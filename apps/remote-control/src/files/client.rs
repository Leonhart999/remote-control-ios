use std::{
    future::Future,
    path::PathBuf,
    pin::Pin,
    sync::{Arc, Mutex},
};

use anyhow::Result;
use iroh::{EndpointId, endpoint::Connection};
use rc_files::DialError;
use rc_proto::files::{FILES_ALPN, validate_text};
use tokio::sync::mpsc::UnboundedReceiver;
use tokio_util::sync::CancellationToken;

use super::{
    api::{Direction, FileCommand, FileUiEvent, Phase, TransferHub, TransferJobSnapshot},
    new_batch_id, new_job_id,
};

#[derive(Clone)]
pub(crate) struct FileLink {
    conn: Connection,
    // Keeps the dial endpoint alive; a FileLink must never close a shared endpoint.
    _endpoint: Option<iroh::Endpoint>,
    _lease: Option<Arc<dyn std::any::Any + Send + Sync>>,
    proof: String,
}

impl FileLink {
    pub(crate) fn direct(conn: Connection) -> Self {
        Self { conn, _endpoint: None, _lease: None, proof: String::new() }
    }

    pub(crate) fn delegated(conn: Connection, endpoint: iroh::Endpoint, proof: String) -> Self {
        Self { conn, _endpoint: Some(endpoint), _lease: None, proof }
    }

    pub(crate) fn with_lease(mut self, lease: Arc<dyn std::any::Any + Send + Sync>) -> Self {
        self._lease = Some(lease);
        self
    }
}

impl std::ops::Deref for FileLink {
    type Target = Connection;

    fn deref(&self) -> &Connection {
        &self.conn
    }
}

type Dial = dyn Fn(EndpointId) -> Pin<Box<dyn Future<Output = Result<FileLink>> + Send>> + Send + Sync;

pub(crate) async fn run<F>(
    mut rx: UnboundedReceiver<FileCommand>,
    hub: Arc<TransferHub>,
    on_event: impl Fn(FileUiEvent) + Send + Sync + 'static,
    dial: impl Fn(EndpointId) -> F + Send + Sync + 'static,
) where
    F: Future<Output = Result<FileLink>> + Send + 'static,
{
    let dial: Arc<Dial> = Arc::new(move |id| Box::pin(dial(id)));
    let emit: Arc<dyn Fn(FileUiEvent) + Send + Sync> = Arc::new(on_event);

    let mut watch_rx = hub.subscribe();
    let watch_emit = emit.clone();
    let watcher = tokio::spawn(async move {
        while watch_rx.changed().await.is_ok() {
            let jobs = watch_rx.borrow_and_update().clone();
            (watch_emit)(FileUiEvent::Jobs(jobs));
        }
    });

    while let Some(cmd) = rx.recv().await {
        match cmd {
            FileCommand::Cancel { job_id } => {
                hub.cancel(&job_id);
            }
            FileCommand::Retry { job_id } => {
                if let Some((peer, sources, batch_id)) = hub.get_retry(&job_id) {
                    spawn_send(peer, sources, Some((job_id, batch_id)), hub.clone(), dial.clone(), emit.clone());
                }
            }
            FileCommand::Send { peer, sources } => {
                if sources.is_empty() {
                    (emit)(FileUiEvent::Error {
                        message: crate::i18n::tr("没有可发送的文件", "No files selected").into(),
                    });
                    continue;
                }
                spawn_send(peer, sources, None, hub.clone(), dial.clone(), emit.clone());
            }
            FileCommand::SendText { peer, text } => {
                if let Err(e) = validate_text(&text) {
                    (emit)(FileUiEvent::Error { message: format!("{e:#}") });
                    continue;
                }
                spawn_send_text(peer, text, dial.clone(), emit.clone());
            }
        }
    }

    hub.cancel_all();
    watcher.abort();
}

fn dial_error(error: anyhow::Error) -> DialError {
    use iroh::endpoint::{ConnectError, ConnectingError, ConnectionError};
    if let Some(typed) = error.downcast_ref::<DialError>() {
        return typed.clone();
    }
    let connection = error.chain().find_map(|cause| cause.downcast_ref::<ConnectionError>());
    if let Some(ConnectionError::ApplicationClosed(close)) = connection {
        let code = close.error_code.into_inner();
        let message = file_close_message(code);
        return if code == u64::from(crate::net::CLOSE_HANDOFF) {
            DialError::Transient(message.into())
        } else {
            DialError::Fatal(message.into())
        };
    }
    let message = format!("{error:#}");
    if connection.is_some_and(|e| matches!(e, ConnectionError::TimedOut | ConnectionError::Reset))
        || error.is::<tokio::time::error::Elapsed>()
        || error.downcast_ref::<std::io::Error>().is_some_and(|e| matches!(e.kind(),
            std::io::ErrorKind::TimedOut | std::io::ErrorKind::ConnectionRefused |
            std::io::ErrorKind::ConnectionReset | std::io::ErrorKind::ConnectionAborted |
            std::io::ErrorKind::NetworkUnreachable | std::io::ErrorKind::HostUnreachable))
        || (connection.is_none() && error.downcast_ref::<ConnectError>().is_some_and(|e| !matches!(e,
            ConnectError::Connecting { source: ConnectingError::HandshakeFailure { .. }, .. })))
    {
        DialError::Transient(message)
    } else {
        DialError::Fatal(message)
    }
}

async fn connect_identified(dial: &Arc<Dial>, peer: EndpointId, text: bool) -> Result<FileLink, DialError> {
    let link = (dial)(peer).await.map_err(dial_error)?;
    if link.remote_id() != peer || link.alpn() != FILES_ALPN {
        return Err(DialError::Fatal("wrong file peer".into()));
    }
    if let Err(e) = rc_net::net::wait_file_path_allowed(&link, rc_net::net::FILE_PATH_UPGRADE_GRACE).await {
        if e.is::<iroh::endpoint::ConnectionError>() { return Err(dial_error(e)); }
        link.close(crate::net::CLOSE_NO_DIRECT.into(), rc_net::net::FILE_PATH_ERR.as_bytes());
        return Err(DialError::Fatal(rc_net::net::FILE_PATH_ERR.into()));
    }
    let proof = if text { format!("text:{}", link.proof) } else { link.proof.clone() };
    crate::net::send_file_identity(&link, &proof).await.map_err(|e|
        dial_error(link.close_reason().map_or(e, Into::into)))?;
    Ok(link)
}

fn spawn_send(
    peer: EndpointId,
    sources: Vec<PathBuf>,
    reuse: Option<(String, [u8; 16])>,
    hub: Arc<TransferHub>,
    dial: Arc<Dial>,
    emit: Arc<dyn Fn(FileUiEvent) + Send + Sync>,
) {
    tokio::spawn(async move {
        let (job_id, batch_id) = match reuse {
            Some(pair) => pair,
            None => {
                let Ok(job_id) = new_job_id() else { return };
                let Ok(batch_id) = new_batch_id() else { return };
                (job_id, batch_id)
            }
        };
        let cancel = CancellationToken::new();
        hub.register_cancel(job_id.clone(), Some(peer), cancel.clone());
        let title = sources.first().and_then(|path| path.file_name())
            .map(|name| name.to_string_lossy().into_owned())
            .unwrap_or_else(|| crate::i18n::tr("文件传输", "File transfer").into());
        let scan = tokio::task::spawn_blocking(move || {
            rc_files::collect_sources(&sources).map(|entries| (entries, sources))
        }).await;
        let (collected, sources) = match scan.unwrap_or_else(|join_error| Err(join_error.into())) {
            Ok(batch) => batch,
            Err(e) => {
                let message = format!("{e:#}");
                hub.upsert(TransferJobSnapshot {
                    job_id, peer_id: peer.to_string(), direction: Direction::Send, phase: Phase::Failed,
                    title, files_done: 0, files_total: 0, bytes_done: 0, bytes_total: 0,
                    speed_bps: 0.0, eta_secs: None, primary_saved_path: None, saved_dir: None, saved_file_paths: None,
                    error_message: Some(message.clone()), can_retry: false, can_cancel: false,
                    updated_at_ms: TransferJobSnapshot::now_ms(),
                });
                (emit)(FileUiEvent::Error { message });
                return;
            }
        };
        hub.register_retry(job_id.clone(), peer, sources, batch_id);

        let held_link: Arc<Mutex<Option<FileLink>>> = Arc::new(Mutex::new(None));
        let dial_fn = {
            let dial = dial.clone();
            let held_link = held_link.clone();
            move || {
                let dial = dial.clone();
                let held_link = held_link.clone();
                async move {
                    let link = connect_identified(&dial, peer, false).await?;
                    let conn = link.conn.clone();
                    *held_link.lock().unwrap() = Some(link);
                    Ok(conn)
                }
            }
        };

        let hub_cb = hub.clone();
        let res = rc_files::send_batch(
            dial_fn,
            peer.to_string(),
            job_id.clone(),
            batch_id,
            collected,
            cancel,
            move |snap| hub_cb.upsert(snap),
        )
        .await;

        hub.finish_cancel(&job_id);
        drop(held_link);

        if let Err(e) = res {
            (emit)(FileUiEvent::Error { message: format!("{e:#}") });
        }
    });
}

fn spawn_send_text(
    peer: EndpointId,
    text: String,
    dial: Arc<Dial>,
    emit: Arc<dyn Fn(FileUiEvent) + Send + Sync>,
) {
    tokio::spawn(async move {
        let res = async {
            let link = connect_identified(&dial, peer, true).await?;
            rc_files::send_text(&link, &text).await?;
            Ok::<_, anyhow::Error>(())
        }
        .await;
        if let Err(e) = res {
            (emit)(FileUiEvent::Error { message: text_send_error(&e) });
        }
    });
}

fn file_close_message(code: u64) -> &'static str {
    if code == u64::from(crate::net::CLOSE_NO_DIRECT) {
        rc_net::net::FILE_PATH_ERR
    } else {
        crate::net::close_text(u32::try_from(code).unwrap_or(u32::MAX))
    }
}

fn text_send_error(error: &anyhow::Error) -> String {
    match error.root_cause().downcast_ref::<iroh::endpoint::ConnectionError>() {
        Some(iroh::endpoint::ConnectionError::ApplicationClosed(close)) => {
            file_close_message(close.error_code.into_inner()).into()
        }
        _ => format!("{error:#}"),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::files::{Host, api::FileTransferHandle, receive_text};
    use std::{fs, time::Duration};
    use tokio::time::timeout;

    fn test_dir() -> PathBuf {
        let dir = std::env::temp_dir().join(format!("rc-files-v2-{:032x}", crate::files::new_nonce().unwrap()));
        fs::create_dir(&dir).unwrap();
        #[cfg(unix)]
        let dir = dir.canonicalize().unwrap();
        dir
    }

    #[tokio::test]
    async fn missing_send_source_reports_failed_job_and_error_without_retry() -> Result<()> {
        let root = test_dir();
        let missing = root.join("missing.txt");
        let peer = iroh::SecretKey::from_bytes(&[7; 32]).public();

        for retry in [false, true] {
            let (handle, rx) = FileTransferHandle::channel();
            let hub = Arc::new(TransferHub::new());
            let (events, mut inbox) = tokio::sync::mpsc::unbounded_channel();
            let worker = tokio::spawn(run(rx, hub.clone(), move |ev| {
                events.send(ev).unwrap();
            }, |_| async { panic!("pre-flight failure must not dial") }));

            let sources = vec![missing.clone()];
            let cmd = if retry {
                let job_id = new_job_id()?;
                hub.register_retry(job_id.clone(), peer, sources, new_batch_id()?);
                FileCommand::Retry { job_id }
            } else {
                FileCommand::Send { peer, sources }
            };
            handle.request(cmd)?;
            timeout(Duration::from_secs(5), async {
                let (mut failed, mut error) = (None, None);
                while failed.is_none() || error.is_none() {
                    match inbox.recv().await.expect("file client stopped") {
                        FileUiEvent::Jobs(jobs) => {
                            let job = jobs.into_iter().next().expect("missing failed job");
                            assert_eq!(job.phase, Phase::Failed);
                            assert_eq!(job.title, "missing.txt");
                            assert!(!job.can_retry && !job.can_cancel);
                            assert!(hub.get_retry(&job.job_id).is_none());
                            assert!(!hub.cancel(&job.job_id));
                            failed = Some(job.error_message.expect("missing job error"));
                        }
                        FileUiEvent::Error { message } => error = Some(message),
                        FileUiEvent::Text { .. } => panic!("unexpected text"),
                    }
                }
                assert!(error.as_ref().unwrap().contains("missing.txt"));
                assert_eq!(failed, error);
            }).await?;
            drop(handle);
            worker.await?;
        }
        fs::remove_dir(root)?;
        Ok(())
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn loopback_batch_send_recv_and_retry() -> Result<()> {
        use iroh::{Endpoint, RelayMode, endpoint::presets::Minimal};
        let root = test_dir();
        let dest = root.join("dest");
        let source = root.join("source");
        fs::create_dir(&dest)?;
        fs::create_dir(&source)?;
        fs::create_dir(source.join("empty"))?;
        let data = vec![0x67; rc_proto::files::CHUNK_SIZE + 31];
        fs::write(source.join("sample.bin"), &data)?;
        fs::write(source.join("b.txt"), b"new")?;

        let bind = || {
            Endpoint::builder(Minimal)
                .alpns(vec![FILES_ALPN.to_vec()])
                .relay_mode(RelayMode::Disabled)
                .bind_addr("127.0.0.1:0")
                .unwrap()
                .bind()
        };
        let (a, b) = tokio::try_join!(bind(), bind())?;
        let peer = b.id();
        let addr = b.bound_sockets().into_iter().find(|a| a.is_ipv4() && a.ip().is_loopback()).unwrap();

        let host = Arc::new(Host::default());
        let host_srv = host.clone();
        let dest_str = dest.to_str().unwrap().to_owned();
        let server_ep = b.clone();
        let server_task = tokio::spawn(async move {
            while let Some(inc) = server_ep.accept().await {
                let Ok(conn) = inc.await else { break };
                let host_srv = host_srv.clone();
                let dest_str = dest_str.clone();
                tokio::spawn(async move {
                    let _ = crate::net::read_file_identity(&conn).await;
                    let _ = host_srv
                        .serve(&conn, conn.remote_id(), false, Some(dest_str), async || Ok(true), |_| {})
                        .await;
                });
            }
        });

        let (handle, rx) = FileTransferHandle::channel();
        let hub = Arc::new(TransferHub::new());
        let (events, mut inbox) = tokio::sync::mpsc::unbounded_channel();
        let client_ep = a.clone();
        let worker = tokio::spawn(run(
            rx,
            hub.clone(),
            move |ev| {
                let _ = events.send(ev);
            },
            move |target| {
                let ep = client_ep.clone();
                async move {
                    let conn = ep.connect(crate::net::dial_addr(target, &[addr], &[]), FILES_ALPN).await?;
                    Ok(FileLink::direct(conn))
                }
            },
        ));

        handle.request(FileCommand::Send { peer, sources: vec![source.clone()] })?;
        let total = data.len() as u64 + 3;
        timeout(Duration::from_secs(12), async {
            loop {
                match inbox.recv().await.expect("file client stopped") {
                    FileUiEvent::Error { message } => anyhow::bail!("file client: {message}"),
                    FileUiEvent::Text { .. } => panic!("unexpected text"),
                    FileUiEvent::Jobs(jobs) => {
                        if let Some(job) = jobs.first() {
                            if job.bytes_total != 0 {
                                assert_eq!(job.bytes_total, total);
                            }
                            if job.phase == Phase::Completed {
                                assert_eq!(job.bytes_done, total);
                                return Ok::<_, anyhow::Error>(());
                            }
                        }
                    }
                }
            }
        })
        .await??;

        assert!(dest.join("source/empty").is_dir());
        assert_eq!(fs::read(dest.join("source/sample.bin"))?, data);
        assert_eq!(fs::read(dest.join("source/b.txt"))?, b"new");

        drop(handle);
        worker.await?;
        server_task.abort();
        a.close().await;
        b.close().await;
        fs::remove_dir_all(root)?;
        Ok(())
    }

    #[test]
    fn text_send_error_translates_only_peer_application_close() {
        use iroh::endpoint::{ApplicationClose, ConnectionError, ReadError, ReadExactError};

        let receipt_error = |error| anyhow::Error::new(ReadExactError::from(ReadError::ConnectionLost(error)));
        let denied = receipt_error(ConnectionError::ApplicationClosed(ApplicationClose {
            error_code: crate::net::CLOSE_DENIED.into(),
            reason: "text unavailable".into(),
        }));
        assert_eq!(text_send_error(&denied), crate::net::close_text(crate::net::CLOSE_DENIED));

        let timeout = receipt_error(ConnectionError::TimedOut).context("text receipt");
        assert_eq!(text_send_error(&timeout), format!("{timeout:#}"));
    }

    #[test]
    fn dial_classifies_policy_peer_close_and_network_interruption() {
        use iroh::endpoint::{ApplicationClose, ConnectionError, ReadError, ReadExactError};
        let closed = |code: u32| anyhow::Error::new(ReadExactError::from(ReadError::ConnectionLost(
            ConnectionError::ApplicationClosed(ApplicationClose { error_code: code.into(), reason: "closed".into() })
        ))).context("identify");
        assert!(matches!(dial_error(closed(crate::net::CLOSE_LOCKED)),
            DialError::Fatal(msg) if msg == crate::net::close_text(crate::net::CLOSE_LOCKED)));
        assert!(matches!(dial_error(closed(crate::net::CLOSE_NO_DIRECT)),
            DialError::Fatal(msg) if msg == rc_net::net::FILE_PATH_ERR));
        assert!(matches!(dial_error(closed(crate::net::CLOSE_HANDOFF)), DialError::Transient(_)));
        assert!(matches!(dial_error(ConnectionError::TimedOut.into()), DialError::Transient(_)));
        assert!(matches!(dial_error(anyhow::anyhow!("host-only mode")), DialError::Fatal(_)));
    }

    async fn text_loopback() -> Result<(iroh::Endpoint, iroh::Endpoint, Connection, Connection)> {
        use iroh::{Endpoint, RelayMode, endpoint::presets::Minimal};
        let bind = || {
            Endpoint::builder(Minimal)
                .alpns(vec![FILES_ALPN.to_vec()])
                .relay_mode(RelayMode::Disabled)
                .bind_addr("127.0.0.1:0")
                .unwrap()
                .bind()
        };
        let (a, b) = tokio::try_join!(bind(), bind())?;
        let addr = b.bound_sockets().into_iter().find(|a| a.is_ipv4() && a.ip().is_loopback()).unwrap();
        let (client, server) = tokio::join!(
            a.connect(crate::net::dial_addr(b.id(), &[addr], &[]), FILES_ALPN),
            async { b.accept().await.unwrap().await.unwrap() },
        );
        Ok((a, b, client?, server))
    }

    #[tokio::test]
    async fn initial_file_revocation_preserves_peer_close_code() -> Result<()> {
        use iroh::endpoint::ConnectionError;
        let (a, b, client, server) = text_loopback().await?;
        let host = Host::default();
        let result = host.serve(&server, a.id(), false, None,
            async || Err(crate::net::CLOSE_LOCKED), |_| panic!("rejected upload completed")).await;
        assert!(result.is_err());
        assert!(matches!(timeout(Duration::from_secs(5), client.closed()).await?,
            ConnectionError::ApplicationClosed(c)
                if c.error_code.into_inner() == u64::from(crate::net::CLOSE_LOCKED)));
        a.close().await;
        b.close().await;
        Ok(())
    }

    #[tokio::test]
    async fn revoked_upload_closes_with_code_and_cleans_partial_without_notifying() -> Result<()> {
        use iroh::endpoint::ConnectionError;
        use rc_proto::files::{Entry, WireMsg, encode_msg};
        use std::sync::atomic::{AtomicBool, Ordering};
        let (a, b, client, server) = text_loopback().await?;
        let dest = test_dir();
        let configured = dest.to_str().unwrap().to_owned();
        let allowed = Arc::new(AtomicBool::new(true));
        let permit = allowed.clone();
        let host = tokio::spawn(async move {
            Host::default().serve(&server, server.remote_id(), false, Some(configured),
                move || std::future::ready(if permit.load(Ordering::SeqCst) { Ok(false) } else { Err(crate::net::CLOSE_LOCKED) }),
                |_| panic!("cancelled upload completed")).await
        });
        let (mut send, mut recv) = client.open_bi().await?;
        let batch_id = [1; 16];
        let entry = Entry { relative: "sample.bin".into(), size: 16, is_dir: false };
        send.write_all(&encode_msg(&WireMsg::BatchHeader { batch_id, entries: vec![entry] })?).await?;
        let expected = encode_msg(&WireMsg::ResumeReply { offsets: vec![0] })?;
        let mut bytes = vec![0; expected.len()];
        timeout(Duration::from_secs(5), recv.read_exact(&mut bytes)).await??;
        assert_eq!(bytes, expected);
        send.write_all(b"abc").await?;
        let part = rc_files::paths::part_path(&dest, &batch_id, 0);
        timeout(Duration::from_secs(5), async {
            while !part.metadata().is_ok_and(|m| m.len() == 3) {
                tokio::time::sleep(Duration::from_millis(10)).await;
            }
        }).await?;
        allowed.store(false, Ordering::SeqCst);
        // Revocation must close with CLOSE_LOCKED before BatchCancel can race onto the stream.
        assert!(timeout(Duration::from_secs(5), recv.read_to_end(1024)).await?.is_err());
        assert!(matches!(timeout(Duration::from_secs(5), client.closed()).await?,
            ConnectionError::ApplicationClosed(c)
                if c.error_code.into_inner() == u64::from(crate::net::CLOSE_LOCKED)));
        timeout(Duration::from_secs(5), host).await???;
        assert!(!part.exists() && !dest.join("sample.bin").exists());
        a.close().await;
        b.close().await;
        fs::remove_dir(dest)?;
        Ok(())
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn loopback_text_rejection_reports_localized_ui_error() -> Result<()> {
        let (a, b, client, server) = text_loopback().await?;
        let (events, mut inbox) = tokio::sync::mpsc::unbounded_channel();
        let dial: Arc<Dial> = Arc::new(move |_| {
            let link = FileLink::direct(client.clone());
            Box::pin(async move { Ok(link) })
        });
        spawn_send_text(b.id(), "test".into(), dial, Arc::new(move |event| {
            events.send(event).unwrap();
        }));
        assert_eq!(timeout(Duration::from_secs(5), crate::net::read_file_identity(&server)).await??, "text:");
        server.close(crate::net::CLOSE_DENIED.into(), b"text unavailable");
        let Some(FileUiEvent::Error { message }) = timeout(Duration::from_secs(5), inbox.recv()).await? else {
            anyhow::bail!("expected a text-send error");
        };
        assert_eq!(message, crate::net::close_text(crate::net::CLOSE_DENIED));
        a.close().await;
        b.close().await;
        Ok(())
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn loopback_text_push_round_trip() -> Result<()> {
        let (a, b, client, server) = text_loopback().await?;
        let got = Arc::new(Mutex::new(None::<String>));
        let got_srv = got.clone();
        let srv = tokio::spawn(async move {
            receive_text(&server, async move |text| {
                *got_srv.lock().unwrap() = Some(text);
                Ok(())
            })
            .await
        });
        rc_files::send_text(&client, "hello v2").await?;
        timeout(Duration::from_secs(5), srv).await???;
        assert_eq!(got.lock().unwrap().as_deref(), Some("hello v2"));
        a.close().await;
        b.close().await;
        Ok(())
    }
}
