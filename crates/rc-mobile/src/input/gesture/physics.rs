use super::{Action, Emit};
use std::{
    collections::VecDeque,
    ops::{Add, Mul, Sub},
};

/// Two-finger scroll baseline curve (at 100% / 1.0x) in WHEEL_DELTA units (120 = 1 notch).
const SCROLL_GAIN_MIN: f32 = 1.6;
const SCROLL_GAIN_SPAN: f32 = 2.6;
const SCROLL_FLING_MAX: f32 = 1500.;
const SCROLL_FLING_MIN: f32 = 85.;
const SCROLL_FLING_STOP: f32 = 22.;
/// Minimum fraction of each viewport axis that remains occupied by the video when overscrolling.
const OVERSCROLL_KEEP_RATIO: f32 = 0.25;
/// Zoom span above 1.0 over which overscroll ramps linearly from 0 to full, avoiding snaps at 1.0x.
const OVERSCROLL_RAMP_ZOOM: f32 = 0.15;

#[derive(Clone, Copy, Debug, Default, PartialEq, serde::Deserialize, serde::Serialize)]
#[serde(deny_unknown_fields)]
pub struct Point {
    pub x: f32,
    pub y: f32,
}
impl Point {
    pub const fn new(x: f32, y: f32) -> Self {
        Self { x, y }
    }
    pub(super) fn len(self) -> f32 {
        self.x.hypot(self.y)
    }
    pub(super) fn dot(self, b: Self) -> f32 {
        self.x * b.x + self.y * b.y
    }
    fn unit(self) -> Self {
        Self::new(self.x.clamp(0., 1.), self.y.clamp(0., 1.))
    }
}
impl Add for Point {
    type Output = Self;
    fn add(self, b: Self) -> Self {
        Self::new(self.x + b.x, self.y + b.y)
    }
}
impl Sub for Point {
    type Output = Self;
    fn sub(self, b: Self) -> Self {
        Self::new(self.x - b.x, self.y - b.y)
    }
}
impl Mul<f32> for Point {
    type Output = Self;
    fn mul(self, k: f32) -> Self {
        Self::new(self.x * k, self.y * k)
    }
}

/// Current presentation, in dp. `video` is the aspect-fitted image size before zoom.
/// Supply measured positive dimensions, zoom in [1,6], and the actual normalized cursor.
#[derive(Clone, Copy, Debug, serde::Deserialize)]
#[serde(deny_unknown_fields)]
pub struct View {
    pub size: Point,
    pub video: Point,
    pub pan: Point,
    pub zoom: f32,
    pub ime_lift_y: f32,
    pub cursor: Point,
    pub precision_hover: bool,
}
impl View {
    fn raw_norm(self, pos: Point) -> Point {
        let d = pos - self.size * 0.5 - self.pan - Point::new(0., self.ime_lift_y);
        Point::new(
            0.5 + d.x / (self.video.x * self.zoom),
            0.5 + d.y / (self.video.y * self.zoom),
        )
    }
    pub(super) fn contains(self, p: Point) -> bool {
        let n = self.raw_norm(p);
        n == n.unit()
    }
    pub(super) fn norm(self, p: Point) -> Point {
        self.raw_norm(p).unit()
    }
    pub(super) fn track(self, d: Point, cursor_scale: f32) -> Point {
        let step = 1.15 * cursor_scale;
        (self.cursor + Point::new(d.x / self.video.x, d.y / self.video.y) * (step / self.zoom))
            .unit()
    }
    pub(super) fn move_trackpad(self, d: Point, cursor_scale: f32, emit: &mut Emit<'_>) {
        let at = self.track(d, cursor_scale);
        if self.zoom > 1.02 {
            let pos = self.size * 0.5
                + self.pan
                + Point::new(0., self.ime_lift_y)
                + Point::new((at.x - 0.5) * self.video.x, (at.y - 0.5) * self.video.y) * self.zoom;
            let margin = |p: f32, s: f32| {
                if p < 28. {
                    28. - p
                } else if p > s - 28. {
                    s - 28. - p
                } else {
                    0.
                }
            };
            self.pan_by(
                Point::new(margin(pos.x, self.size.x), margin(pos.y, self.size.y)),
                emit,
            );
        }
        emit(Action::Cursor(at));
    }
    fn clamp(self, p: Point, zoom: f32) -> Point {
        let axis = |v: f32, image: f32, view: f32| {
            let scaled = image * zoom;
            let base = ((scaled - view) * 0.5).max(0.);
            let keep = (view * OVERSCROLL_KEEP_RATIO).min(scaled);
            let full = ((scaled + view) * 0.5 - keep).max(0.);
            let t = ((zoom - 1.) / OVERSCROLL_RAMP_ZOOM).clamp(0., 1.);
            let lim = base.max(full * t);
            v.clamp(-lim, lim)
        };
        Point::new(
            axis(p.x, self.video.x, self.size.x),
            axis(p.y, self.video.y, self.size.y),
        )
    }
    pub(super) fn pan_by(self, d: Point, emit: &mut Emit<'_>) -> Option<View> {
        let pan = self.clamp(self.pan + d, self.zoom);
        if pan == self.pan {
            return None;
        }
        emit(Action::Viewport {
            pan,
            zoom: self.zoom,
        });
        Some(Self { pan, ..self })
    }
    pub(crate) fn pinch(
        self,
        old: (Point, f32),
        new: (Point, f32),
        old_lift: f32,
        emit: &mut Emit<'_>,
    ) {
        let z = if old.1.min(new.1) < 24. {
            self.zoom
        } else {
            (self.zoom * new.1 / old.1).clamp(1., 6.)
        };
        let origin = self.size * 0.5 + Point::new(0., self.ime_lift_y);
        let old_origin = self.size * 0.5 + Point::new(0., old_lift);
        let pan = self.clamp(
            new.0 - origin - (old.0 - old_origin - self.pan) * (z / self.zoom),
            z,
        );
        if pan != self.pan || z != self.zoom {
            emit(Action::Viewport { pan, zoom: z });
        }
    }
    pub(super) fn edge(self, pos: Point, ms: u64, emit: &mut Emit<'_>) {
        if self.zoom <= 1.02 {
            return;
        }
        let axis = |v: f32, s: f32| {
            if v < 48. {
                1. - v.max(0.) / 48.
            } else if v > s - 48. {
                -(1. - (s - v).max(0.) / 48.)
            } else {
                0.
            }
        };
        let delta = Point::new(axis(pos.x, self.size.x), axis(pos.y, self.size.y))
            * (14. * ms.min(50) as f32 / 16.);
        let flush = |cur: f32, next: f32, image: f32, view: f32| {
            let lim = ((image * self.zoom - view) * 0.5).max(0.);
            next.clamp((-lim).min(cur), lim.max(cur))
        };
        let pan = Point::new(
            flush(self.pan.x, self.pan.x + delta.x, self.video.x, self.size.x),
            flush(self.pan.y, self.pan.y + delta.y, self.video.y, self.size.y),
        );
        if pan != self.pan {
            emit(Action::Viewport {
                pan,
                zoom: self.zoom,
            });
            let next = Self { pan, ..self };
            emit(Action::Cursor(next.norm(pos)));
        }
    }
}

#[derive(Debug, Default)]
pub(super) struct Motion(VecDeque<(u64, Point)>);
impl Motion {
    pub fn reset(&mut self, ms: u64, pos: Point) {
        self.0.clear();
        self.0.push_back((ms, pos));
    }
    pub fn sample(&mut self, ms: u64, pos: Point) -> Point {
        let q = &mut self.0;
        if q.back().is_some_and(|s| s.0 == ms) {
            q.pop_back();
        }
        q.push_back((ms, pos));
        let cutoff = ms.saturating_sub(60);
        while q.len() > 1 && q[1].0 <= cutoff {
            q.pop_front();
        }
        let (t, p) = q[0];
        if t == ms {
            return Point::default();
        }
        let anchor = if t < cutoff && q.len() > 2 {
            p + (q[1].1 - p) * ((cutoff - t) as f32 / (q[1].0 - t) as f32)
        } else {
            p
        };
        (pos - anchor) * (1000. / (ms - t).min(60) as f32)
    }
}

#[derive(Clone, Copy, Debug, Default)]
pub(super) struct Wheel {
    pub horizontal: bool,
    carry: f32,
}
impl Wheel {
    fn send(&mut self, delta: f32, threshold: f32, emit: &mut Emit<'_>) {
        self.carry += delta;
        if self.carry.abs() < threshold {
            return;
        }
        let units = self.carry as i32;
        self.carry -= units as f32;
        emit(Action::Wheel {
            horizontal: self.horizontal,
            units,
        });
    }
}
#[derive(Debug)]
enum Axes {
    Locked { wheel: Wheel, cross: f32, speed: f32 },
    Both { wheels: [Wheel; 2], velocity: Point },
}
#[derive(Debug)]
pub(super) struct Scroll {
    axes: Axes,
    last: Option<u64>,
    pub volume: f32,
}

fn scroll_gain(speed: f32) -> f32 {
    let t = ((speed - 120.) / 1080.).clamp(0., 1.);
    SCROLL_GAIN_MIN + SCROLL_GAIN_SPAN * t * t * (3. - 2. * t)
}

fn send_both(wheels: &mut [Wheel; 2], delta: Point, emit: &mut Emit<'_>) {
    wheels[0].send(delta.y, 3., emit);
    wheels[1].send(delta.x, 3., emit);
}

impl Scroll {
    pub fn new(dual_axis: bool) -> Self {
        let axes = if dual_axis {
            Axes::Both {
                wheels: [Wheel::default(), Wheel { horizontal: true, carry: 0. }],
                velocity: Point::default(),
            }
        } else {
            Axes::Locked { wheel: Wheel::default(), cross: 0., speed: 0. }
        };
        Self { axes, last: None, volume: 0. }
    }
    pub fn lock(&mut self, d: Point) {
        if let Axes::Locked { wheel, .. } = &mut self.axes {
            wheel.horizontal = d.x.abs() > 1.2 * d.y.abs();
        }
    }
    pub fn rebase(&mut self) {
        match &mut self.axes {
            Axes::Locked { wheel, cross, speed } => {
                wheel.carry = 0.;
                *cross = 0.;
                *speed = 0.;
            }
            Axes::Both { wheels, velocity } => {
                for w in wheels { w.carry = 0.; }
                *velocity = Point::default();
            }
        }
        self.last = None;
    }
    pub fn feed(&mut self, d: Point, velocity: Point, ms: u64, scale: f32, emit: &mut Emit<'_>) {
        match &mut self.axes {
            Axes::Both { wheels, velocity: vel } => {
                let gain = scroll_gain(velocity.len());
                let base = Point::new(-d.x, d.y) * gain;
                self.volume += base.len();
                *vel = Point::new(-velocity.x, velocity.y) * gain;
                send_both(wheels, base * scale, emit);
            }
            Axes::Locked { wheel, cross, speed } => {
                let (along, across) = if wheel.horizontal { (d.x, d.y) } else { (d.y, d.x) };
                if across.abs() > 2. * along.abs() {
                    *cross = if across * *cross < 0. { across } else { *cross + across };
                    if cross.abs() >= 28. {
                        wheel.horizontal = !wheel.horizontal;
                        wheel.carry = 0.;
                        *cross = 0.;
                    }
                } else if along != 0. {
                    *cross = 0.;
                }
                let (delta, rate) = if wheel.horizontal { (-d.x, -velocity.x) } else { (d.y, velocity.y) };
                if delta == 0. { return; }
                let gain = scroll_gain(rate.abs());
                let base = delta * gain;
                self.volume += base.abs();
                *speed = rate * gain;
                wheel.send(base * scale, 12., emit);
            }
        }
        self.last = Some(ms);
    }
    pub fn fling(&self, ms: u64, scale: f32) -> Option<Fling> {
        let idle = ms - self.last?;
        let fade = ((120. - idle as f32) / 75.).clamp(0., 1.);
        match self.axes {
            Axes::Locked { wheel, speed, .. } => {
                let speed = speed.clamp(-SCROLL_FLING_MAX, SCROLL_FLING_MAX) * fade;
                (speed.abs() >= SCROLL_FLING_MIN).then_some(Fling::Wheel(wheel, speed, scale))
            }
            Axes::Both { wheels, velocity } => {
                let speed = velocity.len();
                if speed.min(SCROLL_FLING_MAX) * fade < SCROLL_FLING_MIN { return None; }
                let vel = velocity * (speed.min(SCROLL_FLING_MAX) / speed * fade);
                Some(Fling::Wheel2D { wheels, vel, scale })
            }
        }
    }
}
#[derive(Debug)]
pub(super) enum Fling {
    Wheel(Wheel, f32, f32),
    Wheel2D { wheels: [Wheel; 2], vel: Point, scale: f32 },
    Pan(Point),
}
impl Fling {
    pub fn step(&mut self, ms: u64, view: View, emit: &mut Emit<'_>) -> bool {
        if ms == 0 {
            return true;
        }
        let decay = (-8. * ms.min(50) as f32 / 1000.).exp();
        let distance = (1. - decay) / 8.;
        match self {
            Self::Wheel(w, v, scale) => {
                w.send(*v * distance * *scale, 12., emit);
                *v *= decay;
                v.abs() >= SCROLL_FLING_STOP
            }
            Self::Wheel2D { wheels, vel, scale } => {
                send_both(wheels, *vel * (distance * *scale), emit);
                *vel = *vel * decay;
                vel.len() >= SCROLL_FLING_STOP
            }
            Self::Pan(v) => {
                let moved = view.pan_by(*v * distance, emit).is_some();
                *v = *v * decay;
                moved && v.len() >= 20.
            }
        }
    }
}
