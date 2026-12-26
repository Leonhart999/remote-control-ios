//! Shared PCM queue accounting, in sample frames (not bytes or channel samples).
//! Keep one budget per native output. Recreate it on format changes or flush.

use std::num::NonZeroU32;

const HIGH_MS: u32 = 80;
const LOW_MS: u32 = 60;

pub struct AudioBudget {
    high: u32,
    low: u32,
    queued: u32,
    draining: bool,
}

impl AudioBudget {
    pub fn new(sample_rate: NonZeroU32) -> Self {
        let frames = |ms: u32| (u64::from(sample_rate.get()) * u64::from(ms) / 1000) as u32;
        Self {
            high: frames(HIGH_MS),
            low: frames(LOW_MS),
            queued: 0,
            draining: false,
        }
    }

    /// Admit or drop the whole packet; never accrue partial packets or playback debt.
    /// After overflow, let the output drain to 60 ms before admitting more.
    pub fn admit(&mut self, frames: u32) -> bool {
        if frames == 0 || frames > self.high || (self.draining && self.queued > self.low) {
            return false;
        }
        self.draining = frames > self.high - self.queued;
        if self.draining {
            return false;
        }
        self.queued += frames;
        true
    }

    /// Cancel a native short write's unaccepted tail, not a playback acknowledgment.
    pub fn discard(&mut self, frames: u32) -> bool {
        if frames > self.queued { return false; }
        self.queued -= frames;
        true
    }

    /// Actual PCM frames to consume. The difference from the requested count
    /// is the underrun budget for the native renderer to fill with silence.
    pub fn consume(&mut self, requested: u32) -> u32 {
        let available = requested.min(self.queued);
        self.queued -= available;
        available
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn includes_pending_and_scheduled_pcm_and_drains_before_readmission() {
        let mut q = AudioBudget::new(NonZeroU32::new(48_000).unwrap());
        assert!(q.admit(3840)); // exactly 80 ms
        assert!(!q.admit(1));
        assert_eq!(q.consume(959), 959);
        assert!(!q.admit(1)); // still one frame above 60 ms
        assert_eq!(q.consume(1), 1);
        assert!(q.admit(960));
        assert_eq!(q.consume(4000), 3840); // 160 missing; don't debit future PCM
        assert_eq!(q.consume(10), 0);
        assert!(q.admit(480));
        assert_eq!(q.consume(480), 480);
    }

    #[test]
    fn short_and_zero_writes_release_only_unwritten_frames() {
        let mut q = AudioBudget::new(NonZeroU32::new(48_000).unwrap());
        assert!(q.admit(3840));
        assert!(!q.admit(960));
        assert!(!q.discard(3841));
        assert!(q.discard(3360));
        assert_eq!(q.consume(960),480);
        assert!(q.admit(960));
        assert!(q.discard(960));
        assert_eq!(q.consume(960),0);
        assert!(q.admit(3840));
    }

    #[test]
    fn oversize_or_empty_packets_do_not_poison_next_write() {
        let mut q = AudioBudget::new(NonZeroU32::new(44_100).unwrap());
        assert!(!q.admit(0));
        assert!(!q.admit(u32::MAX));
        assert!(!q.admit(3529));
        assert!(q.admit(3528));
        assert_eq!(q.consume(3528), 3528);
    }
}
