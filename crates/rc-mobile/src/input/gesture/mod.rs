//! Deterministic native-touch interpreter. Feed one hardware frame at a time (including the final
//! positions of lifted fingers), then call `tick` on the native clock for holds, flings and edge pan.
//! Touch/viewport coordinates are dp; cursor/button and pen targets are normalized. The caller
//! applies actions in order and supplies the resulting presentation on the next call.
#![forbid(unsafe_code)]
mod multi;
mod physics;
#[cfg(test)]
mod tests;
use multi::Multi;
use physics::{Fling, Motion};
pub use physics::{Point, View};

#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Mode {
    Direct,
    Trackpad,
}
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Contact {
    pub id: i64,
    pub pos: Point,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PenPhase {
    Down,
    Move,
    Up,
    Cancel,
}
/// Input is already normalized by the native pen adapter; retain pressure, tilt and eraser flags.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Pen {
    pub id: i64,
    pub phase: PenPhase,
    pub at: Point,
    pub pressure: f32,
    pub tilt_x: i16,
    pub tilt_y: i16,
    pub flags: u8,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Click {
    ConfirmedTap,
    Left,
    Right,
    LongPressRight,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SwipeShortcut { TaskView, ShowDesktop, SwitchAppNext, SwitchAppPrev, DesktopNext, DesktopPrev }

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Action {
    /// A whole click at a normalized target. Only ConfirmedTap qualifies as an IME tap-up.
    Click {
        kind: Click,
        at: Point,
    },
    Cursor(Point),
    LeftDown(Point),
    LeftUp,
    /// Some = armed at this screen location (dp), None = clear the hold indicator.
    Hold(Option<Point>),
    Wheel {
        units: i32,
        horizontal: bool,
    },
    Viewport {
        pan: Point,
        zoom: f32,
    },
    Shortcut(SwipeShortcut),
    PinchEnded,
    ToggleKeyboard,
    Pen(Pen),
}
type Emit<'a> = dyn FnMut(Action) + 'a;

#[derive(Debug, Clone, Copy, PartialEq)]
enum Stage {
    Pending,
    Held,
    Moving,
    DoubleDown,
    ResumeDown,
    Drag,
}
#[derive(Debug)]
struct Single {
    first: Contact,
    ms: u64,
    prev: Point,
    prev_ms: u64,
    target: Point,
    remote: bool,
    brake: bool,
    repeated: bool,
    travel: f32,
    stage: Stage,
    velocity: Point,
    last_motion: u64,
}
impl Single {
    fn unwind(&self, emit: &mut Emit<'_>) {
        match self.stage {
            Stage::Held => emit(Action::Hold(None)),
            Stage::DoubleDown | Stage::ResumeDown | Stage::Drag => emit(Action::LeftUp),
            _ => {}
        }
    }
}
#[derive(Debug, Default)]
enum Active {
    #[default]
    Idle,
    Single(Single),
    Multi(Multi),
    DragLock { until: u64 },
    Ignore,
}
#[derive(Debug, Clone, Copy)]
struct Tap {
    ms: u64,
    screen: Point,
    target: Point,
}

const DRAG_LOCK_MS: u64 = 350;
const TRACKPAD_TAP_WINDOW_MS: u64 = 190;
const TRACKPAD_TAP_MAX_MS: u64 = 220;
const TRACKPAD_HOLD_MS: u64 = 500;
const TRACKPAD_QUICK_TAP_MS: u64 = 120;
const TRACKPAD_MICRO_SLOP_DP: f32 = 3.5;
const TRACKPAD_REPEAT_RADIUS_DP: f32 = 36.;
const TRACKPAD_DRAG_START_DP: f32 = 4.;
const TRACKPAD_RESUME_START_DP: f32 = 2.;

/// One interpreter per input surface. Cancel it before switching mode or detaching that surface.
#[derive(Debug)]
pub struct Gesture {
    mode: Mode,
    slop: f32,
    pinch_slop: f32,
    scroll_scale: f32,
    cursor_scale: f32,
    active: Active,
    tap: Option<Tap>,
    motion: Motion,
    fling: Option<Fling>,
    clock: u64,
    pen: Option<Pen>,
}
impl Gesture {
    /// `slop` and `pinch_slop` are the native motion thresholds in dp (8 and 0 if using defaults).
    pub fn new(mode: Mode, slop: f32, pinch_slop: f32) -> Self {
        Self {
            mode,
            slop,
            pinch_slop,
            scroll_scale: 1.,
            cursor_scale: 1.,
            active: Active::Idle,
            tap: None,
            motion: Motion::default(),
            fling: None,
            clock: 0,
            pen: None,
        }
    }
    pub fn set_scroll_scale(&mut self, scale: f32) {
        self.scroll_scale = scale;
    }
    pub fn set_trackpad_sensitivity(&mut self, scale: f32) {
        self.cursor_scale = scale;
    }
    fn hold_delay(&self) -> u64 {
        if self.mode == Mode::Direct { 300 } else { TRACKPAD_HOLD_MS }
    }
    fn move_slop(&self, repeated: bool, held_ms: u64) -> f32 {
        if self.mode == Mode::Direct {
            if repeated { self.slop * 1.75 } else { self.slop }
        } else if held_ms < TRACKPAD_QUICK_TAP_MS {
            self.slop
        } else {
            self.slop.min(TRACKPAD_MICRO_SLOP_DP)
        }
    }
    pub fn next_deadline(&self) -> Option<u64> {
        match &self.active {
            Active::Single(s) if s.stage == Stage::Pending && s.remote && !s.brake =>
                Some(s.ms.saturating_add(self.hold_delay())),
            Active::DragLock { until } => Some(*until),
            _ if self.mode == Mode::Trackpad => self.tap.map(|t| t.ms.saturating_add(TRACKPAD_TAP_WINDOW_MS)),
            _ => None,
        }
    }

    /// Presentation anchor and absolute arm time, owned by the same pending gesture as tick().
    pub fn pending_hold(&self) -> Option<(Point, u64)> {
        match &self.active {
            Active::Single(s) if s.stage == Stage::Pending && s.remote && !s.brake =>
                Some((s.first.pos, self.next_deadline()?)),
            _ => None,
        }
    }

    /// Current contact in surface dp, not the normalized cursor or a trackpad drag.
    pub fn direct_drag(&self) -> Option<Point> {
        match &self.active {
            Active::Single(s) if self.mode == Mode::Direct && s.stage == Stage::Drag => Some(s.prev),
            _ => None,
        }
    }

    pub fn brake(&mut self, emit: &mut dyn FnMut(Action)) {
        self.fling = None;
        self.tap = None;
        if matches!(self.active, Active::DragLock { .. }) {
            self.active = Active::Idle;
            emit(Action::LeftUp);
        }
    }

    /// Rebase active pinch's cached lift when the host absorbs `ime_lift_y` into `pan.y` mid-gesture.
    pub fn adjust_pinch_lift(&mut self, delta: f32) {
        if let Active::Multi(m) = &mut self.active {
            m.adjust_lift(delta);
        }
    }

    pub fn wants_vsync(&self) -> bool {
        self.fling.is_some() || self.direct_drag().is_some()
    }

    fn flush(&mut self, emit: &mut Emit<'_>) {
        if let Some(t) = self.tap.take()
            && self.mode == Mode::Trackpad
        {
            emit(Action::Click {
                kind: Click::ConfirmedTap,
                at: t.target,
            });
        }
    }
    fn begin(
        &mut self,
        first: Contact,
        ms: u64,
        v: View,
        solo: bool,
        emit: &mut Emit<'_>,
    ) -> Single {
        let brake = self.fling.take().is_some();
        let remote = self.mode == Mode::Trackpad || v.contains(first.pos);
        if brake || !remote {
            self.tap = None;
        }
        let (window, radius) = if self.mode == Mode::Trackpad {
            (TRACKPAD_TAP_WINDOW_MS, TRACKPAD_REPEAT_RADIUS_DP)
        } else {
            (400, 44.)
        };
        let repeat = self
            .tap
            .filter(|t| solo && ms - t.ms <= window && (first.pos - t.screen).len() <= radius);
        let target = if self.mode == Mode::Direct {
            repeat.map_or(first.pos, |t| t.screen)
        } else {
            first.pos
        };
        let stage = if repeat.is_some() && self.mode == Mode::Trackpad {
            self.tap = None;
            emit(Action::LeftDown(v.cursor));
            Stage::DoubleDown
        } else {
            self.flush(emit);
            Stage::Pending
        };
        self.motion.reset(ms, first.pos);
        self.clock = ms;
        Single {
            first,
            ms,
            prev: first.pos,
            prev_ms: ms,
            target,
            remote,
            brake,
            repeated: repeat.is_some(),
            travel: 0.,
            stage,
            velocity: Point::default(),
            last_motion: ms,
        }
    }
    fn hold(&self, s: &mut Single, ms: u64, emit: &mut Emit<'_>) {
        if s.stage == Stage::Pending && s.remote && !s.brake && ms - s.ms >= self.hold_delay() {
            s.stage = Stage::Held;
            emit(Action::Hold(Some(s.first.pos)));
        }
    }
    fn one(&mut self, s: &mut Single, p: Point, ms: u64, v: View, emit: &mut Emit<'_>) {
        let d = p - s.first.pos;
        let travel = d.len();
        s.travel = s.travel.max(travel);
        let delta = p - s.prev;
        let direct = self.mode == Mode::Direct;
        let slop = self.move_slop(s.repeated, ms.saturating_sub(s.ms));
        if direct && matches!(s.stage, Stage::Pending | Stage::Moving) && delta != Point::default()
        {
            s.velocity = self.motion.sample(ms, p);
            s.last_motion = ms;
        }
        match s.stage {
            Stage::Held if direct && travel >= 10. => {
                s.stage = Stage::Drag;
                emit(Action::Hold(None));
                emit(Action::LeftDown(v.norm(s.first.pos)));
                emit(Action::Cursor(v.norm(p)));
                self.clock = ms;
            }
            Stage::Held if !direct && travel > self.slop.min(TRACKPAD_MICRO_SLOP_DP) => {
                s.stage = Stage::Drag;
                emit(Action::Hold(None));
                emit(Action::LeftDown(v.cursor));
                if d != Point::default() {
                    v.move_trackpad(d, self.cursor_scale, emit);
                }
            }
            Stage::Pending if travel > slop => {
                s.stage = Stage::Moving;
                if direct {
                    v.pan_by(d, emit);
                } else if delta != Point::default() {
                    v.move_trackpad(delta, self.cursor_scale, emit);
                }
            }
            Stage::DoubleDown if travel > TRACKPAD_DRAG_START_DP => {
                s.stage = Stage::Drag;
                if d != Point::default() {
                    v.move_trackpad(d, self.cursor_scale, emit);
                }
            }
            Stage::ResumeDown if travel > TRACKPAD_RESUME_START_DP => {
                s.stage = Stage::Drag;
                if d != Point::default() {
                    v.move_trackpad(d, self.cursor_scale, emit);
                }
            }
            Stage::Moving | Stage::Drag if delta != Point::default() => {
                if !direct {
                    v.move_trackpad(delta, self.cursor_scale, emit);
                } else if s.stage == Stage::Drag {
                    emit(Action::Cursor(v.norm(p)));
                } else {
                    v.pan_by(delta, emit);
                }
            }
            _ => {}
        }
        s.prev = p;
        s.prev_ms = ms;
    }
    fn finish(&mut self, s: Single, ms: u64, v: View, emit: &mut Emit<'_>) -> Active {
        let direct = self.mode == Mode::Direct;
        let tap_slop = if direct && s.repeated {
            self.slop * 1.75
        } else {
            self.slop
        };
        match s.stage {
            Stage::Pending
                if s.remote
                    && !s.brake
                    && s.travel <= tap_slop
                    && (direct || ms.saturating_sub(s.ms) <= TRACKPAD_TAP_MAX_MS) =>
            {
                let target = if direct { v.norm(s.target) } else { v.cursor };
                self.tap = Some(Tap {
                    ms,
                    screen: if direct { s.target } else { s.first.pos },
                    target,
                });
                if direct {
                    emit(Action::Click {
                        kind: Click::ConfirmedTap,
                        at: target,
                    });
                }
            }
            Stage::Held => {
                emit(Action::Hold(None));
                if (direct && s.travel < 10.) || (!direct && s.travel <= self.slop) {
                    emit(Action::Click {
                        kind: Click::LongPressRight,
                        at: if direct { v.norm(s.first.pos) } else { v.cursor },
                    });
                }
            }
            Stage::DoubleDown => {
                emit(Action::LeftUp);
                if ms - s.ms <= 260 && s.travel <= TRACKPAD_DRAG_START_DP {
                    emit(Action::Click {
                        kind: Click::Left,
                        at: v.cursor,
                    });
                }
            }
            Stage::Drag if !direct => return Active::DragLock { until: ms.saturating_add(DRAG_LOCK_MS) },
            Stage::Drag | Stage::ResumeDown => emit(Action::LeftUp),
            Stage::Moving
                if direct
                    && v.zoom > 1.02
                    && ms - s.last_motion <= 60
                    && s.velocity.len() >= 100. =>
            {
                self.fling = Some(Fling::Pan(s.velocity));
            }
            _ => {}
        }
        Active::Idle
    }
    /// `pressed` contains all still-down contacts; `lifted` contains actual UP positions, never a
    /// fabricated last MOVE. A cancelled native stream must call `cancel`, not send an empty UP.
    pub fn touch(
        &mut self,
        ms: u64,
        pressed: &[Contact],
        lifted: &[Contact],
        v: View,
        emit: &mut dyn FnMut(Action),
    ) {
        if self.pen.is_some() {
            self.active = if pressed.is_empty() {
                Active::Idle
            } else {
                Active::Ignore
            };
            return;
        }
        let mut active = std::mem::take(&mut self.active);
        if let Active::DragLock { until } = active {
            if ms < until && pressed.len() < 2 {
                self.active = if let [first] = pressed {
                    let mut s = self.begin(*first, ms, v, true, emit);
                    s.stage = Stage::ResumeDown;
                    Active::Single(s)
                } else {
                    active
                };
                return;
            }
            emit(Action::LeftUp);
            active = Active::Idle;
        }
        if matches!(active, Active::Idle) {
            let Some(first) = pressed.first() else { return };
            active = Active::Single(self.begin(*first, ms, v, pressed.len() == 1, emit));
        }
        self.active = match active {
            Active::Single(mut s) => {
                if let Some(q) = lifted.iter().find(|p| p.id == s.first.id) {
                    s.travel = s.travel.max((q.pos - s.first.pos).len());
                    if self.mode == Mode::Direct && s.stage == Stage::Drag && q.pos != s.prev {
                        emit(Action::Cursor(v.norm(q.pos)));
                    }
                }
                if pressed.len() >= 2 {
                    s.unwind(emit);
                    self.tap = None;
                    let mut m = Multi::begin(
                        &s,
                        self.mode,
                        pressed,
                        ms,
                        self.slop,
                        self.pinch_slop,
                        v,
                        &mut self.motion,
                    );
                    for p in lifted {
                        m.observe(*p);
                    }
                    Active::Multi(m)
                } else if let Some(p) = pressed.first() {
                    if p.id != s.first.id {
                        s.unwind(emit);
                        Active::Ignore
                    } else {
                        self.hold(&mut s, ms, emit);
                        self.one(&mut s, p.pos, ms, v, emit);
                        Active::Single(s)
                    }
                } else {
                    self.hold(&mut s, ms, emit);
                    self.clock = ms;
                    self.finish(s, ms, v, emit)
                }
            }
            Active::Multi(mut m) => {
                for p in lifted {
                    m.observe(*p);
                }
                if pressed.is_empty() {
                    self.fling = m.finish(ms, self.scroll_scale, v, emit);
                    self.clock = ms;
                    Active::Idle
                } else {
                    m.update(pressed, ms, self.slop, self.scroll_scale, v, &mut self.motion, emit);
                    Active::Multi(m)
                }
            }
            Active::Ignore if !pressed.is_empty() => Active::Ignore,
            _ => Active::Idle,
        };
    }
    /// Advance using the same monotonic clock as touch. Dispatch hardware input first at a tied timestamp.
    pub fn tick(&mut self, ms: u64, v: View, emit: &mut dyn FnMut(Action)) {
        if self.mode == Mode::Trackpad && self.tap.is_some_and(|t| ms - t.ms >= TRACKPAD_TAP_WINDOW_MS) {
            self.flush(emit);
        }
        if matches!(self.active, Active::DragLock { until } if ms >= until) {
            self.brake(emit);
        }
        let mut active = std::mem::take(&mut self.active);
        if let Active::Single(s) = &mut active {
            self.hold(s, ms, emit);
            if self.mode == Mode::Direct && s.stage == Stage::Drag {
                v.edge(s.prev, ms - self.clock, emit);
            }
        }
        self.active = active;
        if let Some(f) = &mut self.fling
            && !f.step(ms - self.clock, v, emit)
        {
            self.fling = None;
        }
        self.clock = ms;
    }
    /// Exclusive pen route: no tap/drag recognition, even in trackpad mode. Historical samples
    /// go through this same entry in native order. Other pens and incidental fingers cannot end it.
    pub fn stylus(&mut self, p: Pen, emit: &mut dyn FnMut(Action)) {
        match p.phase {
            PenPhase::Down if self.pen.is_none() => {
                self.flush(emit);
                let busy = !matches!(self.active, Active::Idle | Active::DragLock { .. });
                self.cancel(emit);
                if busy {
                    self.active = Active::Ignore;
                }
                self.pen = Some(p);
            }
            PenPhase::Move if self.pen.is_some_and(|s| s.id == p.id) => self.pen = Some(p),
            PenPhase::Up | PenPhase::Cancel if self.pen.is_some_and(|s| s.id == p.id) => {
                self.pen = None
            }
            _ => return,
        }
        emit(Action::Pen(p));
    }
    /// Discard pending clicks; release any owned button or pen exactly once.
    pub fn cancel(&mut self, emit: &mut dyn FnMut(Action)) {
        match std::mem::take(&mut self.active) {
            Active::Single(s) => s.unwind(emit),
            Active::Multi(mut m) => m.cancel(emit),
            Active::DragLock { .. } => emit(Action::LeftUp),
            _ => {}
        }
        if let Some(p) = self.pen.take() {
            emit(Action::Pen(Pen {
                phase: PenPhase::Cancel,
                pressure: 0.,
                ..p
            }));
        }
        self.tap = None;
        self.fling = None;
    }
}
