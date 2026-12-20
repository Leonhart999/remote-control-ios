//! 模拟器本地 QUIC 回环。仅使用合成数据，固定丢包位置，不连接真实主机或中转。
use std::{net::SocketAddr, sync::Arc, time::Duration};

use bytes::Bytes;
use iroh::{Endpoint, EndpointAddr, RelayMode, TransportAddr, endpoint::presets::Minimal};
use rc_proto::proto::FrameHeader;
use rc_stream::{fec::FrameEncoder, wire::{self, Resend, ShardHeader}};
use rc_viewer::video_rx::{self, FramePush, Sample};
use tokio::{sync::mpsc, time::{self, Instant}};

const ALPN: &[u8] = b"rc-loopback-test";
const FRAMES: u32 = 600;

async fn endpoint() -> Endpoint {
    Endpoint::builder(Minimal)
        .relay_mode(RelayMode::Disabled)
        .clear_ip_transports()
        .bind_addr(SocketAddr::from(([127, 0, 0, 1], 0))).unwrap()
        .transport_config(rc_net::net::transport_config())
        .alpns(vec![ALPN.to_vec()])
        .bind().await.unwrap()
}

async fn exercise(loss: bool, lose_request: bool) {
    let host = endpoint().await;
    let viewer = endpoint().await;
    let addr = host.bound_sockets().into_iter().find(|a| a.is_ipv4()).unwrap();
    assert!(addr.ip().is_loopback());
    let remote = EndpointAddr::from_parts(host.id(), [TransportAddr::Ip(addr)]);
    let (rx, tx) = tokio::join!(viewer.connect(remote, ALPN), async { host.accept().await.unwrap().await.unwrap() });
    let (ctrl, mut keys) = mpsc::unbounded_channel();
    let (events, mut output) = mpsc::unbounded_channel();
    let counts = Arc::new(std::sync::atomic::AtomicU32::new(0));
    let fec = counts.clone();
    let task = tokio::spawn(video_rx::run(rx.unwrap(), ctrl, move |frame| {
        assert_eq!(frame.data.len(), 24 * 1024);
        assert!(frame.data.iter().all(|&b| b == frame.frame as u8));
        output_timestamp(&events, frame.frame);
        FramePush::Queued
    }, |_| {}, || false, move |s| {
        if matches!(s, Sample::Picture { recovered: true, .. }) {
            fec.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        }
    }));
    let mut encoder = FrameEncoder::new();
    let mut cache = std::collections::BTreeMap::new();
    let mut asked = [0u32; FRAMES as usize];
    let (mut skipped, mut expected, mut resent, mut dropped_requests) = (0, 0, 0, 0);
    let mut idr = false;
    let mut clock = time::interval(Duration::from_micros(16667));
    clock.set_missed_tick_behavior(time::MissedTickBehavior::Delay);
    let mut idx = 0;
    let mut key_requests = 0;
    let mut end = None;
    loop {
        tokio::select! {
            _ = clock.tick() => {
                if idx == FRAMES {
                    if Instant::now() >= *end.get_or_insert_with(|| Instant::now()+Duration::from_millis(250)) { break; }
                    continue;
                }
                let key = idx % 60 == 0 || std::mem::take(&mut idr);
                let h = FrameHeader { key, hevc: false, yuv444: false, width: 1920, height: 1080, host_us: idx*16667 };
                let packets = encoder.encode_frame(idx, &[h.to_bytes().as_slice(), &vec![idx as u8; 24*1024]].concat(), 1160, 20, 1);
                let parity = ShardHeader::parse(&packets[0]).unwrap().0.parity as usize;
                let omit = match (loss, idx % 10) { (true, 2) => parity, (true, 5) => parity + 2, _ => 0 };
                expected += packets.len();
                skipped += omit;
                for (i, pkt) in packets.iter().enumerate() {
                    if !(1..1+omit).contains(&i) { tx.send_datagram(Bytes::copy_from_slice(pkt)).unwrap(); }
                }
                cache.insert(idx, packets);
                if idx >= 30 { cache.remove(&(idx-30)); }
                idx += 1;
            }
            Some(_) = keys.recv() => { key_requests += 1; idr = true; }
            packet = tx.read_datagram() => {
                let packet = packet.unwrap();
                let Some(req) = Resend::parse(&packet) else { continue };
                let Some(packets) = cache.get(&req.frame) else { continue };
                let count = &mut asked[req.frame as usize];
                *count += 1;
                if lose_request && *count == 1 && req.frame % 20 == 5 {
                    dropped_requests += 1;
                    continue;
                }
                let indices = if req.shards.is_empty() {
                    (0..ShardHeader::parse(&packets[0]).unwrap().0.data).collect()
                } else { req.shards };
                for i in indices {
                    tx.send_datagram(wire::resent_shard(&packets[i as usize]).into()).unwrap();
                    resent += 1;
                }
            }
        }
    }
    task.abort();
    assert!(task.await.unwrap_err().is_cancelled());
    let mut frames = Vec::new();
    while let Ok(item) = output.try_recv() { frames.push(item); }
    assert!(frames.windows(2).all(|w| w[0].0 < w[1].0));
    let mut gaps: Vec<_> = frames.windows(2).map(|w| (w[1].1-w[0].1).as_micros()).collect();
    gaps.sort_unstable();
    let requests: u32 = asked.iter().sum();
    let line = format!("loss={loss} lose_request={lose_request} sent={FRAMES} delivered={} omitted={skipped}/{expected} requests={requests} requests_lost={dropped_requests} resent={resent} key_requests={key_requests} recovered={} p99_us={}",
        frames.len(), counts.load(std::sync::atomic::Ordering::Relaxed), gaps[gaps.len()*99/100]);
    println!("{line}");
    #[cfg(target_env = "ohos")]
    {
        #[link(name = "hilog_ndk.z")]
        unsafe extern "C" {
            fn OH_LOG_Print(kind: i32, level: i32, domain: u32, tag: *const i8, fmt: *const i8, ...) -> i32;
        }
        let line = std::ffi::CString::new(line).unwrap();
        unsafe { OH_LOG_Print(0, 4, 0, c"RCBench".as_ptr().cast(), c"%{public}s".as_ptr().cast(), line.as_ptr()); }
    }
    viewer.close().await;
    host.close().await;
}

fn output_timestamp(events: &mpsc::UnboundedSender<(u32, Instant)>, frame: u32) {
    events.send((frame, Instant::now())).unwrap();
}

#[cfg(target_env = "ohos")]
#[unsafe(no_mangle)]
pub extern "C" fn run_loopback() {
    main();
}

#[tokio::main(worker_threads = 3)]
async fn main() {
    for (loss, lose_request) in [(false, false), (true, false), (true, true)] {
        time::timeout(Duration::from_secs(20), exercise(loss, lose_request)).await.unwrap();
    }
}
