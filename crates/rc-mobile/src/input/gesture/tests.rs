use super::*;

const ZERO: Point = Point::new(0., 0.);
fn pt(x: f32, y: f32) -> Point {
    Point::new(x, y)
}
fn finger(id: i64, x: f32, y: f32) -> Contact {
    Contact { id, pos: pt(x, y) }
}
fn view() -> View {
    View {
        size: pt(400., 300.),
        video: pt(400., 300.),
        pan: ZERO,
        zoom: 1.,
        ime_lift_y: 0.,
        cursor: pt(0.5, 0.5),
        precision_hover: false,
    }
}
struct Surface {
    g: Gesture,
    v: View,
    a: Vec<Action>,
}
impl Surface {
    fn new(mode: Mode) -> Self {
        Self {
            g: Gesture::new(mode, 8., 0.),
            v: view(),
            a: vec![],
        }
    }
    fn apply(&mut self) {
        for a in &self.a {
            match *a {
                Action::Viewport { pan, zoom } => {
                    self.v.zoom = zoom;
                    self.v.pan = pan;
                }
                Action::Cursor(at) | Action::LeftDown(at) | Action::Click { at, .. } => {
                    self.v.cursor = at
                }
                _ => {}
            }
        }
    }
    fn frame(&mut self, ms: u64, p: &[Contact], up: &[Contact]) {
        self.a.clear();
        self.g.touch(ms, p, up, self.v, &mut |a| self.a.push(a));
        self.apply();
    }
    fn tick(&mut self, ms: u64) {
        self.a.clear();
        self.g.tick(ms, self.v, &mut |a| self.a.push(a));
        self.apply();
    }
    fn cancel(&mut self) {
        self.a.clear();
        self.g.cancel(&mut |a| self.a.push(a));
        self.apply();
    }
    fn pen(&mut self, p: Pen) {
        self.a.clear();
        self.g.stylus(p, &mut |a| self.a.push(a));
        self.apply();
    }
    fn assert_click(&self, kind: Click, at: Point) {
        assert_eq!(self.a, [Action::Click { kind, at }]);
    }
}
#[test]
fn direct_up_checks_actual_position_without_starting_a_pan_or_drag() {
    let start = finger(4, 100., 100.);
    for (x, clicked) in [(108., true), (108.01, false)] {
        let mut h = Surface::new(Mode::Direct);
        let at = h.v.norm(start.pos);
        h.frame(0, &[start], &[]);
        h.frame(10, &[], &[finger(4, x, 100.)]);
        if clicked {
            h.assert_click(Click::ConfirmedTap, at)
        } else {
            assert!(h.a.is_empty())
        }
    }
    for (x, click) in [(109.99, true), (110., false), (150., false)] {
        let mut h = Surface::new(Mode::Direct);
        let at = h.v.norm(start.pos);
        h.frame(0, &[start], &[]);
        h.tick(299);
        assert!(h.a.is_empty());
        h.tick(300);
        assert_eq!(h.a, [Action::Hold(Some(start.pos))]);
        h.frame(340, &[], &[finger(4, x, 100.)]);
        assert_eq!(
            h.a,
            if click {
                vec![
                    Action::Hold(None),
                    Action::Click {
                        kind: Click::LongPressRight,
                        at,
                    },
                ]
            } else {
                vec![Action::Hold(None)]
            }
        );
    }
}
#[test]
fn direct_repeated_tap_keeps_normalized_target_and_inclusive_slop() {
    let mut h = Surface::new(Mode::Direct);
    let a = finger(1, 100., 80.);
    let b = finger(1, 140., 80.);
    let at = h.v.norm(a.pos);
    h.frame(0, &[a], &[]);
    h.frame(10, &[], &[a]);
    h.assert_click(Click::ConfirmedTap, at);
    h.frame(410, &[b], &[]);
    h.frame(430, &[], &[finger(1, 154., 80.)]);
    h.assert_click(Click::ConfirmedTap, at);
    h.frame(440, &[b], &[]);
    h.frame(450, &[], &[finger(1, 154.01, 80.)]);
    assert!(h.a.is_empty());
    h.frame(480, &[b], &[]);
    h.frame(490, &[], &[b]);
    h.assert_click(Click::ConfirmedTap, h.v.norm(b.pos));
}
#[test]
fn direct_swipe_is_local_pan_with_decay_and_braking_tap() {
    let mut h = Surface::new(Mode::Direct);
    h.v.zoom = 2.;
    let a = finger(1, 100., 100.);
    let b = finger(1, 112., 106.);
    h.frame(0, &[a], &[]);
    h.frame(16, &[b], &[]);
    assert_eq!(
        h.a,
        [Action::Viewport {
            pan: pt(12., 6.),
            zoom: 2.
        }]
    );
    h.frame(20, &[], &[b]);
    h.tick(36);
    let p = h.v.pan;
    assert!(p.x > 12. && p.y > 6.);
    h.frame(40, &[a], &[]);
    h.frame(55, &[], &[a]);
    assert!(h.a.is_empty());
    h.tick(200);
    assert_eq!(h.v.pan, p);
}
#[test]
fn established_direct_drag_uses_changed_up_position_before_release() {
    let start = finger(1, 100., 100.);
    let moved = finger(1, 120., 100.);
    for end in [moved, finger(1, 150., 110.)] {
        let mut h = Surface::new(Mode::Direct);
        h.frame(0, &[start], &[]);
        h.tick(300);
        h.frame(310, &[moved], &[]);
        h.frame(320, &[], &[end]);
        if end == moved {
            assert_eq!(h.a, [Action::LeftUp]);
        } else {
            assert_eq!(h.a, [Action::Cursor(h.v.norm(end.pos)), Action::LeftUp]);
        }
    }
}

#[test]
fn held_direct_drag_remaps_after_edge_pan_and_cancellation_releases_once() {
    let mut h = Surface::new(Mode::Direct);
    h.v.zoom = 2.;
    let a = finger(1, 370., 100.);
    let b = finger(1, 400., 100.);
    let start = h.v.norm(a.pos);
    let end = h.v.norm(b.pos);
    h.frame(0, &[a], &[]);
    h.tick(300);
    h.frame(310, &[b], &[]);
    assert_eq!(
        h.a,
        [
            Action::Hold(None),
            Action::LeftDown(start),
            Action::Cursor(end)
        ]
    );
    h.tick(326);
    assert_eq!(
        h.a,
        [
            Action::Viewport {
                pan: pt(-14., 0.),
                zoom: 2.
            },
            Action::Cursor(h.v.norm(b.pos))
        ]
    );
    for t in 1..25 {
        h.tick(326 + t * 16);
    }
    assert_eq!(h.v.pan.x, -200.);
    assert!(h.a.is_empty());
    h.cancel();
    assert_eq!(h.a, [Action::LeftUp]);
    h.cancel();
    assert!(h.a.is_empty());
}
#[test]
fn trackpad_single_tap_delays_original_cursor_and_cancel_discards_it() {
    let mut h = Surface::new(Mode::Trackpad);
    let a = finger(1, 10., 10.);
    let original = h.v.cursor;
    h.frame(0, &[a], &[]);
    h.frame(10, &[], &[a]);
    h.v.cursor = pt(0.1, 0.1);
    h.tick(199);
    assert!(h.a.is_empty());
    h.tick(200);
    h.assert_click(Click::ConfirmedTap, original);
    h.frame(230, &[a], &[]);
    h.frame(240, &[], &[a]);
    h.cancel();
    h.tick(500);
    assert!(h.a.is_empty());
}
#[test]
fn second_down_at_boundary_drag_and_double_click_are_mutually_exclusive() {
    let a = finger(1, 80., 80.);
    for (dx, dt, click) in [(4., 260, true), (4.01, 260, false), (0., 261, false)] {
        let mut h = Surface::new(Mode::Trackpad);
        let at = h.v.cursor;
        h.frame(0, &[a], &[]);
        h.frame(10, &[], &[a]);
        h.frame(200, &[a], &[]);
        assert_eq!(h.a, [Action::LeftDown(at)]);
        h.frame(200 + dt, &[], &[finger(1, 80. + dx, 80.)]);
        assert_eq!(
            h.a,
            if click {
                vec![
                    Action::LeftUp,
                    Action::Click {
                        kind: Click::Left,
                        at,
                    },
                ]
            } else {
                vec![Action::LeftUp]
            }
        );
    }
    let mut h = Surface::new(Mode::Trackpad);
    h.frame(0, &[a], &[]);
    h.frame(1, &[], &[a]);
    h.frame(80, &[a], &[]);
    h.frame(90, &[finger(1, 90., 80.)], &[]);
    assert!(matches!(h.a[..], [Action::Cursor(_)]));
    h.cancel();
    assert_eq!(h.a, [Action::LeftUp]);
    h.tick(400);
    assert!(h.a.is_empty());
}
#[test]
fn pad_long_hold_is_right_click_but_motion_starts_drag() {
    let a = finger(1, 100., 100.);
    // Quick tap with 5dp finger roll (< 8dp native slop, <= 120ms) still registers as tap and arms drag.
    let mut h = Surface::new(Mode::Trackpad);
    h.frame(0, &[a], &[]);
    assert_eq!(h.g.pending_hold(), Some((a.pos, 500)));
    assert_eq!(h.g.next_deadline(), Some(500));
    h.frame(40, &[finger(1, 105., 100.)], &[]);
    assert!(h.a.is_empty());
    h.frame(60, &[], &[finger(1, 105., 100.)]);
    h.tick(250);
    h.assert_click(Click::ConfirmedTap, h.v.cursor);

    // Aborted hold (221..499ms) cancels cleanly without misfiring a left click.
    let mut h = Surface::new(Mode::Trackpad);
    h.frame(0, &[a], &[]);
    h.tick(300);
    assert!(h.a.is_empty());
    h.frame(300, &[], &[a]);
    h.tick(500);
    assert!(h.a.is_empty());

    // Micro-aiming after 120ms breaks out at 3.5dp and cancels pending hold.
    let mut h = Surface::new(Mode::Trackpad);
    h.frame(0, &[a], &[]);
    h.frame(130, &[finger(1, 104., 100.)], &[]);
    assert!(matches!(h.a[..], [Action::Cursor(_)]));
    assert_eq!(h.g.pending_hold(), None);

    // Holding 500ms then lifting emits right click at cursor.
    let mut h = Surface::new(Mode::Trackpad);
    h.frame(0, &[a], &[]);
    h.tick(500);
    assert_eq!(h.a, [Action::Hold(Some(a.pos))]);
    h.frame(510, &[], &[a]);
    assert_eq!(
        h.a,
        [
            Action::Hold(None),
            Action::Click {
                kind: Click::LongPressRight,
                at: h.v.cursor,
            }
        ]
    );

    // Holding 500ms then moving transitions to left-button drag (unified with Direct mode) + DragLock.
    let mut h = Surface::new(Mode::Trackpad);
    let at = h.v.cursor;
    h.frame(0, &[a], &[]);
    h.tick(500);
    assert_eq!(h.a, [Action::Hold(Some(a.pos))]);
    h.frame(510, &[finger(1, 104., 100.)], &[]);
    assert!(matches!(
        h.a[..],
        [Action::Hold(None), Action::LeftDown(p), Action::Cursor(_)] if p == at
    ));
    assert!(h.v.cursor.x > 0.5);
    h.frame(530, &[], &[a]);
    assert!(h.a.is_empty()); // entered DragLock
    h.tick(880);
    assert_eq!(h.a, [Action::LeftUp]);
}
#[test]
fn trackpad_movement_is_linear_across_distances_hover_and_zoom() {
    let v = view();
    let gain = |dx: f32, hover, scale| {
        let view = View {
            video: pt(2000., 1500.), // Keep travel inside the canvas at 250%.
            precision_hover: hover,
            ..v
        };
        (view.track(pt(dx, 0.), scale).x - view.cursor.x) * view.video.x / (dx * 1.15)
    };
    for dx in [8., 16., 55., 200.] {
        for scale in [0.25, 1., 2.5] {
            assert_eq!(gain(dx, true, scale), gain(dx, false, scale));
            assert!((gain(dx, false, scale) - scale).abs() < 0.0001);
        }
    }
    assert_eq!(
        View {
            cursor: pt(0.99, 0.01),
            ..v
        }
        .track(pt(200., -200.), 1.),
        pt(1., 0.)
    );
    let z = View { zoom: 2., ..v };
    assert!(
        ((z.track(pt(10., 0.), 1.).x - 0.5) * 2. - (v.track(pt(10., 0.), 1.).x - 0.5)).abs()
            < 0.00001
    );
}
#[test]
fn two_finger_tap_uses_centroid_only_in_direct_tracks_ids_and_final_lift() {
    let a = finger(7, 60., 50.);
    let b = finger(3, 140., 50.);
    for mode in [Mode::Direct, Mode::Trackpad] {
        let mut h = Surface::new(mode);
        let at = if mode == Mode::Direct {
            h.v.norm(pt(100., 50.))
        } else {
            h.v.cursor
        };
        h.frame(3, &[a], &[]);
        h.frame(10, &[b, a], &[]);
        h.frame(15, &[a, b], &[]);
        h.frame(20, &[b], &[a]);
        h.frame(280, &[], &[b]);
        h.assert_click(Click::Right, at);
        h.frame(300, &[a, b], &[]);
        h.frame(301, &[], &[finger(7, 68., 50.), b]);
        assert!(h.a.is_empty());
        h.frame(400, &[a, b], &[]);
        h.frame(671, &[], &[a, b]);
        assert!(h.a.is_empty());
    }
}
#[test]
fn three_or_four_finger_chord_once_no_keyboard_after_replacement_or_late_finger() {
    let a = finger(1, 80., 80.);
    let b = finger(2, 120., 80.);
    let c = finger(3, 160., 80.);
    let d = finger(4, 190., 100.);
    for mode in [Mode::Direct, Mode::Trackpad] {
        for fourth in [true, false] {
            let mut h = Surface::new(mode);
            h.frame(0, &[a], &[]);
            h.frame(10, &[b, a], &[]);
            h.frame(20, &[a, b, c], &[]);
            if fourth {
                h.frame(23, &[c, a, d, b], &[]);
                h.frame(30, &[a, b], &[c, d]);
            } else {
                h.frame(30, &[a, b], &[c]);
            }
            h.frame(40, &[b], &[a]);
            h.frame(60, &[], &[b]);
            assert_eq!(h.a, [Action::ToggleKeyboard]);
            h.frame(65, &[], &[]);
            assert!(h.a.is_empty());
        }
        let mut h = Surface::new(mode);
        h.frame(0, &[a, b], &[]);
        h.frame(20, &[a, c], &[b]);
        h.frame(25, &[a, c, d], &[]);
        h.frame(60, &[], &[a, c, d]);
        assert!(h.a.is_empty());
        h.frame(100, &[a], &[]);
        h.frame(371, &[a, b], &[]);
        h.frame(380, &[], &[a, b]);
        assert!(h.a.is_empty());
    }
}
fn pair(y: f32) -> [Contact; 2] {
    [finger(1, 80., y), finger(2, 180., y)]
}
#[test]
fn natural_scroll_locks_axis_and_fast_but_not_stale_motion_flings() {
    for mode in [Mode::Direct, Mode::Trackpad] {
        for horizontal in [true, false] {
            for idle in [12, 120] {
                let mut h = Surface::new(mode);
                let p = pair(100.);
                let shifted = if horizontal {
                    [finger(2, 170., 100.), finger(1, 70., 100.)]
                } else {
                    pair(90.)
                };
                h.frame(0, &p, &[]);
                h.frame(16, &shifted, &[]);
                let n = h.a.len();
                assert_eq!(n, if mode == Mode::Direct { 2 } else { 1 });
                let Action::Wheel {
                    units,
                    horizontal: axis,
                } = h.a[n - 1]
                else {
                    panic!("no wheel")
                };
                assert_eq!(axis, horizontal);
                assert_eq!(units > 0, horizontal);
                h.frame(21, &[shifted[0]], &[shifted[1]]);
                h.frame(16 + idle, &[], &[shifted[0]]);
                h.tick(32 + idle);
                assert_eq!(
                    h.a.iter().any(|a| matches!(a, Action::Wheel { .. })),
                    idle < 120
                );
            }
        }
    }
}
#[test]
fn only_early_low_volume_scrolling_can_reconsider_without_a_zoom_jump() {
    for (window, dx, pinch) in [(260, 8., true), (261, 8., false), (30, 60., false)] {
        let mut h = Surface::new(Mode::Trackpad);
        let p = pair(100.);
        h.frame(0, &p, &[]);
        h.frame(
            100,
            &[finger(1, 80. + dx, 100.), finger(2, 180. + dx, 100.)],
            &[],
        );
        assert!(matches!(h.a[..], [Action::Wheel { .. }]));
        h.frame(
            100 + window,
            &[finger(2, 196., 100.), finger(1, 76., 100.)],
            &[],
        );
        assert_eq!(h.v.zoom, 1.);
        assert!(!h.a.iter().any(|a| matches!(a, Action::Viewport { .. })));
        h.frame(
            116 + window,
            &[finger(1, 60., 100.), finger(2, 210., 100.)],
            &[],
        );
        assert_eq!(h.v.zoom > 1., pinch);
        h.frame(126 + window, &[], &[]);
        assert_eq!(h.a.contains(&Action::PinchEnded), pinch);
    }
}
#[test]
fn thumb_anchored_pinch_then_single_handoff_is_direct_only_and_consumes_dead_zone() {
    for mode in [Mode::Direct, Mode::Trackpad] {
        let mut h = Surface::new(mode);
        let p = pair(100.);
        h.frame(0, &p, &[]);
        h.frame(16, &[p[0], finger(2, 191., 100.)], &[]);
        assert!(h.a.is_empty());
        h.frame(32, &[finger(2, 194., 100.), p[0]], &[]);
        assert!(h.v.zoom > 1.);
        let z = h.v.zoom;
        h.frame(40, &[p[0]], &[finger(2, 194., 100.)]);
        assert!(h.a.is_empty());
        h.frame(50, &[finger(1, 92., 100.)], &[]);
        assert!(h.a.is_empty());
        h.frame(60, &[finger(1, 88., 100.)], &[]);
        assert_eq!(
            h.a.iter().any(|a| matches!(a, Action::Viewport { .. })),
            mode == Mode::Direct
        );
        h.frame(70, &[finger(1, 88., 100.), finger(2, 200., 100.)], &[]);
        assert!(h.a.is_empty());
        h.frame(80, &[finger(1, 84., 100.), finger(2, 204., 100.)], &[]);
        assert!(h.v.zoom > z);
        h.frame(90, &[], &[]);
        assert_eq!(h.a, [Action::PinchEnded]);
    }
}
#[test]
fn black_bar_and_black_bar_second_contact_never_issue_remote_input() {
    let mut h = Surface::new(Mode::Direct);
    h.v.video = pt(400., 100.);
    let a = finger(1, 100., 0.);
    let b = finger(2, 200., 150.);
    h.frame(0, &[a], &[]);
    h.tick(310);
    h.frame(330, &[], &[a]);
    assert!(h.a.is_empty());
    h.frame(400, &[b], &[]);
    h.frame(420, &[b, a], &[]);
    h.frame(430, &[finger(2, 200., 160.), finger(1, 100., 10.)], &[]);
    assert!(
        !h.a.iter()
            .any(|a| matches!(a, Action::Cursor(_) | Action::Wheel { .. }))
    );
    h.frame(450, &[], &[]);
    h.tick(470);
    assert!(h.a.is_empty());
}
#[test]
fn pen_passthrough_preserves_historical_samples_ignores_palms_and_cancels_once() {
    for mode in [Mode::Direct, Mode::Trackpad] {
        let mut h = Surface::new(mode);
        let p = Pen {
            id: 9,
            phase: PenPhase::Down,
            at: pt(0.4, 0.2),
            pressure: 0.61,
            tilt_x: -35,
            tilt_y: 18,
            flags: 2,
        };
        h.pen(p);
        assert_eq!(h.a, [Action::Pen(p)]);
        let palm = finger(1, 23., 100.);
        h.frame(1, &[palm], &[]);
        assert!(h.a.is_empty());
        h.pen(Pen {
            id: 1,
            phase: PenPhase::Up,
            ..p
        });
        assert!(h.a.is_empty());
        let m = Pen {
            phase: PenPhase::Move,
            pressure: 0.71,
            at: pt(0.48, 0.24),
            ..p
        };
        h.pen(m);
        assert_eq!(h.a, [Action::Pen(m)]);
        let up = Pen {
            phase: PenPhase::Up,
            pressure: 0.,
            ..m
        };
        h.pen(up);
        assert_eq!(h.a, [Action::Pen(up)]);
        h.frame(10, &[palm], &[]);
        h.frame(20, &[], &[palm]);
        h.tick(400);
        assert!(h.a.is_empty());
        h.pen(p);
        h.cancel();
        assert_eq!(
            h.a,
            [Action::Pen(Pen {
                phase: PenPhase::Cancel,
                pressure: 0.,
                ..p
            })]
        );
        h.cancel();
        assert!(h.a.is_empty());
    }
}
#[test]
fn pinch_keeps_the_same_image_point_when_the_ime_lift_changes() {
    let mut h = Surface::new(Mode::Direct);
    h.v.zoom = 2.;
    let p = pair(150.);
    h.frame(0, &p, &[]);
    h.frame(16, &[finger(1, 60., 150.), finger(2, 200., 150.)], &[]);
    let anchor = h.v.norm(pt(130., 150.));
    h.v.ime_lift_y = -12.;
    h.frame(32, &[finger(2, 200., 150.), finger(1, 60., 150.)], &[]);
    assert_eq!(h.v.norm(pt(130., 150.)), anchor);
}

#[test]
fn fractional_wheel_carry_is_shared_with_real_time_inertia() {
    let mut fast = physics::Scroll::new(false);
    let mut units = vec![];
    fast.lock(pt(0., 10.));
    // First fractional motion does not reach 12 wheel units; fling alone would not either.
    fast.feed(pt(0., 6.), pt(0., 160.), 10, 1., &mut |a| units.push(a));
    assert!(units.is_empty());
    let velocity = |idle: u64| match fast.fling(10 + idle, 1.) {
        Some(physics::Fling::Wheel(_, speed, _)) => speed,
        _ => 0.,
    };
    assert_eq!(velocity(45), velocity(10));
    assert!((velocity(90) - 0.4 * velocity(10)).abs() < 1e-4);
    assert_eq!(velocity(120), 0.);
    let mut fling = fast.fling(20, 1.).expect("recent 160dp/s scroll");
    assert!(fling.step(16, view(), &mut |a| units.push(a)));
    assert!(matches!(
        units[..],
        [Action::Wheel {
            units: 13,
            horizontal: false
        }]
    ));
    for _ in 0..60 {
        if !fling.step(16, view(), &mut |_| {}) {
            return;
        }
    }
    panic!("wheel never decayed below stop threshold");
}

#[test]
fn scroll_scale_scales_wheel_and_fling_without_breaking_pinch_reconsider() {
    let measure = |scale: f32| {
        let mut h = Surface::new(Mode::Trackpad);
        h.g.set_scroll_scale(scale);
        let p = pair(100.);
        h.frame(0, &p, &[]);
        h.frame(20, &[finger(1, 80., 140.), finger(2, 180., 140.)], &[]);
        let mut total: i32 = h
            .a
            .iter()
            .filter_map(|a| match a {
                Action::Wheel { units, horizontal: false } => Some(*units),
                _ => None,
            })
            .sum();
        h.frame(30, &[], &[]);
        for t in 1..=30 {
            h.tick(30 + t * 16);
            total += h
                .a
                .iter()
                .filter_map(|a| match a {
                    Action::Wheel { units, horizontal: false } => Some(*units),
                    _ => None,
                })
                .sum::<i32>();
        }
        total
    };
    let slow = measure(0.4);
    let normal = measure(1.0);
    let fast = measure(2.0);
    assert!(slow > 0 && slow < normal && normal < fast);
    assert!((slow as f32 / normal as f32 - 0.4).abs() < 0.15);
    assert!((fast as f32 / normal as f32 - 2.0).abs() < 0.15);

    // Pinch reconsideration stays invariant at extreme scales.
    for scale in [0.4, 2.0] {
        for (dx, expect_pinch) in [(8., true), (60., false)] {
            let mut h = Surface::new(Mode::Trackpad);
            h.g.set_scroll_scale(scale);
            let p = pair(100.);
            h.frame(0, &p, &[]);
            h.frame(100, &[finger(1, 80. + dx, 100.), finger(2, 180. + dx, 100.)], &[]);
            h.frame(130, &[finger(2, 196., 100.), finger(1, 76., 100.)], &[]);
            h.frame(146, &[finger(1, 60., 100.), finger(2, 210., 100.)], &[]);
            assert_eq!(h.v.zoom > 1., expect_pinch, "scale={scale} dx={dx}");
        }
    }
}
#[test]
fn zoomed_trackpad_pans_the_viewport_to_keep_the_accelerated_cursor_visible() {
    let mut h = Surface::new(Mode::Trackpad);
    h.v.zoom = 2.;
    h.v.cursor = pt(0.72, 0.5);
    h.frame(0, &[finger(1, 100., 100.)], &[]);
    h.frame(16, &[finger(1, 120., 100.)], &[]);
    assert!(matches!(
        h.a[..],
        [Action::Viewport { .. }, Action::Cursor(_)]
    ));
    assert!(h.v.pan.x < 0.);
    assert_eq!(h.v.pan.y, 0.);
    assert!((h.v.norm(pt(372., 150.)).x - h.v.cursor.x).abs() < 1e-6);
}

#[test]
fn replaced_or_travelled_contact_cannot_complete_a_two_finger_tap() {
    let [a, b] = pair(100.);
    let replacement = Contact { id: 9, ..a };
    for mode in [Mode::Direct, Mode::Trackpad] {
        for contacts in [[replacement, b], [finger(1, 88., 100.), b]] {
            let mut h = Surface::new(mode);
            h.frame(0, &[a, b], &[]);
            h.frame(10, &contacts, &[]);
            assert!(h.a.is_empty());
            h.frame(
                20,
                &[
                    b,
                    Contact {
                        pos: a.pos,
                        ..contacts[0]
                    },
                ],
                &[],
            );
            assert!(h.a.is_empty());
            h.frame(30, &[], &[]);
            assert!(h.a.is_empty());
        }
    }
}

#[test]
fn uneven_parallel_swipe_scrolls_but_anchored_pinch_requires_consecutive_evidence() {
    for mode in [Mode::Direct, Mode::Trackpad] {
        let mut h = Surface::new(mode);
        let a = finger(7, 100., 100.);
        let b = |span: f32| finger(3, 100., 100. + span);
        h.frame(0, &[a, b(60.)], &[]);
        h.frame(50, &[b(88.), finger(7, 100., 110.)], &[]);
        let wheel = h.a.pop().unwrap();
        assert!(matches!(
            wheel,
            Action::Wheel {
                units: 1..,
                horizontal: false
            }
        ));
        if mode == Mode::Direct {
            assert_eq!(h.a, [Action::Cursor(h.v.norm(pt(100., 130.)))]);
        } else {
            assert!(h.a.is_empty());
        }
        h.cancel();
        h.frame(100, &[a, b(60.)], &[]);
        for (t, span) in [(110, 71.), (120, 68.), (130, 72.)] {
            h.frame(t, &[b(span), a], &[]);
            assert!(h.a.is_empty());
        }
        h.frame(140, &[a, b(73.)], &[]);
        assert!(matches!(h.a[..], [Action::Viewport { .. }]));
        assert!((h.v.zoom - 73. / 72.).abs() < 1e-6);
    }
}

#[test]
fn scroll_recontact_rebases_without_retargeting_only_within_160ms() {
    for gap in [160, 161] {
        let mut h = Surface::new(Mode::Direct);
        let [a, b] = pair(110.);
        h.frame(0, &pair(100.), &[]);
        h.frame(20, &[a, b], &[]);
        assert!(matches!(h.a[..], [Action::Cursor(_), Action::Wheel { .. }]));
        h.frame(30, &[a], &[b]);
        let recontact = |y| [finger(42, 310., y), finger(1, 80., y)];
        h.frame(30 + gap, &recontact(200.), &[]);
        assert!(h.a.is_empty());
        h.frame(50 + gap, &recontact(220.), &[]);
        if gap == 160 {
            assert!(matches!(
                h.a[..],
                [Action::Wheel {
                    units: 1..,
                    horizontal: false
                }]
            ));
        } else {
            assert!(h.a.is_empty());
        }
    }
}

#[test]
fn interrupted_pinch_releases_exactly_once_on_lift_or_cancel() {
    for mode in [Mode::Direct, Mode::Trackpad] {
        for cancel in [false, true] {
            let mut h = Surface::new(mode);
            let [a, b] = pair(100.);
            let wide = finger(2, 210., 100.);
            h.frame(0, &[a, b], &[]);
            h.frame(20, &[a, wide], &[]);
            assert!(matches!(h.a[..], [Action::Viewport { .. }]));
            let chord = [a, wide, finger(3, 200., 140.)];
            h.frame(30, &chord, &[]);
            assert!(h.a.is_empty());
            if cancel {
                h.cancel();
            } else {
                h.frame(40, &[], &chord);
            }
            assert_eq!(h.a, [Action::PinchEnded]);
            h.cancel();
            assert!(h.a.is_empty());
        }
    }
}

#[test]
fn lifting_or_replacing_a_drag_finger_releases_left_without_clicking() {
    for mode in [Mode::Direct, Mode::Trackpad] {
        for replacement in [false, true] {
            let mut h = Surface::new(mode);
            let a = finger(7, 100., 100.);
            h.frame(0, &[a], &[]);
            if mode == Mode::Direct {
                h.tick(300);
            } else {
                h.frame(10, &[], &[a]);
                h.frame(80, &[a], &[]);
                assert_eq!(h.a, [Action::LeftDown(h.v.cursor)]);
            }
            let moved = finger(7, 140., 100.);
            h.frame(320, &[moved], &[]);
            assert!(matches!(h.a.last(), Some(Action::Cursor(_))));
            let other = [Contact { id: 9, ..moved }];
            h.frame(330, if replacement { &other } else { &[] }, &[moved]);
            let deferred = mode == Mode::Trackpad && !replacement;
            if deferred { assert!(h.a.is_empty()); } else { assert_eq!(h.a, [Action::LeftUp]); }
            h.frame(340, &[], &[]);
            assert!(h.a.is_empty());
            h.tick(800);
            if deferred { assert_eq!(h.a, [Action::LeftUp]); } else { assert!(h.a.is_empty()); }
        }
    }
}

#[test]
fn trackpad_pinch_zooms_viewport_and_emits_pinch_ended_on_lift_or_cancel() {
    let [a, b] = pair(100.);
    let wide = finger(2, 210., 100.);
    for cancel in [false, true] {
        let mut h = Surface::new(Mode::Trackpad);
        h.frame(0, &[a, b], &[]);
        h.frame(10, &[wide, a], &[]);
        assert!(matches!(h.a[..], [Action::Viewport { .. }]));
        assert!((h.v.zoom - 1.3).abs() < 1e-6);
        h.frame(20, &[a, b], &[]);
        assert!(matches!(h.a[..], [Action::Viewport { .. }]));
        assert!((h.v.zoom - 1.).abs() < 1e-6);
        if cancel {
            h.cancel();
        } else {
            h.frame(30, &[], &[a, b]);
        }
        assert_eq!(h.a, [Action::PinchEnded]);
        h.cancel();
        assert!(h.a.is_empty());
    }
}

#[test]
fn trackpad_drag_lock_resumes_within_350ms_and_releases_on_timeout_tap_brake_cancel() {
    let a = finger(3, 60., 60.);
    let b = finger(3, 80., 60.);
    for end in ["timeout", "resume", "tap", "brake", "cancel", "multi", "pen", "late"] {
        let mut h = Surface::new(Mode::Trackpad);
        h.frame(0, &[a], &[]);
        h.frame(5, &[], &[a]);
        h.frame(10, &[a], &[]);
        assert_eq!(h.a, [Action::LeftDown(h.v.cursor)]);
        h.frame(15, &[b], &[]);
        h.frame(20, &[], &[b]);
        assert!(h.a.is_empty());
        assert_eq!(h.g.next_deadline(), Some(370));
        h.tick(369);
        assert!(h.a.is_empty());
        match end {
            "timeout" => h.tick(370),
            "brake" => h.g.brake(&mut |a| h.a.push(a)),
            "cancel" => h.cancel(),
            "multi" => h.frame(369, &[a, finger(4, 90., 60.)], &[]),
            "pen" => {
                h.pen(Pen { id: 2, phase: PenPhase::Down, at: ZERO, pressure: 1., tilt_x: 0, tilt_y: 0, flags: 0 });
                assert!(matches!(h.a.pop(), Some(Action::Pen(_))));
            }
            "late" => h.frame(370, &[a], &[]),
            _ => {
                h.frame(369, &[a], &[]);
                assert!(h.a.is_empty());
                if end == "resume" {
                    h.frame(380, &[b], &[]);
                    assert!(matches!(h.a[..], [Action::Cursor(_)]));
                    h.frame(385, &[], &[b]);
                    assert!(h.a.is_empty());
                    assert_eq!(h.g.next_deadline(), Some(735));
                    h.tick(735);
                } else { h.frame(382, &[], &[a]); }
            }
        }
        assert_eq!(h.a, [Action::LeftUp], "{end}");
        h.tick(900);
        if end == "late" {
            assert_eq!(h.a, [Action::Hold(Some(a.pos))], "{end}");
        } else {
            assert!(h.a.is_empty(), "{end}");
        }
        if end == "pen" {
            h.pen(Pen { id: 2, phase: PenPhase::Up, at: ZERO, pressure: 0., tilt_x: 0, tilt_y: 0, flags: 0 });
            assert!(matches!(h.a[..], [Action::Pen(_)]));
            h.frame(910, &[a], &[]);
            h.frame(920, &[b], &[]);
            assert!(matches!(h.a[..], [Action::Cursor(_)]), "next touch after pen must not be ignored");
        }
    }
}

#[test]
fn trackpad_non_repeat_down_flushes_pending_tap_before_cursor_move() {
    let mut h = Surface::new(Mode::Trackpad);
    let a = finger(1, 80., 80.);
    h.frame(0, &[a], &[]);
    h.frame(10, &[], &[a]);
    h.frame(20, &[finger(2, 180., 80.)], &[]);
    h.assert_click(Click::ConfirmedTap, h.v.cursor);
    h.frame(30, &[finger(2, 195., 80.)], &[]);
    assert!(matches!(h.a[..], [Action::Cursor(_)]));
}

#[test]
fn trackpad_3f_and_4f_swipes_emit_shortcuts_while_stationary_taps_toggle_keyboard() {
    use SwipeShortcut::*;
    for (n, dx, dy, action) in [(3,0.,-32.,Some(TaskView)), (3,0.,32.,Some(ShowDesktop)),
            (3,32.,0.,Some(SwitchAppNext)), (3,-32.,0.,Some(SwitchAppPrev)),
            (4,-32.,0.,Some(DesktopNext)), (4,32.,0.,Some(DesktopPrev)), (4,0.,32.,None)] {
        let origin: Vec<_> = (0..n).map(|id| finger(id, 60.+20.*id as f32, 100.)).collect();
        let shifted = |x,y| origin.iter().rev().map(|q| Contact { pos: q.pos + pt(x,y), ..*q }).collect::<Vec<_>>();
        let mut h = Surface::new(Mode::Trackpad);
        h.frame(0, &origin, &[]);
        h.frame(20, &shifted(dx*0.5,dy*0.5), &[]);
        assert!(h.a.is_empty());
        h.frame(40, &shifted(dx,dy), &[]);
        assert_eq!(h.a, action.map(Action::Shortcut).into_iter().collect::<Vec<_>>());
        h.frame(50, &shifted(dx*2.,dy*2.), &[]);
        assert!(h.a.is_empty());
        h.frame(60, &[], &origin);
        assert!(h.a.is_empty());
        h.frame(80, &origin, &[]);
        h.frame(100, &[], &origin);
        assert_eq!(h.a, [Action::ToggleKeyboard]);
    }
    for (dx, dy, last_dx) in [(40., 36., 40.), (80., 0., 1.)] {
        let origin = [finger(0,60.,100.), finger(1,90.,100.), finger(2,120.,100.)];
        let moved = origin.map(|q| Contact { pos:q.pos + pt(if q.id == 2 { last_dx } else { dx },dy), ..q });
        let mut h = Surface::new(Mode::Trackpad);
        h.frame(0, &origin, &[]);
        h.frame(20, &moved, &[]);
        assert!(h.a.is_empty());
        h.frame(30, &[], &moved);
        assert!(h.a.is_empty());
    }
}

#[test]
fn trackpad_dual_axis_scroll_and_2d_fling_emit_at_carry_3() {
    let mut scroll = physics::Scroll::new(true);
    let mut out = Vec::new();
    scroll.feed(pt(1.,1.), pt(50.,50.), 20, 1., &mut |a| out.push(a));
    assert!(out.is_empty());
    scroll.feed(pt(1.,1.), pt(50.,50.), 40, 1., &mut |a| out.push(a));
    assert_eq!(out, [Action::Wheel { units: 3, horizontal: false }, Action::Wheel { units: -3, horizontal: true }]);
    out.clear();
    let mut fling = scroll.fling(40, 1.).unwrap();
    for _ in 0..4 { fling.step(16, view(), &mut |a| out.push(a)); }
    assert!(matches!(&out[..], [Action::Wheel { units: 3, horizontal: false },
                                  Action::Wheel { units: -3, horizontal: true }]));
    assert!(scroll.fling(160, 1.).is_none());
    // Fast diagonal flings cap the vector, not each axis; idle fade preserves direction.
    scroll.feed(pt(1.,1.), pt(3000.,4000.), 200, 1., &mut |_| {});
    for (idle, speed) in [(0,1500.), (90,600.)] {
        let Some(physics::Fling::Wheel2D { vel, .. }) = scroll.fling(200 + idle, 1.) else { panic!("missing fling") };
        assert!((vel - pt(-0.6 * speed, 0.8 * speed)).len() < 0.001);
    }
    let mut h = Surface::new(Mode::Trackpad);
    let p = pair(100.);
    let q = p.map(|c| Contact { pos: c.pos + pt(25.,20.), ..c });
    h.frame(0, &p, &[]);
    h.frame(16, &q, &[]);
    let both = |a: &[Action]| matches!(a, [Action::Wheel { units: 1.., horizontal: false },
                                           Action::Wheel { units: ..=-1, horizontal: true }]);
    assert!(both(&h.a));
    h.frame(24, &[], &q);
    h.tick(40);
    assert!(both(&h.a));
}

#[test]
fn zoomed_pan_allows_overscroll_for_keyboard_and_ignores_blank_area_taps() {
    let mut h = Surface::new(Mode::Direct);
    h.v.size = pt(390., 844.);
    h.v.video = pt(390., 219.375);

    // At 1.0x zoom, panning stays locked at origin.
    let mut out = Vec::new();
    assert!(h.v.pan_by(pt(0., -200.), &mut |a| out.push(a)).is_none());
    assert_eq!(h.v.pan, pt(0., 0.));

    // At 3.0x (portrait letterbox-fill scale), vertical overscroll keeps 25% (211dp) visible
    // so the video bottom can clear a 40% soft keyboard with generous headroom.
    h.v.zoom = 3.;
    let next = h.v.pan_by(pt(0., -2000.), &mut |_| {}).unwrap();
    let video_bottom = h.v.size.y * 0.5 + next.pan.y + h.v.video.y * h.v.zoom * 0.5;
    assert!((video_bottom - 211.).abs() < 0.05, "video bottom should stop at 25% height: {video_bottom}");
    h.v = next;

    // Tapping in the blank overscroll area below the video emits no remote click.
    let blank = finger(1, 195., 600.);
    h.frame(0, &[blank], &[]);
    h.frame(20, &[], &[blank]);
    assert!(h.a.is_empty(), "blank-area tap must not click remote desktop: {:?}", h.a);

    // Dragging from the blank overscroll area still pans the video back into view.
    let drag_start = finger(2, 195., 600.);
    let drag_end = finger(2, 195., 700.);
    h.frame(40, &[drag_start], &[]);
    h.frame(60, &[drag_end], &[]);
    assert!(h.v.pan.y > next.pan.y, "dragging from blank area must pan video back");
    h.frame(80, &[], &[drag_end]);

    // Pinching smoothly back to 1.0x returns pan to origin.
    let mut actions = Vec::new();
    h.v.pinch((pt(195., 422.), 300.), (pt(195., 422.), 100.), 0., &mut |a| actions.push(a));
    assert_eq!(
        actions,
        [Action::Viewport {
            pan: pt(0., 0.),
            zoom: 1.,
        }]
    );
}
