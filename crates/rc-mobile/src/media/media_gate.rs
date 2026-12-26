//! One gate per active decoder surface. All timestamps are monotonic; feed completions
//! back to the gate that admitted the frame, not to a replacement surface's gate.

use std::time::Duration;

const MAX_IN_FLIGHT: u8 = 4;
const KEY_RETRY: Duration = Duration::from_millis(500);

/// A move-only reservation. Finish it once, on native presentation or discard.
#[derive(Debug)]
pub struct FrameTicket(u64);

pub struct MediaGate {
    in_flight: u8,
    chain: u64,
    retired_through: u64,
    need_key: bool,
    has_picture: bool,
    chain_pending: u8,
    progress: Duration,
    last_request: Option<Duration>,
}

impl Default for MediaGate {
    fn default() -> Self {
        Self {
            in_flight: 0,
            chain: 0,
            retired_through: 0,
            need_key: true,
            has_picture: false,
            chain_pending: 0,
            progress: Duration::ZERO,
            last_request: None,
        }
    }
}

impl MediaGate {
    pub fn needs_key(&self) -> bool { self.need_key }

    pub fn require_key(&mut self) { self.need_key = true; }

    /// On overflow even a dropped delta breaks prediction. Do not admit further
    /// deltas until a fresh key is actually admitted.
    pub fn submit(&mut self, key: bool, now: Duration) -> Option<FrameTicket> {
        if self.in_flight == MAX_IN_FLIGHT {
            self.need_key = true;
            return None;
        }
        if key {
            self.chain += 1;
            self.chain_pending = 0;
            self.need_key = false;
        } else if self.need_key {
            return None;
        }
        if self.chain_pending == 0 {
            self.progress = now;
        }
        self.chain_pending += 1;
        self.in_flight += 1;
        Some(FrameTicket(self.chain))
    }

    /// True exactly once, on the first presented picture (never on submission).
    /// A late failure from before a recovery key frees its slot but cannot break the new chain.
    pub fn finish(&mut self, ticket: FrameTicket, presented: bool, now: Duration) -> bool {
        if ticket.0 <= self.retired_through { return false; }
        self.in_flight -= 1;
        if ticket.0 == self.chain {
            self.chain_pending -= 1;
            if presented {
                self.progress = now;
            } else {
                self.need_key = true;
            }
        }
        presented && !std::mem::replace(&mut self.has_picture, true)
    }

    /// Poll only for an active stream/surface. An empty, static after-first-frame
    /// display isn't stalled. A full decoder that never presents is.
    pub fn request_keyframe(&mut self, now: Duration) -> bool {
        if self.chain_pending != 0 && now - self.progress >= KEY_RETRY {
            self.need_key = true;
        }
        if !self.need_key || self.last_request.is_some_and(|t| now - t < KEY_RETRY) {
            return false;
        }
        // The recovery request retires outstanding reservations. A late native callback
        // must neither consume a new slot nor claim first presentation.
        self.retired_through = self.chain;
        self.in_flight = 0;
        self.chain_pending = 0;
        self.last_request = Some(now);
        true
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn ms(n: u64) -> Duration {
        Duration::from_millis(n)
    }

    #[test]
    fn first_picture_is_presentation_not_admission_and_idle_is_not_a_stall() {
        let mut g = MediaGate::default();
        assert!(g.submit(false, ms(0)).is_none());
        assert!(g.request_keyframe(ms(0)));
        assert!(!g.request_keyframe(ms(499)));
        assert!(g.request_keyframe(ms(500)));
        let k = g.submit(true, ms(505)).unwrap();
        assert!(!g.request_keyframe(ms(900)));
        assert!(g.finish(k, true, ms(910)));
        assert!(!g.request_keyframe(ms(4000)));
        let p = g.submit(false, ms(4100)).unwrap();
        assert!(!g.finish(p, true, ms(4101)));
    }

    #[test]
    fn strict_cap_even_for_keys_and_late_old_drop_cannot_break_recovery() {
        let mut g = MediaGate::default();
        let mut old: Vec<_> = (0..4).map(|i| g.submit(i == 0, ms(i)).unwrap()).collect();
        assert!(g.submit(true, ms(4)).is_none());
        g.finish(old.pop().unwrap(), false, ms(5));
        assert!(g.submit(false, ms(6)).is_none());
        let recovery = g.submit(true, ms(7)).unwrap();
        for t in old {
            assert!(!g.finish(t, false, ms(8)));
        }
        assert!(g.finish(recovery, true, ms(9)));
        assert!(g.submit(false, ms(10)).is_some());
    }

    #[test]
    fn superseded_work_does_not_keep_display_stalled_or_hide_first_presentation() {
        let mut g = MediaGate::default();
        let old = g.submit(true, ms(0)).unwrap();
        let old_delta = g.submit(false, ms(1)).unwrap();
        let new = g.submit(true, ms(490)).unwrap();
        assert!(!g.request_keyframe(ms(500)));
        assert!(g.finish(old, true, ms(501)));
        assert!(!g.finish(new, true, ms(502)));
        assert!(!g.request_keyframe(ms(1100))); // only an old ticket remains
        assert!(!g.finish(old_delta, false, ms(1101)));
        assert!(g.submit(false, ms(1102)).is_some());
    }

    #[test]
    fn poll_retires_a_full_silent_decoder_without_releasing_new_tickets() {
        let mut g = MediaGate::default();
        let old: Vec<_> = (0..4).map(|i| g.submit(i == 0, ms(i)).unwrap()).collect();
        assert!(!g.request_keyframe(ms(499)));
        assert!(g.request_keyframe(ms(500)));
        assert!(g.submit(false, ms(501)).is_none());
        let key = g.submit(true, ms(502)).unwrap();
        for t in old { assert!(!g.finish(t, true, ms(503))); }
        let deltas: Vec<_> = (0..3).map(|_| g.submit(false, ms(504)).unwrap()).collect();
        assert!(g.submit(true, ms(505)).is_none());
        assert!(g.finish(key, true, ms(506)));
        for t in deltas { assert!(!g.finish(t, true, ms(507))); }
    }

    #[test]
    fn accepted_but_silent_decoder_retries_without_flooding() {
        let mut g = MediaGate::default();
        let old = g.submit(true, ms(11)).unwrap();
        assert!(!g.request_keyframe(ms(510)));
        assert!(g.request_keyframe(ms(511)));
        assert!(!g.request_keyframe(ms(1010)));
        assert!(g.request_keyframe(ms(1011)));
        g.finish(old, false, ms(1011));
        let key = g.submit(true, ms(1012)).unwrap();
        assert!(g.finish(key, true, ms(1013)));
        let p = g.submit(false, ms(2000)).unwrap();
        assert!(!g.request_keyframe(ms(2499)));
        assert!(g.request_keyframe(ms(2500)));
        g.finish(p, false, ms(2501));
        assert!(g.submit(false, ms(2502)).is_none());
    }
}
