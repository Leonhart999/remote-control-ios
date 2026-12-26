use super::*;
use std::collections::{BTreeMap, BTreeSet};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Disposition {
    /// No tracking; the underlying surface owns the contact.
    Pass,
    /// Not claimed. Continue forwarding its moves and terminal event (MMO blank drag candidate).
    Observe,
    Claim,
}
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Feedback {
    Key,
    Trigger,
    Look,
    WheelOpen,
    WheelTick,
    StickEdge,
    Turbo,
}
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Effect {
    Key(u16, bool),
    Button(Button, bool),
    Wheel(i16),
    Motion(i16, i16),
    ReleaseAll,
    /// None uses the platform's blank-area haptic preference.
    Haptic(Feedback, Option<Haptic>),
}
#[derive(Debug, Clone, PartialEq)]
pub struct Snapshot<'a> {
    pub pressed: Vec<&'a str>,
    pub toggled: Vec<&'a str>,
    pub aiming: bool,
    pub stick: Option<(Point, Point)>, // center, knob offset
    pub wheel: Option<(&'a str, Point, Option<usize>, bool)>, // id, center, sector, locked
    pub unlocked: bool,
    pub auto_unlocked: bool,
}
#[derive(Clone, Copy, PartialEq, Eq)]
enum Source {
    Control(usize),
    FpsBlank,
    MmoBlank,
    Dismiss,
}
#[derive(Clone, Copy)]
enum Alarm {
    BlankHold,
    OrbHold,
    WheelOpen,
    Repeat(i16),
    TurboUp(u64),
    TurboDown,
}
struct Contact {
    id: i64,
    source: Source,
    start: Point,
    last: Point,
    drag: bool,
    remainder: Point,
    right: bool,
    held: Option<Binding>,
    direction: Option<usize>,
    edge: bool,
    alarm: Option<(u64, Alarm)>,
}
impl Contact {
    fn new(id: i64, source: Source, at: Point) -> Self {
        Self {
            id,
            source,
            start: at,
            last: at,
            drag: false,
            remainder: Point::default(),
            right: false,
            held: None,
            direction: None,
            edge: false,
            alarm: None,
        }
    }
    fn disposition(&self) -> Disposition {
        if self.source == Source::MmoBlank && !self.drag {
            Disposition::Observe
        } else {
            Disposition::Claim
        }
    }
}
#[derive(Clone, Copy)]
struct Wheel {
    index: usize,
    center: Point,
    sector: Option<usize>,
    locked: bool,
}

#[derive(Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
enum Press {
    Key(u16),
    Button(Button),
}
const DIRECTIONS: [&[u16]; 8] = [
    &[0x11],
    &[0x11, 0x20],
    &[0x20],
    &[0x1f, 0x20],
    &[0x1f],
    &[0x1f, 0x1e],
    &[0x1e],
    &[0x11, 0x1e],
];
fn sector(d: Point, n: usize) -> usize {
    ((d.0.atan2(-d.1) / std::f32::consts::TAU * n as f32 + 0.5).floor() as i32).rem_euclid(n as i32)
        as usize
}

/// Single-threaded reducer; feed monotonic milliseconds on touch events and scheduled ticks.
/// `take_effects` drains ordered outputs. The engine never injects input itself.
pub struct Engine {
    profile: Profile,
    view: Viewport,
    preview: bool,
    jitter: Box<dyn FnMut() -> f32 + Send>,
    contacts: Vec<Contact>,
    held: BTreeMap<Press, usize>,
    toggles: BTreeSet<usize>,
    taps: Vec<(u64, Binding)>,
    stick: Option<(Point, Point)>,
    wheel: Option<Wheel>,
    latest_relative: Option<bool>,
    relative: Option<bool>,
    edge: Option<(u64, bool)>,
    manual: bool,
    auto: bool,
    out: Vec<Effect>,
}
impl Engine {
    /// The platform supplies the turbo duration factor (normally uniform 0.85..1.15).
    pub fn new(mut profile: Profile, view: Viewport, preview: bool, jitter: impl FnMut() -> f32 + Send + 'static) -> Self {
        profile.normalize();
        Self {
            profile,
            view,
            preview,
            jitter: Box::new(jitter),
            contacts: vec![],
            held: BTreeMap::new(),
            toggles: BTreeSet::new(),
            taps: vec![],
            stick: None,
            wheel: None,
            latest_relative: None,
            relative: None,
            edge: None,
            manual: false,
            auto: false,
            out: vec![],
        }
    }
    /// Keep active anchors in the same canvas position when the local origin moves.
    /// Rotation selects a different indexed layout, so retire only the old mappings.
    pub fn set_viewport(&mut self, view: Viewport, local_shift_px: Point) {
        if self.view.portrait != view.portrait {
            self.release_mappings();
        } else if local_shift_px != Point::default() {
            let shift = |p: &mut Point| {
                p.0 += local_shift_px.0;
                p.1 += local_shift_px.1;
            };
            for contact in &mut self.contacts {
                shift(&mut contact.start);
                shift(&mut contact.last);
            }
            if let Some((center, _)) = &mut self.stick {
                shift(center);
            }
            if let Some(wheel) = &mut self.wheel {
                shift(&mut wheel.center);
            }
        }
        self.view = view;
    }
    fn controls(&self) -> &[Control] {
        self.profile.layout(self.view.portrait)
    }
    pub fn take_effects(&mut self) -> impl Iterator<Item = Effect> + '_ {
        self.out.drain(..)
    }
    fn send(&mut self, e: Effect) {
        if !self.preview {
            self.out.push(e)
        }
    }
    fn cue(&mut self, f: Feedback, c: Option<usize>) {
        let level = c.map(|i| self.controls()[i].haptic);
        if level != Some(Haptic::Off) {
            self.out.push(Effect::Haptic(f, level));
        }
    }
    pub fn snapshot(&self) -> Snapshot<'_> {
        let mut pressed = Vec::new();
        let mut aiming = false;
        for p in &self.contacts {
            match p.source {
                Source::Control(i) => {
                    let c = &self.controls()[i];
                    if !pressed.contains(&c.id.as_str()) {
                        pressed.push(c.id.as_str());
                    }
                    aiming |= c.kind == Kind::FireAim
                        || (c.kind == Kind::Key
                            && (p.held.as_ref().is_some_and(Binding::aims)
                                || (c.trigger == Trigger::Turbo
                                    && c.binding.as_ref().is_some_and(Binding::aims))));
                }
                Source::FpsBlank => aiming |= p.held.is_some(),
                _ => {}
            }
        }
        let toggled = self
            .toggles
            .iter()
            .map(|&i| {
                let c = &self.controls()[i];
                aiming |= c.binding.as_ref().is_some_and(Binding::aims);
                c.id.as_str()
            })
            .collect();
        Snapshot {
            pressed,
            toggled,
            aiming,
            stick: self.stick,
            wheel: self.wheel.map(|w| {
                (
                    self.controls()[w.index].id.as_str(),
                    w.center,
                    w.sector,
                    w.locked,
                )
            }),
            unlocked: self.auto || self.manual,
            auto_unlocked: self.auto,
        }
    }
    fn press(&mut self, k: Press, down: bool) {
        if down {
            let count = self.held.entry(k).or_default();
            *count += 1;
            if *count != 1 {
                return;
            }
        } else {
            let count = self.held.get_mut(&k).expect("release must have an owner");
            *count -= 1;
            if *count > 0 {
                return;
            }
            self.held.remove(&k);
        }
        self.send_press(k, down);
    }
    fn send_press(&mut self, k: Press, down: bool) {
        self.send(match k {
            Press::Key(s) => Effect::Key(s, down),
            Press::Button(b) => Effect::Button(b, down),
        });
    }
    fn bind(&mut self, b: &Binding, down: bool) {
        if down {
            for &k in b.keys() {
                self.press(Press::Key(k), true)
            }
        }
        if let Some(mouse) = b.mouse {
            match mouse {
                Mouse::Button(btn) => self.press(Press::Button(btn), down),
                _ if down => self.send(Effect::Wheel(mouse.wheel().unwrap())),
                _ => {}
            }
        }
        if !down {
            for &k in b.keys().iter().rev() {
                self.press(Press::Key(k), false)
            }
        }
    }
    fn tap(&mut self, b: Binding, now: u64) {
        self.bind(&b, true);
        if !(b.keys().is_empty() && b.wheel().is_some()) {
            self.taps.push((now + 60, b));
        }
    }
    fn turbo_down(&mut self, p: &mut Contact, c: usize, now: u64) {
        let control = &self.controls()[c];
        let binding = control.binding.clone().unwrap();
        let period = 1000. / f32::from(control.rate_hz);
        let hold = (period * 0.42).clamp(25., 90.);
        let mut jitter = || (self.jitter)().clamp(0.85, 1.15);
        let h = (hold * jitter()).round().clamp(25., 90.) as u64;
        let gap = ((period - hold) * jitter()).round().max(15.) as u64;
        self.cue(Feedback::Turbo, Some(c));
        self.bind(&binding, true);
        p.held = Some(binding);
        p.alarm = Some((now + h, Alarm::TurboUp(gap)));
    }
    fn trigger(&mut self, p: &mut Contact, index: usize, now: u64) {
        let c = &self.controls()[index];
        let mode = c.trigger;
        let Some(b) = c.binding.clone() else { return };
        match mode {
            Trigger::Turbo => self.turbo_down(p, index, now),
            Trigger::Hold => {
                if let Some(w) = b.wheel() {
                    p.alarm = Some((now + 220, Alarm::Repeat(w)));
                }
                self.bind(&b, true);
                p.held = Some(b);
            }
            Trigger::Tap => self.tap(b, now),
            Trigger::Toggle => {
                let down = if self.toggles.remove(&index) {
                    false
                } else {
                    self.toggles.insert(index);
                    true
                };
                self.bind(&b, down);
            }
        }
    }
    fn hit(&self, at: Point) -> Option<usize> {
        self.controls()
            .iter()
            .rposition(|c| {
                at.distance(c.center(self.view)) <= c.radius().max(22.) * self.view.density
            })
            .or_else(|| {
                if self.stick.is_none()
                    && at.0 < self.view.size.0 * 0.45
                    && at.1 > self.view.size.1 * 0.4
                {
                    self.controls()
                        .iter()
                        .rposition(|c| c.kind == Kind::Stick && c.free_stick)
                } else {
                    None
                }
            })
    }
    pub fn down(&mut self, id: i64, at: Point, now: u64) -> Disposition {
        self.tick(now);
        self.cancel(id);
        if self.manual
            || self.auto
            || self.view.size.0 <= 0.
            || self.view.size.1 <= 0.
            || self.view.density <= 0.
        {
            return Disposition::Pass;
        }
        let source = if let Some(w) = self.wheel.filter(|w| w.locked) {
            let c = &self.controls()[w.index];
            let selected = if at.distance(w.center) <= 90. * c.scale * self.view.density {
                self.wheel_sector(at, w.center)
                    .and_then(|s| c.sectors[s].clone())
            } else {
                None
            };
            if let Some(b) = selected {
                self.cue(Feedback::Key, Some(w.index));
                self.tap(b, now)
            }
            self.wheel = None;
            Source::Dismiss
        } else if let Some(index) = self.hit(at) {
            Source::Control(index)
        } else {
            match self.profile.camera {
                Camera::Passthrough => return Disposition::Pass,
                Camera::Mmo => Source::MmoBlank,
                Camera::Fps => Source::FpsBlank,
            }
        };
        let mut p = Contact::new(id, source, at);
        match source {
            Source::Control(i) => {
                let c = &self.controls()[i];
                match c.kind {
                    Kind::Key | Kind::FireAim => {
                        if (c.kind == Kind::FireAim || c.binding.is_some())
                            && !(c.trigger == Trigger::Turbo && c.binding.is_some())
                        {
                            self.cue(
                                if c.kind == Kind::FireAim {
                                    Feedback::Trigger
                                } else {
                                    Feedback::Key
                                },
                                Some(i),
                            );
                        }
                        self.trigger(&mut p, i, now);
                    }
                    Kind::Stick => {
                        if self.stick.is_some() {
                            return Disposition::Pass;
                        }
                        self.stick = Some((
                            if c.free_stick {
                                at
                            } else {
                                c.center(self.view)
                            },
                            Point::default(),
                        ));
                        self.update_stick(&mut p, i, at);
                    }
                    Kind::LookOrb => {
                        self.cue(Feedback::Look, Some(i));
                        p.alarm = Some((now + 80, Alarm::OrbHold));
                    }
                    Kind::Wheel => {
                        if self.contacts.iter().any(|p|matches!(p.source,Source::Control(k) if self.controls()[k].kind==Kind::Wheel)){return Disposition::Pass}
                        p.alarm = Some((now + 140, Alarm::WheelOpen));
                    }
                }
            }
            Source::FpsBlank => {
                self.cue(Feedback::Look, None);
                if self.profile.blank_left {
                    p.alarm = Some((now + 220, Alarm::BlankHold));
                }
            }
            _ => {}
        }
        let disposition = p.disposition();
        self.contacts.push(p);
        disposition
    }
    fn hold_right(&mut self, p: &mut Contact) {
        p.right = true;
        self.press(Press::Button(Button::Right), true);
    }
    fn set_direction(&mut self, p: &mut Contact, next: Option<usize>) {
        if p.direction == next {
            return;
        }
        let old = p.direction.map_or(&[][..], |i| DIRECTIONS[i]);
        let new = next.map_or(&[][..], |i| DIRECTIONS[i]);
        for &k in old {
            if !new.contains(&k) {
                self.press(Press::Key(k), false)
            }
        }
        for &k in new {
            if !old.contains(&k) {
                self.press(Press::Key(k), true)
            }
        }
        p.direction = next;
    }
    fn update_stick(&mut self, p: &mut Contact, i: usize, at: Point) {
        let (center, _) = self.stick.unwrap();
        let d = Point(at.0 - center.0, at.1 - center.1);
        let len = d.0.hypot(d.1) / (37. * self.view.density * self.controls()[i].scale);
        if !p.edge && len >= 0.92 {
            p.edge = true;
            self.cue(Feedback::StickEdge, Some(i));
        } else if len < 0.85 {
            p.edge = false;
        }
        self.stick = Some((center, Point(d.0 / len.max(1.), d.1 / len.max(1.))));
        if len < (if p.direction.is_some() { 0.22 } else { 0.28 }) {
            self.set_direction(p, None);
            return;
        }
        let deg = d.0.atan2(-d.1).to_degrees();
        if p.direction
            .is_some_and(|n| ((deg - 45. * n as f32 + 180.).rem_euclid(360.) - 180.).abs() <= 28.5)
        {
            return;
        }
        self.set_direction(p, Some(sector(d, 8)));
    }
    fn wheel_sector(&self, at: Point, center: Point) -> Option<usize> {
        (at.distance(center) >= 14. * self.view.density)
            .then(|| sector(Point(at.0 - center.0, at.1 - center.1), 6))
    }
    fn open_wheel(&mut self, i: usize, locked: bool) {
        let c = &self.controls()[i];
        let center = c.center(self.view);
        let radius = 90. * self.view.density * c.scale;
        let dim = |x: f32, span: f32| {
            let margin = radius.min(span / 2.);
            x.clamp(margin, span - margin)
        };
        self.wheel = Some(Wheel {
            index: i,
            center: Point(
                dim(center.0, self.view.size.0),
                dim(center.1, self.view.size.1),
            ),
            sector: None,
            locked,
        });
        self.cue(Feedback::WheelOpen, Some(i));
    }
    fn track_wheel(&mut self, p: &mut Contact, opened: bool) {
        if !p.drag && p.last == p.start {
            return;
        }
        p.drag = true;
        let w = self.wheel.unwrap();
        let s = self.wheel_sector(p.last, w.center);
        if !opened && s.is_some() && s != w.sector {
            self.cue(Feedback::WheelTick, Some(w.index));
        }
        self.wheel.as_mut().unwrap().sector = s;
    }
    fn motion(&mut self, p: &mut Contact, d: Point) {
        if !d.0.is_finite() || !d.1.is_finite() {
            return;
        }
        // Keep fractional motion with the contributing finger, never with a following tap.
        let gain = self.profile.sensitivity;
        p.remainder.0 += (d.0 * gain).clamp(-131072., 131068.);
        p.remainder.1 += (d.1 * gain).clamp(-131072., 131068.);
        let (mut x, mut y) = (p.remainder.0 as i32, p.remainder.1 as i32);
        p.remainder.0 -= x as f32;
        p.remainder.1 -= y as f32;
        while x != 0 || y != 0 {
            let a = x.clamp(-32768, 32767);
            let b = y.clamp(-32768, 32767);
            self.send(Effect::Motion(a as i16, b as i16));
            x -= a;
            y -= b;
        }
    }
    fn move_contact(&mut self, p: &mut Contact, at: Point) {
        let mut delta = Point(at.0 - p.last.0, at.1 - p.last.1);
        let dist = at.distance(p.start) / self.view.density;
        p.last = at;
        match p.source {
            Source::Dismiss => return,
            Source::Control(i) => match self.controls()[i].kind {
                Kind::Key => return,
                Kind::Stick => {
                    self.update_stick(p, i, at);
                    return;
                }
                Kind::Wheel => {
                    let opened = self.wheel.is_none();
                    if opened {
                        if dist < 14. {
                            return;
                        }
                        p.alarm = None;
                        self.open_wheel(i, false);
                    }
                    self.track_wheel(p, opened);
                    return;
                }
                kind => {
                    if !p.drag {
                        let orb = kind == Kind::LookOrb;
                        if dist
                            < (if orb && self.profile.camera != Camera::Fps {
                                4.
                            } else {
                                2.
                            })
                        {
                            return;
                        }
                        if orb && !p.right {
                            p.alarm = None;
                            self.hold_right(p);
                        }
                        p.drag = true;
                    }
                }
            },
            Source::MmoBlank if !p.drag => {
                if dist < 6. {
                    return;
                }
                p.drag = true;
                self.cue(Feedback::Look, None);
                self.hold_right(p);
            }
            Source::FpsBlank if !p.drag && p.held.is_none() => {
                if dist >= 6. {
                    p.drag = true;
                    p.alarm = None;
                    if self.profile.blank_left {
                        // Slop deferred the preceding moves: replay them only once a drag wins.
                        delta = Point(at.0 - p.start.0, at.1 - p.start.1);
                    }
                } else if self.profile.blank_left {
                    return;
                }
            }
            _ => {}
        }
        self.motion(p, delta);
    }
    pub fn moved(&mut self, id: i64, at: Point, now: u64) -> Disposition {
        self.tick(now);
        let Some(i) = self.contacts.iter().position(|p| p.id == id) else {
            return Disposition::Pass;
        };
        let mut p = self.contacts.remove(i);
        self.move_contact(&mut p, at);
        let d = p.disposition();
        self.contacts.insert(i, p);
        d
    }
    pub fn up(&mut self, id: i64, at: Point, now: u64) -> Disposition {
        self.tick(now);
        let Some(i) = self.contacts.iter().position(|p| p.id == id) else {
            return Disposition::Pass;
        };
        let mut p = self.contacts.remove(i);
        match p.source {
            Source::Control(i) if self.controls()[i].kind == Kind::Wheel => {
                self.move_contact(&mut p, at);
                if let Some(w) = self.wheel.take() {
                    if let Some(b) = w.sector.and_then(|j| self.controls()[i].sectors[j].clone()) {
                        self.tap(b, now)
                    }
                } else {
                    self.open_wheel(i, true);
                }
            }
            Source::FpsBlank
                if self.profile.blank_left
                    && !p.drag
                    && p.held.is_none()
                    && p.start.distance(at) < 6. * self.view.density =>
            {
                self.tap(Binding::button(Button::Left), now)
            }
            _ => {}
        }
        let disposition = if p.disposition() == Disposition::Observe {
            Disposition::Pass
        } else {
            Disposition::Claim
        };
        self.finish(p);
        disposition
    }
    fn finish(&mut self, mut p: Contact) {
        if p.right {
            self.press(Press::Button(Button::Right), false)
        }
        if let Some(b) = p.held.take() {
            self.bind(&b, false)
        }
        if matches!(p.source,Source::Control(i) if self.controls()[i].kind==Kind::Stick) {
            self.set_direction(&mut p, None);
            self.stick = None;
        }
    }
    pub fn cancel(&mut self, id: i64) {
        if let Some(i) = self.contacts.iter().position(|p| p.id == id) {
            let p = self.contacts.remove(i);
            if matches!(p.source,Source::Control(i) if self.controls()[i].kind==Kind::Wheel) {
                self.wheel = None
            }
            self.finish(p);
        }
    }
    /// Call after a native touch batch. A missing up is cancellation, never a tap.
    pub fn sync_active(&mut self, ids: &[i64]) {
        for i in (0..self.contacts.len()).rev() {
            let id = self.contacts[i].id;
            if !ids.contains(&id) {
                self.cancel(id);
            }
        }
    }
    pub fn next_deadline(&self) -> Option<u64> {
        self.taps
            .iter()
            .map(|(t, _)| *t)
            .chain(self.contacts.iter().filter_map(|p| p.alarm.map(|a| a.0)))
            .chain(self.edge.map(|e| e.0))
            .min()
    }
    pub fn tick(&mut self, now: u64) {
        if self.edge.is_some_and(|e| e.0 <= now) {
            let (_, relative) = self.edge.take().unwrap();
            self.relative = Some(relative);
            self.manual = false;
            self.auto = !relative;
            if self.auto {
                self.release_mappings();
            }
        }
        // Tap deadlines are appended in event order. Repeaters emit at most one edge per
        // actual wake (no stale input bursts after a paused app resumes).
        while self.taps.first().is_some_and(|t| t.0 <= now) {
            let (_, b) = self.taps.remove(0);
            self.bind(&b, false)
        }
        for i in 0..self.contacts.len() {
            let Some((t, alarm)) = self.contacts[i].alarm else {
                continue;
            };
            if t > now {
                continue;
            }
            let mut p = self.contacts.remove(i);
            p.alarm = None;
            match (p.source, alarm) {
                (Source::FpsBlank, Alarm::BlankHold) => {
                    let b = Binding::button(Button::Left);
                    self.cue(Feedback::Key, None);
                    self.bind(&b, true);
                    p.held = Some(b);
                }
                (Source::Control(_), Alarm::OrbHold) => {
                    self.hold_right(&mut p);
                    p.drag = self.profile.camera != Camera::Fps;
                }
                (Source::Control(i), Alarm::WheelOpen) => {
                    self.open_wheel(i, false);
                    self.track_wheel(&mut p, true);
                }
                (_, Alarm::Repeat(w)) => {
                    self.send(Effect::Wheel(w));
                    p.alarm = Some((now + 110, alarm));
                }
                (_, Alarm::TurboUp(gap)) => {
                    let b = p.held.take().unwrap();
                    self.bind(&b, false);
                    p.alarm = Some((now + gap, Alarm::TurboDown));
                }
                (Source::Control(i), Alarm::TurboDown) => self.turbo_down(&mut p, i, now),
                _ => unreachable!("alarm must match its contact"),
            }
            self.contacts.insert(i, p);
        }
    }
    fn active(&self) -> bool {
        !self.held.is_empty()
            || !self.toggles.is_empty()
            || self
                .contacts
                .iter()
                .any(|p| p.disposition() == Disposition::Claim)
    }
    pub fn release_mappings(&mut self) {
        // Cancel each mapping-owned wire press once, even if several controls share it.
        for k in std::mem::take(&mut self.held).into_keys().rev() {
            self.send_press(k, false);
        }
        self.clear(false);
    }
    fn clear(&mut self, wire: bool) {
        self.contacts.clear();
        self.taps.clear();
        self.toggles.clear();
        self.held.clear();
        self.stick = None;
        self.wheel = None;
        if wire {
            self.send(Effect::ReleaseAll)
        }
    }
    pub fn release_owned(&mut self, now: u64) { self.release_all(self.active(), now); }

    pub fn release_all(&mut self, wire: bool, now: u64) {
        self.edge = None;
        self.clear(wire);
        self.sync_relative(now);
    }
    pub fn configure(&mut self, mut profile: Profile, view: Viewport, preview: bool, now: u64) {
        profile.normalize();
        if self.profile == profile && self.view == view && self.preview == preview {
            return;
        }
        self.edge = None;
        self.clear(self.active());
        if self.profile.id != profile.id
            || self.profile.camera != profile.camera
            || self.preview != preview
        {
            self.relative = None;
            self.auto = false;
            self.manual = false;
        }
        self.profile = profile;
        self.view = view;
        self.preview = preview;
        self.sync_relative(now);
    }
    fn sync_relative(&mut self, now: u64) {
        let Some(next) = self.latest_relative else {
            return;
        };
        if self.profile.camera == Camera::Passthrough
            || self.relative == Some(next)
            || (!next && self.relative.is_none())
        {
            self.edge = None;
        } else if !self.edge.is_some_and(|(_, v)| v == next) {
            self.edge = Some((now + if next { 200 } else { 350 }, next));
        }
    }
    pub fn remote_relative(&mut self, relative: bool, now: u64) {
        self.tick(now);
        self.latest_relative = Some(relative);
        self.sync_relative(now);
    }
    pub fn toggle_cursor(&mut self, now: u64) {
        self.tick(now);
        let enable = !(self.manual || self.auto);
        if let Some(next) = self.latest_relative {
            if next || self.relative.is_some() {
                self.relative = Some(next);
            }
        }
        self.manual = enable;
        self.auto = false;
        self.edge = None;
        if enable {
            self.release_mappings();
        }
    }
}
