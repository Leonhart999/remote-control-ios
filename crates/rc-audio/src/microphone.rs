//! Viewer -> host only, on the authenticated desktop connection. One datagram
//! carries one mono 48 kHz / 20 ms Opus frame; no fragmentation or retransmits.
use std::time::{Duration, Instant};

use anyhow::{Result, ensure};
use bytes::Bytes;
use rusty_opus::{Application, OpusEncoder, SignalType};

use crate::{CODEC_OPUS, FRAME_SAMPLES, PlayoutPacket, SAMPLE_RATE};

pub const TAG: u8 = 0x1a;
const HEADER: usize = 1 + 4 + 2; // tag, activation ID, wrapping sequence (big endian)
const MAX_OPUS: usize = 256;
pub const MAX_AGE: Duration = Duration::from_millis(100);
const PERIOD: Duration = Duration::from_millis(20);

/// Token bucket in units of time. Allow a few frames to arrive together after
/// scheduler or network jitter without accepting sustained rates above 50 fps.
#[derive(Default)]
pub struct FrameBudget {
    next: Option<Instant>,
}

impl FrameBudget {
    pub fn accept(&mut self, now: Instant) -> bool {
        let next = self.next.unwrap_or(now).max(now);
        if next.duration_since(now) > PERIOD * 3 {
            return false;
        }
        self.next = Some(next + PERIOD);
        true
    }
}

pub struct Encoder(OpusEncoder);

impl Encoder {
    pub fn new() -> Result<Self> {
        let mut enc = OpusEncoder::new(SAMPLE_RATE as i32, 1, Application::Voip)?;
        enc.bitrate_bps = 32_000;
        enc.complexity = 5;
        enc.signal_type = Some(SignalType::Voice);
        Ok(Self(enc))
    }

    pub fn encode(&mut self, stream: u32, seq: u16, pcm: &[i16; FRAME_SAMPLES]) -> Result<Bytes> {
        ensure!(stream != 0, "inactive microphone stream");
        let mut buf = [0u8; HEADER + MAX_OPUS];
        buf[0] = TAG;
        buf[1..5].copy_from_slice(&stream.to_be_bytes());
        buf[5..7].copy_from_slice(&seq.to_be_bytes());
        let samples = pcm.map(|s| f32::from(s) / 32768.0);
        let n = self.0.encode(&samples, FRAME_SAMPLES, &mut buf[HEADER..])?;
        ensure!(n > 0 && n <= MAX_OPUS, "invalid microphone frame size");
        Ok(Bytes::copy_from_slice(&buf[..HEADER + n]))
    }
}

pub fn parse(data: &Bytes, stream: u32) -> Option<PlayoutPacket> {
    if stream == 0 || !(HEADER + 1..=HEADER + MAX_OPUS).contains(&data.len())
        || data[0] != TAG || data[1..5] != stream.to_be_bytes()
    {
        return None;
    }
    // RFC 6716 §3.1: exactly one frame, mono, 20 ms (SILK, hybrid or CELT).
    let toc = data[HEADER];
    if toc & 7 != 0 || !matches!(toc >> 3, 1 | 5 | 9 | 13 | 15 | 19 | 23 | 27 | 31) {
        return None;
    }
    Some(PlayoutPacket {
        codec: CODEC_OPUS,
        seq: u16::from_be_bytes([data[5], data[6]]),
        ch: 1,
        rate: SAMPLE_RATE,
        payload: data.slice(HEADER..),
        is_redundant: false,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{AudioPlayout, DecodedFrame};

    #[test]
    fn microphone_opus_wrap_and_loss_use_existing_playout_and_plc() {
        let mut enc = Encoder::new().unwrap();
        let mut player = AudioPlayout::new(true).unwrap();
        let now = Instant::now();
        let pcm = std::array::from_fn(|i| if i % 80 < 40 { i16::MIN } else { i16::MAX });
        for seq in [u16::MAX, 0, 1] {
            let data = enc.encode(11, seq, &pcm).unwrap();
            assert!(data.len() <= HEADER + MAX_OPUS);
            let packet = parse(&data, 11).unwrap();
            assert_eq!(packet.seq, seq);
            if seq != 0 { player.push_packet(packet, now, true); }
        }
        player.tick_and_prime(now);
        for _ in 0..3 {
            let Some(DecodedFrame::Opus { ch: 1, samples }) = player.next_frame(now, 0) else { panic!() };
            assert_eq!(samples.len(), FRAME_SAMPLES);
            assert!(samples.iter().all(|s| s.is_finite()));
        }
        assert!(player.next_frame(now, 0).is_none());
    }

    #[test]
    fn microphone_rejects_wrong_stream_size_duration_and_layout() {
        let mut data = vec![TAG, 0, 0, 0, 1, 0, 0, 0xf8, 0xff, 0xfe];
        assert!(parse(&Bytes::from(data.clone()), 1).is_some());
        for stream in [0, 2] { assert!(parse(&Bytes::from(data.clone()), stream).is_none()); }
        for len in 0..=HEADER { assert!(parse(&Bytes::copy_from_slice(&data[..len]), 1).is_none()); }
        for toc in [0xfc, 0xf9, 0xfb, 0xf0, 0x10] {
            data[HEADER] = toc;
            assert!(parse(&Bytes::from(data.clone()), 1).is_none());
        }
        data[HEADER] = 0xf8;
        data.resize(HEADER + MAX_OPUS + 1, 0);
        assert!(parse(&Bytes::from(data), 1).is_none());
    }

    #[test]
    fn microphone_budget_caps_bursts_and_recovers_without_a_backlog() {
        let now = Instant::now();
        let mut budget = FrameBudget::default();
        assert_eq!((0..100).filter(|_| budget.accept(now)).count(), 4);
        assert!(!budget.accept(now + PERIOD / 2));
        assert!(budget.accept(now + PERIOD));
        assert!(!budget.accept(now + PERIOD));
        assert_eq!((0..100).filter(|_| budget.accept(now + Duration::from_secs(5))).count(), 4);
    }
}
