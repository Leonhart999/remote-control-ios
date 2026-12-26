//! Shared presentation for the live surface and the wire-free editor preview.
use rc_mobile::input::virtual_kbm as vk;

// UI timing only: sample fresh high bits for each turbo hold and gap.
pub(super) fn turbo_jitter(seed: Option<u64>) -> impl FnMut() -> f32 {
    use std::hash::{BuildHasher, RandomState};
    let mut state = seed.unwrap_or_else(|| RandomState::new().hash_one(()));
    move || {
        state = state.wrapping_mul(6364136223846793005).wrapping_add(1);
        0.85 + (state >> 40) as f32 * (0.30 / 16777216.)
    }
}

pub(super) fn haptic_cue(level: Option<vk::Haptic>) -> u8 {
    match level {
        Some(vk::Haptic::Off) => 0,
        Some(vk::Haptic::Light) => 1,
        Some(vk::Haptic::Medium) => 2,
        Some(vk::Haptic::Strong) => 3,
        None => 4,
    }
}

pub(super) fn snapshot(ui: Option<vk::Snapshot<'_>>) -> serde_json::Value {
    serde_json::json!({
        "pressed_ids":ui.as_ref().map_or(&[][..], |u| u.pressed.as_slice()),
        "toggled_ids":ui.as_ref().map_or(&[][..], |u| u.toggled.as_slice()),
        "stick":ui.as_ref().and_then(|u| u.stick).map(|(c, k)| serde_json::json!({
            "center":[c.0,c.1],
            "knob":[k.0,k.1]
        })),
        "wheel":ui.as_ref().and_then(|u| u.wheel).map(|(id, c, sector, locked)| serde_json::json!({
            "id":id,
            "center":[c.0,c.1],
            "sector":sector,
            "locked":locked
        })),
        "is_aiming_or_firing":ui.as_ref().is_some_and(|u| u.aiming),
        "effective_cursor_unlocked":ui.as_ref().is_some_and(|u| u.unlocked),
        "auto_unlocked":ui.as_ref().is_some_and(|u| u.auto_unlocked)
    })
}
