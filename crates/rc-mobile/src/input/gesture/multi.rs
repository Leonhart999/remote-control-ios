use super::physics::{Fling, Motion, Scroll};
use super::{Action, Click, Contact, Emit, MagnifyPhase, Mode, Point, Single, Stage, SwipeShortcut, View};

/// Parallel motion scrolls immediately; an early, low-volume scroll may turn into a pinch
/// for up to 260 ms. A stationary pair never scrolls merely because a timer expired.
const SCROLL_RECONSIDER_MS: u64 = 260;
const TWO_TAP_MS: u64 = 270;
const THREE_TAP_MS: u64 = 280;

#[derive(Debug, Clone, Copy, PartialEq)]
enum Phase {
    Pending,
    Scroll(u64),
    Pinch,
    Chord,
    Pan,
    End,
}
#[derive(Debug)]
pub(super) struct Multi {
    phase: Phase,
    mode: Mode,
    start: u64,
    threshold: f32,
    pinch_slop: f32,
    pair: [Contact; 2],
    previous: (Point, f32),
    previous_lift: f32,
    candidate: bool,
    had_pinch: bool,
    origins: [Contact; 4],
    count: usize,
    prev_count: usize,
    eligible: bool,
    remote: bool,
    remaining: Option<(Contact, u64)>,
    scroll: Scroll,
    pan_velocity: Point,
    last_pan: u64,
}
fn geometry(a: Point, b: Point) -> (Point, f32) {
    ((a + b) * 0.5, (a - b).len())
}
impl Multi {
    pub fn begin(
        one: &Single,
        mode: Mode,
        points: &[Contact],
        ms: u64,
        slop: f32,
        pinch_slop: f32,
        view: View,
        motion: &mut Motion,
    ) -> Self {
        let threshold = if ms - one.ms <= 60 {
            8.
        } else {
            slop.clamp(8., 10.)
        };
        let mut m = Self {
            phase: Phase::Pending,
            mode,
            start: ms,
            threshold,
            pinch_slop: pinch_slop.max(1.25 * threshold),
            pair: [points[0], points[1]],
            previous: geometry(points[0].pos, points[1].pos),
            previous_lift: view.ime_lift_y,
            origins: [one.first; 4],
            count: 1,
            prev_count: points.len(),
            candidate: false,
            had_pinch: false,
            eligible: !one.brake
                && one.stage == Stage::Pending
                && ms - one.ms <= TWO_TAP_MS
                && one.travel < threshold
                && points.iter().any(|p| p.id == one.first.id),
            remote: one.remote,
            remaining: None,
            scroll: Scroll::new(mode == Mode::Trackpad),
            pan_velocity: Point::default(),
            last_pan: ms,
        };
        m.add_origins(points, view);
        for p in points {
            m.observe(*p);
        }
        match points.len() {
            2 => m.rebase(points, ms, motion),
            3 | 4 if m.eligible => m.phase = Phase::Chord,
            _ => m.phase = Phase::End,
        }
        m
    }
    fn add_origins(&mut self, points: &[Contact], v: View) {
        for p in points {
            if !self.origins[..self.count].iter().any(|q| q.id == p.id) {
                if self.mode == Mode::Direct && !v.contains(p.pos) {
                    self.remote = false;
                }
                if self.count == 4 {
                    self.eligible = false;
                    return;
                }
                self.origins[self.count] = *p;
                self.count += 1;
            }
        }
    }
    pub fn observe(&mut self, p: Contact) {
        if self.eligible {
            self.eligible = self.origins[..self.count]
                .iter()
                .any(|o| o.id == p.id && (p.pos - o.pos).len() < self.threshold);
        }
    }
    fn rebase(&mut self, p: &[Contact], ms: u64, motion: &mut Motion) {
        self.pair = [p[0], p[1]];
        self.previous = geometry(p[0].pos, p[1].pos);
        self.candidate = false;
        self.remaining = None;
        motion.reset(ms, self.previous.0);
    }
    fn begin_pinch(&mut self, emit: &mut Emit<'_>) {
        self.phase = Phase::Pinch;
        self.had_pinch = true;
        if self.mode == Mode::Trackpad {
            emit(Action::Magnify { phase: MagnifyPhase::Began, delta: 0 });
        }
    }
    fn end_magnify(&mut self, cancelled: bool, emit: &mut Emit<'_>) {
        self.had_pinch = false;
        let phase = if cancelled { MagnifyPhase::Cancelled } else { MagnifyPhase::Ended };
        emit(Action::Magnify { phase, delta: 0 });
    }
    fn chord(&mut self, p: &[Contact], emit: &mut Emit<'_>) {
        if self.mode == Mode::Direct || p.len() != self.count {
            if !self.eligible { self.phase = Phase::End; }
            return;
        }
        let mut offsets = [Point::default(); 4];
        let offsets = &mut offsets[..self.count];
        let mut sum = Point::default();
        for (delta, origin) in offsets.iter_mut().zip(&self.origins) {
            let Some(q) = p.iter().find(|q| q.id == origin.id) else {
                self.phase = Phase::End;
                return;
            };
            *delta = q.pos - origin.pos;
            sum = sum + *delta;
        }
        let d = sum * (1. / self.count as f32);
        let horizontal = d.x.abs() >= d.y.abs();
        let (primary, secondary) = if horizontal { (d.x, d.y) } else { (d.y, d.x) };
        if primary.abs() < 32. || primary.abs() < 1.5 * secondary.abs()
            || offsets.iter().any(|d| (if horizontal { d.x } else { d.y }) * primary.signum() < self.threshold)
        { return; }
        self.phase = Phase::End;
        let shortcut = match (self.count, horizontal, primary > 0.) {
            (3, false, false) => SwipeShortcut::TaskView,
            (3, false, true) => SwipeShortcut::ShowDesktop,
            (3, true, true) => SwipeShortcut::SwitchAppNext,
            (3, true, false) => SwipeShortcut::SwitchAppPrev,
            (4, true, false) => SwipeShortcut::DesktopNext,
            (4, true, true) => SwipeShortcut::DesktopPrev,
            _ => return, // Four-finger vertical swipe is consumed locally.
        };
        emit(Action::Shortcut(shortcut));
    }
    pub fn update(
        &mut self,
        p: &[Contact],
        ms: u64,
        slop: f32,
        scroll_scale: f32,
        v: View,
        motion: &mut Motion,
        emit: &mut Emit<'_>,
    ) {
        if self.phase == Phase::End {
            return;
        }
        let n = p.len();
        let old_n = self.prev_count;
        self.prev_count = n;
        let old_lift = std::mem::replace(&mut self.previous_lift, v.ime_lift_y);
        if self.mode == Mode::Trackpad && self.had_pinch
            && (n != 2 || !self.pair.iter().all(|o| p.iter().any(|q| q.id == o.id))) {
            let single_lift = n == 1 && self.pair.iter().any(|o| o.id == p[0].id);
            self.end_magnify(!single_lift, emit);
            self.phase = Phase::End;
            return;
        }
        if n > 4 {
            self.phase = Phase::End;
            return;
        }
        if n >= 3 && (self.phase != Phase::Chord || n > old_n) {
            let growing = (self.phase == Phase::Pending
                || (self.phase == Phase::Chord && old_n == 3 && n == 4))
                && self.remaining.is_none()
                && ms - self.start <= THREE_TAP_MS
                && self.count == old_n
                && self.origins[..self.count]
                    .iter()
                    .all(|o| p.iter().any(|q| q.id == o.id));
            if !growing {
                self.phase = Phase::End;
                return;
            }
            self.add_origins(p, v);
            self.phase = Phase::Chord;
        } else if n > old_n {
            self.eligible = false;
        }
        for q in p {
            self.observe(*q);
        }
        if self.phase == Phase::Chord {
            self.chord(p, emit);
            return;
        }
        if n == 1 {
            let q = p[0];
            match self.remaining {
                Some((r, _)) if r.id != q.id => self.phase = Phase::End,
                _ if !self.pair.iter().any(|c| c.id == q.id) => self.phase = Phase::End,
                Some((r, _)) if self.phase == Phase::Pan => {
                    let delta = q.pos - r.pos;
                    if delta != Point::default() {
                        self.pan_velocity = motion.sample(ms, q.pos);
                        self.last_pan = ms;
                        v.pan_by(delta, emit);
                    }
                    self.remaining = Some((q, ms));
                }
                Some((r, _))
                    if self.phase == Phase::Pinch
                        && self.mode == Mode::Direct
                        && v.zoom > 1.02
                        && (q.pos - r.pos).len() > slop =>
                {
                    self.phase = Phase::Pan;
                    self.remaining = Some((q, ms));
                    motion.reset(ms, q.pos);
                    self.pan_velocity = Point::default();
                }
                None => self.remaining = Some((q, ms)),
                _ => {}
            }
            return;
        }
        if let Some((r, t)) = self.remaining {
            if !p.iter().any(|c| c.id == r.id) || (self.phase != Phase::Pan && ms - t > 160) {
                self.phase = Phase::End;
                return;
            }
            if self.mode == Mode::Direct && p.iter().any(|q| q.id != r.id && !v.contains(q.pos)) {
                self.remote = false;
            }
            if self.phase == Phase::Pan {
                self.phase = Phase::Pinch;
            }
            self.scroll.rebase();
            self.rebase(p, ms, motion);
            return;
        }
        let [a, b] = if self.pair[0].id == p[0].id {
            [p[0], p[1]]
        } else {
            [p[1], p[0]]
        };
        if a.id != self.pair[0].id || b.id != self.pair[1].id {
            if self.mode == Mode::Direct
                && p.iter()
                    .any(|q| !self.pair.iter().any(|o| o.id == q.id) && !v.contains(q.pos))
            {
                self.remote = false;
            }
            self.eligible = false;
            self.scroll.rebase();
            self.rebase(p, ms, motion);
            return;
        }
        let old = self.previous;
        let new = geometry(a.pos, b.pos);
        self.previous = new;
        let origin = geometry(self.pair[0].pos, self.pair[1].pos);
        let speed = motion.sample(ms, new.0);
        let u = a.pos - self.pair[0].pos;
        let w = b.pos - self.pair[1].pos;
        let mid = (u + w) * 0.5;
        let travel = mid.len();
        let spread = (new.1 - origin.1).abs();
        if self.phase == Phase::Pending {
            let pinch = spread >= self.pinch_slop && spread >= 0.85 * travel;
            if travel >= self.threshold
                && u.dot(w) > 0.
                && u.dot(mid).min(w.dot(mid)) >= 0.5 * self.threshold * travel
                && spread < 1.25 * travel
            {
                self.phase = Phase::Scroll(ms);
                self.scroll.lock(mid);
                if self.remote && self.mode == Mode::Direct {
                    emit(Action::Cursor(v.norm(origin.0)));
                }
            } else if pinch
                && (self.candidate
                    || u.len().min(w.len()) >= 0.5 * self.threshold
                    || spread >= 2. * self.threshold)
            {
                self.begin_pinch(emit);
            }
            self.candidate = pinch;
        } else if let Phase::Scroll(start) = self.phase
            && ms - start <= SCROLL_RECONSIDER_MS
            && self.scroll.volume < 120.
            && u.dot(w) < 0.
            && spread >= 18f32.max(self.pinch_slop)
        {
            self.begin_pinch(emit);
            return; // rebase at crossover; no jump
        }
        match self.phase {
            Phase::Scroll(_) if self.remote => {
                self.scroll.feed(new.0 - old.0, speed, ms, scroll_scale, emit)
            }
            Phase::Scroll(_) => {
                v.pan_by(new.0 - old.0, emit);
            }
            Phase::Pinch if self.mode == Mode::Direct => v.pinch(old, new, old_lift, emit),
            Phase::Pinch if old.1.min(new.1) >= 24. => {
                let delta = ((new.1 / old.1 - 1.) * 10000.).round()
                    .clamp(i16::MIN as f32, i16::MAX as f32) as i16;
                if delta != 0 { emit(Action::Magnify { phase: MagnifyPhase::Changed, delta }); }
            }
            _ => {}
        }
    }
    pub fn finish(mut self, ms: u64, scroll_scale: f32, v: View, emit: &mut Emit<'_>) -> Option<Fling> {
        let tap = self.eligible && self.remote;
        match self.phase {
            Phase::Pending if tap && ms - self.start <= TWO_TAP_MS => {
                let at = if self.mode == Mode::Direct {
                    v.norm(geometry(self.pair[0].pos, self.pair[1].pos).0)
                } else {
                    v.cursor
                };
                emit(Action::Click {
                    kind: Click::Right,
                    at,
                });
            }
            Phase::Chord if tap && ms - self.start <= THREE_TAP_MS => emit(Action::ToggleKeyboard),
            Phase::Scroll(_) if self.remote => return self.scroll.fling(ms, scroll_scale),
            Phase::Pan
                if v.zoom > 1.04 && ms - self.last_pan <= 60 && self.pan_velocity.len() >= 100. =>
            {
                return Some(Fling::Pan(self.pan_velocity));
            }
            _ if self.had_pinch && self.mode == Mode::Trackpad => self.end_magnify(false, emit),
            _ if self.had_pinch => emit(Action::PinchEnded),
            _ => {}
        }
        None
    }
    pub fn cancel(&mut self, emit: &mut Emit<'_>) {
        if self.had_pinch && self.mode == Mode::Trackpad {
            self.end_magnify(true, emit);
        } else if self.had_pinch {
            emit(Action::PinchEnded);
        }
    }
}
