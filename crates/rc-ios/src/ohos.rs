use std::{
    ffi::{c_char, c_void},
    sync::{OnceLock, RwLock},
};

use super::{cs, ffi, get_engine, rstr};

/// Starts the engine using an authenticated seed already unwrapped by HarmonyOS.
///
/// # Safety
/// The string and callback requirements are the same as `rc_init`. `seed` must
/// point to `len` readable bytes and remain valid for the duration of the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ohos_init_with_identity(
    files_dir: *const c_char,
    device_name: *const c_char,
    callbacks: super::RcCallbacks,
    seed: *const u8,
    len: usize,
) -> *mut c_char {
    ffi(|| super::out("Engine initialization panicked"), || {
        if seed.is_null() || len != 32 || files_dir.is_null() {
            return super::out("Invalid device identity or directory");
        }
        let identity = unsafe { &*seed.cast::<[u8; 32]>() };
        unsafe { super::init_engine(files_dir, device_name, callbacks, Some(identity)) }
    })
}

/// HarmonyOS-only extended callbacks matching Android capabilities without altering `RcCallbacks`.
#[repr(C)]
#[derive(Clone, Copy)]
pub struct OhosExtCallbacks {
    pub ctx: *mut c_void,
    pub on_touch_capability: Option<extern "C" fn(ctx: *mut c_void, session_token: u64, supported: bool)>,
    pub on_ime_capability: Option<extern "C" fn(ctx: *mut c_void, session_token: u64, supported: bool)>,
    pub on_ime_target: Option<extern "C" fn(ctx: *mut c_void, session_token: u64, seq: u32, field: u32)>,
    pub on_relative_mouse: Option<extern "C" fn(ctx: *mut c_void, session_token: u64, active: bool)>,
    pub on_gamepad_rumble: Option<extern "C" fn(ctx: *mut c_void, session_token: u64, slot: i32, large_motor: i32, small_motor: i32)>,
    pub on_gamepad_driver_status: Option<extern "C" fn(ctx: *mut c_void, session_token: u64, status: i32, error: *const c_char)>,
    pub on_lock_state: Option<extern "C" fn(ctx: *mut c_void, session_token: u64, locked: bool, can_unlock: bool)>,
    pub on_unlock_result: Option<extern "C" fn(ctx: *mut c_void, session_token: u64, ok: bool, reason: u8)>,
}

impl Default for OhosExtCallbacks {
    fn default() -> Self {
        Self {
            ctx: std::ptr::null_mut(),
            on_touch_capability: None,
            on_ime_capability: None,
            on_ime_target: None,
            on_relative_mouse: None,
            on_gamepad_rumble: None,
            on_gamepad_driver_status: None,
            on_lock_state: None,
            on_unlock_result: None,
        }
    }
}

unsafe impl Send for OhosExtCallbacks {}
unsafe impl Sync for OhosExtCallbacks {}

static EXT_CALLBACKS: OnceLock<RwLock<OhosExtCallbacks>> = OnceLock::new();

fn ext_slot() -> &'static RwLock<OhosExtCallbacks> {
    EXT_CALLBACKS.get_or_init(|| RwLock::new(OhosExtCallbacks::default()))
}

fn current_ext() -> OhosExtCallbacks {
    *ext_slot().read().unwrap_or_else(|e| e.into_inner())
}

pub(crate) fn dispatch_touch_capability(token: u64, supported: bool) {
    let cb = current_ext();
    if let Some(f) = cb.on_touch_capability {
        f(cb.ctx, token, supported);
    }
}

pub(crate) fn dispatch_ime_capability(token: u64, supported: bool) {
    let cb = current_ext();
    if let Some(f) = cb.on_ime_capability {
        f(cb.ctx, token, supported);
    }
}

pub(crate) fn dispatch_ime_target(token: u64, seq: u32, field: u32) {
    let cb = current_ext();
    if let Some(f) = cb.on_ime_target {
        f(cb.ctx, token, seq, field);
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn ohos_ime_tap_up(session_token: u64, seq: u32) {
    ffi(|| (), || {
        if let Some(engine) = get_engine() {
            engine.ime_tap_up(session_token, seq);
        }
    });
}

pub(crate) fn dispatch_relative_mouse(token: u64, active: bool) {
    let cb = current_ext();
    if let Some(f) = cb.on_relative_mouse {
        f(cb.ctx, token, active);
    }
}

pub(crate) fn dispatch_gamepad_rumble(token: u64, slot: i32, large_motor: i32, small_motor: i32) {
    let cb = current_ext();
    if let Some(f) = cb.on_gamepad_rumble {
        f(cb.ctx, token, slot, large_motor, small_motor);
    }
}

pub(crate) fn dispatch_gamepad_driver_status(token: u64, status: i32, error: &str) {
    let cb = current_ext();
    if let Some(f) = cb.on_gamepad_driver_status {
        let e = cs(error);
        f(cb.ctx, token, status, e.as_ptr());
    }
}

pub(crate) fn dispatch_lock_state(token: u64, locked: bool, can_unlock: bool) {
    let cb = current_ext();
    if let Some(f) = cb.on_lock_state {
        f(cb.ctx, token, locked, can_unlock);
    }
}

pub(crate) fn dispatch_unlock_result(token: u64, ok: bool, reason: u8) {
    let cb = current_ext();
    if let Some(f) = cb.on_unlock_result {
        f(cb.ctx, token, ok, reason);
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn ohos_set_ext_callbacks(callbacks: OhosExtCallbacks) {
    ffi(|| (), || {
        *ext_slot().write().unwrap_or_else(|e| e.into_inner()) = callbacks;
    });
}

#[unsafe(no_mangle)]
pub extern "C" fn ohos_set_hevc_supported(supported: bool) {
    ffi(|| (), || {
        if let Some(engine) = get_engine() {
            engine.set_hevc_supported(supported);
        }
    });
}

#[unsafe(no_mangle)]
pub extern "C" fn ohos_fallback_to_h264(token: u64) -> bool {
    ffi(|| false, || get_engine().is_some_and(|engine| engine.fallback_to_h264(token)))
}

/// # Safety
/// `id` must be a valid NUL-terminated UTF-8 string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ohos_set_monitor_dpi(id: *const c_char, dpi: i32) {
    ffi(|| (), || {
        let id = unsafe { rstr(id) };
        if let (Some(eng), Ok(dpi)) = (get_engine(), u16::try_from(dpi)) {
            eng.set_monitor_dpi(id, dpi);
        }
    });
}

/// # Safety
/// `id_hex` must be a valid NUL-terminated UTF-8 string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ohos_set_remember_monitor_dpi(id_hex: *const c_char, session_token: u64, enabled: bool) {
    ffi(|| (), || {
        let id = unsafe { rstr(id_hex) };
        if let Some(eng) = get_engine() {
            eng.set_remember_monitor_dpi(&id, session_token, enabled);
        }
    });
}

#[unsafe(no_mangle)]
pub extern "C" fn ohos_microphone_state(token: u64) -> u8 {
    ffi(|| 0, || get_engine().map_or(0, |e| e.microphone_state(token)))
}

#[unsafe(no_mangle)]
pub extern "C" fn ohos_set_microphone(token: u64, enabled: bool) -> bool {
    ffi(|| false, || get_engine().is_some_and(|e| e.set_microphone(token, enabled)))
}

/// # Safety
/// `samples` points to a borrowed, aligned 20 ms mono PCM frame for the duration of this call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ohos_push_microphone_pcm(token: u64, samples: *const i16, count: usize) -> bool {
    ffi(|| false, || {
        if count != 960 || samples.is_null() || !samples.is_aligned() {
            return false;
        }
        let pcm = unsafe { std::slice::from_raw_parts(samples, count) };
        get_engine().is_some_and(|e| e.push_microphone_pcm(token, pcm))
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn ohos_move_window_to_monitor(hwnd: u64, monitor: i32) {
    ffi(|| (), || {
        if let Some(eng) = get_engine() {
            eng.move_window_to_monitor(hwnd, monitor.clamp(0, 255) as u8);
        }
    });
}

/// # Safety
/// `secret` must be a valid NUL-terminated UTF-8 string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ohos_send_unlock(secret: *const c_char, is_pin: bool, auto: bool) {
    ffi(|| (), || {
        let s = unsafe { rstr(secret) };
        if !s.is_empty() && let Some(eng) = get_engine() {
            eng.send_unlock(s, is_pin, auto);
        }
    });
}

/// # Safety
/// `words` must point to at least `len` readable `i32` values when `len > 0`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ohos_send_touch_frame(words: *const i32, len: usize) {
    ffi(|| (), || {
        use rc_proto::proto::{MAX_TOUCH_CONTACTS, TouchContact, TouchFrame};
        if words.is_null() || len == 0 || len > MAX_TOUCH_CONTACTS * 4 || !len.is_multiple_of(4) {
            return;
        }
        let slice = unsafe { std::slice::from_raw_parts(words, len) };
        let mut contacts = Vec::with_capacity(len / 4);
        for v in slice.chunks_exact(4) {
            let (Ok(id), Ok(raw_phase), Ok(x), Ok(y)) =
                (u8::try_from(v[0]), u8::try_from(v[1]), u16::try_from(v[2]), u16::try_from(v[3]))
            else {
                return;
            };
            let Ok(phase) = raw_phase.try_into() else { return };
            contacts.push(TouchContact { id, phase, x, y });
        }
        if let (Ok(frame), Some(eng)) = (TouchFrame::new(contacts), get_engine()) {
            eng.send_touch_frame(frame);
        }
    });
}

#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub extern "C" fn ohos_send_gamepad_state(
    slot: i32,
    active_mask: i32,
    buttons: i32,
    lt: i32,
    rt: i32,
    lx: i32,
    ly: i32,
    rx: i32,
    ry: i32,
) {
    ffi(|| (), || {
        if let Some(eng) = get_engine() {
            eng.send_gamepad_state(rc_proto::proto::GamepadState {
                slot: slot.clamp(0, 3) as u8,
                active_mask: active_mask.clamp(0, 0x0F) as u8,
                buttons: buttons.clamp(0, u16::MAX as i32) as u16,
                lt: lt.clamp(0, u8::MAX as i32) as u8,
                rt: rt.clamp(0, u8::MAX as i32) as u8,
                lx: lx.clamp(i16::MIN as i32, i16::MAX as i32) as i16,
                ly: ly.clamp(i16::MIN as i32, i16::MAX as i32) as i16,
                rx: rx.clamp(i16::MIN as i32, i16::MAX as i32) as i16,
                ry: ry.clamp(i16::MIN as i32, i16::MAX as i32) as i16,
            });
        }
    });
}

#[unsafe(no_mangle)]
pub extern "C" fn ohos_install_gamepad_driver() {
    ffi(|| (), || {
        if let Some(eng) = get_engine() {
            eng.install_gamepad_driver();
        }
    });
}

/// # Safety
/// `id_hex` must be a valid NUL-terminated UTF-8 string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ohos_set_auto_privacy_session(id_hex: *const c_char, session_token: u64, on: bool) {
    ffi(|| (), || {
        let id = unsafe { rstr(id_hex) };
        if let Some(eng) = get_engine() {
            eng.set_session_auto_privacy(&id, session_token, on);
        }
    });
}

/// # Safety
/// `id_hex` must be a valid NUL-terminated UTF-8 string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ohos_set_lock_on_disconnect(id_hex: *const c_char, session_token: u64, on: bool) {
    ffi(|| (), || {
        let id = unsafe { rstr(id_hex) };
        if let Some(eng) = get_engine() {
            eng.set_lock_on_disconnect(&id, session_token, on);
        }
    });
}

/// # Safety
/// `id_hex` must be a valid NUL-terminated UTF-8 string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ohos_send_lock_on_disconnect(id_hex: *const c_char, session_token: u64, on: bool) {
    ffi(|| (), || {
        let id = unsafe { rstr(id_hex) };
        if let Some(eng) = get_engine() {
            eng.send_lock_on_disconnect(&id, session_token, on);
        }
    });
}

/// Decodes a canonical `rcet1:` EasyTier room code into `{"n":...,"s":...,"p":[...]}`.
/// Returns an owned string (empty if invalid); free with `rc_string_free`.
///
/// # Safety
/// `code` must be a valid NUL-terminated UTF-8 string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ohos_decode_room(code: *const c_char) -> *mut c_char {
    ffi(
        || cs("").into_raw(),
        || {
            let code = unsafe { rstr(code) };
            let json = rc_mobile::easytier_plugin::decode_room(&code)
                .ok()
                .and_then(|r| serde_json::to_string(&r).ok())
                .unwrap_or_default();
            cs(&json).into_raw()
        },
    )
}

/// Applies or clears (`code == ""`) the active EasyTier room on the mobile engine.
///
/// # Safety
/// `code` must be a valid NUL-terminated UTF-8 string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn ohos_set_easytier(code: *const c_char) -> bool {
    ffi(
        || false,
        || {
            let code = unsafe { rstr(code) };
            get_engine().is_some_and(|eng| eng.set_easytier(&code).is_ok())
        },
    )
}

/// Reports whether the bundled `librc_easytier.so` plugin can be loaded on this build.
#[unsafe(no_mangle)]
pub extern "C" fn ohos_easytier_available() -> bool {
    ffi(|| false, rc_mobile::easytier_plugin::Api::is_available)
}
