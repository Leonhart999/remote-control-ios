/// A lock report is not session authorization. Absence is not an unlocked desktop.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum LockState {
    #[default]
    Unknown,
    Unlocked,
    Locked {
        can_unlock: bool,
    },
}

impl LockState {
    pub fn reported(locked: bool, can_unlock: bool) -> Self {
        if locked {
            Self::Locked { can_unlock }
        } else {
            Self::Unlocked
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PrivacyMode {
    Off,
    Overlay,
    Physical,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct PrivacyReport {
    pub mode: PrivacyMode,
    pub allowed: bool,
}

impl PrivacyReport {
    pub fn reported(on: bool, allowed: bool, physical: bool) -> Self {
        let mode = match (on, physical) {
            (false, _) => PrivacyMode::Off,
            (true, false) => PrivacyMode::Overlay,
            (true, true) => PrivacyMode::Physical,
        };
        Self { mode, allowed }
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct SecurityView {
    pub lock: LockState,
    pub privacy: Option<PrivacyReport>,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn missing_report_is_not_off_or_unlocked() {
        assert_eq!(SecurityView::default().lock, LockState::Unknown);
        assert_eq!(SecurityView::default().privacy, None);
        assert_eq!(
            PrivacyReport::reported(false, false, true),
            PrivacyReport {
                mode: PrivacyMode::Off,
                allowed: false
            }
        );
        assert_eq!(
            PrivacyReport::reported(true, true, false).mode,
            PrivacyMode::Overlay
        );
        assert_eq!(
            PrivacyReport::reported(true, false, true).mode,
            PrivacyMode::Physical
        );
        assert_eq!(LockState::reported(false, true), LockState::Unlocked);
    }
}
