/// The four modules have independent native seen keys. Rust never opens the preference store.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Guide {
    HubFling,
    FullscreenTouch,
    MorphKeyboard,
    VirtualGamepad,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Decision {
    Show,
    AlreadySeen,
    /// Skip the initial touch tutorial and write its seen flag, not the other three.
    MarkSeen,
}

/// `legacy_settings` is the existing native signal (HarmonyOS); Android supplies false.
/// A replay clears all four seen flags and sets force_replay in the native store.
pub fn decide(
    guide: Guide,
    seen: bool,
    force_replay: bool,
    saved_device_count: usize,
    legacy_settings: bool,
) -> Decision {
    if seen {
        Decision::AlreadySeen
    } else if !force_replay
        && guide == Guide::FullscreenTouch
        && (saved_device_count > 1 || legacy_settings)
    {
        Decision::MarkSeen
    } else {
        Decision::Show
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn existing_users_skip_only_unseen_fullscreen_and_reset_replays_once() {
        for count in [0, 1] {
            assert_eq!(
                decide(Guide::FullscreenTouch, false, false, count, false),
                Decision::Show
            );
        }
        for (count, legacy) in [(2, false), (0, true)] {
            assert_eq!(
                decide(Guide::FullscreenTouch, false, false, count, legacy),
                Decision::MarkSeen
            );
            for other in [Guide::HubFling, Guide::MorphKeyboard, Guide::VirtualGamepad] {
                assert_eq!(decide(other, false, false, count, legacy), Decision::Show);
            }
            assert_eq!(
                decide(Guide::FullscreenTouch, false, true, count, legacy),
                Decision::Show
            );
            assert_eq!(
                decide(Guide::FullscreenTouch, true, true, count, legacy),
                Decision::AlreadySeen
            );
        }
    }
}
