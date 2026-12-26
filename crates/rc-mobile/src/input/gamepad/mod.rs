//! Shared XInput normalization and tracking. The active mask describes *all* four slots.

use rc_proto::proto::{GamepadState, MAX_GAMEPAD_SLOTS};

mod gyro;
pub use gyro::{GyroAim, GyroSample, Rotation};

/// Platform and virtual axes both enter in XInput coordinates (right/up positive).
/// An adapter with a screen-down Y axis passes its negated value here.
pub fn stick_axis(value: f32) -> i16 {
    const DEADZONE: f32 = 0.05;
    let magnitude = (value.abs().min(1.0) - DEADZONE).max(0.0) / (1.0 - DEADZONE);
    (value.signum() * magnitude * i16::MAX as f32).round() as i16
}

pub fn trigger_axis(value: f32) -> u8 {
    (value.clamp(0.0, 1.0) * u8::MAX as f32).round() as u8
}

/// Virtual and physical pads use the same normalized complete report. A zeroed
/// but connected pad is not an unplug. Already-quantized reports go straight to apply.
pub fn normalized_state(
    slot: u8,
    active_mask: u8,
    buttons: u16,
    triggers: [f32; 2],
    left: [f32; 2],
    right: [f32; 2],
) -> GamepadState {
    GamepadState {
        slot,
        active_mask,
        buttons,
        lt: trigger_axis(triggers[0]),
        rt: trigger_axis(triggers[1]),
        lx: stick_axis(left[0]),
        ly: stick_axis(left[1]),
        rx: stick_axis(right[0]),
        ry: stick_axis(right[1]),
    }
}

#[derive(Default)]
pub struct GamepadSlots {
    slots: [Option<GamepadState>; MAX_GAMEPAD_SLOTS],
}

impl GamepadSlots {
    pub fn state(&self, slot: u8) -> Option<GamepadState> {
        self.slots.get(usize::from(slot)).copied().flatten()
    }

    /// Apply the complete plug mask before using the selected slot's payload.
    /// Returns the report to send, including a neutral report when the slot
    /// was unplugged. Invalid slot/mask pairs do not change any cached state.
    pub fn apply(&mut self, report: GamepadState) -> Option<GamepadState> {
        if usize::from(report.slot) >= MAX_GAMEPAD_SLOTS
            || report.active_mask >> MAX_GAMEPAD_SLOTS != 0
        {
            return None;
        }
        for (i, entry) in self.slots.iter_mut().enumerate() {
            if report.active_mask & (1 << i) == 0 {
                *entry = None;
            } else if i == usize::from(report.slot) {
                *entry = Some(report);
            } else {
                entry
                    .get_or_insert_with(|| GamepadState {
                        slot: i as u8,
                        ..Default::default()
                    })
                    .active_mask = report.active_mask;
            }
        }
        Some(self.state(report.slot).unwrap_or(GamepadState {
            slot: report.slot,
            active_mask: report.active_mask,
            ..Default::default()
        }))
    }
}

#[cfg(test)]
mod tests;
