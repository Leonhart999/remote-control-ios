use super::{
    control_center::Page,
    hub_state::{Display, Focus, HubState},
    security_policy::{LockState, PrivacyReport, SecurityView},
    shell_state::{Layer, SessionLayer, Visibility},
};
use std::num::NonZeroU64;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Phase {
    Connecting,
    WaitingConsent,
    Connected,
    Paused,
    Disconnected,
    Error,
}

impl Phase {
    fn terminal(self) -> bool {
        matches!(self, Self::Disconnected | Self::Error)
    }
}

#[derive(Debug)]
pub struct SessionView {
    pub peer_id: String,
    pub token: NonZeroU64,
    pub phase: Phase,
    pub layer: SessionLayer,
    pub hub: HubState,
    pub security: SecurityView,
    pub page: Option<Page>,
}

/// Only low-frequency reports or accepted UI transitions, never transport commands.
/// Native display-switch, first-frame and authorization checks stay at their existing boundaries.
pub enum SessionEvent {
    Phase(Phase),
    Displays(Vec<Display>, Option<u8>),
    Windows(Vec<NonZeroU64>),
    Focus(Focus),
    Lock(LockState),
    Privacy(PrivacyReport),
    Fullscreen(Focus),
    Hub,
    ControlCenter(Option<Page>),
}

#[derive(Debug, Default)]
pub struct AppState {
    last_token: u64,
    session: Option<SessionView>,
    visibility: Visibility,
}

impl AppState {
    pub fn session(&self) -> Option<&SessionView> {
        self.session.as_ref()
    }
    pub fn layer(&self) -> Layer {
        self.session().map_or(Layer::Devices, |s| s.layer.into())
    }
    pub fn visibility(&self) -> Visibility {
        self.visibility
    }

    /// A lifecycle report is not a disconnect, a grant or a resume of input.
    pub fn set_visibility(&mut self, visibility: Visibility) {
        self.visibility = visibility;
    }

    /// Use the platform's monotonically increasing session generation; zero is never a session.
    /// Explicit reconnects may preserve the fullscreen layer but never another generation's facts.
    pub fn begin(&mut self, token: NonZeroU64, peer_id: String, layer: SessionLayer) -> bool {
        if token.get() <= self.last_token {
            return false;
        }
        self.last_token = token.get();
        self.session = Some(SessionView {
            peer_id,
            token,
            layer,
            phase: Phase::Connecting,
            hub: HubState::default(),
            security: SecurityView::default(),
            page: None,
        });
        true
    }

    pub fn dismiss(&mut self, token: u64) -> bool {
        if self.session().is_none_or(|s| s.token.get() != token) {
            return false;
        }
        self.session = None;
        true
    }

    /// False means the event did not apply. Even a terminal callback cannot close a newer peer.
    pub fn apply(&mut self, token: u64, event: SessionEvent) -> bool {
        let Some(s) = self
            .session
            .as_mut()
            .filter(|s| s.token.get() == token && !s.phase.terminal())
        else {
            return false;
        };
        match event {
            SessionEvent::Phase(phase) => {
                let redial = phase == Phase::Connecting && s.phase != Phase::Connecting;
                s.phase = phase;
                if redial || phase.terminal() {
                    s.security = SecurityView::default();
                    s.hub = HubState::default();
                }
                if phase.terminal() {
                    s.layer = SessionLayer::Hub;
                    s.page = None;
                }
            }
            SessionEvent::Displays(list, current) => s.hub.report_displays(list, current),
            SessionEvent::Windows(windows) => s.hub.report_windows(windows),
            // Info/Connected is a video report; lock and privacy arrive independently.
            SessionEvent::Lock(lock) => s.security.lock = lock,
            SessionEvent::Privacy(report) => s.security.privacy = Some(report),
            SessionEvent::Focus(focus) if s.phase == Phase::Connected => {
                return s.hub.select_focus(focus);
            }
            SessionEvent::Fullscreen(target)
                if self.visibility == Visibility::Foreground
                    && s.phase == Phase::Connected
                    && s.hub.current_display().is_some() =>
            {
                if !s.hub.select_focus(target) {
                    return false;
                }
                s.layer = SessionLayer::Fullscreen;
            }
            SessionEvent::Hub => {
                s.hub.select_focus(Focus::Desktop);
                s.layer = SessionLayer::Hub;
                s.page = None;
            }
            SessionEvent::ControlCenter(page) if s.layer == SessionLayer::Fullscreen => {
                s.page = page
            }
            _ => return false,
        }
        true
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn begin(app: &mut AppState, token: u64, peer: &str) {
        assert!(app.begin(
            NonZeroU64::new(token).unwrap(),
            peer.into(),
            SessionLayer::Hub
        ));
    }

    fn display() -> SessionEvent {
        SessionEvent::Displays(
            vec![Display {
                index: 0,
                id: "physical".into(),
                name: "Main".into(),
            }],
            Some(0),
        )
    }

    #[test]
    fn a_to_b_rejects_all_late_callbacks_including_close_and_same_peer_redial() {
        let mut app = AppState::default();
        begin(&mut app, 1, "A");
        assert!(app.apply(1, SessionEvent::Phase(Phase::Connected)));
        assert!(app.apply(1, SessionEvent::Lock(LockState::Unlocked)));
        assert!(app.apply(1, display()));
        begin(&mut app, 2, "B");
        for event in [
            display(),
            SessionEvent::Phase(Phase::Disconnected),
            SessionEvent::Lock(LockState::Unlocked),
        ] {
            assert!(!app.apply(1, event));
        }
        assert!(!app.dismiss(1));
        let b = app.session().unwrap();
        assert_eq!(b.peer_id, "B");
        assert_eq!(b.phase, Phase::Connecting);
        assert_eq!(b.security, SecurityView::default());
        assert_eq!(b.hub.current_display(), None);
        begin(&mut app, 3, "B");
        assert!(!app.apply(2, SessionEvent::Phase(Phase::Connected)));
        assert!(app.dismiss(3));
        assert!(!app.apply(3, display()));
        assert!(!app.begin(NonZeroU64::new(3).unwrap(), "B".into(), SessionLayer::Hub));
        assert_eq!(app.layer(), Layer::Devices);
    }

    #[test]
    fn foreground_background_and_return_preserve_navigation_not_authority() {
        let mut app = AppState::default();
        begin(&mut app, 7, "A");
        assert_eq!(app.layer(), Layer::Hub);
        assert!(!app.apply(7, SessionEvent::Fullscreen(Focus::Desktop)));
        assert!(app.apply(7, SessionEvent::Phase(Phase::Connected)));
        assert!(!app.apply(7, SessionEvent::Fullscreen(Focus::Desktop)));
        assert!(app.apply(7, display()));
        app.set_visibility(Visibility::Background);
        assert!(!app.apply(7, SessionEvent::Fullscreen(Focus::Desktop)));
        app.set_visibility(Visibility::Foreground);
        assert!(app.apply(7, SessionEvent::Fullscreen(Focus::Desktop)));
        assert!(app.apply(7, SessionEvent::ControlCenter(Some(Page::Audio))));
        assert!(app.apply(7, SessionEvent::Lock(LockState::Unlocked)));
        app.set_visibility(Visibility::Background);
        assert_eq!(app.layer(), Layer::Fullscreen);
        assert!(app.apply(7, SessionEvent::Phase(Phase::Paused)));
        app.set_visibility(Visibility::Foreground);
        assert_eq!(app.session().unwrap().phase, Phase::Paused);
        assert_eq!(app.session().unwrap().security.lock, LockState::Unlocked);
        assert!(!app.apply(7, SessionEvent::Fullscreen(Focus::Desktop)));
        assert!(app.apply(7, SessionEvent::Hub));
        assert_eq!(app.layer(), Layer::Hub);
        assert_eq!(app.session().unwrap().page, None);
        assert!(app.dismiss(7));
        assert_eq!(app.layer(), Layer::Devices);
    }

    #[test]
    fn security_reports_before_video_info_survive_connect_but_not_a_new_control_stream() {
        let mut app = AppState::default();
        begin(&mut app, 5, "A");
        let lock = LockState::reported(true, true);
        let privacy = PrivacyReport::reported(true, true, true);
        assert!(app.apply(5, SessionEvent::Lock(lock)));
        assert!(app.apply(5, SessionEvent::Privacy(privacy)));
        assert!(app.apply(5, SessionEvent::Phase(Phase::Connected)));
        assert_eq!(
            app.session().unwrap().security,
            SecurityView {
                lock,
                privacy: Some(privacy)
            }
        );
        assert!(app.apply(5, display()));
        assert!(app.apply(5, SessionEvent::Phase(Phase::Connecting)));
        assert_eq!(app.session().unwrap().security, SecurityView::default());
        assert!(app.session().unwrap().hub.current_display().is_none());
    }

    #[test]
    fn terminal_report_keeps_hub_visible_and_rejects_late_success() {
        for terminal in [Phase::Error, Phase::Disconnected] {
            let mut app = AppState::default();
            assert!(app.begin(
                NonZeroU64::new(5).unwrap(),
                "A".into(),
                SessionLayer::Fullscreen
            ));
            assert!(app.apply(5, SessionEvent::Phase(Phase::WaitingConsent)));
            assert!(app.apply(5, SessionEvent::Phase(terminal)));
            assert!(!app.apply(5, SessionEvent::Phase(Phase::Connected)));
            assert_eq!(app.layer(), Layer::Hub);
            assert_eq!(app.session().unwrap().phase, terminal);
        }
    }
}
