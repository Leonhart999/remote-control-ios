//! Layer 0 deterministic virtual-clock invariant test suite.
//!
//! Covers the core physical invariants:
//! 1. Byte conservation, bounded backlog, and valid frame delivery under FIFO bottleneck
//!    and token-bucket policer links using the stateless media budget projection.
//! 2. Finite time to picture without `NeedKey` storm/oscillation after burst loss/blackout.

#[allow(dead_code)]
#[path = "support/link.rs"]
mod link;

use std::{
    collections::HashSet,
    time::{Duration, Instant},
};

use link::{Link, LinkConfig};
use rc_proto::{
    proto::{FRAME_HDR, FrameHeader, KeyframeStreamHeader, Msg},
    reorder::Reorder,
};
use rc_stream::{
    fec::{Assembler, FrameEncoder, ShardLayout},
    ledger::{FecTracker, MIN_ENCODER_BPS, playout_bytes},
};

const MAX_DATAGRAM: usize = 1200;
const PLAYOUT_WINDOW: Duration = Duration::from_millis(120);
const FRAME_INTERVAL: Duration = Duration::from_millis(33);
const REPORT_INTERVAL: Duration = Duration::from_millis(100);
const ASSEMBLER_LINGER: Duration = Duration::from_millis(150);

fn frame_header(key: bool, frame_idx: u32) -> FrameHeader {
    FrameHeader {
        key,
        hevc: false,
        yuv444: false,
        width: 1280,
        height: 720,
        host_us: frame_idx.saturating_mul(33_000),
    }
}

fn synthetic_frame_body(len: usize, seed: u8) -> Vec<u8> {
    (0..len).map(|i| (i as u8).wrapping_mul(31).wrapping_add(seed)).collect()
}

struct BudgetRunStats {
    total_offered_bytes: u64,
    total_delivered_bytes: u64,
    link_in_bytes: u64,
    link_dropped_bytes: u64,
    dropped_queue: u64,
    max_queue_ms: f64,
    delivered_frames: u64,
    offered_frames: u64,
    initial_target_bps: u64,
    min_target_bps: u64,
}

fn run_budget_over_link(
    cfg: LinkConfig,
    seed: u64,
    native_wire_bps: u64,
    duration: Duration,
) -> BudgetRunStats {
    let base = Instant::now();
    let drain_time = cfg.delay + cfg.queue + Duration::from_millis(200);
    let mut net = Link::<Vec<u8>>::new(cfg, seed);
    let mut fec = FecTracker::new();
    let mut encoder = FrameEncoder::new();
    let mut assembler = Assembler::new(ASSEMBLER_LINGER);

    let mut next_frame = Duration::ZERO;
    let mut next_report = REPORT_INTERVAL;
    let mut frame_id = 0u32;
    let mut offered_frames = 0u64;
    let mut delivered_frames = 0u64;
    let mut total_offered_bytes = 0u64;
    let mut total_delivered_bytes = 0u64;
    let mut max_queue_ms = 0.0f64;
    let mut initial_target_bps = 0u64;
    let mut min_target_bps = u64::MAX;

    let total_steps = (duration + drain_time).as_millis() as u64;
    for ms in 0..=total_steps {
        let t = Duration::from_millis(ms);
        let now = base + t;

        if t < duration && t >= next_frame {
            next_frame += FRAME_INTERVAL;
            let control_bytes = 32usize;
            let audio_bytes = 120usize;
            let audio_ctrl_bps = ((control_bytes + audio_bytes) * 8) as u64 * 30;
            net.push(t, vec![0u8; control_bytes + audio_bytes], control_bytes + audio_bytes);
            total_offered_bytes += (control_bytes + audio_bytes) as u64;

            let (fec_num, fec_den) = fec.codec_share(now);
            let p_bytes = playout_bytes(native_wire_bps, PLAYOUT_WINDOW, MAX_DATAGRAM);
            let queued_est = (net.queue_ms() / 1000.0 * native_wire_bps as f64 / 8.0) as usize;
            let target_bps = (native_wire_bps.saturating_sub(audio_ctrl_bps)
                .saturating_mul(95)
                / 100)
                .saturating_mul(fec_num as u64)
                .checked_div(fec_den.max(1) as u64)
                .unwrap_or(0)
                .clamp(MIN_ENCODER_BPS, 16_000_000);
            if initial_target_bps == 0 {
                initial_target_bps = target_bps;
            }
            min_target_bps = min_target_bps.min(target_bps);

            let codec_payload = ((target_bps / 8) * FRAME_INTERVAL.as_millis() as u64 / 1000)
                .clamp(64, 16_000) as usize;
            let hdr = frame_header(frame_id == 0, frame_id).to_bytes();
            let body = synthetic_frame_body(codec_payload, frame_id as u8);
            let data_layout = ShardLayout::new(FRAME_HDR + body.len(), MAX_DATAGRAM);
            let parity = fec.parity_for(data_layout.data_shards(), frame_id == 0, now);
            let layout = data_layout.with_parity(parity);
            let encoded = encoder.encode_frame_parts_with_layout(frame_id, &hdr, &body, layout);
            let mut local_queued = queued_est;
            let mut sent_count = 0usize;

            for pkt in encoded.iter() {
                if local_queued + pkt.len() <= p_bytes {
                    let pkt_len = pkt.len();
                    net.push(t, pkt.to_vec(), pkt_len);
                    total_offered_bytes += pkt_len as u64;
                    local_queued += pkt_len;
                    sent_count += 1;
                } else {
                    break;
                }
            }

            if sent_count > 0 {
                offered_frames += 1;
            }
            frame_id = frame_id.wrapping_add(1);
        }

        for pkt in net.pop_ready(t) {
            total_delivered_bytes += pkt.len() as u64;
            if pkt.len() == 152 && pkt.iter().all(|&b| b == 0) {
                continue;
            }
            if let Some(completed) = assembler.push(&pkt, now) {
                assembler.note_valid_frame(completed.recovered || completed.resent);
                delivered_frames += 1;
            }
        }

        max_queue_ms = max_queue_ms.max(net.queue_ms());
        assembler.expire(now);

        if t >= next_report {
            next_report += REPORT_INTERVAL;
            let report = assembler.take_report();
            if report.shards_expected > 0 {
                fec.observe(report.shards_expected, report.shards_received, report.max_run, now);
            }
        }
    }

    let c = net.counters;
    let link_dropped_bytes =
        c.dropped_queue_bytes + c.dropped_loss_bytes + c.dropped_policer_bytes;
    assert_eq!(
        c.in_bytes,
        c.out_bytes + link_dropped_bytes,
        "link byte conservation violated: {c:?}"
    );
    assert_eq!(total_delivered_bytes, c.out_bytes);

    BudgetRunStats {
        total_offered_bytes,
        total_delivered_bytes,
        link_in_bytes: c.in_bytes,
        link_dropped_bytes,
        dropped_queue: c.dropped_queue,
        max_queue_ms,
        delivered_frames,
        offered_frames,
        initial_target_bps,
        min_target_bps: if min_target_bps == u64::MAX { 0 } else { min_target_bps },
    }
}

#[test]
fn invariant_1_byte_conservation_and_bounded_backlog() {
    let run_duration = Duration::from_secs(4);

    // 1a. FIFO bottleneck: 2.5 Mbps, 500 ms link queue, 20 ms delay, 1% loss.
    let fifo_bps = 2_500_000u64;
    let fifo_cfg = LinkConfig {
        schedule: vec![(fifo_bps as f64, Duration::from_secs(1))],
        queue: Duration::from_millis(500),
        policer_burst: None,
        delay: Duration::from_millis(20),
        loss: 0.01,
        loss_burst: 1,
        hiccup_every: None,
        hiccup: Duration::ZERO,
        hiccup_factor: 1.0,
        catchup_factor: 1.0,
    };
    let fifo_stats = run_budget_over_link(fifo_cfg, 101, fifo_bps, run_duration);
    let fifo_budget =
        (fifo_bps as f64 * run_duration.as_secs_f64() / 8.0) as u64 + 64 * 1024;
    assert!(
        fifo_stats.total_offered_bytes <= fifo_budget,
        "FIFO offered bytes {} exceeded budget {}",
        fifo_stats.total_offered_bytes,
        fifo_budget
    );
    assert_eq!(fifo_stats.total_offered_bytes, fifo_stats.link_in_bytes);
    assert!(
        fifo_stats.max_queue_ms < 250.0,
        "FIFO queue depth {} ms exceeded 250 ms bound",
        fifo_stats.max_queue_ms
    );
    assert_eq!(
        fifo_stats.dropped_queue, 0,
        "stateless budget must bound queue well below the 500 ms link queue limit"
    );
    assert!(
        fifo_stats.delivered_frames >= 80 && fifo_stats.total_delivered_bytes >= 600_000,
        "FIFO delivered too few valid frames/bytes: frames={}/{} bytes={}",
        fifo_stats.delivered_frames,
        fifo_stats.offered_frames,
        fifo_stats.total_delivered_bytes
    );

    // 1b. Token-bucket policer (2 Mbps / 32 KiB): stateless projection under native BBRv3 rate
    // deducts FEC + overhead pre-encode so frames stay within the policer budget and deliver cleanly.
    let policer_bps = 2_000_000u64;
    let policer_cfg = LinkConfig {
        schedule: vec![(policer_bps as f64, Duration::from_secs(1))],
        queue: Duration::from_millis(10),
        policer_burst: Some(32 * 1024),
        delay: Duration::from_millis(15),
        loss: 0.0,
        loss_burst: 1,
        hiccup_every: None,
        hiccup: Duration::ZERO,
        hiccup_factor: 1.0,
        catchup_factor: 1.0,
    };
    let policer_stats = run_budget_over_link(policer_cfg, 202, policer_bps, run_duration);
    assert_eq!(policer_stats.total_offered_bytes, policer_stats.link_in_bytes);
    assert_eq!(
        policer_stats.max_queue_ms, 0.0,
        "policer must never build a FIFO queue"
    );
    assert!(
        policer_stats.min_target_bps <= policer_bps && policer_stats.initial_target_bps <= policer_bps,
        "stateless projection must never exceed native wire rate (init={}, min={})",
        policer_stats.initial_target_bps,
        policer_stats.min_target_bps
    );
    assert!(
        policer_stats.delivered_frames >= 70 && policer_stats.total_delivered_bytes >= 400_000,
        "policer delivered too few valid frames/bytes: frames={} bytes={} (dropped={})",
        policer_stats.delivered_frames,
        policer_stats.total_delivered_bytes,
        policer_stats.link_dropped_bytes
    );
}

#[test]
fn invariant_2_finite_time_to_picture_without_oscillation() {
    let base = Instant::now();
    let cfg = LinkConfig {
        schedule: vec![(4_000_000.0, Duration::from_secs(1))],
        queue: Duration::from_millis(150),
        policer_burst: None,
        delay: Duration::from_millis(15),
        loss: 0.0,
        loss_burst: 1,
        hiccup_every: None,
        hiccup: Duration::ZERO,
        hiccup_factor: 1.0,
        catchup_factor: 1.0,
    };
    let mut net = Link::<(u8, Vec<u8>)>::new(cfg, 303);
    let mut encoder = FrameEncoder::new();
    let mut assembler = Assembler::new(ASSEMBLER_LINGER);
    let mut reorder = Reorder::default();
    reorder.rtt = Duration::from_millis(30);

    let mut sent_key_epochs = HashSet::<u32>::new();
    let mut sent_frames = std::collections::HashMap::<u32, Vec<Vec<u8>>>::new();
    let mut key_chunks_expected: Option<(u32, u32, usize, Vec<u8>)> = None;
    let mut delivered_before_blackout = 0u32;
    let mut delivered_after_recovery = 0u32;
    let mut recovered_at: Option<Duration> = None;
    let mut resends_served = 0u32;

    let blackout_start = Duration::from_millis(600);
    let blackout_end = Duration::from_millis(900);

    let send_p_frame = |net: &mut Link<(u8, Vec<u8>)>,
                        enc: &mut FrameEncoder,
                        cache: &mut std::collections::HashMap<u32, Vec<Vec<u8>>>,
                        t: Duration,
                        frame: u32| {
        let hdr = frame_header(false, frame).to_bytes();
        let body = synthetic_frame_body(2_000, frame as u8);
        let layout = ShardLayout::new(FRAME_HDR + body.len(), MAX_DATAGRAM);
        let encoded = enc.encode_frame_parts_with_layout(frame, &hdr, &body, layout);
        let pkts: Vec<Vec<u8>> = encoded.iter().map(|p| p.to_vec()).collect();
        for pkt in &pkts {
            net.push(t, (0, pkt.clone()), pkt.len());
        }
        cache.insert(frame, pkts);
    };

    let schedule_keyframe =
        |net: &mut Link<(u8, Vec<u8>)>,
         epoch: u32,
         frame: u32,
         t: Duration,
         sent: &mut HashSet<u32>,
         pending_key: &mut Option<(u32, u32, usize, Vec<u8>)>| {
            assert!(
                sent.insert(epoch),
                "sent more than one recovery IDR for epoch {epoch}"
            );
            let hdr = frame_header(true, frame);
            let mut payload = hdr.to_bytes().to_vec();
            payload.extend_from_slice(&synthetic_frame_body(4_000, epoch as u8));
            let chunks: Vec<&[u8]> = payload.chunks(MAX_DATAGRAM).collect();
            let count = chunks.len();
            for chunk in chunks {
                net.push(t, (1, chunk.to_vec()), chunk.len());
            }
            *pending_key = Some((epoch, frame, count, Vec::with_capacity(payload.len())));
        };

    // Initial startup request for epoch 1.
    let start_msg = reorder.tick(base);
    assert_eq!(start_msg, Some(Msg::NeedKey { epoch: 1 }));
    let mut host_epoch = 1u32;
    let mut host_frame = 0u32;
    schedule_keyframe(&mut net, host_epoch, host_frame, Duration::ZERO, &mut sent_key_epochs, &mut key_chunks_expected);

    let mut next_frame = FRAME_INTERVAL;
    let mut out = Vec::new();
    let mut pending_blackout_key: Option<(u32, u32)> = None;

    for ms in 0..=2_500u64 {
        let t = Duration::from_millis(ms);
        let now = base + t;
        let in_blackout = t >= blackout_start && t < blackout_end;

        // Release recovery IDR into the real Link once blackout ends.
        if !in_blackout
            && let Some((epoch, frame)) = pending_blackout_key.take()
        {
            schedule_keyframe(&mut net, epoch, frame, t, &mut sent_key_epochs, &mut key_chunks_expected);
        }

        // Host generates P-frames only while not waiting for recovery IDR.
        if t >= next_frame {
            next_frame += FRAME_INTERVAL;
            if reorder.next().is_some() || (host_epoch == 2 && t >= blackout_end) {
                let id = host_frame.wrapping_add(1);
                host_frame = id;
                if !in_blackout {
                    send_p_frame(&mut net, &mut encoder, &mut sent_frames, t, id);
                }
            }
        }

        // Deliver arrived datagrams and Link-routed keyframe chunks through Assembler -> Reorder.
        out.clear();
        for (kind, pkt) in net.pop_ready(t) {
            if kind == 1 {
                if let Some((_epoch, _frame, ref mut rem, ref mut buf)) = key_chunks_expected {
                    buf.extend_from_slice(&pkt);
                    *rem = rem.saturating_sub(1);
                    if *rem == 0 {
                        let (epoch, frame, _, payload) = key_chunks_expected.take().unwrap();
                        let key_hdr = KeyframeStreamHeader {
                            epoch,
                            codec: 0,
                            frame,
                            len: payload.len() as u32,
                        };
                        if let Some(d) = reorder.keyframe_received(key_hdr, payload.into(), now)
                            && d.epoch == 2
                            && recovered_at.is_none()
                        {
                            recovered_at = Some(t);
                        }
                    }
                }
            } else if let Some(completed) = assembler.push(&pkt, now) {
                let (hdr, body) = FrameHeader::parse(&completed.data).expect("valid frame header");
                reorder.on_shard(host_epoch, completed.frame, now);
                let delivered = rc_proto::reorder::Delivered {
                    epoch: host_epoch,
                    frame: completed.frame,
                    header: hdr,
                    data: body.to_vec().into(),
                    complete_at: now,
                };
                reorder.push_into(delivered, now, &mut out);
            }
        }

        for d in &out {
            if d.epoch == 1 {
                delivered_before_blackout += 1;
            } else if d.epoch == 2 {
                delivered_after_recovery += 1;
            }
        }

        // Wire Reorder::resends(now) back through Link so NACK path is exercised.
        for missing_frame in reorder.resends(now) {
            if !in_blackout && let Some(pkts) = sent_frames.get(&missing_frame) {
                for pkt in pkts {
                    net.push(t, (0, pkt.clone()), pkt.len());
                }
                resends_served += 1;
            }
        }
        if let Some(Msg::NeedKey { epoch }) = reorder.tick(now) {
            host_epoch = epoch;
            host_frame = host_frame.wrapping_add(1);
            if in_blackout {
                pending_blackout_key = Some((epoch, host_frame));
            } else {
                schedule_keyframe(&mut net, epoch, host_frame, t, &mut sent_key_epochs, &mut key_chunks_expected);
            }
        }

        assembler.expire(now);
    }

    let _ = resends_served;

    assert!(
        delivered_before_blackout >= 10,
        "expected normal P-frame delivery before blackout, got {delivered_before_blackout}"
    );
    let rec_t = recovered_at.expect("must recover to Phase::Playing after blackout");
    assert!(
        rec_t - blackout_end < Duration::from_millis(500),
        "recovery took too long after blackout ended: {:?}",
        rec_t - blackout_end
    );
    assert_eq!(
        reorder.key_requests, 2,
        "expected exactly 1 initial + 1 recovery key request (no NeedKey storm), got {}",
        reorder.key_requests
    );
    assert_eq!(sent_key_epochs.len(), 2);
    assert!(
        reorder.recovered.is_some(),
        "recovered duration must be recorded after keyframe_received"
    );
    assert!(
        delivered_after_recovery >= 35,
        "expected resumed P-frame delivery after recovery, got {delivered_after_recovery}"
    );
    assert!(reorder.next().is_some(), "must remain in Phase::Playing");
}
