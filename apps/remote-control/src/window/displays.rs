use std::{
    sync::{Mutex, atomic::{AtomicBool, Ordering}},
    time::Instant,
};

use windows::Win32::Foundation::HWND;

use crate::proto::{MonitorDesc, Msg, VDRIVER_NOT_INSTALLED, WIN_WATCH_LIST, WIN_WATCH_OFF, WindowDesc};

use super::{
    cursor_state::invalidate_cursor, detached, game_mouse, input, send_ctrl, set_detached,
    show_title,
};

pub use crate::view::actions::pick_monitor;
pub(crate) use crate::quality::displays::{active_monitor_dpi, supports_dpi};
pub use crate::quality::displays::{
    on_vdisplay_memory, reset_session_monitor_dpi, reset_vdisplay_memory, set_monitor_dpi,
    toggle_remember_monitor_dpi, toggle_remember_vdisplays, vdisplay_memory_supported,
};

struct DisplayState {
    /// The host's displays: (streamed index, full list), from its latest list.
    monitors: Mutex<(usize, Vec<MonitorDesc>)>,
    /// True when host has no display (`HINT_NO_DISPLAY`).
    no_display: AtomicBool,
    /// Visible top-level windows reported by the host (on-demand when the display menu opens).
    remote_windows: Mutex<Vec<WindowDesc>>,
    /// Host virtual display driver status (`VDRIVER_*`, error message).
    vdriver: Mutex<(u8, String)>,
    /// Last virtual display error sent by host (`Msg::VirtualDisplayError`).
    vdisp_err: Mutex<Option<String>>,
}

impl DisplayState {
    const fn new() -> Self {
        Self {
            monitors: Mutex::new((0, Vec::new())),
            no_display: AtomicBool::new(false),
            remote_windows: Mutex::new(Vec::new()),
            vdriver: Mutex::new((VDRIVER_NOT_INSTALLED, String::new())),
            vdisp_err: Mutex::new(None),
        }
    }
}

struct PrivacyState {
    /// True when host privacy screen is active (`Msg::PrivacyScreenState`).
    active: AtomicBool,
    /// True when host privacy screen is using physical display isolation.
    physical: AtomicBool,
    allowed: AtomicBool,
    request: Mutex<Option<(bool, Instant)>>,
    /// Last privacy screen error sent by host (`Msg::PrivacyScreenState`).
    error: Mutex<Option<String>>,
}

impl PrivacyState {
    const fn new() -> Self {
        Self {
            active: AtomicBool::new(false),
            physical: AtomicBool::new(false),
            allowed: AtomicBool::new(true),
            request: Mutex::new(None),
            error: Mutex::new(None),
        }
    }
}

pub fn set_vdriver_status(status: u8, error: String) {
    let win = crate::window::current_instance();
    *win.displays.roster.vdriver.lock().unwrap() = (status, error);
    crate::toolbar::refresh();
}

pub fn vdriver_status() -> (u8, String) {
    let win = crate::window::current_instance();
    win.displays.roster.vdriver.lock().unwrap().clone()
}

pub fn set_vdisplay_error(msg: String) {
    let win = crate::window::current_instance();
    *win.displays.roster.vdisp_err.lock().unwrap() = Some(msg);
    crate::toolbar::refresh();
}

pub fn vdisplay_error() -> Option<String> {
    let win = crate::window::current_instance();
    win.displays.roster.vdisp_err.lock().unwrap().clone()
}

pub fn clear_vdisplay_error() {
    let win = crate::window::current_instance();
    *win.displays.roster.vdisp_err.lock().unwrap() = None;
}

pub fn set_no_display(on: bool) {
    let win = crate::window::current_instance();
    if win.displays.roster.no_display.swap(on, Ordering::SeqCst) != on {
        super::invalidate_absolute_position();
        if on {
            game_mouse::request_stop();
        }
        crate::toolbar::on_no_display_changed(on);
    }
}

pub fn no_display() -> bool {
    let win = crate::window::current_instance();
    win.displays.roster.no_display.load(Ordering::SeqCst)
}

pub fn set_privacy_screen(on: bool, error: String, allowed: bool, physical: bool) {
    let win = crate::window::current_instance();
    *win.displays.privacy.request.lock().unwrap() = None;
    {
        let mut monitors = win.displays.roster.monitors.lock().unwrap();
        if win.displays.privacy.active.swap(on, Ordering::SeqCst) != on {
            super::invalidate_absolute_position();
        }
        win.displays.privacy.physical.store(on && physical, Ordering::SeqCst);
        if !crate::monitors::roster_allowed(on && physical, &monitors.1) {
            *monitors = (0, Vec::new());
        }
    }
    win.displays.privacy.allowed.store(allowed, Ordering::SeqCst);
    *win.displays.privacy.error.lock().unwrap() = (!error.is_empty()).then_some(error);
    crate::toolbar::on_privacy_changed();
}

pub fn privacy_screen() -> bool {
    let win = crate::window::current_instance();
    win.displays.privacy.active.load(Ordering::SeqCst)
}

pub fn privacy_physical() -> bool {
    let win = crate::window::current_instance();
    win.displays.privacy.physical.load(Ordering::SeqCst)
}

pub fn privacy_allowed() -> bool {
    let win = crate::window::current_instance();
    win.displays.privacy.allowed.load(Ordering::SeqCst)
}

pub fn privacy_error() -> Option<String> {
    let win = crate::window::current_instance();
    win.displays.privacy.error.lock().unwrap().clone()
}

pub fn clear_privacy_error() {
    let win = crate::window::current_instance();
    *win.displays.privacy.error.lock().unwrap() = None;
}

pub fn pending_privacy() -> Option<bool> {
    let win = crate::window::current_instance();
    let mut request = win.displays.privacy.request.lock().unwrap();
    if request.is_some_and(|(_, when)| when.elapsed().as_secs() >= 15) {
        *request = None;
        *win.displays.privacy.error.lock().unwrap() =
            Some(crate::i18n::tr("主机尚未确认，请重试", "No confirmation from host. Try again.").into());
    }
    request.map(|(on, _)| on)
}

pub fn request_privacy_screen(on: bool) {
    let win = crate::window::current_instance();
    if pending_privacy().is_some() {
        return;
    }
    clear_privacy_error();
    let mut request = win.displays.privacy.request.lock().unwrap();
    let prefer_physical = !crate::quality::current().privacy_overlay();
    if win.state.get().is_some_and(|s| s.ctrl.send(Msg::SetPrivacyScreen { on, prefer_physical }).is_ok()) {
        super::invalidate_absolute_position();
        *request = Some((on, Instant::now()));
    }
}

pub fn monitors_list() -> (usize, Vec<MonitorDesc>) {
    let win = crate::window::current_instance();
    win.displays.roster.monitors.lock().unwrap().clone()
}

/// The host's displays: (streamed one, how many).
pub fn monitors() -> (usize, usize) {
    let win = crate::window::current_instance();
    let m = win.displays.roster.monitors.lock().unwrap();
    (m.0, m.1.len())
}

pub fn set_remote_windows(list: Vec<WindowDesc>) {
    let win = crate::window::current_instance();
    *win.displays.roster.remote_windows.lock().unwrap() = list;
    crate::toolbar::refresh();
}

pub fn remote_windows() -> Vec<WindowDesc> {
    let win = crate::window::current_instance();
    win.displays.roster.remote_windows.lock().unwrap().clone()
}

pub fn request_remote_windows(on: bool) {
    send_ctrl(Msg::WatchWindows { mode: if on { WIN_WATCH_LIST } else { WIN_WATCH_OFF } });
}

pub fn move_window_to_monitor(hwnd: u64, monitor: usize) {
    send_ctrl(Msg::MoveWindowToMonitor { hwnd, monitor: monitor.min(255) as u8 });
}

pub(crate) fn can_switch_private() -> bool {
    !detached()
        && input()
        && privacy_allowed()
        && pending_privacy().is_none()
        && crate::view::local().private_switch.load(Ordering::Acquire)
}

fn monitor_switch_blocked(
    privacy_physical: bool,
    current_index: usize,
    target_index: usize,
    can_switch_private: bool,
    all_virtual: bool,
) -> bool {
    privacy_physical && target_index != current_index && (!can_switch_private || !all_virtual)
}

pub fn select_monitor_index(index: usize) {
    let win = crate::window::current_instance();
    game_mouse::request_stop(); // also invalidate a queued auto-start for the old screen
    let phys_privacy = privacy_physical();
    let target = {
        let g = win.displays.roster.monitors.lock().unwrap();
        if monitor_switch_blocked(
            phys_privacy,
            g.0,
            index,
            can_switch_private(),
            g.1.iter().all(|m| m.is_virtual),
        ) {
            return;
        }
        g.1.get(index).map(|m| m.id.clone())
    };
    if let Some(id) = target
        && crate::quality::displays::request_monitor(index.min(255) as u8, &id)
        && detached()
    {
        set_detached(&id);
    }
}

// An initial monitor announcement isn't a switch. It can arrive after the cursor
// reader's first (edge-triggered) hint, which must survive until first present.
fn game_mouse_display_changed(old: Option<&str>, new: Option<&str>) -> bool {
    old.is_some() && old != new
}

/// The host sent its display list (any thread, also before the window exists).
pub fn set_monitors(current: usize, list: &[MonitorDesc]) {
    let win = crate::window::current_instance();
    let (changed, roster_changed) = {
        let mut previous = win.displays.roster.monitors.lock().unwrap();
        let old = previous.1.get(previous.0);
        let new = list.get(current);
        // The same display ID can move on the host desktop or change size/rotation.
        if previous.0 != current || old != new {
            super::invalidate_absolute_position();
        }
        let changed = game_mouse_display_changed(old.map(|m| m.id.as_str()), new.map(|m| m.id.as_str()));
        let roster_changed = previous.1 != list;
        *previous = (current, list.to_vec());
        (changed, roster_changed)
    };
    if changed {
        game_mouse::request_stop();
    }
    let popout = detached();
    crate::quality::current().observe_monitors(current, list, popout, roster_changed);
    if !list.is_empty() {
        set_no_display(false);
        if popout && let Some(m) = list.get(current) {
            set_detached(&m.id);
        }
    }
    let h = win.window.load(Ordering::Relaxed);
    if h != 0 {
        show_title(HWND(h as *mut _));
    }
    invalidate_cursor(&win);
}

pub(super) fn current_monitor_wh() -> Option<(u32, u32)> {
    let win = crate::window::current_instance();
    let m = win.displays.roster.monitors.lock().unwrap();
    m.1.get(m.0).map(|d| (d.width, d.height))
}

/// The stream changed size (another display, or the host's resolution
/// changed): map the pointer for the new size.
pub fn set_stream(size: (u32, u32)) {
    let win = crate::window::current_instance();
    let Some(s) = win.state.get() else {
        return;
    };
    let Some(size) = super::valid_stream_size(size) else { return };
    *s.stream.lock().unwrap() = Some(size);
    s.invalidate_absolute_position();
    invalidate_cursor(&win);
}

fn display_label(list: &[MonitorDesc], index: usize) -> Option<String> {
    let cur = list.get(index)?;
    if cur.is_virtual {
        let n = list[..=index].iter().filter(|d| d.is_virtual).count();
        Some(if crate::i18n::is_en() { format!("Virtual {n}") } else { format!("虚拟屏 {n}") })
    } else {
        let n = list[..=index].iter().filter(|d| !d.is_virtual).count();
        Some(if cur.primary {
            if crate::i18n::is_en() { format!("Primary {n}") } else { format!("主屏 {n}") }
        } else if crate::i18n::is_en() {
            format!("Display {n}")
        } else {
            format!("屏幕 {n}")
        })
    }
}

pub(super) fn active_display_label() -> Option<String> {
    let win = crate::window::current_instance();
    let m = win.displays.roster.monitors.lock().unwrap();
    display_label(&m.1, m.0)
}

#[cfg(test)]
mod tests {
    use super::{MonitorDesc, display_label, game_mouse_display_changed, monitor_switch_blocked};

    #[test]
    fn game_mouse_initial_monitor_does_not_cancel_early_hint() {
        assert!(!game_mouse_display_changed(None, Some("A")));
        assert!(!game_mouse_display_changed(Some("A"), Some("A")));
        assert!(game_mouse_display_changed(Some("A"), Some("B")));
        assert!(game_mouse_display_changed(Some("A"), None));
    }

    #[test]
    fn non_physical_privacy_allows_monitor_switch() {
        assert!(!monitor_switch_blocked(false, 0, 1, false, false));
        assert!(!monitor_switch_blocked(false, 0, 1, true, false));
    }

    #[test]
    fn physical_privacy_screen_blocks_physical_monitor_switch() {
        assert!(monitor_switch_blocked(true, 0, 1, false, false));
        assert!(monitor_switch_blocked(true, 0, 1, true, false));
        assert!(monitor_switch_blocked(true, 0, 1, false, true));
        assert!(!monitor_switch_blocked(true, 0, 1, true, true));
        assert!(!monitor_switch_blocked(true, 0, 0, false, false));
    }

    #[test]
    fn display_label_uses_primary_flag_when_secondary_is_first() {
        let list = vec![
            MonitorDesc {
                name: "DISPLAY1".into(),
                id: "mac-2".into(),
                x: -1920,
                y: 0,
                width: 1920,
                height: 1080,
                primary: false,
                rotation: 0,
                hz: 60,
                is_virtual: false,
                kind: 0,
                slot: 0,
                dpi_percent: 0,
                dpi_min_percent: 0,
                dpi_max_percent: 0,
                dpi_two_step: false,
                protected: false,
                is_privacy_auto: false,
            },
            MonitorDesc {
                name: "DISPLAY2".into(),
                id: "mac-1".into(),
                x: 0,
                y: 0,
                width: 2560,
                height: 1440,
                primary: true,
                rotation: 0,
                hz: 60,
                is_virtual: false,
                kind: 0,
                slot: 0,
                dpi_percent: 0,
                dpi_min_percent: 0,
                dpi_max_percent: 0,
                dpi_two_step: false,
                protected: false,
                is_privacy_auto: false,
            },
        ];
        assert_eq!(display_label(&list, 0).as_deref(), Some(crate::i18n::tr("屏幕 1", "Display 1")));
        assert_eq!(display_label(&list, 1).as_deref(), Some(crate::i18n::tr("主屏 2", "Primary 2")));
    }

    fn test_monitor(id: &str, primary: bool, is_virtual: bool) -> MonitorDesc {
        MonitorDesc {
            name: id.into(),
            id: id.into(),
            x: 0,
            y: 0,
            width: 1920,
            height: 1080,
            primary,
            rotation: 0,
            hz: 60,
            is_virtual,
            kind: 0,
            slot: 0,
            dpi_percent: 0,
            dpi_min_percent: 0,
            dpi_max_percent: 0,
            dpi_two_step: false,
            protected: false,
            is_privacy_auto: false,
        }
    }

    #[test]
    fn display_label_edge_cases() {
        // No monitor marked primary: physical monitors use Display N / 屏幕 N.
        let no_primary = vec![
            test_monitor("phys-1", false, false),
            test_monitor("phys-2", false, false),
        ];
        assert_eq!(display_label(&no_primary, 0).as_deref(), Some(crate::i18n::tr("屏幕 1", "Display 1")));
        assert_eq!(display_label(&no_primary, 1).as_deref(), Some(crate::i18n::tr("屏幕 2", "Display 2")));
        assert_eq!(display_label(&no_primary, 2), None);

        // Mixed virtual + physical: virtual and physical indices count independently.
        let mixed = vec![
            test_monitor("virt-1", false, true),
            test_monitor("phys-1", false, false),
            test_monitor("virt-2", false, true),
            test_monitor("phys-2", true, false),
        ];
        assert_eq!(display_label(&mixed, 0).as_deref(), Some(crate::i18n::tr("虚拟屏 1", "Virtual 1")));
        assert_eq!(display_label(&mixed, 1).as_deref(), Some(crate::i18n::tr("屏幕 1", "Display 1")));
        assert_eq!(display_label(&mixed, 2).as_deref(), Some(crate::i18n::tr("虚拟屏 2", "Virtual 2")));
        assert_eq!(display_label(&mixed, 3).as_deref(), Some(crate::i18n::tr("主屏 2", "Primary 2")));
        assert_eq!(display_label(&mixed, 4), None);

        // Empty roster out-of-bounds returns None.
        assert_eq!(display_label(&[], 0), None);
    }
}

pub(crate) struct DisplaysState {
    roster: DisplayState,
    privacy: PrivacyState,
}

impl DisplaysState {
    pub(crate) fn new() -> Self {
        Self {
            roster: DisplayState::new(),
            privacy: PrivacyState::new(),
        }
    }
}
