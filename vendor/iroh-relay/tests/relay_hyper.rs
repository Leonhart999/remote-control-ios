//! Embeds the relay inside a plain hyper HTTP server. Routes `/relay`
//! through [`RelayServiceWithNotify`] and serves a `/ping` probe matching
//! the iroh-relay server's built-in probe.

#![cfg(feature = "server")]

use std::{convert::Infallible, net::SocketAddr, sync::Arc, time::Duration};

use bytes::Bytes;
use http::{HeaderMap, Method, Response, StatusCode, header::ACCESS_CONTROL_ALLOW_ORIGIN};
use http_body_util::Full;
use hyper::{
    Request,
    body::Incoming,
    server::conn::http1,
    service::{Service as _, service_fn},
};
use hyper_util::rt::TokioIo;
use iroh_base::{RelayUrl, SecretKey};
use iroh_dns::dns::DnsResolver;
use iroh_relay::{
    KeyCache,
    client::ClientBuilder,
    http::{RELAY_PATH, RELAY_PROBE_PATH},
    server::{
        AllowAll, Metrics,
        http_server::{BytesBody, Handlers, RelayService, RelayServiceWithNotify},
        streams::MaybeTlsStream,
    },
    tls::{CaTlsConfig, default_provider},
};
use n0_error::{Result, StdResultExt};
use n0_future::task::AbortOnDropHandle;
use n0_tracing_test::traced_test;
use rand::{RngExt, SeedableRng};
use tokio::{net::TcpListener, sync::Notify};

async fn dispatch(req: Request<Incoming>, service: RelayService) -> Response<BytesBody> {
    match (req.method(), req.uri().path()) {
        (&Method::GET, RELAY_PROBE_PATH) => Response::builder()
            .status(StatusCode::OK)
            .header(ACCESS_CONTROL_ALLOW_ORIGIN, "*")
            .body(Box::new(Full::new(Bytes::new())) as BytesBody)
            .expect("valid response"),
        (&Method::GET, RELAY_PATH) => RelayServiceWithNotify::new(service, Arc::new(Notify::new()))
            .call(req)
            .await
            .expect("RelayServiceWithNotify::call returns Ok"),
        _ => Response::builder()
            .status(StatusCode::NOT_FOUND)
            .body(Box::new(Full::new("not found".into())) as BytesBody)
            .expect("valid response"),
    }
}

async fn serve_hyper() -> Result<(SocketAddr, AbortOnDropHandle<()>)> {
    let service = RelayService::new(
        Handlers::default(),
        HeaderMap::new(),
        None,
        KeyCache::new(1024),
        Arc::new(AllowAll),
        Arc::new(Metrics::default()),
    );

    let listener = TcpListener::bind("127.0.0.1:0").await?;
    let addr = listener.local_addr()?;
    let task = tokio::spawn(async move {
        loop {
            let Ok((stream, _)) = listener.accept().await else {
                return;
            };
            // The relay handler downcasts the hyper `Upgraded` back to
            // `TokioIo<MaybeTlsStream>`, so wrap the stream as such.
            let stream = MaybeTlsStream::Plain(stream);
            let service = service.clone();
            tokio::spawn(async move {
                http1::Builder::new()
                    .serve_connection(
                        TokioIo::new(stream),
                        service_fn(move |req: Request<Incoming>| {
                            let service = service.clone();
                            async move { Ok::<_, Infallible>(dispatch(req, service).await) }
                        }),
                    )
                    .with_upgrades()
                    .await
                    .expect("serve_connection failed");
            });
        }
    });
    Ok((addr, AbortOnDropHandle::new(task)))
}

/// A successful TLS handshake must reach HTTP with the original IP identity.
/// The stub stops after the first request; it never forwards a CONNECT.
#[tokio::test]
async fn ipv6_tls_direct_and_proxy() {
    use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};
    use tokio_rustls::TlsAcceptor;

    for (via_proxy, matching_cert) in [(false, true), (true, true), (false, false), (true, false)] {
        let san = if matching_cert { "::1" } else { "127.0.0.1" };
        let cert = rcgen::generate_simple_self_signed(vec![san.into()]).unwrap();
        let der = cert.cert.der().clone();
        let key = rustls::pki_types::PrivatePkcs8KeyDer::from(cert.signing_key.serialize_der());
        let server_config = rustls::ServerConfig::builder_with_provider(default_provider())
            .with_safe_default_protocol_versions()
            .unwrap()
            .with_no_client_auth()
            .with_single_cert(vec![der.clone()], key.into())
            .unwrap();
        let client_config = CaTlsConfig::custom_roots([der])
            .client_config(default_provider())
            .unwrap();
        let listener = TcpListener::bind("[::1]:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let endpoint = format!("https://{addr}");
        let relay = if via_proxy {
            "https://[::1]:8443"
        } else {
            &endpoint
        };
        let mut client = ClientBuilder::new(
            relay.parse::<RelayUrl>().unwrap(),
            SecretKey::from_bytes(&[17; 32]),
            DnsResolver::new(),
        )
        .tls_client_config(client_config);
        if via_proxy {
            client = client.proxy_url(endpoint.parse().unwrap());
        }
        let observe = async {
            let (tcp, _) = listener.accept().await.unwrap();
            let tls = TlsAcceptor::from(Arc::new(server_config)).accept(tcp).await;
            if !matching_cert {
                assert!(tls.is_err(), "wrong IP SAN unexpectedly accepted");
                return;
            }
            let mut io = BufReader::new(tls.unwrap());
            let mut request = String::new();
            io.read_line(&mut request).await.unwrap();
            let expected = if via_proxy {
                "CONNECT [::1]:8443 HTTP/1.1".to_owned()
            } else {
                format!("GET {RELAY_PATH} HTTP/1.1")
            };
            assert_eq!(request.trim_end(), expected);
            io.get_mut()
                .write_all(b"HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\n\r\n")
                .await
                .unwrap();
        };
        let (_, result) = tokio::time::timeout(Duration::from_secs(5), async {
            tokio::join!(observe, client.connect())
        })
        .await
        .expect("loopback TLS timed out");
        assert!(result.is_err(), "stub never establishes a relay session");
    }
}

#[tokio::test]
#[traced_test]
async fn relay_embed_hyper() -> Result<()> {
    let _ = rustls::crypto::ring::default_provider().install_default();
    let (addr, _guard) = serve_hyper().await?;

    let res = reqwest::get(format!("http://{addr}/ping"))
        .await
        .std_context("ping request")?;
    assert_eq!(res.status(), 200);

    // Connect a relay client to `/relay`.
    let mut rng = rand_chacha::ChaCha8Rng::seed_from_u64(0u64);
    let relay_url: RelayUrl = format!("http://{addr}").parse()?;
    let tls_config = CaTlsConfig::default().client_config(default_provider())?;
    tokio::time::timeout(
        Duration::from_secs(5),
        ClientBuilder::new(
            relay_url,
            SecretKey::from_bytes(&rng.random()),
            DnsResolver::new(),
        )
        .tls_client_config(tls_config)
        .connect(),
    )
    .await
    .std_context("timeout")??;
    Ok(())
}
