use super::{Action, Emit};
use std::{
    collections::VecDeque,
    ops::{Add, Mul, Sub},
};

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
    pub(super) fn track(self, d: Point, ms: u64) -> Point {
        let speed = d.len() / (ms.max(1) as f32);
        let gain = if speed < 0.16 {
            0.45 + speed * (0.35 / 0.16)
        } else if speed < 0.55 {
            0.80 + (speed - 0.16) * (0.65 / 0.39)
        } else {
            (1.45 + (speed - 0.55) * 1.15).min(2.45)
        };
        let step = 1.15
            * gain
            * if self.precision_hover && speed < 0.28 {
                0.78
            } else {
                1.
            };
        (self.cursor + Point::new(d.x / self.video.x, d.y / self.video.y) * (step / self.zoom))
            .unit()
    }
    pub(super) fn move_trackpad(self, d: Point, ms: u64, emit: &mut Emit<'_>) {
        let at = self.track(d, ms);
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
            let lim = ((zoom - 1.) * image).min((image * zoom - view).abs()) * 0.5;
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
        if let Some(next) = self.pan_by(delta, emit) {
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
    fn send(&mut self, delta: f32, emit: &mut Emit<'_>) -> u32 {
        self.carry += delta;
        if self.carry.abs() < 12. {
            return 0;
        }
        let units = self.carry as i32;
        self.carry -= units as f32;
        emit(Action::Wheel {
            horizontal: self.horizontal,
            units,
        });
        units.unsigned_abs()
    }
}
#[derive(Debug, Default)]
pub(super) struct Scroll {
    wheel: Wheel,
    cross: f32,
    speed: f32,
    last: Option<u64>,
    pub emitted: u32,
}
impl Scroll {
    pub fn lock(&mut self, d: Point) {
        self.wheel.horizontal = d.x.abs() > 1.2 * d.y.abs();
    }
    pub fn rebase(&mut self) {
        let horizontal = self.wheel.horizontal;
        let emitted = self.emitted;
        *self = Self::default();
        self.wheel.horizontal = horizontal;
        self.emitted = emitted;
    }
    pub fn feed(&mut self, d: Point, velocity: Point, ms: u64, emit: &mut Emit<'_>) {
        let (along, cross) = if self.wheel.horizontal {
            (d.x, d.y)
        } else {
            (d.y, d.x)
        };
        if cross.abs() > 2. * along.abs() {
            self.cross = if cross * self.cross < 0. {
                cross
            } else {
                self.cross + cross
            };
            if self.cross.abs() >= 28. {
                self.wheel.horizontal = !self.wheel.horizontal;
                self.rebase();
            }
        } else if along != 0. {
            self.cross = 0.;
        }
        let (delta, rate) = if self.wheel.horizontal {
            (-d.x, -velocity.x)
        } else {
            (d.y, velocity.y)
        };
        if delta == 0. {
            return;
        }
        let t = ((rate.abs() - 120.) / 1080.).clamp(0., 1.);
        let gain = 3. + 6. * t * t * (3. - 2. * t);
        self.speed = rate * gain;
        self.last = Some(ms);
        self.emitted = self
            .emitted
            .saturating_add(self.wheel.send(delta * gain, emit));
    }
    pub fn fling(&self, ms: u64) -> Option<Fling> {
        let idle = ms - self.last?;
        let speed = self.speed.clamp(-2600., 2600.) * ((120. - idle as f32) / 75.).clamp(0., 1.);
        (speed.abs() >= 160.).then_some(Fling::Wheel(self.wheel, speed))
    }
}
#[derive(Debug)]
pub(super) enum Fling {
    Wheel(Wheel, f32),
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
            Self::Wheel(w, v) => {
                w.send(*v * distance, emit);
                *v *= decay;
                v.abs() >= 40.
            }
            Self::Pan(v) => {
                let moved = view.pan_by(*v * distance, emit).is_some();
                *v = *v * decay;
                moved && v.len() >= 20.
            }
        }
    }
}
