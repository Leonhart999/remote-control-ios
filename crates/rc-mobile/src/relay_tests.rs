//! 只在本机启动临时 rc-relay。两端禁用直连，使用合成身份和音频，不打开录音或播放设备。
use super::*;
use rc_audio::{AudioPlayout, DecodedFrame, FRAME_SAMPLES, microphone};
use rc_ident::proof::{DeviceProof, unix_now};
use rc_proto::proto::{ALPN, GP_A, Streaming};
use rc_relay::{client, config::{Config, Tls}, server::Relay, tls};
use std::net::{TcpListener, UdpSocket};

async fn loopback_relay(dir: &std::path::Path) -> Result<(Relay, RelayUrl)> {
    // Windows 可能为 Hyper-V 保留 UDP 端口，先选 UDP 可用端口再检查同端口的 TCP。
    for _ in 0..10 {
        let addr = UdpSocket::bind((Ipv4Addr::LOCALHOST, 0))?.local_addr()?;
        if TcpListener::bind(addr).is_err() { continue; }
        let cfg = Config {
            state_dir: dir.join("relay"),
            http_bind_addr: (Ipv4Addr::LOCALHOST, 0).into(),
            enable_quic_addr_discovery: false,
            tls: Tls { https_bind_addr: addr, ..Tls::default() },
            ..Config::default()
        };
        let resolved = cfg.resolve(&[Ipv4Addr::LOCALHOST.to_string()]).await?;
        let url = resolved.urls[0].clone();
        if let Ok(relay) = Relay::spawn(&cfg, resolved).await {
            return Ok((relay, url));
        }
    }
    anyhow::bail!("Could not bind the local test relay")
}

#[test]
fn microphone_duplex_and_input_over_self_hosted_relay() -> Result<()> {
    let dir = tempfile::tempdir()?;
    let (pcm_tx, pcm_rx) = tokio::sync::oneshot::channel();
    let engine = Engine {
        inner: keep_tests::offline_inner_with_events(&dir.path().join("mobile"), None, Some(pcm_tx)),
        rt: tokio::runtime::Builder::new_multi_thread().worker_threads(2).enable_all().build()?,
    };
    engine.rt.block_on(async {
        tokio::time::timeout(Duration::from_secs(20), async {
            let (relay, url) = loopback_relay(dir.path()).await?;
            let owner = SecretKey::generate();
            tls::learn(&url);
            let ca = tls::ca();
            let code = RelayCode::decode(&relay.first_code()?.expect("fresh relay")).unwrap();
            let urls = client::claim(&code, &owner, "test-host", &ca).await?;
            let guest = Guest::new(engine.inner.me, "test-viewer", GuestKind::Trusted);
            assert!(client::set_guests(&urls, &owner, &ca, &[guest]).await?.is_empty());
            engine.inner.store.lock().unwrap().add_own_relay(&urls);
            let host = Endpoint::builder(iroh::endpoint::presets::Minimal)
                .secret_key(owner).alpns(vec![ALPN.to_vec()])
                .clear_ip_transports()
                .relay_mode(iroh::RelayMode::Custom(net_util::build_relay_map(&urls, &[], true)))
                .ca_tls_config(ca).bind().await?;
            host.online().await;
            let token = 71;
            engine.connect_with_watch_windows_token(&host.id().to_string(), 320, 200, 60, true,
                1280, 720, 60, WIN_WATCH_FULL, token)?;
            let conn = host.accept().await.expect("test host closed").await?;
            let (mut send, mut recv) = conn.accept_bi().await?;
            let Msg::Hello { proof, .. } = read_msg(&mut recv).await? else { panic!("expected Hello") };
            let proof = DeviceProof::check(&proof, &conn.remote_id(), unix_now()).unwrap();
            assert!(proof.device == engine.inner.me);
            assert_eq!(net_util::selected_path(&conn).0, PathKind::Relay);
            assert!(!net_util::has_direct_path(&conn));
            let info = Msg::Info { width: 320, height: 200, encoder: "test".into(),
                streaming: Streaming { microphone_supported: true, ime_supported: true, ..Default::default() } };
            send.write_all(&info.encode()).await?;
            while engine.microphone_state(token) != 1 { tokio::task::yield_now().await; }
            assert!(!engine.set_microphone(token + 1, true));
            assert!(engine.set_microphone(token, true));
            let stream = loop {
                if let Msg::Microphone { stream, enabled: true } = read_msg(&mut recv).await? { break stream; }
            };
            let samples: [i16; FRAME_SAMPLES] = std::array::from_fn(|i| if i % 120 < 60 { 8000 } else { -8000 });
            assert!(!engine.push_microphone_pcm(token, &samples));
            send.write_all(&Msg::MicrophoneState { stream, active: true }.encode()).await?;
            while engine.microphone_state(token) != 3 { tokio::task::yield_now().await; }
            assert!(!engine.push_microphone_pcm(token + 1, &samples));

            // 在同一条会话上验证输入消息、麦克风数据报和反向桌面音频，不操作系统输入设备。
            let pad = GamepadState { slot: 1, active_mask: 2, buttons: GP_A, rx: -789, ..Default::default() };
            engine.send_mouse_delta(15, -12);
            engine.send_gamepad_state(pad);
            engine.send_pen(2, 40, 50, 600, -5, 7, 2);
            engine.ime_tap_up(token, 11);
            let mut inputs = Vec::new();
            while inputs.len() < 4 {
                let msg = read_msg(&mut recv).await?;
                if rc_viewer::control::is_common_input(&msg) { inputs.push(msg); }
            }
            assert_eq!(inputs, [Msg::MouseDelta { dx: 15, dy: -12 }, Msg::GamepadState(pad),
                Msg::Pen { phase: 2, x: 40, y: 50, pressure: 600, tilt_x: -5, tilt_y: 7, flags: 2 },
                Msg::ImeTapUp { seq: 11 }]);
            let mut playout = AudioPlayout::new(true)?;
            for seq in 0..3u16 {
                while !engine.push_microphone_pcm(token, &samples) { tokio::task::yield_now().await; }
                let packet = loop {
                    let data = conn.read_datagram().await?;
                    if let Some(p) = microphone::parse(&data, stream) { break p; }
                };
                assert_eq!(packet.seq, seq);
                let mut audio = vec![rc_stream::wire::T_AUDIO];
                audio.extend_from_slice(&seq.to_be_bytes());
                audio.push(1);
                audio.extend_from_slice(&packet.payload);
                playout.push_packet(packet, Instant::now(), true);
                conn.send_datagram(audio.into())?;
            }
            let now = Instant::now();
            playout.tick_and_prime(now);
            let Some(DecodedFrame::Opus { ch: 1, samples: decoded }) = playout.next_frame(now, 0)
                else { panic!("missing uplink audio") };
            assert_eq!(decoded.len(), FRAME_SAMPLES);
            assert!(decoded.iter().any(|v| v.abs() > 0.01));
            assert_eq!(pcm_rx.await?, (token, 48_000, 1, FRAME_SAMPLES * 2));
            assert_eq!(net_util::selected_path(&conn).0, PathKind::Relay);
            engine.on_background();
            assert!(!engine.push_microphone_pcm(token, &samples));
            loop {
                if let Msg::Microphone { stream: stopped, enabled } = read_msg(&mut recv).await? {
                    assert_eq!((stopped, enabled), (stream, false));
                    break;
                }
            }
            engine.disconnect();
            assert_eq!(engine.microphone_state(token), 0);
            host.close().await;
            relay.shutdown().await?;
            Ok::<(), anyhow::Error>(())
        }).await?
    })
}
