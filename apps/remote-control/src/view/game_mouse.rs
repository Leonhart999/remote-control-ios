//! Game mouse intent shared by the Windows and Linux viewer event loops.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(crate) enum AutoAction {
    #[default]
    None,
    StartAuto,
    Stop,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(crate) struct AutoState {
    remote_want: bool,
    pub(crate) auto_suppressed: bool,
    manual: bool,
    pub(crate) rearm_on_click: bool,
}

impl AutoState {
    pub(crate) fn on_remote(&mut self, want: bool, is_active: bool) -> AutoAction {
        if want {
            self.remote_want = true;
            if self.should_sync_auto(is_active) {
                AutoAction::StartAuto
            } else {
                AutoAction::None
            }
        } else {
            self.remote_want = false;
            self.auto_suppressed = false;
            if is_active && !self.manual {
                AutoAction::Stop
            } else {
                AutoAction::None
            }
        }
    }

    pub(crate) fn on_manual_start(&mut self, is_active: bool) {
        self.rearm_on_click = false;
        self.auto_suppressed = false;
        if is_active {
            self.manual = true;
        }
    }

    pub(crate) fn captured(&mut self, manual: bool) {
        self.manual = manual;
        if manual {
            self.auto_suppressed = false;
            self.rearm_on_click = false;
        }
    }

    /// Suppress even a hint received by the reader but still queued on the UI thread.
    pub(crate) fn release_with_hint(&mut self, hint: &mut Hint, release_input: bool, is_active: bool) {
        hint.suppressed = hint.want;
        self.remote_want |= hint.want;
        self.on_manual_release(release_input, is_active);
    }

    fn on_manual_release(&mut self, release_input: bool, is_active: bool) {
        self.rearm_on_click = release_input && (is_active || self.remote_want || self.rearm_on_click);
        if self.remote_want {
            self.auto_suppressed = true;
        }
    }

    pub(crate) fn take_rearm(&mut self) -> bool {
        if !self.rearm_on_click { return false; }
        self.rearm_on_click = false;
        self.auto_suppressed = false;
        true
    }

    pub(crate) fn on_stop(&mut self) {
        self.manual = false;
    }

    pub(crate) fn on_reset(&mut self) {
        *self = Self::default();
    }

    pub(crate) fn should_sync_auto(&self, is_active: bool) -> bool {
        self.remote_want && !self.auto_suppressed && !self.rearm_on_click && !is_active
    }
}

// The reader may see the only "on" edge before the window, connection or first frame exists.
// A queued hint can only update the UI while it still matches this reader's latest intent.
#[derive(Default)]
pub(crate) struct Hint {
    pub(crate) stream: u32,
    pub(crate) want: bool,
    pub(crate) suppressed: bool,
}

impl Hint {
    pub(crate) const EMPTY: Self = Self { stream: 0, want: false, suppressed: false };

    pub(crate) fn next(&mut self) -> u32 {
        self.stream = self.stream.wrapping_add(1);
        self.clear();
        self.stream
    }

    pub(crate) fn clear(&mut self) {
        self.want = false;
        self.suppressed = false;
    }

    pub(crate) fn allows_capture(&self) -> bool {
        self.want && !self.suppressed
    }

    pub(crate) fn update(&mut self, stream: u32, want: bool) -> bool {
        if self.stream != stream { return false; }
        self.want = want;
        if !want { self.suppressed = false; }
        true
    }

    pub(crate) fn current(&self, stream: u32, want: bool) -> Option<bool> {
        (self.stream == stream && self.want == want).then_some(self.suppressed)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn game_mouse_stale_off_does_not_stop_capture_or_rearm_manual_release() {
        let mut h = Hint::default();
        let stream = h.next();
        h.update(stream, true);
        h.update(stream, false);
        h.update(stream, true); // all three edges queued before UI dispatch
        assert_eq!(h.current(stream, false), None);
        assert_eq!(h.current(stream, true), Some(false));
        let mut state = AutoState::default();
        state.release_with_hint(&mut h, false, false);
        assert!(!h.allows_capture());
        assert!(!state.should_sync_auto(false));
        assert_eq!(h.current(stream, false), None);
        assert_eq!(h.current(stream, true), Some(true));
        h.update(stream, false);
        h.update(stream, true);
        assert_eq!(h.current(stream, true), Some(false)); // a genuinely new capture is allowed
    }

    #[test]
    fn game_mouse_early_hint_belongs_to_its_reader() {
        let mut h = Hint::default();
        let first = h.next();
        assert!(h.update(first, true)); // before HWND/first present
        assert!(h.want);
        let next = h.next();
        assert!(!h.want);
        assert!(!h.update(first, true));
        assert!(h.update(next, true));
        assert!(h.update(next, false));
        assert!(!h.want); // release before first frame must not capture
    }

    #[test]
    fn display_reset_keeps_the_reader_but_disconnect_rejects_its_queued_events() {
        let mut hint = Hint::default();
        let reader = hint.next();
        assert!(hint.update(reader, true));
        hint.clear();
        assert_eq!(hint.current(reader, true), None);
        assert!(hint.update(reader, true));
        assert!(hint.allows_capture());
        hint.next();
        assert_eq!(hint.current(reader, true), None);
        assert!(!hint.update(reader, true));
        assert!(!hint.allows_capture());
    }

    #[test]
    fn auto_state_remote_true_starts_and_false_stops() {
        let mut s = AutoState::default();
        assert_eq!(s.on_remote(true, false), AutoAction::StartAuto);
        assert!(s.remote_want);
        assert!(!s.auto_suppressed);
        assert_eq!(s.on_remote(false, true), AutoAction::Stop);
        assert!(!s.remote_want);
        assert!(!s.auto_suppressed);
    }

    #[test]
    fn auto_state_manual_release_suppresses_until_remote_false() {
        let mut s = AutoState::default();
        assert_eq!(s.on_remote(true, false), AutoAction::StartAuto);
        s.on_manual_release(false, true);
        s.on_stop();
        assert!(s.remote_want);
        assert!(s.auto_suppressed);
        assert!(!s.should_sync_auto(false));
        // Repeated remote true does NOT re-grab while suppressed.
        assert_eq!(s.on_remote(true, false), AutoAction::None);
        // Remote false clears suppression without stopping an already-inactive session.
        assert_eq!(s.on_remote(false, false), AutoAction::None);
        assert!(!s.remote_want);
        assert!(!s.auto_suppressed);
        // Next remote true auto-starts again.
        assert_eq!(s.on_remote(true, false), AutoAction::StartAuto);
    }

    #[test]
    fn release_waits_for_one_picture_click_even_across_focus_and_hint_changes() {
        let mut s = AutoState::default();
        s.on_manual_release(true, false);
        assert!(!s.take_rearm()); // ordinary desktop
        s.on_manual_release(true, true); // manual game capture with no host hint
        s.on_stop();
        assert!(s.take_rearm());
        assert!(!s.take_rearm());
        s.on_remote(true, false);
        s.on_manual_release(true, false); // host wants capture, but the viewer lost focus
        s.on_stop();
        assert!(s.auto_suppressed);
        assert!(!s.should_sync_auto(false));
        s.on_remote(false, false);
        assert_eq!(s.on_remote(true, false), AutoAction::None);
        assert!(s.take_rearm());
        assert!(s.should_sync_auto(false));
        assert!(!s.take_rearm());
        s.on_manual_release(true, true);
        s.on_manual_release(false, true); // explicit off / held Esc overrides a pending click
        assert!(!s.take_rearm());
        assert!(s.auto_suppressed);
    }

    #[test]
    fn auto_state_manual_start_ignores_remote_false() {
        let mut s = AutoState::default();
        s.on_manual_start(true);
        assert!(s.manual);
        assert!(!s.auto_suppressed);
        assert_eq!(s.on_remote(false, true), AutoAction::None);
        assert!(s.manual);
    }

    #[test]
    fn auto_state_reset_clears_remote_want_and_suppression() {
        let mut s = AutoState::default();
        assert_eq!(s.on_remote(true, false), AutoAction::StartAuto);
        s.on_manual_release(true, true);
        assert!(s.rearm_on_click);
        assert!(s.remote_want);
        assert!(s.auto_suppressed);
        s.on_reset();
        assert_eq!(s, AutoState::default());
    }
}
