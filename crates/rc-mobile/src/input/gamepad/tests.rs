use super::*;
use rc_proto::proto::{GP_A, GP_B};

fn held(slot: u8, mask: u8) -> GamepadState {
    normalized_state(
        slot,
        mask,
        GP_A | GP_B,
        [1.0, 0.5],
        [-1.0, 1.0],
        [0.5, -0.5],
    )
}

#[test]
fn analog_deadzone_triggers_directions_and_limits() {
    let report = normalized_state(3, 8, GP_A, [-2.0, 2.0], [-0.05, 0.05], [-1.5, 1.5]);
    assert_eq!(
        (report.slot, report.active_mask, report.buttons),
        (3, 8, GP_A)
    );
    assert_eq!((report.lt, report.rt), (0, 255));
    assert_eq!(
        (report.lx, report.ly, report.rx, report.ry),
        (0, 0, -32767, 32767)
    );
    assert_eq!(trigger_axis(0.5), 128);
    assert!((stick_axis(0.525) - 16384).abs() <= 1);
    assert_eq!(stick_axis(-0.525), -stick_axis(0.525));
}

#[test]
fn slot_zero_idle_is_connected_but_zero_mask_unplugs_even_with_stale_input() {
    let mut pads = GamepadSlots::default();
    let neutral_connected = GamepadState {
        active_mask: 1,
        ..Default::default()
    };
    assert_eq!(pads.apply(neutral_connected), Some(neutral_connected));
    assert_eq!(pads.state(0), Some(neutral_connected));
    let pressed = held(0, 1);
    assert_eq!(pads.apply(pressed), Some(pressed));
    assert_eq!(pads.apply(held(0, 0)), Some(GamepadState::default()));
    assert_eq!(pads.state(0), None);
    assert_eq!(pads.apply(neutral_connected), Some(neutral_connected));
    assert_eq!(pads.state(0), Some(neutral_connected));
}

#[test]
fn mask_clears_other_slots_preserves_survivors_and_reconnects_neutral() {
    let mut pads = GamepadSlots::default();
    let a = held(0, 0b1001);
    let b = GamepadState {
        lx: i16::MIN,
        ..held(3, 0b1001)
    };
    pads.apply(a).unwrap();
    assert_eq!(pads.apply(b), Some(b)); // Wire input must not get normalized twice.
    let unplug_a = GamepadState {
        active_mask: 8,
        ..a
    };
    assert_eq!(
        pads.apply(unplug_a),
        Some(GamepadState {
            active_mask: 8,
            ..Default::default()
        })
    );
    assert_eq!(pads.state(0), None);
    assert_eq!(
        pads.state(3),
        Some(GamepadState {
            active_mask: 8,
            ..b
        })
    );
    pads.apply(b).unwrap();
    assert_eq!(
        pads.state(0),
        Some(GamepadState {
            active_mask: 9,
            ..Default::default()
        })
    );
    pads.apply(GamepadState::default()).unwrap();
    assert!((0..4).all(|slot| pads.state(slot).is_none()));
}

#[test]
fn invalid_slot_or_mask_cannot_mutate_a_valid_report() {
    let mut pads = GamepadSlots::default();
    let good = held(0, 1);
    pads.apply(good).unwrap();
    assert_eq!(pads.apply(held(4, 0)), None);
    assert_eq!(pads.apply(held(0, 0x10)), None);
    assert_eq!(pads.state(0), Some(good));
}

fn sample(rotation: Rotation) -> GyroSample {
    GyroSample {
        rate: [1.0, 2.0, 0.0],
        dt_sec: 0.025,
        rotation,
    }
}

#[test]
fn all_rotations_map_mouse_and_stick_to_their_respective_y_conventions() {
    for (r, counts, stick) in [
        (Rotation::R0, [-21, -10], [-0.05, 0.025]),
        (Rotation::R90, [-10, 21], [-0.025, -0.05]),
        (Rotation::R180, [21, 10], [0.05, -0.025]),
        (Rotation::R270, [10, -21], [0.025, 0.05]),
    ] {
        assert_eq!(GyroAim::default().delta(sample(r), 1.0), counts);
        assert_eq!(sample(r).stick_delta(1.0), stick);
    }
}

#[test]
fn fractional_aim_survives_deadzone_and_invalid_samples_without_drift() {
    let motion = GyroSample {
        rate: [0.0, -0.15, 0.0],
        dt_sec: 0.01,
        rotation: Rotation::R0,
    };
    let mut aim = GyroAim::default();
    assert_eq!(aim.delta(motion, 1.0), [0, 0]); // 0.63 count.
    for (rate, dt) in [
        ([0.01, 0.0, 100.0], 0.01),
        ([0.0, -1.0, f32::NAN], 0.01),
        (motion.rate, 0.0),
        (motion.rate, -0.5),
        (motion.rate, f32::INFINITY),
    ] {
        assert_eq!(
            aim.delta(
                GyroSample {
                    rate,
                    dt_sec: dt,
                    ..motion
                },
                1.0
            ),
            [0, 0]
        );
    }
    assert_eq!(aim.delta(motion, f32::NAN), [0, 0]);
    assert_eq!(aim.delta(motion, 1.0), [1, 0]);
    let reverse = GyroSample {
        rate: [0.0, 0.15, 0.0],
        ..motion
    };
    assert_eq!(aim.delta(reverse, 1.0), [0, 0]);
    assert_eq!(aim.delta(reverse, 1.0), [-1, 0]);
}

#[test]
fn gyro_caps_sample_time_sensitivity_and_full_stick_travel() {
    let s = GyroSample {
        dt_sec: 1.0,
        ..sample(Rotation::R180)
    };
    assert_eq!(GyroAim::default().delta(s, 7.0), [126, 63]);
    assert_eq!(GyroAim::default().delta(s, 0.0), [8, 4]);
    let fast = GyroSample {
        rate: [-100.0, -100.0, 0.0],
        ..s
    };
    assert_eq!(fast.stick_delta(1.0), [-1.0, 1.0]);
}
