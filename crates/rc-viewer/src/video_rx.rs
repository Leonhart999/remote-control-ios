//! One datagram reader per connection. Playback queues, audio sinks and diagnostics
//! belong to the endpoint, but ACK timing, repair and ordering do not.

use std::{collections::VecDeque, time::{Duration, Instant}};

use bytes::Bytes;
use iroh::endpoint::Connection;
use rc_proto::{
    proto::{FrameHeader, Msg},
    reorder::{Delivered, FRAME_LINGER, PROBE_DONE, REPORT_EVERY, RESEND_SLACK, Reorder},
};
use rc_stream::{
    fec::Assembler,
    wire::{self, Ack, ProbeResult, Resend, ShardHeader, T_AUDIO, T_AUDIO_RED, T_PROBE},
};
use tokio::sync::mpsc;

pub enum FramePush {
    Queued,
    DroppedPFrame,
    Closed,
}

/// Synchronous taps for tracing and counters, not a second media queue.
pub enum Sample {
    Shard(ShardHeader),
    Complete(u32),
    Picture { frame: u32, host_us: u32, bytes: usize, recovered: bool },
    Recovered(Duration, Option<Duration>),
    Loss { missing: Option<u32>, asked: bool },
    Report { key_requests: u64, lost: u64, resend_asked: u64, resend_saved: u64, failed: u16 },
}

struct Pictures {
    asm: Assembler,
    ro: Reorder,
    recent_acked: VecDeque<u32>,
    // 仅为阻塞播放的下一帧保留一次小范围补包机会，不延长原始丢帧截止时间。
    retry: Option<(u32, Instant)>,
}

impl Pictures {
    fn new() -> Self {
        Self {
            asm: Assembler::new(FRAME_LINGER),
            ro: Reorder::default(),
            recent_acked: VecDeque::with_capacity(64),
            retry: None,
        }
    }

    fn next_deadline(&self, now: Instant) -> Option<Instant> {
        let deadline = self.ro.next_deadline(now)?;
        Some(match self.retry {
            Some((frame, at)) if self.ro.next() == Some(frame) => deadline.min(at),
            _ => deadline,
        })
    }

    fn repairs(&mut self, now: Instant, retry_small_gaps: bool, mut send: impl FnMut(Resend)) {
        const MAX_SHARDS: usize = 8;
        let small = |shards: &[u16]| (1..=MAX_SHARDS).contains(&shards.len());
        if let Some((frame, at)) = self.retry.filter(|(_, at)| now >= *at) {
            self.retry = None;
            // 计时器晚醒时不发送已经来不及返回的请求；空列表意为重发整帧。
            if self.ro.next() == Some(frame) && now - at < Duration::from_millis(8)
                && let Some(shards) = self.asm.wanted(frame)
                && small(&shards)
            {
                send(Resend { frame, shards });
            }
        }
        for frame in self.ro.resends(now) {
            if let Some(shards) = self.asm.wanted(frame) {
                // 在原有 1.5 RTT + 25ms 预算内为首次请求或回复丢失留一次重试。
                // 高 RTT 路径不追加流量，其他平台保持原策略。
                if retry_small_gaps && self.ro.next() == Some(frame) && small(&shards)
                    && self.ro.rtt <= Duration::from_millis(24)
                {
                    self.retry = Some((frame, now + self.ro.rtt + Duration::from_millis(5)));
                }
                send(Resend { frame, shards });
            }
        }
    }

    fn push(
        &mut self,
        datagram: &[u8],
        now: Instant,
        out: &mut Vec<Delivered>,
        ack: impl FnOnce(Ack),
        sample: &mut impl FnMut(Sample),
    ) {
        if let Some((h, payload)) = ShardHeader::parse(datagram) {
            let key_hint = if h.index == 0 {
                FrameHeader::parse(payload).map(|(fh, _)| fh.key)
            } else {
                None
            };
            self.ro.on_shard_meta(h.frame, h.index, h.data, key_hint, now);
            sample(Sample::Shard(h));
        }
        let Some(c) = self.asm.push(datagram, now) else { return };
        sample(Sample::Complete(c.frame));
        let mut prev_mask = 0u32;
        for &f in &self.recent_acked {
            let diff = c.frame.wrapping_sub(f);
            if (1..=32).contains(&diff) {
                prev_mask |= 1u32 << (diff - 1);
            }
        }
        if self.recent_acked.len() == 64 {
            self.recent_acked.pop_front();
        }
        self.recent_acked.push_back(c.frame);
        // ACK assembly, not playout: out-of-order frames can wait for their predecessors.
        ack(Ack { frame: c.frame, recovered: c.recovered, resent: c.resent, prev_mask });

        let Some((header, body)) = FrameHeader::parse(&c.data) else { return };
        let bytes = c.data.len();
        let body_at = bytes - body.len();
        sample(Sample::Picture { frame: c.frame, host_us: header.host_us, bytes, recovered: c.recovered });
        let d = Delivered { header, data: Bytes::from_owner(self.asm.pooled_data(c.data)).slice(body_at..), complete_at: now, frame: c.frame };
        self.ro.push_into(c.frame, d, now, out);
        if self.retry.is_some_and(|(f, _)| f == c.frame || self.ro.next() != Some(f)) {
            self.retry = None;
        }
    }
}

pub async fn run(
    conn: Connection,
    ctrl: mpsc::UnboundedSender<Msg>,
    mut push: impl FnMut(Delivered) -> FramePush,
    mut audio: impl FnMut(Bytes),
    mut drop_shard: impl FnMut() -> bool,
    mut sample: impl FnMut(Sample),
) {
    let mut now = Instant::now();
    let mut first_idr_since = Some(now);
    let mut rx = Pictures::new();
    let mut tick = tokio::time::interval(REPORT_EVERY);
    tick.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Delay);
    let mut delivered = Vec::new();
    let mut prev_key_requests = 0u64;
    let mut prev_lost = 0u64;
    let mut prev_resends = (0u64, 0u64);
    // Video and probe datagram bytes received so far (what the host counts
    // as sent while it probes), and the probe arriving: its number, first
    // and last datagram's arrival and the count at each.
    let mut total = 0u64;
    let mut probe: Option<(u16, Instant, u64, Instant, u64)> = None;
    let mut probe_again: Option<ProbeResult> = None;
    let deadline_sleep = tokio::time::sleep(Duration::ZERO);
    tokio::pin!(deadline_sleep);
    let mut armed_deadline: Option<Instant> = None;
    loop {
        // Both timers stop while there is nothing to look for or report.
        let mut deadline = rx.next_deadline(now);
        if deadline.is_some_and(|d| d <= now) {
            run_deadline(&mut rx, &conn, &ctrl, now, &mut sample);
            deadline = rx.next_deadline(now);
        }
        if let Some(d) = deadline
            && armed_deadline != Some(d)
        {
            deadline_sleep.as_mut().reset(d.into());
            armed_deadline = Some(d);
        }
        let reporting = deadline.is_some() || rx.asm.has_partials() || probe.is_some() || probe_again.is_some();
        tokio::select! {
            d = conn.read_datagram() => {
                let Ok(d) = d else { return };
                if matches!(d.first(), Some(&T_AUDIO | &T_AUDIO_RED)) {
                    audio(d);
                    now = Instant::now();
                    continue;
                }
                if d.first() == Some(&T_PROBE) && d.len() >= 3 {
                    total += d.len() as u64;
                    now = Instant::now();
                    let id = u16::from_be_bytes([d[1], d[2]]);
                    match probe.as_mut() {
                        Some(p) if p.0 == id => (p.3, p.4) = (now, total),
                        _ => {
                            if let Some(p) = probe.take() {
                                probe_again = send_probe_result(&conn, p);
                            }
                            probe = Some((id, now, total, now, total));
                        }
                    }
                    continue;
                }
                if !wire::is_shard(&d) || drop_shard() {
                    now = Instant::now();
                    continue;
                }
                total += d.len() as u64;
                now = Instant::now();
                let ack = |a: Ack| {
                    let _ = conn.send_datagram(Bytes::copy_from_slice(&a.encode()));
                };
                rx.push(&d, now, &mut delivered, ack, &mut sample);
                for f in delivered.drain(..) {
                    // Assembly time is carried by the reordered frame. Report it only
                    // after the decoder queue accepted a complete keyframe, once per reader.
                    let first_idr = first_idr_since.filter(|_| f.header.key && !f.data.is_empty())
                        .map(|start| (start, f.frame, f.complete_at));
                    match push(f) {
                        FramePush::Queued => {
                            if let Some((start, frame, assembled)) = first_idr {
                                first_idr_since = None;
                                tracing::info!(frame, assembled_us = assembled.duration_since(start).as_micros() as u64,
                                    queued_us = start.elapsed().as_micros() as u64, "first_idr_assembled");
                            }
                        }
                        FramePush::DroppedPFrame => {
                            // The frames after it cannot be decoded either.
                            rx.retry = None;
                            if rx.ro.mark_need_key(now) {
                                let _ = ctrl.send(Msg::RequestKeyframe);
                            }
                            break;
                        }
                        FramePush::Closed => return,
                    }
                }
                if let Some((after, still)) = rx.ro.recovered.take() {
                    sample(Sample::Recovered(after, still));
                }
            }
            _ = &mut deadline_sleep, if deadline.is_some() => {
                armed_deadline = None;
                now = Instant::now();
                run_deadline(&mut rx, &conn, &ctrl, now, &mut sample);
            }
            _ = tick.tick(), if reporting => {
                now = Instant::now();
                rx.ro.rtt = Duration::from_secs_f64(rc_net::net::selected_path(&conn).1.max(0.0) / 1000.0);
                // Shards sent again must still find their frame.
                rx.asm.set_linger(FRAME_LINGER.max(rx.ro.rtt * 2 + RESEND_SLACK));
                rx.asm.expire(now);
                let r = rx.asm.take_report();
                if r.shards_expected > 0 {
                    let _ = conn.send_datagram(r.encode().into());
                }
                if let Some(r) = probe_again.take() {
                    let _ = conn.send_datagram(Bytes::copy_from_slice(&r.encode()));
                }
                if let Some(p) = probe.take_if(|p| now.duration_since(p.3) >= PROBE_DONE) {
                    probe_again = send_probe_result(&conn, p);
                }
                sample(Sample::Report {
                    key_requests: rx.ro.key_requests - prev_key_requests,
                    lost: rx.ro.lost - prev_lost,
                    resend_asked: rx.ro.resend_asked - prev_resends.0,
                    resend_saved: rx.ro.resend_saved - prev_resends.1,
                    failed: r.frames_failed,
                });
                prev_key_requests = rx.ro.key_requests;
                prev_lost = rx.ro.lost;
                prev_resends = (rx.ro.resend_asked, rx.ro.resend_saved);
            }
        }
    }
}

fn run_deadline(
    rx: &mut Pictures,
    conn: &Connection,
    ctrl: &mpsc::UnboundedSender<Msg>,
    now: Instant,
    sample: &mut impl FnMut(Sample),
) {
    rx.repairs(now, cfg!(target_env = "ohos"), |request| {
        let _ = conn.send_datagram(request.encode().into());
    });
    let lost = rx.ro.lost;
    let asked = rx.ro.tick(now);
    if asked {
        let _ = ctrl.send(Msg::RequestKeyframe);
    }
    if rx.ro.lost > lost || asked {
        rx.retry = None;
        let missing = (rx.ro.lost > lost).then(|| rx.ro.next().unwrap_or(0));
        sample(Sample::Loss { missing, asked });
    }
}

/// Tells the host what arrived while its probe did (`rc_stream::rate`):
/// the bytes after the probe's first datagram up to its last, and the time
/// between them. `p`: number, first arrival and byte count, last ones.
/// Returns the answer, to be sent once more a report interval later: it is
/// one datagram, and a lost answer wastes the probe.
fn send_probe_result(conn: &Connection, p: (u16, Instant, u64, Instant, u64)) -> Option<ProbeResult> {
    let (id, first, first_total, last, last_total) = p;
    let span = last.duration_since(first);
    if span.is_zero() {
        return None;
    }
    let r = ProbeResult {
        id,
        bytes: (last_total - first_total).min(u32::MAX as u64) as u32,
        span_us: span.as_micros().min(u32::MAX as u128) as u32,
    };
    let _ = conn.send_datagram(Bytes::copy_from_slice(&r.encode()));
    Some(r)
}

#[cfg(test)]
mod tests {
    use super::*;
    use rc_stream::fec::FrameEncoder;

    fn with_gap(now: Instant, rtt_ms: u64, missing: usize) -> Pictures {
        let mut rx = Pictures::new();
        rx.ro.rtt = Duration::from_millis(rtt_ms);
        let mut encoder = FrameEncoder::new();
        for frame in 1..=3 {
            let header = FrameHeader { key: frame == 1, hevc: false, yuv444: false, width: 640, height: 480, host_us: frame };
            let shards = encoder.encode_frame_parts(frame, &header.to_bytes(), &[0; 180], wire::SHARD_HDR + 16, 0, 0);
            for shard in shards.iter().skip(if frame == 2 { missing } else { 0 }) {
                rx.push(shard, now, &mut Vec::new(), |_| {}, &mut |_| {});
            }
        }
        assert_eq!(rx.ro.next(), Some(2));
        rx
    }

    #[test]
    fn short_path_retries_one_small_gap_without_extending_loss_deadline() {
        let now = Instant::now();
        let mut rx = with_gap(now, 10, 2);
        let mut control = with_gap(now, 10, 2);
        let first = rx.next_deadline(now).unwrap();
        let mut requests = Vec::new();
        rx.repairs(first, true, |r| requests.push(r));
        control.repairs(first, false, |_| {});
        let retry = rx.next_deadline(first).unwrap();
        let lost = control.next_deadline(first).unwrap();
        assert!(first < retry && retry < lost);
        rx.repairs(retry, true, |r| requests.push(r));
        assert_eq!(requests.len(), 2);
        assert_eq!(requests[0].shards, [0, 1]);
        assert_eq!(requests[1].shards, requests[0].shards);
        assert_eq!(rx.next_deadline(retry), Some(lost));
        rx.repairs(lost, true, |_| panic!("no third request"));
        assert!(rx.ro.tick(lost));
    }

    #[test]
    fn retry_is_cancelled_after_repair_and_skips_large_or_slow_requests() {
        let now = Instant::now();
        for (rtt, missing) in [(25, 2), (5, 9), (5, 99)] {
            let mut rx = with_gap(now, rtt, missing);
            rx.repairs(rx.next_deadline(now).unwrap(), true, |_| {});
            assert!(rx.retry.is_none());
        }
        let mut rx = with_gap(now, 5, 1);
        let first = rx.next_deadline(now).unwrap();
        rx.repairs(first, true, |_| {});
        let retry = rx.retry.unwrap().1;
        let h = FrameHeader { key: false, hevc: false, yuv444: false, width: 640, height: 480, host_us: 2 };
        let packets = FrameEncoder::new().encode_frame_parts(2, &h.to_bytes(), &[0; 180], wire::SHARD_HDR + 16, 0, 0);
        let mut delivered = Vec::new();
        rx.push(&wire::resent_shard(&packets[0]), first, &mut delivered, |_| {}, &mut |_| {});
        assert_eq!(delivered.len(), 2);
        assert!(rx.retry.is_none());
        assert_eq!(rx.next_deadline(first), None);
        rx.repairs(retry, true, |_| panic!("already complete"));
    }

    #[test]
    fn ack_recovered_frame_and_reorder_before_playout() {
        let now = Instant::now();
        let mut rx = Pictures::new();
        let mut encoder = FrameEncoder::new();
        let mut acks = Vec::new();
        let mut delivered = Vec::new();
        for frame in [10, 12, 11] {
            let header = FrameHeader { key: frame == 10, hevc: false, yuv444: false, width: 640, height: 480, host_us: frame };
            let body = [frame as u8; 12];
            let shards = encoder.encode_frame_parts(frame, &header.to_bytes(), &body, wire::SHARD_HDR + 12, 50, 1);
            // Recover one missing data shard with parity; frame 12 must ACK before 11 arrives.
            for i in [0, if frame == 10 { 2 } else { 1 }] {
                rx.push(&shards[i], now, &mut delivered, |a| acks.push(a), &mut |_| {});
            }
            if frame == 12 {
                assert_eq!(acks[1].frame, 12);
                assert_eq!(acks[1].prev_mask, 0b10);
                assert_eq!(delivered.len(), 1);
            }
        }
        assert!(acks[0].recovered);
        assert_eq!(acks[2].prev_mask, 1);
        assert_eq!(delivered.iter().map(|d| d.frame).collect::<Vec<_>>(), [10, 11, 12]);
        for d in delivered {
            assert_eq!(d.header.host_us, d.frame);
            assert_eq!(&d.data[..], &[d.frame as u8; 12]);
        }
    }
}
