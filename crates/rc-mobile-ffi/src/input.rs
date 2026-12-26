use std::{num::NonZeroU32, time::Instant};

use rc_mobile::input::{
    gamepad::{GamepadSlots, GyroAim, GyroSample, Rotation},
    keyboard::{
        AutoImeAction, AutoImePolicy, ImeEdit, ImeEffect, ImeIntent, ImePoint, Modifier,
        ModifierLatch, MorphIme,
    },
};
use rc_proto::proto::GamepadState;
use serde::Deserialize;

#[derive(Deserialize)]
#[serde(rename_all = "snake_case", deny_unknown_fields)]
pub(super) enum AimMode {
    Off,
    Mouse,
    RightStick { slot: u8 },
}
#[derive(Debug, PartialEq, Eq)]
pub(super) enum GyroOutput {
    Mouse([i16; 2]),
    Pad(GamepadState),
    Idle,
}
use serde_json::{Value, json};

#[derive(Deserialize)]
#[serde(tag = "op", rename_all = "snake_case", deny_unknown_fields)]
pub(super) enum Command {
    SetGyro {
        token: u64,
        mode: AimMode,
        sensitivity: f32,
    },
    ImeTransition {
        token: u64,
        intent: ImeIntent,
    },
    ModifierSetup {
        token: u64,
        lock_window_ms: u64,
        meta_taps_start: bool,
    },
    ModifierAction {
        token: u64,
        action: ModifierAction,
    },
    AutoImeSetup {
        token: u64,
        enabled: bool,
        bar_open: bool,
        clear_dismissed: Option<bool>,
    },
    AutoImeDismiss {
        token: u64,
    },
    AutoImeInvalidate {
        token: u64,
    },
}

#[derive(Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case", deny_unknown_fields)]
pub(super) enum ModifierAction {
    Snapshot,
    Press {
        key: Modifier,
    },
    Release {
        key: Modifier,
        gesture: u64,
        cancelled: bool,
    },
    Lock {
        key: Modifier,
    },
    BeginChord {
        consume_one_shots: bool,
    },
    EndChord,
    ReleaseArmed,
    ReleaseAll,
}

impl Command {
    pub fn token(&self) -> u64 {
        match self {
            Self::SetGyro { token, .. }
            | Self::ImeTransition { token, .. }
            | Self::ModifierSetup { token, .. }
            | Self::ModifierAction { token, .. }
            | Self::AutoImeSetup { token, .. }
            | Self::AutoImeDismiss { token }
            | Self::AutoImeInvalidate { token } => *token,
        }
    }
}

fn modifier_states(latch: &ModifierLatch) -> Value {
    use Modifier::*;
    json!({"ctrl":latch.state(Ctrl),"alt":latch.state(Alt),"shift":latch.state(Shift),"meta":latch.state(Meta),
        "right_ctrl":latch.state(RightCtrl),"right_alt":latch.state(RightAlt),
        "right_shift":latch.state(RightShift),"right_meta":latch.state(RightMeta)})
}

/// TAP_UP optionally carries the same two little-endian coordinates as PROBE.
pub(super) fn tap_payload(kind: u8, bytes: &[u8]) -> Option<(u32, Option<ImePoint>)> {
    let (seq, coords) = bytes.split_at_checked(4)?;
    let seq = NonZeroU32::new(u32::from_le_bytes(seq.try_into().unwrap()))?.get();
    if coords.is_empty() && kind == super::RC_IME_TAP_UP { return Some((seq, None)); }
    let (x, y) = coords.split_at_checked(4)?;
    let x = f32::from_le_bytes(x.try_into().unwrap());
    let y = f32::from_le_bytes(y.try_into().ok()?);
    if !x.is_finite() || !y.is_finite() { return None; }
    Some((seq, Some(ImePoint { x: x.clamp(0., 1.), y: y.clamp(0., 1.) })))
}

pub(super) struct Input {
    clock: Instant,
    pub(super) unlocked: bool,
    gyro: Option<(AimMode, GyroAim, f32, Option<u8>)>,
    pads: GamepadSlots,
    reported: u8,
    ime: MorphIme,
    modifiers: Option<ModifierLatch>,
    auto: AutoImePolicy,
    auto_config: Option<(bool, bool)>,
    auto_seq: u32,
}
impl Default for Input {
    fn default() -> Self {
        Self {
            clock: Instant::now(),
            unlocked: false,
            gyro: None,
            pads: Default::default(),
            reported: 0,
            ime: Default::default(),
            modifiers: None,
            auto: Default::default(),
            auto_config: None,
            auto_seq: 0,
        }
    }
}
impl Input {
    pub fn lock_state(&mut self, locked: bool) {
        self.unlocked = !locked;
        if locked {
            self.suspend();
        }
    }
    pub fn shift_down(&self) -> bool {
        self.modifiers.as_ref().is_some_and(|m| m.wire_down(Modifier::Shift) || m.wire_down(Modifier::RightShift))
    }
    pub fn modifiers_down(&self) -> bool {
        self.modifiers.as_ref().is_some_and(|m| m.wire_down_keys().next().is_some())
    }
    pub fn suspend(&mut self) {
        self.gyro = None;
        self.pads = Default::default();
        self.reported = 0;
        self.ime.transition(ImeIntent::Hide);
        self.modifiers = None;
        self.auto.reset(true);
        self.auto_config = None;
    }

    pub fn command(&mut self, cmd: Command) -> Value {
        use Command::*;
        if !self.unlocked {
            return json!({"ok":false,"error":"input unavailable"});
        }
        let now = self.clock.elapsed().as_millis() as u64;
        match cmd {
            SetGyro {
                mode, sensitivity, ..
            } => {
                if matches!(mode,AimMode::RightStick{slot} if slot>3) {
                    return json!({"ok":false,"error":"invalid slot"});
                }
                self.gyro = (!matches!(mode, AimMode::Off))
                    .then(|| (mode, GyroAim::default(), sensitivity, None));
            }
            ImeTransition { intent, .. } => {
                return json!({"ok":true,"generation":self.ime.transition(intent)});
            }
            ModifierSetup {
                lock_window_ms,
                meta_taps_start,
                ..
            } => {
                let edges = self
                    .modifiers
                    .as_mut()
                    .map(ModifierLatch::release_all)
                    .unwrap_or_default();
                let latch = self.modifiers.insert(ModifierLatch::new(lock_window_ms, meta_taps_start));
                return json!({"ok":true,"edges":edges,"states":modifier_states(latch),"any_active":latch.any_active()});
            }
            ModifierAction { action, .. } => {
                use self::ModifierAction::*;
                let Some(latch) = self.modifiers.as_mut() else {
                    return json!({"ok":false,"error":"modifier not configured"});
                };
                let edges = match action {
                    Snapshot => return json!({"ok":true,"states":modifier_states(latch),"any_active":latch.any_active(),
                        "wire_down":latch.wire_down_keys().collect::<Vec<_>>()}),
                    Press { key } => {
                        let gesture = latch.press(key, now);
                        return json!({"ok":true,"gesture":gesture,"states":modifier_states(latch),"any_active":latch.any_active()});
                    }
                    Release {
                        key,
                        gesture,
                        cancelled,
                    } => latch.release(key, gesture, now, cancelled),
                    Lock { key } => latch.lock(key),
                    BeginChord { consume_one_shots } => latch.begin_chord(consume_one_shots),
                    EndChord => latch.end_chord(),
                    ReleaseArmed => {
                        latch.release_armed();
                        Vec::new()
                    }
                    ReleaseAll => latch.release_all(),
                };
                return json!({"ok":true,"edges":edges,"states":modifier_states(latch),"any_active":latch.any_active()});
            }
            AutoImeSetup {
                enabled, bar_open, clear_dismissed, ..
            } => {
                if !enabled || clear_dismissed.is_some() {
                    self.auto.reset(clear_dismissed.unwrap_or(false));
                }
                self.auto_config = Some((enabled, bar_open));
            }
            AutoImeDismiss { .. } => self.auto.manual_dismiss(),
            AutoImeInvalidate { .. } => self.auto.invalidate(),
        }
        json!({"ok":true})
    }

    pub fn gamepad(&mut self, mut report: GamepadState) -> GamepadState {
        if report.active_mask == super::RC_GAMEPAD_MASK_UNAVAILABLE {
            // Preserve the former selected-slot-only wire report, never cache it as plug evidence.
            self.pads = Default::default();
            self.reported = 0;
            report.active_mask = 1 << report.slot;
            return report;
        }
        self.reported = (self.reported | (1 << report.slot)) & report.active_mask;
        self.pads
            .apply(report)
            .expect("validated FFI slot and mask")
    }
    pub fn gyro(&mut self, rate: [f32; 3], dt_sec: f32, rot: u8) -> Result<GyroOutput, i32> {
        let rotation = match rot {
            0 => Rotation::R0,
            1 => Rotation::R90,
            2 => Rotation::R180,
            3 => Rotation::R270,
            _ => return Err(super::RC_ERR_INVALID_ARG),
        };
        let Some((mode, aim, sensitivity, last)) = self.gyro.as_mut() else {
            return Err(super::RC_ERR_REJECTED);
        };
        if last.replace(rot) != Some(rot) {
            *aim = GyroAim::default();
        }
        let sample = GyroSample {
            rate,
            dt_sec,
            rotation,
        };
        match mode {
            AimMode::Off => unreachable!(),
            AimMode::Mouse => {
                let v = aim
                    .delta(sample, *sensitivity)
                    .map(|x| x.clamp(i16::MIN.into(), i16::MAX.into()) as i16);
                Ok(if v == [0, 0] {
                    GyroOutput::Idle
                } else {
                    GyroOutput::Mouse(v)
                })
            }
            AimMode::RightStick { slot } => {
                if self.reported & (1 << *slot) == 0 {
                    return Err(super::RC_ERR_REJECTED);
                }
                let mut pad = self.pads.state(*slot).expect("reported slot");
                let [x, y] = sample.stick_delta(*sensitivity);
                let old = (pad.rx, pad.ry);
                let axis =
                    |base: i16, delta: f32| (f32::from(base) + delta * 32767.).round() as i16;
                pad.rx = axis(pad.rx, x);
                pad.ry = axis(pad.ry, y);
                Ok(if old == (pad.rx, pad.ry) {
                    GyroOutput::Idle
                } else {
                    GyroOutput::Pad(self.pads.apply(pad).unwrap())
                })
            }
        }
    }

    pub fn probe(&mut self, seq: u32, x: f32, y: f32) {
        self.auto_seq = seq;
        if self.auto_config.is_some_and(|(enabled, _)| enabled) {
            self.auto.confirm(
                self.auto.interaction(),
                self.clock.elapsed().as_millis() as u64,
                ImePoint { x, y },
                || NonZeroU32::new(seq),
            );
        }
    }

    pub fn confirm_tap(&mut self, x: f32, y: f32) -> Option<u32> {
        if !self.auto_config.is_some_and(|(enabled, _)| enabled) {
            return None;
        }
        let seq = match self.auto_seq.wrapping_add(1) {
            0 => 1,
            n => n,
        };
        self.auto_seq = seq;
        let anchor = ImePoint {
            x: x.clamp(0., 1.),
            y: y.clamp(0., 1.),
        };
        self.auto
            .confirm(
                self.auto.interaction(),
                self.clock.elapsed().as_millis() as u64,
                anchor,
                || NonZeroU32::new(seq),
            )
            .then_some(seq)
    }

    pub fn target(&mut self, seq: u32, field: u32) -> Option<Value> {
        let (enabled, bar) = self.auto_config?;
        match self.auto.target(
            seq,
            field,
            self.clock.elapsed().as_millis() as u64,
            enabled,
            bar,
        ) {
            AutoImeAction::None => None,
            AutoImeAction::Open(o) => Some(
                json!({"open":true,"field":o.field,"x":o.anchor.x,"y":o.anchor.y,"opened_bar":o.opened_bar}),
            ),
            AutoImeAction::Close { close_bar } => Some(json!({"open":false,"close_bar":close_bar})),
        }
    }

    pub fn ime_edit<'a>(&mut self, generation: u64, edit: ImeEdit<'a>) -> ImeEffect<'a> {
        self.ime.edit(
            generation,
            edit,
            self.modifiers
                .as_ref()
                .is_some_and(ModifierLatch::any_active),
        )
    }
}
