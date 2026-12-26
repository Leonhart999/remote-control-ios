use std::{collections::VecDeque, sync::{Arc, MutexGuard}};

use rc_mobile::input::{gesture as g, virtual_kbm as vk};
use rc_proto::proto::{TouchFrame, TouchPhase};

use super::{RC_ERR_INVALID_ARG, RcFrameEffects};

#[derive(Clone, Copy, Debug, serde::Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct VkbmRect {
    pub x: f32,
    pub y: f32,
    pub width: f32,
    pub height: f32,
}

impl VkbmRect {
    fn viewport(self, density: f32) -> vk::Viewport {
        vk::Viewport {
            size: vk::Point(self.width * density, self.height * density),
            density,
            portrait: self.height >= self.width,
        }
    }
}

fn validate_geometry(v: g::View, rect: Option<VkbmRect>) -> Result<VkbmRect, i32> {
    let rect = rect.unwrap_or(VkbmRect { x: 0., y: 0., width: v.size.x, height: v.size.y });
    if [v.size.x, v.size.y, v.video.x, v.video.y, rect.width, rect.height]
        .into_iter().all(|n| n.is_finite() && n > 0.)
        && (1.0..=6.0).contains(&v.zoom)
        && [v.pan.x, v.pan.y, v.ime_lift_y, v.cursor.x, v.cursor.y, rect.x, rect.y]
            .into_iter().all(f32::is_finite)
    {
        Ok(rect)
    } else {
        Err(RC_ERR_INVALID_ARG)
    }
}

#[derive(serde::Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct Config {
    pub view: g::View,
    #[serde(default)]
    vkbm_rect: Option<VkbmRect>,
    mode: g::Mode,
    density: f32,
    slop: f32,
    pinch_slop: f32,
    profile: Option<vk::Profile>,
    #[serde(default)]
    probe_blocked: bool,
    #[serde(default)]
    testing: bool,
    #[serde(default)]
    jitter_seed: Option<u64>,
}
#[derive(serde::Deserialize)]
#[serde(tag = "op", rename_all = "snake_case", deny_unknown_fields)]
pub(super) enum Bind {
    InputSurface { token: u64, config: Option<Config> },
    InputSurfaceView { token: u64, view: g::View, #[serde(default)] vkbm_rect: Option<VkbmRect>, #[serde(default)] probe_blocked: bool },
    InputSurfaceSnapshot { token: u64 },
    InputSurfaceBrake { token: u64 },
    InputSurfaceCursor { token: u64, now_ms: i64, action: CursorAction },
}

#[derive(serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub(super) enum CursorAction {
    Toggle,
    Relative(bool),
}

pub(super) enum Event {
    Move(u16, u16),
    Down(u8, Option<(u16, u16)>),
    Up(u8),
    Key(u16, bool),
    Wheel(i16, bool),
    Magnify(u8, i16),
    Delta(i16, i16),
    Release,
    Pen(g::Pen),
    Confirmed(g::Point),
    RightClick(g::Point),
    Keyboard,
    PinchEnded,
}
// Distinguish a gesture arm from a VKBM Medium cue until the frame is drained.
const HOLD_ARM: u8 = 6;

pub(super) struct Surface {
    view: g::View,
    vkbm_rect: VkbmRect,
    density: f32,
    gesture: g::Gesture,
    virtual_kbm: Option<vk::Engine>,
    claimed: u16,
    observed: u16,
    fence: bool,
    pen_active: bool,
    clock: u64,
    cue: u8,
    last_arm_cue: bool,
    pub(super) probe_blocked: bool,
    testing: bool,
    hold: Option<g::Point>,
    events: VecDeque<Event>,
    retiring: Option<Arc<()>>,
}

impl Surface {
    pub fn new(c: Config) -> Result<Self, i32> {
        let rect = validate_geometry(c.view, c.vkbm_rect)?;
        if !(c.density.is_finite() && c.density > 0.)
            || ![c.slop, c.pinch_slop].into_iter().all(|s| s.is_finite() && s >= 0.)
            || c.profile
                .as_ref()
                .is_some_and(|p| p.landscape.len() > vk::MAX_CONTROLS || p.portrait.len() > vk::MAX_CONTROLS)
        {
            return Err(RC_ERR_INVALID_ARG);
        }
        let view = rect.viewport(c.density);
        Ok(Self {
            view: c.view,
            vkbm_rect: rect,
            density: c.density,
            gesture: g::Gesture::new(c.mode, c.slop, c.pinch_slop),
            virtual_kbm: c.profile.map(|p| vk::Engine::new(p, view, c.testing, super::vkbm::turbo_jitter(c.jitter_seed))),
            claimed: 0,
            observed: 0,
            fence: false,
            pen_active: false,
            clock: 0,
            cue: 0,
            last_arm_cue: false,
            probe_blocked: c.probe_blocked,
            testing: c.testing,
            hold: None,
            events: VecDeque::new(),
            retiring: None,
        })
    }
    pub fn update_view(&mut self, view: g::View, rect: Option<VkbmRect>, send: &mut dyn FnMut(Event)) -> Result<(), i32> {
        let rect = validate_geometry(view, rect)?;
        if let Some(k) = &mut self.virtual_kbm {
            let local_shift_px = vk::Point(
                (self.vkbm_rect.x - rect.x) * self.density,
                (self.vkbm_rect.y - rect.y) * self.density,
            );
            k.set_viewport(rect.viewport(self.density), local_shift_px);
            Self::drain(k, &mut self.cue, send);
        }
        self.view = view;
        self.vkbm_rect = rect;
        Ok(())
    }
    pub fn brake(&mut self, send: &mut dyn FnMut(Event)) {
        self.gesture.brake(&mut |a| Self::apply(&mut self.view, &mut self.cue, &mut self.hold, a, send));
    }
    pub fn set_input_scales(&mut self, (scroll, cursor): (f32, f32)) {
        self.gesture.set_scroll_scale(scroll);
        self.gesture.set_trackpad_sensitivity(cursor);
    }
    pub fn cursor(&mut self, x: f32, y: f32) {
        self.view.cursor = g::Point::new(x, y);
    }
    pub fn snapshot(&self) -> serde_json::Value {
        let mut snapshot = super::vkbm::snapshot(self.virtual_kbm.as_ref().map(vk::Engine::snapshot));
        snapshot["cursor"] = serde_json::json!(self.view.cursor);
        snapshot["pending_hold"] = serde_json::json!(self.gesture.pending_hold());
        snapshot["hold_cue"] = serde_json::json!(self.last_arm_cue);
        snapshot["hold"] = serde_json::json!(self.hold);
        snapshot["direct_drag"] = serde_json::json!(self.gesture.direct_drag());
        snapshot
    }
    pub fn cursor_action(&mut self, ms: i64, action: CursorAction, send: &mut dyn FnMut(Event)) -> Result<(), i32> {
        let t = self.time(ms)?;
        let k = self.virtual_kbm.as_mut().ok_or(super::RC_ERR_REJECTED)?;
        match action {
            CursorAction::Toggle => k.toggle_cursor(t),
            CursorAction::Relative(on) => k.remote_relative(on, t),
        }
        Self::drain(k, &mut self.cue, send);
        Ok(())
    }
    fn time(&mut self, ms: i64) -> Result<u64, i32> {
        let t = u64::try_from(ms).map_err(|_| RC_ERR_INVALID_ARG)?;
        if t < self.clock {
            return Err(RC_ERR_INVALID_ARG);
        }
        self.clock = t;
        Ok(t)
    }
    fn apply(view: &mut g::View, cue: &mut u8, hold: &mut Option<g::Point>, a: g::Action, send: &mut dyn FnMut(Event)) {
        let pos =
            |p: g::Point| ((p.x * 65535.).round() as u16, (p.y * 65535.).round() as u16);
        match a {
            g::Action::Click { kind, at } => {
                let right = matches!(kind, g::Click::Right | g::Click::LongPressRight);
                if kind != g::Click::LongPressRight { *cue = 5; }
                let button = u8::from(right);
                send(Event::Down(button, Some(pos(at))));
                if kind == g::Click::ConfirmedTap {
                    send(Event::Confirmed(at));
                } else {
                    send(Event::Up(button));
                    if right {
                        send(Event::RightClick(at));
                    }
                }
            }
            g::Action::Cursor(p) => {
                view.cursor = p;
                let (x, y) = pos(p);
                send(Event::Move(x, y))
            }
            g::Action::LeftDown(p) => { *cue = 5; send(Event::Down(0, Some(pos(p)))); }
            g::Action::LeftUp => send(Event::Up(0)),
            g::Action::Wheel { units, horizontal } => {
                send(Event::Wheel(units.clamp(-32768, 32767) as i16, horizontal))
            }
            g::Action::Magnify { phase, delta } => {
                use rc_proto::proto::*;
                let phase = match phase {
                    g::MagnifyPhase::Began => MAGNIFY_BEGAN,
                    g::MagnifyPhase::Changed => MAGNIFY_CHANGED,
                    g::MagnifyPhase::Ended => MAGNIFY_ENDED,
                    g::MagnifyPhase::Cancelled => MAGNIFY_CANCELLED,
                };
                send(Event::Magnify(phase, delta));
            }
            g::Action::Shortcut(shortcut) => {
                use g::SwipeShortcut::*;
                let codes: &[u16] = match shortcut {
                    TaskView => &[0xE05B, 0x000F],
                    ShowDesktop => &[0xE05B, 0x0020],
                    SwitchAppNext => &[0x0038, 0x000F],
                    SwitchAppPrev => &[0x0038, 0x002A, 0x000F],
                    DesktopNext => &[0x001D, 0xE05B, 0xE04D],
                    DesktopPrev => &[0x001D, 0xE05B, 0xE04B],
                };
                *cue = 5;
                for &code in codes { send(Event::Key(code, true)); }
                for &code in codes.iter().rev() { send(Event::Key(code, false)); }
            }
            g::Action::Viewport { pan, zoom } => {
                view.pan = pan;
                view.zoom = zoom
            }
            g::Action::ToggleKeyboard => { *cue = 5; send(Event::Keyboard); }
            g::Action::Hold(p) => {
                *hold = p;
                if p.is_some() { *cue = HOLD_ARM; }
            }
            g::Action::Pen(p) => send(Event::Pen(p)),
            g::Action::PinchEnded => send(Event::PinchEnded),
        }
    }
    fn drain(k: &mut vk::Engine, cue: &mut u8, send: &mut dyn FnMut(Event)) {
        for e in k.take_effects() {
            match e {
                vk::Effect::Button(b, d) => {
                    let b = match b {
                        vk::Button::Left => 0,
                        vk::Button::Right => 1,
                        vk::Button::Middle => 2,
                    };
                    send(if d { Event::Down(b, None) } else { Event::Up(b) });
                }
                vk::Effect::Key(s, d) => send(Event::Key(s, d)),
                vk::Effect::Wheel(w) => send(Event::Wheel(w, false)),
                vk::Effect::Motion(x, y) => send(Event::Delta(x, y)),
                vk::Effect::ReleaseAll => send(Event::Release),
                vk::Effect::Haptic(_, level) => *cue = super::vkbm::haptic_cue(level),
            }
        }
    }
    pub fn cancel(&mut self, send: &mut dyn FnMut(Event)) {
        self.gesture
            .cancel(&mut |a| Self::apply(&mut self.view, &mut self.cue, &mut self.hold, a, send));
        if let Some(k) = &mut self.virtual_kbm {
            k.release_mappings();
            Self::drain(k, &mut self.cue, send);
        }
        self.claimed = 0;
        self.observed = 0;
        self.fence = false;
        self.pen_active = false;
    }
    pub fn touch(
        &mut self,
        frame: &TouchFrame,
        ms: i64,
        send: &mut dyn FnMut(Event),
    ) -> Result<(), i32> {
        let t = self.time(ms)?;
        if frame
            .contacts()
            .iter()
            .any(|c| c.phase == TouchPhase::Cancel)
        {
            self.cancel(send);
            return Ok(());
        }
        if self.pen_active {
            self.fence = frame.contacts().iter().any(|c| c.phase != TouchPhase::Up);
            return Ok(());
        }
        let mut pressed = Vec::new();
        let mut lifted = Vec::new();
        let mut live = 0;
        let mut active = [0i64; rc_proto::proto::MAX_TOUCH_CONTACTS];
        let mut n = 0;
        for c in frame.contacts() {
            let id = i64::from(c.id);
            let bit = 1u16 << c.id;
            let p = g::Point::new(
                f32::from(c.x) * self.view.size.x / 65535.,
                f32::from(c.y) * self.view.size.y / 65535.,
            );
            if c.phase != TouchPhase::Up {
                live |= bit;
                active[n] = id;
                n += 1;
            }
            let mut claim = self.claimed & bit != 0;
            if let Some(k) = &mut self.virtual_kbm {
                let rect = self.vkbm_rect;
                let px = vk::Point((p.x - rect.x) * self.density, (p.y - rect.y) * self.density);
                let d = match c.phase {
                    TouchPhase::Down if (rect.x..=rect.x + rect.width).contains(&p.x)
                        && (rect.y..=rect.y + rect.height).contains(&p.y) => k.down(id, px, t),
                    TouchPhase::Down => vk::Disposition::Pass,
                    TouchPhase::Move => k.moved(id, px, t),
                    TouchPhase::Up => k.up(id, px, t),
                    TouchPhase::Cancel => unreachable!(),
                };
                claim |= d == vk::Disposition::Claim;
                if claim && self.observed & bit != 0 {
                    self.gesture
                        .cancel(&mut |a| Self::apply(&mut self.view, &mut self.cue, &mut self.hold, a, send));
                    self.fence = true;
                }
                if d == vk::Disposition::Observe {
                    self.observed |= bit
                }
                Self::drain(k, &mut self.cue, send);
            }
            if claim {
                self.claimed |= bit;
            } else {
                let c2 = g::Contact { id, pos: p };
                if c.phase == TouchPhase::Up {
                    lifted.push(c2)
                } else {
                    pressed.push(c2)
                }
            }
        }
        if let Some(k) = &mut self.virtual_kbm {
            k.sync_active(&active[..n]);
            Self::drain(k, &mut self.cue, send);
        }
        self.claimed &= live;
        self.observed &= live;
        if !self.testing && !self.fence {
            self.gesture
                .touch(t, &pressed, &lifted, self.view, &mut |a| {
                    Self::apply(&mut self.view, &mut self.cue, &mut self.hold, a, send)
                });
        }
        if live == 0 {
            self.fence = false
        }
        Ok(())
    }
    pub fn pen(&mut self, p: g::Pen, ms: i64, send: &mut dyn FnMut(Event)) -> Result<(), i32> {
        self.time(ms)?;
        if self.testing { return Ok(()); }
        if p.phase == g::PenPhase::Down && !self.pen_active {
            if let Some(k) = &mut self.virtual_kbm {
                k.release_mappings();
                Self::drain(k, &mut self.cue, send);
            }
            self.pen_active = true;
            self.fence = self.claimed | self.observed != 0;
            self.claimed = 0;
            self.observed = 0;
        } else if matches!(p.phase, g::PenPhase::Up | g::PenPhase::Cancel) {
            self.pen_active = false;
        }
        self.gesture.stylus(p, &mut |a| {
            Self::apply(&mut self.view, &mut self.cue, &mut self.hold, a, send)
        });
        Ok(())
    }
    pub fn tick(&mut self, ms: i64, send: &mut dyn FnMut(Event)) -> Result<RcFrameEffects, i32> {
        let t = self.time(ms)?;
        self.gesture.tick(t, self.view, &mut |a| {
            Self::apply(&mut self.view, &mut self.cue, &mut self.hold, a, send)
        });
        let mut deadline = self.gesture.next_deadline();
        if let Some(k) = &mut self.virtual_kbm {
            k.tick(t);
            Self::drain(k, &mut self.cue, send);
            deadline = deadline.into_iter().chain(k.next_deadline()).min();
        }
        let cue = std::mem::take(&mut self.cue);
        self.last_arm_cue = cue == HOLD_ARM;
        Ok(RcFrameEffects {
            viewport_scale: self.view.zoom,
            viewport_pan_x: self.view.pan.x,
            viewport_pan_y: self.view.pan.y,
            haptics_cue: if self.last_arm_cue { 2 } else { cue },
            wants_vsync: u8::from(self.gesture.wants_vsync()),
            _pad: [0; 2],
            next_deadline_ms: deadline.map_or(0, |d| d as i64),
        })
    }
}

pub(super) trait WireSink {
    fn mouse_move(&mut self, x: u16, y: u16);
    fn mouse_button(&mut self, button: u8, down: bool);
    fn ime_tap_up(&mut self, seq: u32);
    fn key(&mut self, scan: u16, down: bool);
    fn wheel(&mut self, units: i16, horizontal: bool);
    fn magnify(&mut self, phase: u8, delta: i16);
    fn mouse_delta(&mut self, dx: i16, dy: i16);
    fn release_input(&mut self);
    fn pen(&mut self, p: g::Pen);
}

struct EngineSink<'a>(&'a super::Engine, u64);

impl WireSink for EngineSink<'_> {
    fn mouse_move(&mut self, x: u16, y: u16) {
        self.0.send_session_mouse_move(self.1, x, y);
    }
    fn mouse_button(&mut self, button: u8, down: bool) {
        self.0.send_session_mouse_button(self.1, button, down);
    }
    fn ime_tap_up(&mut self, seq: u32) {
        self.0.ime_tap_up(self.1, seq);
    }
    fn key(&mut self, scan: u16, down: bool) {
        self.0.send_session_key(self.1, scan, down);
    }
    fn wheel(&mut self, units: i16, horizontal: bool) {
        self.0.send_session_wheel(self.1, units, horizontal);
    }
    fn magnify(&mut self, phase: u8, delta: i16) {
        self.0.send_session_magnify(self.1, phase, delta);
    }
    fn mouse_delta(&mut self, dx: i16, dy: i16) {
        self.0.send_session_mouse_delta(self.1, dx, dy);
    }
    fn release_input(&mut self) {
        self.0.release_session_input(self.1);
    }
    fn pen(&mut self, p: g::Pen) {
        let phase = match p.phase {
            g::PenPhase::Down => 1,
            g::PenPhase::Move => 2,
            g::PenPhase::Up => 3,
            g::PenPhase::Cancel => 4,
        };
        self.0.send_session_pen(
            self.1,
            phase,
            (p.at.x * 65535.).round() as u16,
            (p.at.y * 65535.).round() as u16,
            (p.pressure * 1024.).round() as u16,
            p.tilt_x as i8,
            p.tilt_y as i8,
            p.flags,
        );
    }
}

impl Event {
    pub(super) fn send(
        self,
        sink: &mut dyn WireSink,
        token: u64,
        input: &mut super::input::Input,
        probe_blocked: bool,
        ui: &mut Vec<serde_json::Value>,
    ) {
        match self {
            Self::Move(x, y) => sink.mouse_move(x, y),
            Self::Down(b, at) => {
                input.promote_pointer_modifiers(|s, d| sink.key(s, d));
                if let Some((x, y)) = at { sink.mouse_move(x, y); }
                sink.mouse_button(b, true);
            }
            Self::Up(b) => sink.mouse_button(b, false),
            Self::Key(s, d) => sink.key(s, d),
            Self::Wheel(w, h) => {
                input.promote_pointer_modifiers(|s, d| sink.key(s, d));
                sink.wheel(w, h);
            }
            Self::Magnify(phase, delta) => sink.magnify(phase, delta),
            Self::Delta(x, y) => sink.mouse_delta(x, y),
            Self::Release => sink.release_input(),
            Self::Pen(p) => sink.pen(p),
            Self::Confirmed(p) => {
                let seq = if probe_blocked { None } else { input.confirm_tap(p.x, p.y) };
                if let Some(seq) = seq {
                    sink.ime_tap_up(seq);
                } else {
                    sink.mouse_button(0, false);
                }
                ui.push(serde_json::json!({"token":token,"op":"confirmed_tap","x":p.x,"y":p.y,"seq":seq}));
            }
            Self::RightClick(p) => ui.push(serde_json::json!({"token":token,"op":"click_feedback","button":1,"x":p.x,"y":p.y})),
            Self::PinchEnded => ui.push(serde_json::json!({"token":token,"op":"pinch_ended"})),
            Self::Keyboard => ui.push(serde_json::json!({"token":token,"op":"toggle_keyboard"})),
        }
    }
}

impl super::SessionCore {
    pub(super) fn stop_surface(&mut self, eng: &super::Engine) {
        if let Some(mut s) = self.surface.take() {
            let mut sink = EngineSink(eng, self.token);
            let token = self.token;
            let input = &mut self.input;
            s.cancel(&mut |e| e.send(&mut sink, token, input, true, &mut Vec::new()));
        }
    }
}

pub(super) fn route<T>(
    token: u64,
    unbound: Option<T>,
    f: impl FnOnce(&mut Surface, &mut dyn FnMut(Event)) -> Result<T, i32>,
) -> Result<T, i32> {
    super::with_runtime(|rt| {
        let lock = || super::input_guard(rt.callback.session_guard(&rt.engine, token), rt.engine.in_foreground());
        route_with(token, unbound, f, lock, &mut EngineSink(&rt.engine, token), |patch| {
            rt.callback.emit_patch(super::RC_DOMAIN_INPUT, &patch.to_string());
        })
    }).ok_or(super::RC_ERR_NOT_INIT)?
}

pub(super) fn route_with<'a, T>(
    token: u64,
    unbound: Option<T>,
    f: impl FnOnce(&mut Surface, &mut dyn FnMut(Event)) -> Result<T, i32>,
    lock: impl Fn() -> Result<MutexGuard<'a, super::SessionCore>, i32>,
    sink: &mut dyn WireSink,
    mut patch: impl FnMut(serde_json::Value),
) -> Result<T, i32> {
    let mut core = lock()?;
    let Some(surface) = core.surface.as_mut() else {
        return unbound.ok_or(super::RC_ERR_REJECTED);
    };
    let mut events = std::mem::take(&mut surface.events);
    let result = f(surface, &mut |e| events.push_back(e));
    surface.events = events;
    if surface.retiring.is_some() { return result; } // The outer call drains reentrant input in order.

    let mut ui = Vec::new();
    while let Some(e) = core.surface.as_mut().unwrap().events.pop_front() {
        if matches!(e, Event::Down(..) | Event::Pen(g::Pen { phase: g::PenPhase::Down, .. })) {
            let click = Arc::new(());
            core.surface.as_mut().unwrap().retiring = Some(click.clone());
            drop(core);
            patch(serde_json::json!({"token":token,"op":"retire_preedit"}));
            core = lock()?;
            // A callback can unbind, rebind or lock the session. Never replay into its replacement.
            let surface = core.surface.as_mut().ok_or(super::RC_ERR_REJECTED)?;
            if !surface.retiring.as_ref().is_some_and(|id| Arc::ptr_eq(id, &click)) {
                return Err(super::RC_ERR_REJECTED);
            }
            surface.retiring = None;
        }
        let probe_blocked = core.surface.as_ref().unwrap().probe_blocked;
        e.send(sink, token, &mut core.input, probe_blocked, &mut ui);
    }
    drop(core);
    ui.into_iter().for_each(patch);
    result
}
