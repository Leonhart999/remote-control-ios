use std::time::{Duration, Instant};

use rc_stream::{
    fec::{Assembler, FrameEncoder, ShardLayout},
    ledger::{FecMode, FecTracker, playout_bytes},
    wire::resent_shard,
};

const TICK: Duration = Duration::from_millis(100);

#[test]
fn fec_tracker_keeps_clean_lan_at_zero_and_buys_whole_burst2_parity() {
    let t = Instant::now();
    let mut fec = FecTracker::new();
    assert_eq!(fec.mode(t), FecMode::Clean);
    assert_eq!(fec.parity_for(6, false, t), 0);
    assert_eq!(fec.parity_for(6, true, t), 2);

    // Empty reports (e.g. static screen) do not alter state.
    fec.observe(0, 0, 0, t);
    assert_eq!(fec.mode(t), FecMode::Clean);

    // Mild 1% random loss -> Mild mode (1 parity per 8 data shards, min 1 for k >= 2).
    fec.observe(100, 99, 1, t);
    assert_eq!(fec.mode(t), FecMode::Mild);
    assert_eq!(fec.parity_for(1, false, t), 0);
    assert_eq!(fec.parity_for(4, false, t), 1);
    assert_eq!(fec.parity_for(12, false, t), 2);
    assert_eq!(fec.codec_share(t), (8, 9));

    // Burst-2 loss -> Burst2 mode: k=1/2/4/6/8 -> m=1/2/2/2/4.
    fec.observe(100, 92, 2, t + TICK);
    assert_eq!(fec.mode(t + TICK), FecMode::Burst2);
    assert_eq!(fec.parity_for(1, false, t + TICK), 1);
    assert_eq!(fec.parity_for(2, false, t + TICK), 2);
    assert_eq!(fec.parity_for(4, false, t + TICK), 2);
    assert_eq!(fec.parity_for(6, false, t + TICK), 2);
    assert_eq!(fec.parity_for(8, false, t + TICK), 4);
    assert_eq!(fec.codec_share(t + TICK), (3, 4));

    // Expires cleanly back to Clean once loss stops.
    let later = t + Duration::from_secs(2);
    assert_eq!(fec.mode(later), FecMode::Clean);
    assert_eq!(fec.parity_for(6, false, later), 0);
}

#[test]
fn playout_bytes_scales_with_bandwidth_and_respects_datagram_floor() {
    assert_eq!(playout_bytes(80_000, TICK, 400), 1000);
    assert_eq!(playout_bytes(8, TICK, 1200), 1200);
    assert_eq!(playout_bytes(3_000_000, Duration::from_millis(70), 1200), 26_250);
}

#[test]
fn reports_unique_full_datagrams_and_only_confirmed_frames_even_across_delayed_callbacks() {
    let t = Instant::now();
    let mut a = Assembler::new(TICK);
    let data = [4; 300];
    let layout = ShardLayout::new(300, 200);
    let pkts = FrameEncoder::new().encode_frame_parts_with_layout(8, &[], &data, layout);
    assert!(a.push(&pkts[0], t).is_none());
    assert!(a.push(&resent_shard(&pkts[0]), t).is_none());
    let first = a.take_report();
    assert_eq!((first.rx_bytes, first.valid_frames, first.repaired_on_time), (pkts.pkt_len as u64, 0, 0));
    let completed = a.push(&resent_shard(&pkts[1]), t).expect("completes with resent shard");
    assert!(completed.resent);
    assert!(a.push(&pkts[1], t).is_none());
    let assembled = a.take_report();
    assert_eq!((assembled.rx_bytes, assembled.valid_frames, assembled.repaired_on_time), (pkts.slab.len() as u64, 0, 0));
    a.note_valid_frame(completed.recovered || completed.resent);
    a.expire(t + 2 * TICK);
    let reported = a.take_report();
    assert_eq!((reported.shards_received, reported.valid_frames, reported.repaired_on_time), (2, 1, 1));
    let next = a.take_report();
    assert_eq!((next.shards_received, next.rx_bytes, next.valid_frames, next.repaired_on_time), (0, reported.rx_bytes, 1, 1));
}

#[test]
fn retired_shard_cannot_be_counted_again_after_dedup_history_rolls_over() {
    let t = Instant::now();
    let mut asm = Assembler::new(Duration::ZERO);
    let mut enc = FrameEncoder::new();
    let base = ShardLayout::new(1, 1200);
    let oldest = u32::MAX - 2048;
    for i in 0..4097 {
        let frame = enc.encode_frame_parts_with_layout(oldest.wrapping_add(i), &[], &[7], base);
        assert!(asm.push(&frame[0], t).is_some());
    }
    asm.expire(t + TICK);
    let before = asm.take_report();
    let duplicate = enc.encode_frame_parts_with_layout(oldest, &[], &[7], base);
    assert!(asm.push(&duplicate[0], t + 2 * TICK).is_none());
    assert_eq!(asm.take_report().rx_bytes, before.rx_bytes);
    assert_eq!(asm.wanted(oldest), None);
}
