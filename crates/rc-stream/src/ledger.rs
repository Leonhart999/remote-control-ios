//! Forward-loss FEC mode selection and playout byte budget helpers.
//! Native QUIC (BBRv3) owns congestion control and pacing; this module never
//! maintains a second congestion loop.

use std::{
    collections::VecDeque,
    time::{Duration, Instant},
};

const BYTE: u128 = 8_000_000_000;
fn service(bps: u64, span: Duration) -> u128 { u128::from(bps) * span.as_nanos() }
fn bytes(units: u128) -> usize { (units / BYTE).min(usize::MAX as u128) as usize }

pub const MIN_ENCODER_BPS: u64 = 250_000;
pub const AUDIO_CTRL_RESERVE_BPS: u64 = 160_000;
pub const PLAYOUT_BUDGET: Duration = Duration::from_millis(70);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum FecMode {
    Clean,
    Mild,
    Burst2,
}

#[derive(Clone, Copy, Debug)]
struct FecSample {
    at: Instant,
    expected: u32,
    missing: u32,
    max_run: u8,
}

/// Rolling forward-loss tracker driven strictly by non-empty receiver `Report`s.
/// Clean LAN stays at zero parity; reverse-only loss never triggers forward FEC.
#[derive(Debug, Default)]
pub struct FecTracker {
    samples: VecDeque<FecSample>,
}

impl FecTracker {
    const WINDOW: usize = 6;
    const EXPIRE: Duration = Duration::from_millis(1500);

    pub fn new() -> Self {
        Self::default()
    }

    pub fn observe(&mut self, expected: u32, received: u32, max_run: u8, now: Instant) {
        if expected == 0 {
            return;
        }
        let missing = expected.saturating_sub(received);
        self.samples.push_back(FecSample { at: now, expected, missing, max_run });
        while self.samples.len() > Self::WINDOW {
            self.samples.pop_front();
        }
        self.prune(now);
    }

    fn prune(&mut self, now: Instant) {
        while let Some(front) = self.samples.front()
            && now.saturating_duration_since(front.at) > Self::EXPIRE
        {
            self.samples.pop_front();
        }
    }

    fn totals(&self, now: Instant) -> (u32, u32, u8) {
        let mut expected = 0u32;
        let mut missing = 0u32;
        let mut peak_run = 0u8;
        for s in &self.samples {
            if now.saturating_duration_since(s.at) <= Self::EXPIRE {
                expected = expected.saturating_add(s.expected);
                missing = missing.saturating_add(s.missing);
                peak_run = peak_run.max(s.max_run);
            }
        }
        (expected, missing, peak_run)
    }

    pub fn mode(&self, now: Instant) -> FecMode {
        let (expected, missing, peak_run) = self.totals(now);
        if expected == 0 || missing == 0 {
            FecMode::Clean
        } else if peak_run >= 2 || u64::from(missing).saturating_mul(25) >= u64::from(expected) {
            FecMode::Burst2
        } else {
            FecMode::Mild
        }
    }

    /// Whole parity shards to add for a frame of `data_shards`.
    /// Caps small-frame wire amplification (so 3 Mbps P-frames stay below link rate)
    /// and bounds huge-IDR parity so keyframes do not overflow 150 ms FIFOs.
    pub fn parity_for(&self, data_shards: usize, is_key: bool, now: Instant) -> usize {
        let mode_parity = match self.mode(now) {
            FecMode::Clean => 0,
            FecMode::Mild => if data_shards <= 1 { 0 } else { data_shards.div_ceil(8).clamp(1, 16) },
            FecMode::Burst2 => match data_shards {
                0 => 0,
                1 => 1,
                2..=6 => 2,
                7..=12 => 4,
                k => (k / 4).clamp(4, 24),
            },
        };
        if is_key && data_shards >= 4 {
            mode_parity.max(data_shards.div_ceil(6).clamp(2, 24))
        } else {
            mode_parity
        }
    }

    /// Approximate `(data, data + parity)` codec share to deduct from wire
    /// bandwidth *before* encoding so FEC never borrows bytes from QUIC CC.
    pub fn codec_share(&self, now: Instant) -> (u64, u64) {
        match self.mode(now) {
            FecMode::Clean => (1, 1),
            FecMode::Mild => (8, 9),
            FecMode::Burst2 => (3, 4),
        }
    }
}

/// Play-out budget in wire bytes for a given bandwidth and playout window.
pub fn playout_bytes(bps: u64, playout: Duration, max_datagram: usize) -> usize {
    max_datagram.max(bytes(service(bps, playout)))
}
