use super::security_policy::LockState;

/// Only the native vault knows the secret. These fields describe its settings row.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CredentialKind {
    Pin,
    Password,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct SavedCredentialInfo {
    pub kind: CredentialKind,
    pub automatic: bool,
}

/// Text/controls to display, never an instruction to read a credential or send input.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum UnlockView {
    Unknown,
    Unlocked,
    LockedUnavailable,
    Locked { saved: Option<SavedCredentialInfo> },
}

pub fn project(lock: LockState, saved: Option<SavedCredentialInfo>) -> UnlockView {
    match lock {
        LockState::Unknown => UnlockView::Unknown,
        LockState::Unlocked => UnlockView::Unlocked,
        LockState::Locked { can_unlock: false } => UnlockView::LockedUnavailable,
        LockState::Locked { can_unlock: true } => UnlockView::Locked { saved },
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn vault_metadata_does_not_turn_unknown_or_unavailable_into_a_prompt() {
        let saved = Some(SavedCredentialInfo {
            kind: CredentialKind::Pin,
            automatic: true,
        });
        assert_eq!(project(LockState::Unknown, saved), UnlockView::Unknown);
        assert_eq!(
            project(LockState::reported(false, true), saved),
            UnlockView::Unlocked
        );
        assert_eq!(
            project(LockState::reported(true, false), saved),
            UnlockView::LockedUnavailable
        );
        assert_eq!(
            project(LockState::reported(true, true), saved),
            UnlockView::Locked { saved }
        );
        assert_eq!(
            project(LockState::reported(true, true), None),
            UnlockView::Locked { saved: None }
        );
    }
}
