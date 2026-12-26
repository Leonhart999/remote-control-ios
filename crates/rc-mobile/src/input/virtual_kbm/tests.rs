use super::*;
use Effect::{Button as Btn, Key as K, Motion as D, ReleaseAll, Wheel as W};

const VIEW: Viewport = Viewport {
    size: Point(1000., 500.),
    density: 1.,
    portrait: false,
};
fn profile(camera: Camera, controls: Vec<Control>) -> Profile {
    Profile {
        id: "p".into(),
        camera,
        sensitivity: 1.,
        blank_left: false,
        landscape: controls,
        portrait: vec![],
    }
}
fn engine(p: Profile) -> Engine {
    Engine::new(p, VIEW, false, || 1.)
}
fn control(kind: Kind, x: f32) -> Control {
    Control::new(format!("{}{x}", kind.prefix()), kind, Point(x, 50.))
}
fn xy(x: f32) -> Point {
    Point(x, 250.)
}
fn output(e: &mut Engine) -> Vec<Effect> {
    e.take_effects()
        .filter(|s| !matches!(s, Effect::Haptic(_, _)))
        .collect()
}
fn key(x: f32, scans: &[u16], mode: Trigger) -> Control {
    let mut c = control(Kind::Key, x);
    c.binding = Some(Binding::new(scans, None));
    c.trigger = mode;
    c
}

#[test]
fn chords_share_owners_and_release_in_reverse_order() {
    let mut e = engine(profile(
        Camera::Passthrough,
        vec![
            key(20., &[0x11, 0x2a, 0x11, 0x1d], Trigger::Hold),
            key(40., &[0x1d], Trigger::Hold),
        ],
    ));
    e.down(1, xy(200.), 0);
    e.down(2, xy(400.), 1);
    assert_eq!(
        output(&mut e),
        [K(0x1d, true), K(0x2a, true), K(0x11, true)]
    );
    e.up(1, xy(200.), 2);
    assert_eq!(output(&mut e), [K(0x11, false), K(0x2a, false)]);
    e.sync_active(&[]);
    assert_eq!(output(&mut e), [K(0x1d, false)]);
    assert_eq!(
        Binding::new(&[0x39, 0xe05b, 0x38, 0x2a, 0x1d], Some(Mouse::WheelUp)).keys(),
        [0x1d, 0x2a, 0x38]
    );
}
#[test]
fn toggle_topmost_minimum_hit_and_tap_deadline() {
    let mut top = key(20., &[2], Trigger::Toggle);
    top.id = "top".into();
    top.scale = 0.65;
    let mut e = engine(profile(
        Camera::Passthrough,
        vec![
            key(20., &[1], Trigger::Hold),
            top,
            key(60., &[3], Trigger::Tap),
        ],
    ));
    e.down(1, xy(221.), 0);
    e.up(1, xy(221.), 1);
    assert_eq!(e.snapshot().toggled, ["top"]);
    e.down(2, xy(221.), 2);
    e.cancel(2);
    e.down(3, xy(600.), 10);
    e.cancel(3);
    e.tick(69);
    assert_eq!(output(&mut e), [K(2, true), K(2, false), K(3, true)]);
    e.tick(70);
    assert_eq!(output(&mut e), [K(3, false)]);
}
#[test]
fn mmo_blank_taps_pass_through_and_leave_no_drag_or_late_effect() {
    let mut e = engine(profile(Camera::Mmo, vec![]));
    for id in 0..200 {
        let t = id as u64 * 3;
        assert_eq!(e.down(id, xy(800.), t), Disposition::Observe);
        assert_eq!(e.moved(id, xy(805.9), t + 1), Disposition::Observe);
        assert_eq!(e.up(id, xy(805.9), t + 2), Disposition::Pass);
        assert_eq!(e.moved(id, xy(930.), t + 2), Disposition::Pass);
    }
    assert!(e.take_effects().next().is_none());
    assert_eq!(e.next_deadline(), None);
    e.down(999, xy(800.), 700);
    e.sync_active(&[]);
    assert_eq!(e.moved(999, xy(820.), 710), Disposition::Pass);
    e.down(999, xy(800.), 720);
    e.moved(999, xy(805.), 721);
    assert_eq!(e.moved(999, xy(806.), 722), Disposition::Claim);
    assert_eq!(output(&mut e), [Btn(Button::Right, true), D(1, 0)]);
    e.sync_active(&[]);
    assert_eq!(output(&mut e), [Btn(Button::Right, false)]);
    e.configure(profile(Camera::Passthrough, vec![]), VIEW, false, 800);
    assert_eq!(e.down(999, xy(800.), 801), Disposition::Pass);
    assert_eq!(e.up(999, xy(800.), 802), Disposition::Pass);
}
#[test]
fn fps_blank_taps_do_not_accumulate_motion_and_up_only_swipes_do_not_click() {
    let mut p = profile(Camera::Fps, vec![]);
    p.blank_left = true;
    p.sensitivity = 0.5;
    let mut e = engine(p);
    for id in 0..12 {
        let t = id as u64 * 100;
        e.down(id, xy(600.), t);
        e.moved(id, xy(601.5), t + 1);
        e.up(id, xy(601.5), t + 2);
        e.tick(t + 62);
        assert_eq!(
            output(&mut e),
            [Btn(Button::Left, true), Btn(Button::Left, false)]
        );
    }
    e.down(1, xy(600.), 1300);
    e.up(1, Point(604.5, 254.5), 1310);
    e.down(2, xy(600.), 1400);
    e.sync_active(&[]);
    e.tick(2000);
    assert!(output(&mut e).is_empty());
    e.down(3, xy(600.), 2100);
    e.tick(2319);
    assert!(output(&mut e).is_empty());
    e.tick(2320);
    assert!(e.snapshot().aiming);
    e.moved(3, xy(608.), 2321);
    e.up(3, xy(608.), 2322);
    assert_eq!(
        output(&mut e),
        [Btn(Button::Left, true), D(4, 0), Btn(Button::Left, false)]
    );
}
#[test]
fn sensitivity_matches_all_consumers_in_both_layouts_and_scales_actual_motion() {
    for kind in [Kind::FireAim, Kind::LookOrb] {
        for portrait in [false, true] {
            let mut p = profile(Camera::Passthrough, vec![]);
            p.sensitivity = 2.5;
            if portrait {
                p.portrait.push(control(kind, 50.))
            } else {
                p.landscape.push(control(kind, 50.))
            }
            assert!(p.can_adjust_sensitivity());
            let mut e = Engine::new(p, Viewport { portrait, ..VIEW }, false, || 1.);
            e.down(1, xy(500.), 0);
            e.moved(1, Point(504., 248.), 1);
            e.up(1, xy(504.), 2);
            assert!(output(&mut e).contains(&D(10, -5)));
        }
    }
    for mode in [Camera::Fps, Camera::Mmo] {
        let mut p = profile(mode, vec![]);
        assert!(p.can_adjust_sensitivity());
        p.sensitivity = 3.;
        let mut e = engine(p);
        e.down(1, xy(800.), 0);
        e.moved(1, xy(806.), 1);
        assert!(output(&mut e).contains(&D(18, 0)));
    }
    assert!(!profile(Camera::Passthrough, vec![control(Kind::Key, 50.)]).can_adjust_sensitivity());
}
#[test]
fn fractional_look_motion_and_independent_fingers() {
    let mut p = profile(Camera::Fps, vec![control(Kind::FireAim, 40.)]);
    p.sensitivity = 0.5;
    let mut e = engine(p);
    e.down(1, xy(800.), 0);
    e.moved(1, xy(801.), 1);
    e.down(2, xy(400.), 2);
    e.moved(2, xy(403.), 3);
    e.up(2, xy(403.), 4);
    e.moved(1, xy(802.), 5);
    e.up(1, xy(802.), 6);
    assert_eq!(
        output(&mut e),
        [
            Btn(Button::Left, true),
            D(1, 0),
            Btn(Button::Left, false),
            D(1, 0)
        ]
    );
    e.down(1, xy(300.), 7);
    e.moved(1, xy(301.), 8);
    e.cancel(1);
    assert!(output(&mut e).is_empty());
}
#[test]
fn hold_wheel_and_turbo_release_in_both_phases_without_catchup() {
    let mut wheel = key(20., &[], Trigger::Hold);
    wheel.binding = Some(Binding::new(&[0x1d], Some(Mouse::WheelDown)));
    let mut turbo = key(80., &[0x1d, 2], Trigger::Turbo);
    turbo.rate_hz = 10;
    let mut e = engine(profile(Camera::Passthrough, vec![wheel, turbo]));
    e.down(1, xy(200.), 0);
    e.tick(219);
    assert_eq!(output(&mut e), [K(0x1d, true), W(-120)]);
    e.tick(220);
    e.down(2, xy(800.), 230);
    assert_eq!(output(&mut e), [W(-120), K(2, true)]);
    e.tick(272);
    assert_eq!(output(&mut e), [K(2, false)]);
    e.cancel(2);
    e.tick(10000);
    e.cancel(1);
    assert_eq!(output(&mut e), [W(-120), K(0x1d, false)]);
    e.down(2, xy(800.), 10010);
    e.cancel(2);
    e.tick(15000);
    assert_eq!(
        output(&mut e),
        [K(0x1d, true), K(2, true), K(2, false), K(0x1d, false)]
    );
}
#[test]
fn fixed_and_free_stick_hysteresis_and_radial_clamp() {
    let mut stick = control(Kind::Stick, 4.);
    stick.position.1 = 6.;
    stick.scale = 1.5;
    let mut e = engine(profile(Camera::Fps, vec![stick.clone()]));
    let ctr = Point(88.5, 88.5);
    e.down(1, ctr, 0);
    assert_eq!(e.snapshot().stick, Some((ctr, Point(0., 0.))));
    e.moved(1, Point(88.5, 74.5), 1);
    assert!(output(&mut e).is_empty());
    e.moved(1, Point(88.5, 72.5), 2);
    e.moved(1, Point(88.5, 75.5), 3);
    e.moved(1, Point(88.5, 76.5), 4);
    assert_eq!(output(&mut e), [K(0x11, true), K(0x11, false)]);
    e.cancel(1);
    stick.free_stick = true;
    e.configure(profile(Camera::Fps, vec![stick]), VIEW, false, 10);
    e.down(2, Point(200., 400.), 11);
    e.moved(2, Point(300., 400.), 12);
    assert_eq!(
        e.snapshot().stick,
        Some((Point(200., 400.), Point(55.5, 0.)))
    );
    e.cancel(2);
    assert_eq!(output(&mut e), [K(0x20, true), K(0x20, false)]);
}
#[test]
fn wheel_lock_selection_priority_and_stationary_clamped_long_press() {
    let mut wheel = control(Kind::Wheel, 50.);
    wheel.sectors[0] = Some(Binding::new(&[2], None));
    let mut e = engine(profile(Camera::Fps, vec![wheel.clone()]));
    e.down(1, xy(500.), 0);
    e.up(1, xy(500.), 139);
    assert!(e.snapshot().wheel.unwrap().3);
    let cue = |f| Effect::Haptic(f, Some(Haptic::Medium));
    assert!(e.take_effects().eq([cue(Feedback::WheelOpen)]));
    e.down(2, Point(500., 200.), 140);
    e.up(2, Point(500., 200.), 141);
    e.tick(200);
    assert!(
        e.take_effects()
            .eq([cue(Feedback::Key), K(2, true), K(2, false)])
    );
    assert!(e.snapshot().wheel.is_none());
    e.down(1, xy(500.), 201);
    e.up(1, xy(500.), 202);
    assert!(e.take_effects().eq([cue(Feedback::WheelOpen)]));
    let empty_sector = Point(550., 220.);
    e.down(2, empty_sector, 203);
    e.up(2, empty_sector, 204);
    assert!(e.take_effects().next().is_none());
    assert!(e.snapshot().wheel.is_none());
    wheel.position = Point(4., 6.);
    e.configure(profile(Camera::Fps, vec![wheel]), VIEW, false, 300);
    e.down(3, Point(40., 30.), 301);
    e.tick(441);
    let (_, center, sector, locked) = e.snapshot().wheel.unwrap();
    assert_eq!((center, sector, locked), (Point(90., 90.), None, false));
    e.up(3, Point(40., 30.), 442);
    assert!(output(&mut e).is_empty());
    assert!(e.snapshot().wheel.is_none());
}
#[test]
fn editor_spiral_ids_overlap_and_history_are_bounded() {
    let mut e = Editor::new(vec![]);
    assert!(e.add(Kind::Key));
    assert_eq!(e.controls()[0].position, Point(50., 50.));
    assert!(e.add(Kind::Key));
    assert_eq!(e.controls()[1].position, Point(62., 50.));
    e.select(Some("key1"));
    e.edit("key1", |c| c.position.0 = 90.);
    assert!(e.clone_selected());
    assert_eq!(e.selection(), Some("key3"));
    assert_eq!(e.controls()[2].position.0, 82.);
    assert!(e.undo());
    assert_eq!(e.selection(), Some("key1"));
    assert!(e.redo());
    assert!(e.delete_selected());
    assert!(e.add(Kind::Key));
    assert_eq!(e.selection(), Some("key3"));
    for _ in 3..24 {
        assert!(e.add(Kind::Wheel));
    }
    assert!(!e.add(Kind::Key));
    assert!(!e.clone_selected());
    e.select(Some("key1"));
    assert!(!e.edit("key1", |_| {}));
    let mut n = 0;
    while e.undo() {
        n += 1
    }
    assert_eq!(n, 10);
    assert!(e.redo());
    assert!(e.add(Kind::LookOrb));
    assert!(!e.redo());
}
#[test]
fn editor_snap_guides_axis_independent_resize_atomic_and_oversize_midpoint() {
    let mut other = control(Kind::Key, 4.);
    other.position.1 = 60.;
    let stick = control(Kind::Stick, 50.);
    let mut e = Editor::new(vec![other, stick]);
    let id = "stick50";
    let s = e.snap(id, Point(4.5, 60.5), Point(500., 500.)).unwrap();
    assert!((s.position.0 - 11.8).abs() < 0.001);
    assert_eq!((s.guide_x, s.guide_y), (None, Some(60.)));
    assert!(e.edit(id, |c| c.position = Point(4., 6.)));
    assert!(e.resize(id, 2., Point(100., 120.)));
    assert_eq!(
        (e.controls()[1].scale, e.controls()[1].position),
        (1.5, Point(50., 50.))
    );
    assert!(e.undo());
    assert_eq!(
        (e.controls()[1].scale, e.controls()[1].position),
        (1., Point(4., 6.))
    );
}
#[test]
fn wheel_binding_cannot_toggle_and_sectors_edit_as_one_step() {
    let mut e = Editor::new(vec![
        key(20., &[2], Trigger::Toggle),
        control(Kind::Wheel, 50.),
    ]);
    let b = Binding::new(&[0x1d], Some(Mouse::WheelUp));
    assert!(e.edit("key20", |c| c.binding = Some(b.clone())));
    assert_eq!(e.controls()[0].trigger, Trigger::Tap);
    for expected in [Trigger::Hold, Trigger::Turbo, Trigger::Tap] {
        assert!(e.cycle_mode("key20"));
        assert_eq!(e.controls()[0].trigger, expected);
    }
    assert!(e.edit("wheel50", |c| c.sectors =
        std::array::from_fn(|_| Some(b.clone()))));
    assert!(e.undo());
    assert!(e.controls()[1].sectors.iter().all(Option::is_none));
}
#[test]
fn cursor_unlock_only_releases_held_mapping_inputs() {
    let mut button = key(40., &[0x1d], Trigger::Hold);
    button.binding = Some(Binding::new(&[0x1d], Some(Mouse::Button(Button::Right))));
    let mut e = engine(profile(Camera::Fps, vec![key(20., &[0x1d], Trigger::Toggle), button]));
    e.toggle_cursor(0);
    assert!(output(&mut e).is_empty()); // An idle mapping must not release a physical key.
    e.toggle_cursor(1);
    e.down(1, xy(200.), 2);
    e.up(1, xy(200.), 3);
    e.down(2, xy(400.), 4);
    assert_eq!(output(&mut e), [K(0x1d, true), Btn(Button::Right, true)]);
    e.toggle_cursor(5);
    assert_eq!(output(&mut e), [Btn(Button::Right, false), K(0x1d, false)]);
    assert!(e.snapshot().pressed.is_empty() && e.snapshot().toggled.is_empty());
    assert_eq!(e.up(2, xy(400.), 6), Disposition::Pass);
    assert!(output(&mut e).is_empty());
}

#[test]
fn relative_cursor_debounce_manual_override_and_config_preview_release() {
    let p = profile(Camera::Fps, vec![key(20., &[2], Trigger::Tap)]);
    let mut e = engine(p.clone());
    e.remote_relative(false, 0);
    assert_eq!(e.next_deadline(), None);
    e.remote_relative(true, 1);
    e.tick(201);
    e.remote_relative(false, 202);
    e.remote_relative(false, 400);
    e.down(1, xy(200.), 550);
    e.up(1, xy(200.), 551);
    assert!(!e.snapshot().auto_unlocked);
    e.tick(552);
    assert!(e.snapshot().auto_unlocked);
    assert_eq!(output(&mut e), [K(2, true), K(2, false)]);
    assert_eq!(e.next_deadline(), None);
    e.toggle_cursor(553);
    e.remote_relative(false, 600);
    assert!(!e.snapshot().unlocked);
    e.down(2, xy(200.), 700);
    e.configure(p.clone(), VIEW, false, 701);
    assert_eq!(e.next_deadline(), Some(760));
    e.configure(p, VIEW, true, 705);
    assert_eq!(output(&mut e), [K(2, true), ReleaseAll]);
    e.down(9, xy(200.), 800);
    e.up(9, xy(200.), 801);
    e.tick(900);
    assert!(output(&mut e).is_empty());
}

#[test]
fn blank_drag_replays_displacement_only_when_tap_is_ruled_out() {
    let mut p = profile(Camera::Fps, vec![]);
    p.blank_left = true;
    p.sensitivity = 2.;
    let mut e = engine(p);
    e.down(1, xy(600.), 0);
    e.moved(1, xy(604.), 10);
    assert!(output(&mut e).is_empty());
    e.moved(1, xy(606.), 20);
    e.moved(1, xy(607.), 21);
    e.up(1, xy(607.), 22);
    e.tick(400);
    assert_eq!(output(&mut e), [D(12, 0), D(2, 0)]);
}

#[test]
fn lost_turbo_contacts_release_only_their_own_chord_and_stop_the_next_pulse() {
    let mut fire = control(Kind::FireAim, 40.);
    fire.trigger = Trigger::Turbo;
    fire.binding = Some(Binding::new(
        &[0x1d, 0x2a],
        Some(Mouse::Button(Button::Right)),
    ));
    let mut wheel = key(60., &[], Trigger::Turbo);
    wheel.binding = Some(Binding::new(&[0x1d], Some(Mouse::WheelDown)));
    let mut e = engine(profile(Camera::Passthrough, vec![fire, wheel]));
    e.down(7, xy(400.), 0);
    e.down(42, xy(600.), 0);
    assert_eq!(
        output(&mut e),
        [
            K(0x1d, true),
            K(0x2a, true),
            Btn(Button::Right, true),
            W(-120)
        ]
    );
    e.sync_active(&[42]);
    assert_eq!(output(&mut e), [Btn(Button::Right, false), K(0x2a, false)]);
    assert!(!e.snapshot().aiming);
    e.tick(53);
    assert_eq!(output(&mut e), [K(0x1d, false)]);
    e.sync_active(&[]);
    assert_eq!(e.next_deadline(), None);
    e.tick(500);
    assert!(e.take_effects().next().is_none());
}

#[test]
fn profile_change_rotation_and_hard_cancel_release_held_controls_and_forget_turbo() {
    let mut fire = control(Kind::FireAim, 50.);
    fire.trigger = Trigger::Turbo;
    let mut p = profile(Camera::Fps, vec![key(20., &[2], Trigger::Hold), fire]);
    p.portrait = p.landscape.clone();
    for (next, in_gap) in [
        (Some(("other", false)), true),
        (Some(("p", true)), false),
        (None, false),
    ] {
        let mut e = engine(p.clone());
        e.down(1, xy(200.), 0);
        e.down(2, xy(500.), 0);
        assert_eq!(output(&mut e), [K(2, true), Btn(Button::Left, true)]);
        if in_gap {
            e.tick(53);
            assert_eq!(output(&mut e), [Btn(Button::Left, false)]);
        }
        if let Some((id, portrait)) = next {
            e.configure(
                Profile {
                    id: id.into(),
                    ..p.clone()
                },
                Viewport { portrait, ..VIEW },
                false,
                54,
            );
        } else {
            e.release_owned(54);
        }
        assert_eq!(output(&mut e), [ReleaseAll]);
        assert!(e.snapshot().pressed.is_empty() && !e.snapshot().aiming);
        assert_eq!(e.next_deadline(), None);
        assert_eq!(e.up(2, xy(500.), 55), Disposition::Pass);
        e.tick(500);
        e.release_owned(501);
        assert!(e.take_effects().next().is_none());
        e.down(3, xy(200.), 502);
        e.up(3, xy(200.), 503);
        assert_eq!(output(&mut e), [K(2, true), K(2, false)]);
    }
}

#[test]
fn wheel_open_and_same_sector_motion_do_not_emit_an_extra_tick() {
    let cue = |f| Effect::Haptic(f, Some(Haptic::Medium));
    for timer in [false, true] {
        let mut e = engine(profile(Camera::Fps, vec![control(Kind::Wheel, 50.)]));
        e.down(1, Point(500., 240.), 0);
        if timer {
            e.moved(1, Point(500., 234.), 10);
            e.tick(140);
        } else {
            e.moved(1, Point(500., 190.), 10);
        }
        assert_eq!(e.snapshot().wheel.unwrap().2, Some(0));
        assert!(e.take_effects().eq([cue(Feedback::WheelOpen)]));
        e.moved(1, Point(500., 185.), 141);
        assert!(e.take_effects().next().is_none());
        e.moved(1, Point(550., 220.), 142);
        assert_eq!(e.snapshot().wheel.unwrap().2, Some(1));
        assert!(e.take_effects().eq([cue(Feedback::WheelTick)]));
        e.up(1, Point(550., 220.), 143);
        assert!(e.take_effects().next().is_none());
    }
}

#[test]
fn fire_aim_turbo_uses_independent_bounded_hold_and_gap_jitter_with_one_cue_per_pulse() {
    // Inject opposite extremes each pulse; out-of-range samples must clamp to 0.85/1.15.
    for (rate, pulses) in [
        (3, [(77, 184), (90, 136)]), // 4 Hz; base hold capped at 90 ms
        (8, [(45, 83), (60, 62)]),
        (13, [(30, 56), (40, 41)]), // 12 Hz; shortest reachable hold/gap
    ] {
        let mut fire = control(Kind::FireAim, 50.);
        fire.trigger = Trigger::Turbo;
        fire.rate_hz = rate;
        let mut jitter = [0., 2., 2., 0.].into_iter().cycle();
        let mut e = Engine::new(profile(Camera::Fps, vec![fire]), VIEW, false, move || {
            jitter.next().unwrap()
        });
        let pulse = [
            Effect::Haptic(Feedback::Turbo, Some(Haptic::Strong)),
            Btn(Button::Left, true),
        ];
        e.down(1, xy(500.), 0);
        assert!(e.take_effects().eq(pulse));
        e.moved(1, Point(512., 244.), 1);
        assert!(e.take_effects().eq([D(12, -6)]));
        let mut t = 0;
        for (hold, gap) in pulses {
            assert_eq!(e.next_deadline(), Some(t + hold));
            e.tick(t + hold - 1);
            assert!(e.take_effects().next().is_none());
            e.tick(t + hold);
            assert!(e.take_effects().eq([Btn(Button::Left, false)]));
            assert!(e.snapshot().aiming);
            t += hold + gap;
            assert_eq!(e.next_deadline(), Some(t));
            e.tick(t - 1);
            assert!(e.take_effects().next().is_none());
            e.tick(t);
            assert!(e.take_effects().eq(pulse));
        }
        e.up(1, Point(512., 244.), t + 1);
        assert!(e.take_effects().eq([Btn(Button::Left, false)]));
        assert!(!e.snapshot().aiming);
        assert_eq!(e.next_deadline(), None);
    }
}
