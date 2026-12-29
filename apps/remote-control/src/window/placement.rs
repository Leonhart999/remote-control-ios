use std::{path::PathBuf, sync::Mutex};

use windows::Win32::{
    Foundation::{HWND, LPARAM, POINT, RECT, WPARAM},
    Graphics::Gdi::{GetMonitorInfoW, MONITOR_DEFAULTTONEAREST, MONITORINFO, MonitorFromPoint, MonitorFromRect, MonitorFromWindow},
    System::Threading::{AttachThreadInput, GetCurrentThreadId},
    UI::{
        HiDpi::{GetDpiForMonitor, GetDpiForSystem, GetDpiForWindow, MDT_EFFECTIVE_DPI},
        Input::KeyboardAndMouse::{GetFocus, SetFocus},
        WindowsAndMessaging::*,
    },
};

use crate::{log, vp::letterbox};

use super::{WM_APP_FULLSCREEN, hwnd, install_hook, picture, pinned_display, refresh_cursor, set_focused};

/// Per-device viewer window placement kept in `%APPDATA%\remote-control\window.txt`:
/// `<device_id>\t<left>\t<top>\t<right>\t<bottom>\t<maximized 0|1>\t<fullscreen 0|1>`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct WindowPref {
    left: i32,
    top: i32,
    right: i32,
    bottom: i32,
    maximized: bool,
    fullscreen: bool,
}

const MIN_SAVED_WIN_W: i32 = 320;
const MIN_SAVED_WIN_H: i32 = 240;

pub(super) struct PlacementState {
    pref_device: Mutex<Option<String>>,
    /// Where the window was before it filled its display.
    full_wp: Mutex<Option<WINDOWPLACEMENT>>,
}

impl PlacementState {
    pub(super) const fn new() -> Self {
        Self { pref_device: Mutex::new(None), full_wp: Mutex::new(None) }
    }

    pub(super) fn clone_full_wp(&self) -> Option<WINDOWPLACEMENT> {
        *self.full_wp.lock().unwrap_or_else(|e| e.into_inner())
    }

    pub(super) fn set_full_wp(&self, wp: Option<WINDOWPLACEMENT>) {
        *self.full_wp.lock().unwrap_or_else(|e| e.into_inner()) = wp;
    }
}

fn window_pref_path() -> PathBuf {
    crate::quality::current().prefs.with_file_name("window.txt")
}

fn active_window_pref_device() -> Option<String> {
    if cfg!(feature = "preview") {
        return None;
    }
    let device = crate::quality::current_device_id().filter(|d| !d.is_empty() && d != "preview-device")?;
    // A popped-out window remembers its own place, per display it shows.
    Some(match pinned_display() {
        Some(display) => format!("{device}#{display}"),
        None => device,
    })
}

fn parse_window_pref_line(line: &str) -> Option<(&str, WindowPref)> {
    let f: Vec<&str> = line.trim_end().split('\t').collect();
    if (f.len() != 6 && f.len() != 7) || f[0].is_empty() {
        return None;
    }
    let left: i32 = f[1].parse().ok()?;
    let top: i32 = f[2].parse().ok()?;
    let right: i32 = f[3].parse().ok()?;
    let bottom: i32 = f[4].parse().ok()?;
    let maximized = match f[5] {
        "0" => false,
        "1" => true,
        _ => return None,
    };
    let fullscreen = match f.get(6).copied() {
        None | Some("0") => false,
        Some("1") => true,
        _ => return None,
    };
    if right - left < MIN_SAVED_WIN_W || bottom - top < MIN_SAVED_WIN_H {
        return None;
    }
    Some((f[0], WindowPref { left, top, right, bottom, maximized, fullscreen }))
}

fn format_window_pref_line(device: &str, p: WindowPref) -> String {
    format!(
        "{device}\t{}\t{}\t{}\t{}\t{}\t{}",
        p.left, p.top, p.right, p.bottom, p.maximized as u8, p.fullscreen as u8
    )
}

fn load_window_pref_from(path: &std::path::Path, device: &str) -> Option<WindowPref> {
    let text = std::fs::read_to_string(path).ok()?;
    text.lines().filter_map(parse_window_pref_line).find(|(d, _)| *d == device).map(|(_, p)| p)
}

fn load_window_pref(device: &str) -> Option<WindowPref> {
    load_window_pref_from(&window_pref_path(), device)
}

fn save_window_pref_to(path: &std::path::Path, device: &str, pref: WindowPref) {
    if device.is_empty() || pref.right - pref.left < MIN_SAVED_WIN_W || pref.bottom - pref.top < MIN_SAVED_WIN_H {
        return;
    }
    let res = crate::store::update_locked(path, |current| {
        let mut entries: Vec<(String, WindowPref)> = current
            .map(|text| {
                text.lines()
                    .filter_map(parse_window_pref_line)
                    .map(|(d, p)| (d.to_string(), p))
                    .collect()
            })
            .unwrap_or_default();
        if let Some((_, existing)) = entries.iter_mut().find(|(d, _)| d == device) {
            if *existing == pref {
                return None;
            }
            *existing = pref;
        } else {
            entries.push((device.to_string(), pref));
        }
        let mut out = String::new();
        for (d, p) in entries {
            out.push_str(&format_window_pref_line(&d, p));
            out.push('\n');
        }
        Some(out.into_bytes())
    });
    if let Err(e) = res {
        log!("window pref save: {e:#}");
    }
}

/// Clamps a saved window rectangle into `work` (the active monitor's work area)
/// so unplugging an external monitor never spawns an off-screen window.
fn clamp_rect_to_work_area(rc: RECT, work: RECT) -> RECT {
    let work_w = (work.right - work.left).max(1);
    let work_h = (work.bottom - work.top).max(1);
    let min_w = MIN_SAVED_WIN_W.min(work_w);
    let min_h = MIN_SAVED_WIN_H.min(work_h);
    let w = (rc.right - rc.left).clamp(min_w, work_w);
    let h = (rc.bottom - rc.top).clamp(min_h, work_h);
    let max_left = (work.right - w).max(work.left);
    let max_top = (work.bottom - h).max(work.top);
    let left = rc.left.clamp(work.left, max_left);
    let top = rc.top.clamp(work.top, max_top);
    RECT { left, top, right: left + w, bottom: top + h }
}

fn clamp_pref_to_nearest_monitor(pref: WindowPref) -> RECT {
    let saved = RECT { left: pref.left, top: pref.top, right: pref.right, bottom: pref.bottom };
    unsafe {
        let mon = MonitorFromRect(&saved, MONITOR_DEFAULTTONEAREST);
        let mut mi = MONITORINFO { cbSize: size_of::<MONITORINFO>() as u32, ..Default::default() };
        if GetMonitorInfoW(mon, &mut mi).as_bool() {
            return clamp_rect_to_work_area(saved, mi.rcWork);
        }
    }
    saved
}

fn parse_display_drop(value: &str) -> Option<POINT> {
    let (x, y) = value.split_once(',')?;
    Some(POINT { x: x.parse().ok()?, y: y.parse().ok()? })
}

fn rect_at_drop(point: POINT, size: (i32, i32), dpi: u32, work: RECT) -> RECT {
    let dp = crate::gdi::scale_dpi(dpi);
    let right = point.x.saturating_sub(dp(80)).saturating_add(size.0);
    let bottom = point.y.saturating_sub(dp(16)).saturating_add(size.1);
    clamp_rect_to_work_area(crate::gdi::rect(right - size.0, bottom - size.1, right, bottom), work)
}

fn scale_by_dpi(value: i32, src_dpi: u32, dst_dpi: u32) -> i32 {
    let src = if src_dpi > 0 { src_dpi } else { 96 } as i64;
    let dst = if dst_dpi > 0 { dst_dpi } else { src as u32 } as i64;
    let num = value as i64 * dst;
    let half = src / 2;
    let rounded = if num >= 0 { num + half } else { num - half };
    (rounded / src) as i32
}

fn compute_detach_rect(
    normal_size: (i32, i32),
    cursor: POINT,
    grab_offset: POINT,
    size_dpi: u32,
    grab_dpi: u32,
    target_dpi: (u32, u32),
    work: RECT,
) -> RECT {
    let size_src = if size_dpi > 0 { size_dpi } else { 96 };
    let grab_src = if grab_dpi > 0 { grab_dpi } else { 96 };
    let (target_dx, target_dy) = if target_dpi.0 > 0 && target_dpi.1 > 0 {
        target_dpi
    } else {
        (grab_src, grab_src)
    };
    let width = scale_by_dpi(normal_size.0, size_src, target_dx);
    let height = scale_by_dpi(normal_size.1, size_src, target_dy);
    let scaled_grab_x = scale_by_dpi(grab_offset.x, grab_src, target_dx);
    let scaled_grab_y = scale_by_dpi(grab_offset.y, grab_src, target_dy);
    let left = cursor.x.saturating_sub(scaled_grab_x);
    let top = cursor.y.saturating_sub(scaled_grab_y);
    clamp_rect_to_work_area(
        crate::gdi::rect(left, top, left.saturating_add(width), top.saturating_add(height)),
        work,
    )
}

pub(super) fn dpi_for_rect(rc: RECT) -> u32 {
    unsafe {
        let mon = MonitorFromRect(&rc, MONITOR_DEFAULTTONEAREST);
        let (mut dx, mut dy) = (0u32, 0u32);
        if GetDpiForMonitor(mon, MDT_EFFECTIVE_DPI, &mut dx, &mut dy).is_ok() && dx > 0 {
            return dx;
        }
        match GetDpiForSystem() {
            0 => 96,
            dpi => dpi,
        }
    }
}

pub(super) fn scaled_fallback_client(logical: (u32, u32)) -> (u32, u32) {
    let dpi = unsafe {
        match GetDpiForSystem() {
            0 => 96,
            d => d,
        }
    };
    (
        scale_by_dpi(logical.0 as i32, 96, dpi).max(1) as u32,
        scale_by_dpi(logical.1 as i32, 96, dpi).max(1) as u32,
    )
}

/// Computes the initial outer rect for a newly detached window on the monitor
/// under `cursor`, preserving the source window's restored outer size and grab
/// offset across DPI boundaries.
pub(crate) fn detach_window_rect(
    source: HWND,
    cursor: POINT,
    grab_offset: POINT,
    source_dpi: u32,
    old_fullscreen: Option<WINDOWPLACEMENT>,
) -> Option<RECT> {
    let valid_size = |rc: RECT| {
        let w = rc.right - rc.left;
        let h = rc.bottom - rc.top;
        (w > 0 && h > 0).then_some((w, h))
    };
    unsafe {
        let win_dpi = GetDpiForWindow(source);
        let grab_dpi = if win_dpi > 0 { win_dpi } else { source_dpi };
        let (normal_size, size_dpi) = old_fullscreen
            .and_then(|wp| valid_size(wp.rcNormalPosition).map(|sz| (sz, dpi_for_rect(wp.rcNormalPosition))))
            .or_else(|| {
                let mut wp = WINDOWPLACEMENT { length: size_of::<WINDOWPLACEMENT>() as u32, ..Default::default() };
                GetWindowPlacement(source, &mut wp)
                    .ok()
                    .and_then(|()| valid_size(wp.rcNormalPosition).map(|sz| (sz, dpi_for_rect(wp.rcNormalPosition))))
            })
            .or_else(|| {
                let mut rc = RECT::default();
                GetWindowRect(source, &mut rc).ok().and_then(|()| valid_size(rc).map(|sz| (sz, grab_dpi)))
            })?;
        let monitor = MonitorFromPoint(cursor, MONITOR_DEFAULTTONEAREST);
        let mut info = MONITORINFO { cbSize: size_of::<MONITORINFO>() as u32, ..Default::default() };
        if !GetMonitorInfoW(monitor, &mut info).as_bool() { return None; }
        let (mut raw_dx, mut raw_dy) = (0u32, 0u32);
        let target_dpi = if GetDpiForMonitor(monitor, MDT_EFFECTIVE_DPI, &mut raw_dx, &mut raw_dy).is_ok()
            && raw_dx > 0
            && raw_dy > 0
        {
            (raw_dx, raw_dy)
        } else {
            (0, 0)
        };
        Some(compute_detach_rect(normal_size, cursor, grab_offset, size_dpi, grab_dpi, target_dpi, info.rcWork))
    }
}

fn display_drop_rect(pref: Option<WindowPref>, default_size: (i32, i32)) -> Option<RECT> {
    pinned_display()?;
    let point = parse_display_drop(&std::env::var("RC_DISPLAY_DROP").ok()?)?;
    unsafe {
        let mon = MonitorFromPoint(point, MONITOR_DEFAULTTONEAREST);
        let mut mi = MONITORINFO { cbSize: size_of::<MONITORINFO>() as u32, ..Default::default() };
        if !GetMonitorInfoW(mon, &mut mi).as_bool() {
            return None;
        }
        let sys_dpi = match GetDpiForSystem() {
            0 => 96,
            dpi => dpi,
        };
        let (mut raw_dx, mut raw_dy) = (0u32, 0u32);
        let (dx, dy) = if GetDpiForMonitor(mon, MDT_EFFECTIVE_DPI, &mut raw_dx, &mut raw_dy).is_ok()
            && raw_dx > 0
            && raw_dy > 0
        {
            (raw_dx, raw_dy)
        } else {
            (sys_dpi, sys_dpi)
        };
        let size = pref.map_or_else(
            || (scale_by_dpi(default_size.0, sys_dpi, dx), scale_by_dpi(default_size.1, sys_dpi, dy)),
            |p| {
                let pref_dpi = dpi_for_rect(RECT { left: p.left, top: p.top, right: p.right, bottom: p.bottom });
                (scale_by_dpi(p.right - p.left, pref_dpi, dx), scale_by_dpi(p.bottom - p.top, pref_dpi, dy))
            },
        );
        Some(rect_at_drop(point, size, dx, mi.rcWork))
    }
}

pub(super) fn resolve_initial_placement(default_w: i32, default_h: i32) -> (i32, i32, i32, i32, bool, bool) {
    let win = crate::window::current_instance();
    let pref_device = active_window_pref_device();
    *win.placement.pref_device.lock().unwrap_or_else(|e| e.into_inner()) = pref_device.clone();
    let saved_pref = pref_device.as_deref().and_then(load_window_pref);
    let (r, maximized, fullscreen) = if let Some(r) = display_drop_rect(saved_pref, (default_w, default_h)) {
        (r, false, false)
    } else if let Some(pref) = saved_pref {
        (clamp_pref_to_nearest_monitor(pref), pref.maximized, pref.fullscreen)
    } else {
        return (CW_USEDEFAULT, CW_USEDEFAULT, default_w, default_h, false, false);
    };
    (r.left, r.top, r.right - r.left, r.bottom - r.top, maximized, fullscreen)
}

pub(super) fn save_current_window_pref(hwnd: HWND) {
    let win = crate::window::current_instance();
    let full_wp = win.placement.full_wp.lock().unwrap_or_else(|e| e.into_inner()).take();
    let is_fullscreen = full_wp.is_some();
    let device = win.placement.pref_device.lock().unwrap_or_else(|e| e.into_inner()).take();
    // A tab joining an existing window did not run initial placement itself.
    let Some(device) = device.or_else(active_window_pref_device) else {
        return;
    };
    let wp = if let Some(saved_wp) = full_wp {
        saved_wp
    } else {
        let mut wp = WINDOWPLACEMENT { length: size_of::<WINDOWPLACEMENT>() as u32, ..Default::default() };
        if unsafe { GetWindowPlacement(hwnd, &mut wp) }.is_err() {
            return;
        }
        wp
    };
    // `rcNormalPosition` is in workspace coordinates; convert to screen coordinates
    // so top/left taskbars do not cause drift across sessions.
    let mut rc = wp.rcNormalPosition;
    unsafe {
        let mon = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
        let mut mi = MONITORINFO { cbSize: size_of::<MONITORINFO>() as u32, ..Default::default() };
        if GetMonitorInfoW(mon, &mut mi).as_bool() {
            let dx = mi.rcWork.left - mi.rcMonitor.left;
            let dy = mi.rcWork.top - mi.rcMonitor.top;
            rc.left += dx;
            rc.right += dx;
            rc.top += dy;
            rc.bottom += dy;
        }
    }
    let maximized = wp.showCmd == SW_SHOWMAXIMIZED.0 as u32
        || (wp.showCmd == SW_SHOWMINIMIZED.0 as u32 && (wp.flags.0 & WPF_RESTORETOMAXIMIZED.0) != 0);
    let pref = WindowPref {
        left: rc.left,
        top: rc.top,
        right: rc.right,
        bottom: rc.bottom,
        maximized,
        fullscreen: is_fullscreen,
    };
    save_window_pref_to(&window_pref_path(), &device, pref);
}

/// Shows the newly created session window in front: passes through `STARTUPINFO`,
/// asks Windows for foreground focus, and if Windows' foreground lock blocks it
/// (e.g. user switched apps while waiting for remote consent), briefly attaches
/// to the foreground thread or bounces topmost Z-order so it never opens behind.
pub(super) fn bring_to_foreground(hwnd: HWND, maximized: bool) {
    unsafe {
        let show_cmd = if maximized { SW_SHOWMAXIMIZED } else { SW_SHOW };
        let _ = ShowWindow(hwnd, show_cmd);
        let _ = ShowWindow(hwnd, show_cmd);
        let _ = BringWindowToTop(hwnd);
        let _ = SetForegroundWindow(hwnd);
        if GetForegroundWindow() == hwnd {
            return;
        }
        let fg = GetForegroundWindow();
        let cur_tid = GetCurrentThreadId();
        let fg_tid = if !fg.is_invalid() { GetWindowThreadProcessId(fg, None) } else { 0 };
        if fg_tid != 0 && fg_tid != cur_tid && AttachThreadInput(cur_tid, fg_tid, true).as_bool() {
            let _ = BringWindowToTop(hwnd);
            let _ = SetForegroundWindow(hwnd);
            let _ = AttachThreadInput(cur_tid, fg_tid, false);
        }
        if GetForegroundWindow() != hwnd {
            let _ = SetWindowPos(hwnd, Some(HWND_TOPMOST), 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE);
            let _ = SetWindowPos(hwnd, Some(HWND_NOTOPMOST), 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
        }
    }
}

/// Shows a window that must not take the front: it appears where it is and
/// flashes in the taskbar, so it is noticed without interrupting the user.
pub(super) fn show_quietly(hwnd: HWND, maximized: bool) {
    unsafe {
        let _ = ShowWindow(hwnd, SW_SHOWNOACTIVATE);
        if maximized {
            // Every show command that maximizes the window also activates it.
            let mut r = RECT::default();
            if GetWindowRect(hwnd, &mut r).is_ok() {
                let mon = MonitorFromRect(&r, MONITOR_DEFAULTTONEAREST);
                let mut mi = MONITORINFO { cbSize: size_of::<MONITORINFO>() as u32, ..Default::default() };
                if GetMonitorInfoW(mon, &mut mi).as_bool() {
                    let a = mi.rcWork;
                    let _ = SetWindowPos(
                        hwnd,
                        Some(HWND_TOP),
                        a.left,
                        a.top,
                        a.right - a.left,
                        a.bottom - a.top,
                        SWP_NOACTIVATE,
                    );
                }
            }
        }
        // A window shown this way is never activated, so it sees no WM_ACTIVATE
        // and would keep believing it has the front: the gamepad thread takes
        // that as a reason to poll the same pad from two windows at once.
        set_focused(false);
        // Flashing once is gone before the eye is on it; a few flashes in the
        // taskbar catch the eye, and stop on their own if nobody looks. The
        // count is only read when FLASHW_TIMER is set: without it the window is
        // reversed once and left that way.
        let fi = FLASHWINFO {
            cbSize: size_of::<FLASHWINFO>() as u32,
            hwnd,
            dwFlags: FLASHW_ALL | FLASHW_TIMER,
            uCount: 3,
            dwTimeout: 0,
        };
        let _ = FlashWindowEx(&fi);
    }
}

/// The picture fills the window below the title bar, or all of it in full screen.
pub(super) fn place_picture(hwnd: HWND) {
    let pic = picture();
    if pic.is_invalid() {
        return;
    }
    let mut c = RECT::default();
    unsafe {
        let _ = GetClientRect(hwnd, &mut c);
        let top = if fullscreen() || super::current_instance().embedded_caption.load(std::sync::atomic::Ordering::Acquire) { 0 } else { caption_px(hwnd) };
        let _ = MoveWindow(pic, 0, top, c.right, (c.bottom - top).max(1), true);
    }
    refresh_cursor(pic);
}

pub(super) fn caption_px(hwnd: HWND) -> i32 {
    crate::gdi::scale(hwnd)(crate::toolbar::CAPTION)
}

pub(crate) fn video_top_px(hwnd: HWND) -> i32 {
    if super::current_instance().embedded_caption.load(std::sync::atomic::Ordering::Acquire) && !fullscreen() {
        caption_px(hwnd)
    } else {
        0
    }
}

/// Letterbox the stream inside the video area, in picture-client coordinates.
pub(crate) fn video_dest(stream: (u32, u32), client: (u32, u32), top: i32) -> RECT {
    let mut r = letterbox(stream, (client.0, client.1.saturating_sub(top as u32).max(1)));
    r.top += top;
    r.bottom += top;
    r
}

/// A client size that fits 85% of the screen's work area with the stream's aspect.
pub fn initial_client_size(stream: (u32, u32)) -> (u32, u32) {
    let mut work = RECT::default();
    unsafe {
        let _ = SystemParametersInfoW(SPI_GETWORKAREA, 0, Some(&mut work as *mut RECT as *mut _), Default::default());
    }
    let avail = (((work.right - work.left) as f64 * 0.85) as u32, ((work.bottom - work.top) as f64 * 0.85) as u32);
    let r = letterbox(stream, avail);
    ((r.right - r.left).max(320) as u32, (r.bottom - r.top).max(180) as u32)
}

pub fn fullscreen() -> bool {
    let win = crate::window::current_instance();
    win.placement.full_wp.lock().unwrap_or_else(|e| e.into_inner()).is_some()
}

pub(crate) fn pinned() -> bool {
    super::ui_ctx().local.pinned.get()
}

pub(crate) fn toggle_pin() {
    let ctx = super::ui_ctx();
    let next = !ctx.local.pinned.get();
    let z = if next { HWND_TOPMOST } else { HWND_NOTOPMOST };
    if unsafe { SetWindowPos(hwnd(), Some(z), 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE) }.is_ok() {
        ctx.local.pinned.set(next);
        crate::toolbar::refresh();
    }
}

pub(crate) fn minimize() {
    unsafe { let _ = ShowWindow(hwnd(), SW_MINIMIZE); }
}

/// The window fills its display without a frame, or gets its frame back.
pub fn toggle_fullscreen() {
    let hwnd = hwnd();
    if hwnd.is_invalid() {
        return;
    }
    let ui_tid = unsafe { GetWindowThreadProcessId(hwnd, None) };
    if ui_tid != 0 && unsafe { GetCurrentThreadId() } != ui_tid {
        unsafe {
            let _ = PostMessageW(Some(hwnd), WM_APP_FULLSCREEN, WPARAM(0), LPARAM(0));
        }
        return;
    }
    toggle_fullscreen_on_ui(hwnd);
}

pub(super) fn toggle_fullscreen_on_ui(hwnd: HWND) {
    let win = crate::window::current_instance();
    let before = win.placement.full_wp.lock().unwrap_or_else(|e| e.into_inner()).take();
    let visible = if super::boss_hidden() { WINDOW_STYLE(0) } else { WS_VISIBLE };
    unsafe {
        match before {
            Some(wp) => {
                SetWindowLongPtrW(hwnd, GWL_STYLE, (WS_OVERLAPPEDWINDOW | WS_CLIPCHILDREN | visible).0 as isize);
                let _ = SetWindowPlacement(hwnd, &wp);
                let (z, flags) = if pinned() { (Some(HWND_TOPMOST), SWP_NOACTIVATE) } else { (None, SWP_NOZORDER) };
                let _ = SetWindowPos(hwnd, z, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_FRAMECHANGED | flags);
                log!("full screen off");
            }
            None => {
                let mut wp = WINDOWPLACEMENT { length: size_of::<WINDOWPLACEMENT>() as u32, ..Default::default() };
                let _ = GetWindowPlacement(hwnd, &mut wp);
                let mut mi = MONITORINFO { cbSize: size_of::<MONITORINFO>() as u32, ..Default::default() };
                let _ = GetMonitorInfoW(MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST), &mut mi);
                let r = mi.rcMonitor;
                *win.placement.full_wp.lock().unwrap_or_else(|e| e.into_inner()) = Some(wp);
                SetWindowLongPtrW(hwnd, GWL_STYLE, (WS_POPUP | WS_CLIPCHILDREN | visible).0 as isize);
                let _ = SetWindowPos(
                    hwnd,
                    Some(if pinned() { HWND_NOTOPMOST } else { HWND_TOP }),
                    r.left,
                    r.top,
                    r.right - r.left,
                    r.bottom - r.top,
                    SWP_FRAMECHANGED,
                );
                if GetForegroundWindow() == hwnd {
                    let pic = picture();
                    if !pic.is_invalid() && GetFocus() != pic {
                        let _ = SetFocus(Some(pic));
                    }
                    install_hook();
                }
                log!("full screen on");
            }
        }
    }
    let cur_wp = win.placement.clone_full_wp();
    super::tab_host::sync_fullscreen_state(hwnd, cur_wp);
    place_picture(hwnd);
    super::invalidate_caption(hwnd);
    crate::toolbar::refresh();
}

#[cfg(test)]
mod tests {
    use super::{
        WindowPref, clamp_rect_to_work_area, compute_detach_rect, load_window_pref_from, parse_window_pref_line,
        save_window_pref_to,
    };
    use windows::Win32::Foundation::{POINT, RECT};

    #[test]
    fn detach_rect_preserves_size_scales_dpi_falls_back_from_zero_and_clamps() {
        let work = RECT { left: 0, top: 0, right: 3840, bottom: 2100 };

        // Same DPI preserves normal outer size and grab offset.
        let same = compute_detach_rect((1000, 600), POINT { x: 500, y: 200 }, POINT { x: 100, y: 20 }, 96, 96, (96, 96), work);
        assert_eq!(same, RECT { left: 400, top: 180, right: 1400, bottom: 780 });

        // Cross-DPI upscale (96 -> 192) doubles size and grab offset.
        let up = compute_detach_rect((1000, 600), POINT { x: 800, y: 300 }, POINT { x: 100, y: 20 }, 96, 96, (192, 192), work);
        assert_eq!(up, RECT { left: 600, top: 260, right: 2600, bottom: 1460 });

        // Separate size_dpi (96) and grab_dpi (192) when fullscreen/maximized moved monitors.
        let split = compute_detach_rect((1000, 600), POINT { x: 800, y: 300 }, POINT { x: 200, y: 40 }, 96, 192, (192, 192), work);
        assert_eq!(split, up);

        // Cross-DPI downscale (144 -> 96) scales by 2/3.
        let down = compute_detach_rect((1500, 900), POINT { x: 600, y: 300 }, POINT { x: 150, y: 30 }, 144, 144, (96, 96), work);
        assert_eq!(down, RECT { left: 500, top: 280, right: 1500, bottom: 880 });

        // Zero source DPI falls back to 96; zero target DPI keeps grab DPI.
        let zero_src = compute_detach_rect((1000, 600), POINT { x: 800, y: 300 }, POINT { x: 100, y: 20 }, 0, 0, (192, 192), work);
        assert_eq!(zero_src, up);
        let zero_dst = compute_detach_rect((1000, 600), POINT { x: 500, y: 200 }, POINT { x: 100, y: 20 }, 144, 144, (0, 0), work);
        assert_eq!(zero_dst, same);

        // Work-area clamping keeps detached window inside target monitor work area.
        let small_work = RECT { left: 1920, top: 0, right: 3200, bottom: 720 };
        let clamped = compute_detach_rect((1600, 900), POINT { x: 3150, y: 700 }, POINT { x: 100, y: 20 }, 96, 96, (96, 96), small_work);
        assert_eq!(clamped, small_work);
    }

    #[test]
    fn pin_toggles_a_viewers_native_z_order_without_activating_it() {
        use crate::window::{ViewerWindowHandle, WindowInstance};
        use std::sync::{Arc, atomic::Ordering};
        use windows::{Win32::UI::WindowsAndMessaging::*, core::w};

        let viewer = ViewerWindowHandle(Arc::new(WindowInstance::empty()));
        let hwnd = unsafe {
            // Windows only assigns a z-order band once the window is shown.
            CreateWindowExW(
                WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE, w!("STATIC"), None, WS_POPUP | WS_VISIBLE,
                -32000, -32000, 1, 1, None, None, None, None,
            ).unwrap()
        };
        viewer.0.window.store(hwnd.0 as isize, Ordering::Relaxed);
        viewer.with(|| {
            let active = unsafe { windows::Win32::UI::Input::KeyboardAndMouse::GetActiveWindow() };
            assert!(!super::pinned());
            for pinned in [true, false] {
                super::toggle_pin();
                assert_eq!(super::pinned(), pinned);
                let style = unsafe { GetWindowLongPtrW(hwnd, GWL_EXSTYLE) } as u32;
                assert_eq!(style & WS_EX_TOPMOST.0 != 0, pinned);
                assert_eq!(unsafe { windows::Win32::UI::Input::KeyboardAndMouse::GetActiveWindow() }, active);
                let mut bounds = RECT::default();
                unsafe { GetWindowRect(hwnd, &mut bounds).unwrap() };
                assert_eq!((bounds.left, bounds.top, bounds.right, bounds.bottom), (-32000, -32000, -31999, -31999));
            }
        });
        unsafe { DestroyWindow(hwnd).unwrap() };
    }

    #[test]
    fn display_drop_anchors_in_scaled_title_bar_on_negative_monitor() {
        let work = RECT { left: -1920, top: -1080, right: 0, bottom: -40 };
        let at = |value: &str| super::rect_at_drop(super::parse_display_drop(value).unwrap(), (800, 500), 144, work);
        assert_eq!(at("-1500,-800"), RECT { left: -1620, top: -824, right: -820, bottom: -324 });
        assert_eq!(at("-1,-1"), RECT { left: -800, top: -540, right: 0, bottom: -40 });
        for value in ["", "12", "1,2,3", "x,10"] {
            assert!(super::parse_display_drop(value).is_none());
        }
    }

    #[test]
    fn window_pref_round_trip_and_isolation() {
        let dir = std::env::temp_dir().join(format!("rc-winpref-test-{}", std::process::id()));
        let _ = std::fs::create_dir_all(&dir);
        let path = dir.join("window.txt");
        let _ = std::fs::remove_file(&path);

        let p1 = WindowPref { left: 100, top: 80, right: 1380, bottom: 800, maximized: false, fullscreen: false };
        let p2 = WindowPref { left: 2000, top: 40, right: 3280, bottom: 900, maximized: true, fullscreen: true };
        save_window_pref_to(&path, "host-a", p1);
        save_window_pref_to(&path, "host-b", p2);

        assert_eq!(load_window_pref_from(&path, "host-a"), Some(p1));
        assert_eq!(load_window_pref_from(&path, "host-b"), Some(p2));
        assert_eq!(load_window_pref_from(&path, "host-c"), None);

        // Updating host-a keeps host-b untouched.
        let p1_new = WindowPref { left: 200, top: 120, right: 1400, bottom: 840, maximized: true, fullscreen: false };
        save_window_pref_to(&path, "host-a", p1_new);
        assert_eq!(load_window_pref_from(&path, "host-a"), Some(p1_new));
        assert_eq!(load_window_pref_from(&path, "host-b"), Some(p2));

        // Legacy 6-column format (without fullscreen flag) still parses with fullscreen=false.
        assert_eq!(
            parse_window_pref_line("legacy-host\t10\t20\t1290\t740\t1"),
            Some(("legacy-host", WindowPref { left: 10, top: 20, right: 1290, bottom: 740, maximized: true, fullscreen: false }))
        );

        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn clamp_rect_keeps_disconnected_and_oversized_windows_visible() {
        let work = RECT { left: 0, top: 0, right: 1920, bottom: 1040 };

        // Window previously on an unplugged right-hand external monitor.
        let offscreen = RECT { left: 2560, top: 100, right: 3840, bottom: 900 };
        let clamped = clamp_rect_to_work_area(offscreen, work);
        assert_eq!(clamped.right - clamped.left, 1280);
        assert_eq!(clamped.bottom - clamped.top, 800);
        assert!(clamped.left >= work.left && clamped.right <= work.right);
        assert!(clamped.top >= work.top && clamped.bottom <= work.bottom);

        // Window larger than current laptop screen shrinks to fit work area.
        let huge = RECT { left: -500, top: -200, right: 3000, bottom: 2000 };
        let shrunk = clamp_rect_to_work_area(huge, work);
        assert_eq!(shrunk.left, 0);
        assert_eq!(shrunk.top, 0);
        assert_eq!(shrunk.right, 1920);
        assert_eq!(shrunk.bottom, 1040);
    }

    #[test]
    fn window_pref_concurrent_saves_preserve_all_displays() {
        let dir = std::env::temp_dir().join(format!("rc-winpref-conc-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let path = dir.join("window.txt");

        let handles: Vec<_> = (0..6)
            .map(|i| {
                let path = path.clone();
                std::thread::spawn(move || {
                    let pref = WindowPref {
                        left: 100 + i * 50,
                        top: 80 + i * 30,
                        right: 1100 + i * 50,
                        bottom: 780 + i * 30,
                        maximized: i % 2 == 1,
                        fullscreen: i % 3 == 0,
                    };
                    save_window_pref_to(&path, &format!("host-a#disp-{i}"), pref);
                })
            })
            .collect();
        for h in handles {
            h.join().unwrap();
        }
        for i in 0..6 {
            let expected = WindowPref {
                left: 100 + i * 50,
                top: 80 + i * 30,
                right: 1100 + i * 50,
                bottom: 780 + i * 30,
                maximized: i % 2 == 1,
                fullscreen: i % 3 == 0,
            };
            assert_eq!(load_window_pref_from(&path, &format!("host-a#disp-{i}")), Some(expected));
        }
        let _ = std::fs::remove_dir_all(&dir);
    }
}
