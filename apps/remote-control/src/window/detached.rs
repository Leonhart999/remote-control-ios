use std::{
    cell::RefCell,
    sync::{
        Arc, Mutex, OnceLock, Weak,
        atomic::{AtomicBool, AtomicIsize, AtomicUsize, Ordering},
    },
    time::{Duration, Instant},
};

use anyhow::Result;
use windows::{
    Win32::{
        Foundation::{CloseHandle, DUPLICATE_HANDLE_OPTIONS, DuplicateHandle, HANDLE, HWND, LPARAM, POINT, RECT, WPARAM},
        Graphics::{
            Dwm::{DWMWA_CLOAKED, DwmGetWindowAttribute},
            Gdi::ScreenToClient,
        },
        System::DataExchange::COPYDATASTRUCT,
        System::JobObjects::{
            AssignProcessToJobObject, CreateJobObjectW, JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE,
            JOBOBJECT_EXTENDED_LIMIT_INFORMATION, JobObjectExtendedLimitInformation, SetInformationJobObject,
        },
        System::Threading::{
            CloseThreadpoolWait, CreateThreadpoolWait, GetCurrentProcess, PROCESS_SYNCHRONIZE,
            PTP_CALLBACK_INSTANCE, PTP_WAIT, SetThreadpoolWait,
        },
        UI::WindowsAndMessaging::*,
    },
    core::{BOOL, HSTRING, PCWSTR, w},
};

use crate::{log, proto::Msg};

use super::{
    WM_APP_POINT, game_mouse, input, is_closed, outside, picture, send, set_host_cursor,
    set_vdisplay_error, to_stream,
};

/// A viewer this process opened for another display, and when it opened it.
struct Detached {
    display: String,
    child: std::process::Child,
    state_pipe: crate::popout_link::Pipe,
    dock_token: u64,
    since: Instant,
    /// Its window has been seen: no need to look again, or to expire it.
    shown: bool,
}

/// How long a viewer may take to show its window before its display counts as
/// free again: it connects before it opens one, and connecting is the slow part.
/// Relay-only with no relay answering spends `RELAY_TRY` (10s) on the relay,
/// closes the endpoint (1.5s) and dials again on the automatic route (15s); a
/// host handing off is retried for 45s before the first frame arrives. So this
/// is well past the worst of it: a window still without one afterwards is stuck.
pub(crate) const START_GRACE: Duration = Duration::from_secs(120);

/// How long the menu says a window could not be opened.
const FAILED_SHOW: Duration = Duration::from_secs(10);

/// The class of this program's session windows, given in `create`: the main
/// window and every window popped out of it, in whichever process.
pub(super) const SESSION_CLASS: &str = crate::hotkeys::win::SESSION_CLASS;

/// Window property storing the root (main) session HWND shared by a main
/// window and every display window popped out of it, isolating drag handoff
/// and sibling focus checks when controlling multiple hosts simultaneously.
const SESSION_GROUP_PROP: PCWSTR = w!("remote-control.session-group");

pub(super) struct DetachedManager {
    /// Set in a window popped out for one host display: it shows that display
    /// alone, offers no display menu of its own, and keeps its placement apart
    /// from the window it came from.
    pinned: Mutex<Option<String>>,
    /// Windows this process opened for other displays; the job below ends them
    /// when this process exits, whether it closes or crashes.
    children: Mutex<Vec<Detached>>,
    /// Lock-free fast-path mirror of `!children.is_empty()` for WM_MOUSEMOVE.
    has_children: AtomicBool,
    /// Displays whose viewer never showed a window, and when that was seen: the
    /// menu says so for a moment instead of quietly offering another one.
    failed: Mutex<Vec<(String, Instant)>>,
    job: OnceLock<isize>,
    /// The window that opened this one, or 0; see `hand_off`.
    parent: AtomicIsize,
    /// Only this live child proposal may close the detached viewer.
    dock_ticket: AtomicUsize,
    /// Explicit per-session group token passed to popped-out children (`--session-group`).
    group_override: AtomicIsize,
}

impl DetachedManager {
    pub(super) const fn new() -> Self {
        Self {
            pinned: Mutex::new(None),
            children: Mutex::new(Vec::new()),
            has_children: AtomicBool::new(false),
            failed: Mutex::new(Vec::new()),
            job: OnceLock::new(),
            parent: AtomicIsize::new(0),
            group_override: AtomicIsize::new(0),
            dock_ticket: AtomicUsize::new(0),
        }
    }

    fn arm_dock(&self) -> usize {
        static NEXT: AtomicUsize = AtomicUsize::new(1);
        let ticket = NEXT.fetch_add(1, Ordering::Relaxed);
        self.dock_ticket.store(ticket, Ordering::Release);
        ticket
    }

    pub(super) fn take_dock_close(&self, ticket: usize) -> bool {
        ticket != 0 && self.dock_ticket.compare_exchange(ticket, 0, Ordering::AcqRel, Ordering::Relaxed).is_ok()
    }

    pub(super) fn is_pinned(&self) -> bool {
        self.pinned.lock().unwrap_or_else(|e| e.into_inner()).is_some()
    }
}

pub(super) fn parent_hwnd() -> isize {
    let win = crate::window::current_instance();
    win.detached.parent.load(Ordering::Relaxed)
}

/// Whether `w` is a session window of this program, whichever process runs it.
fn is_session_window(w: HWND) -> bool {
    let mut buf = [0u16; 64];
    let n = unsafe { GetClassNameW(w, &mut buf) };
    n > 0 && buf[..n as usize].iter().copied().eq(SESSION_CLASS.encode_utf16())
}

fn session_group_root() -> isize {
    let win = crate::window::current_instance();
    let explicit = win.detached.group_override.load(Ordering::Relaxed);
    if explicit != 0 {
        return explicit;
    }
    let parent = parent_hwnd();
    if parent != 0 {
        return parent;
    }
    let sid = win.session_id.load(Ordering::Relaxed);
    if sid != 0 {
        // Unique per-session group token so two tabs sharing one TabWindow HWND
        // never conflate their popped-out secondary display windows.
        return (((std::process::id() as u64) << 32) ^ sid ^ 0x5243_5441_4200_0000) as isize;
    }
    win.window.load(Ordering::Relaxed)
}

pub fn session_group_token() -> isize {
    session_group_root()
}

pub fn set_session_group_token(token: isize) {
    let win = crate::window::current_instance();
    win.detached.group_override.store(token, Ordering::Relaxed);
}

pub(super) fn sync_session_group_prop(hwnd: HWND) {
    set_session_group(hwnd, session_group_root());
}

fn window_session_group(w: HWND) -> isize {
    unsafe { GetPropW(w, SESSION_GROUP_PROP).0 as isize }
}

fn set_session_group(hwnd: HWND, root: isize) {
    if root != 0 {
        unsafe {
            let _ = SetPropW(hwnd, SESSION_GROUP_PROP, Some(HANDLE(root as *mut _)));
        }
    }
}

fn clear_session_group(hwnd: HWND) {
    unsafe {
        let _ = RemovePropW(hwnd, SESSION_GROUP_PROP);
    }
}

/// Whether `w` belongs to the same host session group (same root main window)
/// as this window.
fn is_same_session_group(w: HWND) -> bool {
    let root = session_group_root();
    root != 0 && is_session_window(w) && window_session_group(w) == root
}

fn display_prop(id: &str) -> Option<HSTRING> {
    // Keys are host-generated UUIDs or GDI names; don't let a malformed ID alias a property.
    (!id.is_empty() && !id.contains('\0') && id.encode_utf16().count() < 224)
        .then(|| HSTRING::from(format!("remote-control.display.{id}")))
}

fn set_display_prop(hwnd: HWND, old: Option<&str>, new: Option<&str>) {
    unsafe {
        if let Some(key) = old.and_then(display_prop) {
            let _ = RemovePropW(hwnd, &key);
        }
        if let Some(key) = new.and_then(display_prop) {
            let _ = SetPropW(hwnd, &key, Some(HANDLE(1usize as _)));
        }
    }
}

pub(super) fn init_window_props(hwnd: HWND) {
    let win = crate::window::current_instance();
    let pin = win.detached.pinned.lock().unwrap_or_else(|e| e.into_inner());
    set_display_prop(hwnd, None, pin.as_deref());
    set_session_group(hwnd, session_group_root());
    if pin.is_some() {
        let hwnd = hwnd.0 as isize;
        crate::popout_link::set_dock_close_handler(move |ticket| unsafe {
            let _ = PostMessageW(Some(HWND(hwnd as _)), super::WM_APP_DOCK_CLOSE, WPARAM(ticket as usize), LPARAM(0));
        });
    }
}

pub(super) fn clear_window_props(hwnd: HWND) {
    let win = crate::window::current_instance();
    let pin = win.detached.pinned.lock().unwrap_or_else(|e| e.into_inner());
    win.window.store(0, Ordering::Relaxed);
    clear_session_group(hwnd);
    set_display_prop(hwnd, pin.as_deref(), None);
}

pub fn set_detached(display: &str) {
    let win = crate::window::current_instance();
    let mut pin = win.detached.pinned.lock().unwrap_or_else(|e| e.into_inner());
    if pin.as_deref() == Some(display) {
        return;
    }
    let h = win.window.load(Ordering::Relaxed);
    if h != 0 {
        set_display_prop(HWND(h as _), pin.as_deref(), Some(display));
    }
    win.detached.dock_ticket.store(0, Ordering::Release);
    *pin = Some(display.to_owned());
}

pub fn detached() -> bool {
    let win = crate::window::current_instance();
    win.detached.pinned.lock().unwrap_or_else(|e| e.into_inner()).is_some()
}

/// A standalone CLI viewer may start on a display without an owning parent.
pub(crate) fn owned_display_window() -> bool { parent_hwnd() != 0 && detached() }

/// The window that opened this one, or 0 for a window opened on its own.
pub fn set_parent(parent: isize) {
    let win = crate::window::current_instance();
    win.detached.parent.store(parent, Ordering::Relaxed);
}

/// This window's handle, for the windows it opens from here.
pub fn this_window() -> isize {
    let win = crate::window::current_instance();
    win.window.load(Ordering::Relaxed)
}

/// The one display this window shows, if it was popped out for a display.
pub fn pinned_display() -> Option<String> {
    let win = crate::window::current_instance();
    win.detached.pinned.lock().unwrap_or_else(|e| e.into_inner()).clone()
}

fn refresh_parent_ui() {
    crate::toolbar::refresh();
    let owner = this_window();
    if owner != 0 {
        unsafe { let _ = PostMessageW(Some(HWND(owner as _)), super::WM_APP_REFRESH_TITLE, WPARAM(0), LPARAM(0)); }
    }
}

fn watch_child(win: &Arc<super::WindowInstance>, child: &std::process::Child) -> windows::core::Result<()> {
    use std::os::windows::io::{AsRawHandle, FromRawHandle, OwnedHandle};
    type Exit = (Weak<super::WindowInstance>, OwnedHandle);

    unsafe extern "system" fn exited(_: PTP_CALLBACK_INSTANCE, ctx: *mut std::ffi::c_void, wait: PTP_WAIT, _: u32) {
        // One-shot: after the signal the pool releases the wait when this callback returns.
        let (owner, handle) = *unsafe { Box::from_raw(ctx.cast::<Exit>()) };
        unsafe { CloseThreadpoolWait(wait); }
        drop(handle);
        if let Some(win) = owner.upgrade() {
            super::ViewerWindowHandle(win).with(|| {
                let _ = live_children();
                let owner = this_window();
                if owner != 0 {
                    unsafe {
                        let _ = PostMessageW(
                            Some(HWND(owner as _)),
                            crate::toolbar::WM_APP_TAB_PREVIEW,
                            WPARAM(usize::MAX),
                            LPARAM(0),
                        );
                    }
                }
                refresh_parent_ui();
            });
        }
    }

    unsafe {
        let this = GetCurrentProcess();
        let mut dup = HANDLE::default();
        DuplicateHandle(this, HANDLE(child.as_raw_handle()), this, &mut dup, PROCESS_SYNCHRONIZE.0,
            false, DUPLICATE_HANDLE_OPTIONS(0))?;
        let ctx = Box::into_raw(Box::new((Arc::downgrade(win), OwnedHandle::from_raw_handle(dup.0))));
        let wait = CreateThreadpoolWait(Some(exited), Some(ctx.cast()), None)
            .inspect_err(|_| drop(Box::from_raw(ctx)))?; // only an armed wait owns the context
        SetThreadpoolWait(wait, Some(dup), None);
    }
    Ok(())
}

/// Keeps `child` (a viewer for another display) with this process.
#[cfg(test)]
pub fn track_detached(display: String, child: std::process::Child, pipe: crate::popout_link::Pipe) {
    track_detached_with_token(display, child, pipe, 0);
}

pub(crate) fn track_detached_with_token(
    display: String, mut child: std::process::Child, pipe: crate::popout_link::Pipe, dock_token: u64,
) {
    let win = crate::window::current_instance();
    if is_closed() {
        let _ = child.kill();
        return;
    }
    if let Ok(Some(status)) = child.try_wait() {
        if !status.success() { failed(&display); }
        refresh_parent_ui();
        return;
    }
    use std::os::windows::io::AsRawHandle;
    let job = job();
    if job == 0 {
        log!("window for {display}: no job to end it with this one");
    } else {
        let kept = unsafe {
            AssignProcessToJobObject(HANDLE(job as *mut _), HANDLE(child.as_raw_handle() as isize as *mut _))
        };
        if let Err(e) = kept {
            // Not fatal: the window works, it just outlives this process.
            log!("window for {display}: not ended with this one: {e}");
        }
    }
    let mut children = win.detached.children.lock().unwrap_or_else(|e| e.into_inner());
    // Hold the registry lock through arming and insertion: even immediate exit
    // must see its entry before the callback reaps it.
    match watch_child(&win, &child) {
        Ok(()) => {
            children.push(Detached { display, child, state_pipe: pipe, dock_token, since: Instant::now(), shown: false });
            win.detached.has_children.store(true, Ordering::Release);
        }
        Err(e) => {
            log!("window for {display}: cannot watch its exit: {e}");
            let _ = child.kill();
            failed(&display);
        }
    }
    drop(children);
    refresh_parent_ui();
}

const DOCK_COPYDATA: usize = 0x5243444b; // "RCDK"
const MAX_DOCK_BYTES: usize = 4096;

fn window_pid(hwnd: HWND) -> u32 {
    let mut pid = 0;
    unsafe { GetWindowThreadProcessId(hwnd, Some(&mut pid)); }
    pid
}

/// A native move can cover the drop point. Ignore only its own source window,
/// stopping at the first visible window, including unrelated apps or dialogs.
pub(super) fn first_window_below(mut top: HWND, pt: POINT) -> Option<HWND> {
    loop {
        top = unsafe { GetWindow(top, GW_HWNDNEXT) }.ok()?;
        let mut bounds = RECT::default();
        if unsafe { IsWindowVisible(top).as_bool() && !IsIconic(top).as_bool()
            && GetWindowRect(top, &mut bounds).is_ok() } && crate::gdi::inside(&bounds, pt.x, pt.y)
        {
            let ex = unsafe { GetWindowLongW(top, GWL_EXSTYLE) } as u32;
            if (ex & WS_EX_TRANSPARENT.0) != 0 {
                continue;
            }
            let mut cloaked: u32 = 0;
            let ok = unsafe {
                DwmGetWindowAttribute(
                    top,
                    DWMWA_CLOAKED,
                    &mut cloaked as *mut u32 as *mut _,
                    std::mem::size_of::<u32>() as u32,
                )
            };
            if ok.is_ok() && cloaked != 0 {
                continue;
            }
            return Some(top);
        }
    }
}

fn drop_window(source: HWND, pt: POINT) -> Option<HWND> {
    let top = top_window_at(pt.x, pt.y)?;
    if top == source { first_window_below(top, pt) } else { Some(top) }
}

/// Actual movement supersedes the last drop even if the next drop is outside the parent.
pub(crate) fn cancel_child_dock() {
    super::current_instance().detached.dock_ticket.store(0, Ordering::Release);
}

fn dock_env() -> Option<(u32, u64)> {
    let parent_pid = std::env::var("RC_DOCK_PARENT_PID").ok()?.parse::<u32>().ok()?;
    let token = std::env::var("RC_DOCK_TOKEN").ok()?.parse::<u64>().ok()?;
    (token != 0).then_some((parent_pid, token))
}

fn send_dock_copydata(source: HWND, target: HWND, token: u64, ticket: usize, msg: &crate::popout_link::ChildMsg, timeout_ms: u32) {
    let Ok(bytes) = serde_json::to_vec(&(token, ticket, msg)) else { return };
    if bytes.len() > MAX_DOCK_BYTES { return; }
    let packet = COPYDATASTRUCT { dwData: DOCK_COPYDATA, cbData: bytes.len() as u32, lpData: bytes.as_ptr() as _ };
    unsafe {
        let _ = SendMessageTimeoutW(target, WM_COPYDATA, WPARAM(source.0 as _), LPARAM(&packet as *const _ as _),
            SMTO_ABORTIFHUNG, timeout_ms, None);
    }
}

thread_local! {
    static LAST_DOCK_PREVIEW: RefCell<Option<(HWND, POINT, Instant)>> = const { RefCell::new(None) };
}

fn in_caption_band(target: HWND, pt: POINT) -> bool {
    let mut client = pt;
    let mut bounds = RECT::default();
    if unsafe { GetClientRect(target, &mut bounds).is_err() || !ScreenToClient(target, &mut client).as_bool() } {
        return false;
    }
    let cap_h = crate::gdi::scale(target)(crate::toolbar::CAPTION);
    (0..bounds.right).contains(&client.x) && (0..cap_h).contains(&client.y)
}

pub(crate) fn preview_display_dock(source: HWND, pt: POINT) {
    let Some(display) = pinned_display() else { return };
    let Some((parent_pid, token)) = dock_env() else { return };
    let prev = LAST_DOCK_PREVIEW.with(|c| *c.borrow());
    let candidate = drop_window(source, pt)
        .filter(|&target| window_pid(target) == parent_pid && is_session_window(target))
        .filter(|&target| in_caption_band(target, pt));
    let Some(target) = candidate else {
        clear_display_dock_preview(source, true);
        return;
    };
    let now = Instant::now();
    if let Some((old_target, old_pt, old_at)) = prev {
        if old_target == target
            && now.saturating_duration_since(old_at) < Duration::from_millis(24)
            && (pt.x - old_pt.x).abs() < 4
            && (pt.y - old_pt.y).abs() < 4
        {
            return;
        }
        if old_target != target {
            send_dock_copydata(source, old_target, token, 0, &crate::popout_link::ChildMsg::DockPreviewClear, 60);
        }
    }
    let msg = crate::popout_link::ChildMsg::DockPreview { display, x: pt.x.into(), y: pt.y.into() };
    send_dock_copydata(source, target, token, 0, &msg, 60);
    LAST_DOCK_PREVIEW.with(|c| *c.borrow_mut() = Some((target, pt, now)));
}

pub(crate) fn clear_display_dock_preview(source: HWND, send_clear: bool) {
    let prev = LAST_DOCK_PREVIEW.with(|c| c.borrow_mut().take());
    if send_clear && let Some((target, _, _)) = prev && let Some((_, token)) = dock_env() {
        send_dock_copydata(source, target, token, 0, &crate::popout_link::ChildMsg::DockPreviewClear, 60);
    }
}

pub(crate) fn propose_display_dock(source: HWND, pt: POINT) {
    let prev = LAST_DOCK_PREVIEW.with(|c| c.borrow_mut().take());
    let Some((parent_pid, token)) = dock_env() else { return };
    let target = pinned_display().and_then(|display| {
        let target = drop_window(source, pt)?;
        (window_pid(target) == parent_pid && is_session_window(target)).then_some((display, target))
    });
    if let Some((old_target, _, _)) = prev && target.as_ref().is_none_or(|(_, t)| *t != old_target) {
        send_dock_copydata(source, old_target, token, 0, &crate::popout_link::ChildMsg::DockPreviewClear, 60);
    }
    let Some((display, target)) = target else { return };
    let msg = crate::popout_link::ChildMsg::TryDock { display, x: pt.x.into(), y: pt.y.into() };
    let ticket = super::current_instance().detached.arm_dock();
    send_dock_copydata(source, target, token, ticket, &msg, 300);
}

pub(super) struct DockChild {
    hwnd: isize,
    owner: isize,
    pid: u32,
    token: u64,
    ticket: usize,
    pub(super) display: String,
    pub(super) since: Instant,
}

fn with_tracked_child(source: HWND, owner: isize, pid: u32, token: u64, action: impl FnOnce(&Detached) -> bool) -> bool {
    let win = super::current_instance();
    owner == this_window() && !is_closed() && !*win.closing.borrow()
        && token != 0 && pid != 0 && window_pid(source) == pid && is_same_session_group(source)
        && win.detached.children.lock().unwrap_or_else(|e| e.into_inner()).iter_mut()
            .find(|d| d.child.id() == pid && d.dock_token == token)
            .is_some_and(|d| matches!(d.child.try_wait(), Ok(None)) && action(d))
}

impl DockChild {
    pub(super) fn matches(&self) -> bool { self.with_child(|_| true) }

    pub(super) fn close(&self) {
        // Leave the child and its authorization pipe attached until normal exit.
        self.with_child(|d| d.state_pipe.request_dock_close(self.ticket as u64));
    }

    fn with_child(&self, action: impl FnOnce(&Detached) -> bool) -> bool {
        let hwnd = HWND(self.hwnd as _);
        let Some(key) = display_prop(&self.display) else { return false };
        with_tracked_child(hwnd, self.owner, self.pid, self.token, |d| {
            !unsafe { GetPropW(hwnd, &key) }.is_invalid() && action(d)
        })
    }
}

pub(super) fn matches_tracked_child(source: HWND, owner: HWND, token: u64) -> bool {
    with_tracked_child(source, owner.0 as isize, window_pid(source), token, |_| true)
}

/// Windows marshals WM_COPYDATA for the lifetime of this synchronous message.
pub(super) unsafe fn receive_dock(hwnd: HWND, wp: WPARAM, lp: LPARAM) -> bool {
    let Some(packet) = (unsafe { (lp.0 as *const COPYDATASTRUCT).as_ref() }) else { return false };
    if packet.dwData != DOCK_COPYDATA || packet.lpData.is_null() || !(1..=MAX_DOCK_BYTES).contains(&(packet.cbData as usize)) {
        return false;
    }
    let bytes = unsafe { std::slice::from_raw_parts(packet.lpData as *const u8, packet.cbData as usize) };
    use crate::popout_link::ChildMsg;
    let Ok((token, ticket, msg)) = serde_json::from_slice::<(u64, usize, ChildMsg)>(bytes) else { return false };
    let source = HWND(wp.0 as _);
    match msg {
        ChildMsg::TryDock { display, x, y } => {
            let pt = POINT { x: x as i32, y: y as i32 };
            if f64::from(pt.x) != x || f64::from(pt.y) != y { return false; }
            let child = DockChild { hwnd: wp.0 as _, owner: hwnd.0 as _, pid: window_pid(source), token, ticket, display, since: Instant::now() };
            // Finish reading the sender's data before tab selection or foreground changes can reenter either UI.
            unsafe { let _ = ReplyMessage(windows::Win32::Foundation::LRESULT(1)); }
            crate::toolbar::clear_dock_preview(true);
            if drop_window(source, pt) == Some(hwnd) {
                super::tab_host::dock_at(hwnd, pt, child);
            }
            true
        }
        ChildMsg::DockPreview { display, x, y } => {
            let pt = POINT { x: x as i32, y: y as i32 };
            if f64::from(pt.x) != x || f64::from(pt.y) != y { return false; }
            let child = DockChild { hwnd: wp.0 as _, owner: hwnd.0 as _, pid: window_pid(source), token, ticket: 0, display, since: Instant::now() };
            unsafe { let _ = ReplyMessage(windows::Win32::Foundation::LRESULT(1)); }
            if drop_window(source, pt) == Some(hwnd) {
                super::tab_host::preview_dock_at(hwnd, pt, child);
            } else {
                crate::toolbar::clear_dock_preview(false);
            }
            true
        }
        ChildMsg::DockPreviewClear => {
            unsafe { let _ = ReplyMessage(windows::Win32::Foundation::LRESULT(1)); }
            if super::tab_host::has_tracked_child(hwnd, source, token) {
                crate::toolbar::clear_dock_preview(false);
            }
            true
        }
        ChildMsg::DockNow { .. } => false,
    }
}

/// A native, nonmodal waiting window on the existing pop-out worker. The main
/// session keeps its normal input and message loop; nothing is polled when idle.
pub fn preparing_display(label: &str, open: impl FnOnce(&dyn Fn() -> bool) -> Result<()>) -> Result<()> {
    use crate::i18n::tr;
    use windows::Win32::{System::Com::*, UI::Shell::*};
    unsafe {
        let com = CoInitializeEx(None, COINIT_APARTMENTTHREADED).is_ok();
        let dialog: Option<IProgressDialog> = if com {
            CoCreateInstance(&CLSID_ProgressDialog, None, CLSCTX_INPROC_SERVER).ok()
        } else {
            None
        };
        let parent = HWND(this_window() as *mut _);
        let dialog_open = std::cell::Cell::new(false);
        if !super::boss_hidden() && let Some(d) = &dialog {
            let _ = d.SetTitle(&HSTRING::from(label));
            let _ = d.SetLine(1, &HSTRING::from(tr("正在准备虚拟屏…", "Preparing virtual display…")), false, None);
            if d.StartProgressDialog(Some(parent), None, PROGDLG_NOTIME | PROGDLG_NOPROGRESSBAR, None).is_ok() {
                dialog_open.set(true);
            }
        }
        let result = open(&|| {
            if super::boss_hidden() && dialog_open.replace(false) && let Some(d) = &dialog {
                let _ = d.StopProgressDialog();
            }
            is_closed() || (dialog_open.get() && dialog.as_ref().is_some_and(|d| d.HasUserCancelled().as_bool()))
        });
        if dialog_open.replace(false) && let Some(d) = dialog {
            let _ = d.StopProgressDialog();
        }
        if com {
            CoUninitialize();
        }
        result
    }
}

pub fn show_popout_error(label: &str, message: String) {
    set_vdisplay_error(message.clone());
    if !is_closed() && !super::boss_hidden() {
        // No owner: acknowledging an error must not lock the parent viewer.
        let _ = unsafe { MessageBoxW(None, &HSTRING::from(message), &HSTRING::from(label), MB_OK | MB_ICONWARNING) };
    }
}

pub fn starting_child_shown(pid: u32) -> Option<bool> {
    let win = crate::window::current_instance();
    let mut windows = win.detached.children.lock().unwrap_or_else(|e| e.into_inner());
    let d = windows.iter_mut().find(|d| d.child.id() == pid)?;
    if !matches!(d.child.try_wait(), Ok(None)) {
        return None;
    }
    drop(windows);
    Some(window_of(pid).is_some_and(is_same_session_group))
}

pub fn cancel_starting_child(pid: u32) {
    let win = crate::window::current_instance();
    let mut windows = win.detached.children.lock().unwrap_or_else(|e| e.into_inner());
    if let Some(i) = windows.iter().position(|d| d.child.id() == pid) {
        let mut d = windows.swap_remove(i);
        win.detached.has_children.store(!windows.is_empty(), Ordering::Release);
        drop(windows);
        refresh_parent_ui();
        if !matches!(d.child.try_wait(), Ok(None)) {
            return;
        }
        if let Some(w) = window_of(pid).filter(|w| is_same_session_group(*w)) {
            if unsafe { PostMessageW(Some(w), WM_CLOSE, WPARAM(0), LPARAM(0)) }.is_ok() {
                return;
            }
        }
        let _ = d.child.kill();
    }
}

/// Ask every popped-out display window to close cleanly (`WM_CLOSE`) so each
/// saves its window placement and sends `bye` to the host, waiting up to
/// `timeout` before falling back to process termination (and the job object).
pub fn close_all_detached(timeout: Duration) {
    let win = crate::window::current_instance();
    if detached() {
        return;
    }
    let children = std::mem::take(&mut *win.detached.children.lock().unwrap_or_else(|e| e.into_inner()));
    win.detached.has_children.store(false, Ordering::Release);
    if children.is_empty() {
        return;
    }
    refresh_parent_ui();
    let mut closing = Vec::new();
    for mut d in children {
        if !matches!(d.child.try_wait(), Ok(None)) {
            continue;
        }
        let pid = d.child.id();
        let close_sent = window_of(pid).filter(|w| is_session_window(*w)).is_some_and(|w| unsafe {
            PostMessageW(Some(w), WM_CLOSE, WPARAM(0), LPARAM(0)).is_ok()
        });
        if close_sent {
            closing.push(d);
        } else {
            let _ = d.child.kill();
        }
    }
    let deadline = Instant::now() + timeout;
    while !closing.is_empty() && Instant::now() < deadline {
        closing.retain_mut(|d| matches!(d.child.try_wait(), Ok(None)));
        if !closing.is_empty() {
            std::thread::sleep(Duration::from_millis(25));
        }
    }
    for mut d in closing {
        if matches!(d.child.try_wait(), Ok(None)) {
            log!("window for {}: did not close in {}ms, ending it", d.display, timeout.as_millis());
            let _ = d.child.kill();
        }
    }
}

/// This parent's tracked process continues to own its target while paused or minimized.
pub fn tracked_child(display: &str) -> Option<u32> {
    let key = display_prop(display)?;
    live_children().into_iter().find_map(|(initial, pid, _)| {
        // Once a HWND exists it can switch screens; its launch ID is no longer authoritative.
        let matches = match window_of(pid) {
            Some(w) => !unsafe { GetPropW(w, &key) }.is_invalid(),
            None => initial == display,
        };
        matches.then_some(pid)
    })
}

pub fn focus_tracked_child(pid: u32, display: &str) {
    // Never activate a modal dialog, another display or another host.
    let Some(key) = display_prop(display) else {
        return;
    };
    if let Some(w) = window_of(pid).filter(|w| !unsafe { GetPropW(*w, &key) }.is_invalid()) {
        unsafe {
            if IsIconic(w).as_bool() {
                let _ = ShowWindowAsync(w, SW_RESTORE);
            }
            let _ = SetForegroundWindow(w);
        }
    }
}

/// The displays whose window was opened but has not shown itself yet: for the
/// moment it takes to connect there is nothing to bring forward.
pub fn opening_ids() -> Vec<String> {
    let win = crate::window::current_instance();
    let _ = live_children();
    let mut g = win.detached.children.lock().unwrap_or_else(|e| e.into_inner());
    let mut out = Vec::new();
    for d in g.iter_mut() {
        if d.shown {
            continue;
        }
        if window_of(d.child.id()).is_some() {
            d.shown = true;
        } else {
            out.push(d.display.clone());
        }
    }
    out
}

/// Notes that no window could be opened for `display`: the menu says so for a
/// moment instead of quietly offering another one.
pub fn mark_failed(display: &str) {
    failed(display);
}

/// The same, for the places that already hold a display name.
fn failed(display: &str) {
    let win = crate::window::current_instance();
    win.detached
        .failed
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .push((display.to_string(), Instant::now()));
}

/// The displays whose window could not be opened a moment ago.
pub fn failed_ids() -> Vec<String> {
    let win = crate::window::current_instance();
    let mut g = win.detached.failed.lock().unwrap_or_else(|e| e.into_inner());
    g.retain(|(_, at)| at.elapsed() < FAILED_SHOW);
    g.iter().map(|(d, _)| d.clone()).collect()
}

/// The display windows still running, with their processes and how long they
/// have been running. Exited ones are forgotten here, once, for everything that
/// lists them — and so is one that never showed a window: a viewer connects
/// before it opens one, so past the grace it is stuck, its display is free
/// again, and this is the one place that decides it.
fn live_children() -> Vec<(String, u32, Instant)> {
    let win = crate::window::current_instance();
    let mut g = win.detached.children.lock().unwrap_or_else(|e| e.into_inner());
    g.retain_mut(|d| {
        // A window closed by hand leaves the way it came: exit code 0. One that
        // never came up leaves a failure code behind, and that is the only case
        // the menu has something to say about — a window closed the moment it
        // appeared is gone for a good reason.
        match d.child.try_wait() {
            Ok(None) => {}
            Ok(Some(code)) => {
                if !code.success() && !d.shown {
                    failed(&d.display);
                }
                return false;
            }
            Err(_) => return false,
        }
        if d.shown || d.since.elapsed() < START_GRACE {
            return true;
        }
        if window_of(d.child.id()).is_some() {
            d.shown = true;
            return true;
        }
        log!("window for {}: no window after {}s, ending it", d.display, START_GRACE.as_secs());
        failed(&d.display);
        let _ = d.child.kill();
        // Ending a process is asynchronous, and waiting for it here would hold
        // this lock — taken by the menu and by every captured mouse move — until
        // it leaves whatever it is stuck in. The handle closes with the child.
        false
    });
    win.detached.has_children.store(!g.is_empty(), Ordering::Release);
    g.iter().map(|d| (d.display.clone(), d.child.id(), d.since)).collect()
}

pub(crate) fn detached_display_ids() -> Vec<String> {
    let mut ids: Vec<_> = live_children().into_iter().map(|(display, _, _)| display).collect();
    ids.sort_unstable();
    ids.dedup();
    ids
}

/// Fast PID membership check for the `WM_MOUSEMOVE` hot path: skips mutex/syscalls
/// when no detached windows exist, and avoids `Child::try_wait()` and heap allocations.
fn has_child_pid(pid: u32) -> bool {
    let win = crate::window::current_instance();
    if !win.detached.has_children.load(Ordering::Acquire) {
        return false;
    }
    let g = win.detached.children.lock().unwrap_or_else(|e| e.into_inner());
    g.iter().any(|d| d.child.id() == pid)
}

/// A drag that leaves this window's picture goes to the window under the mouse:
/// its own when this window opened no others, the window that opened it
/// otherwise, which passes the point on to the display windows it owns.
pub(super) fn hand_off(x: i32, y: i32) {
    let win = crate::window::current_instance();
    let parent = parent_hwnd();
    let target = if parent == 0 {
        win.window.load(Ordering::Relaxed)
    } else if is_same_session_group(HWND(parent as *mut _)) {
        parent
    } else {
        return;
    };
    if target == 0 {
        return;
    }
    unsafe {
        let _ = PostMessageW(Some(HWND(target as *mut _)), WM_APP_POINT, WPARAM(x as u32 as usize), LPARAM(y as isize));
    }
}

/// The screen point, offered to every display window this one opened: the one
/// whose picture holds it takes it.
fn relay_pointer(x: i32, y: i32) {
    if !crate::window::current_instance().detached.has_children.load(Ordering::Acquire) {
        return;
    }
    let Some(top) = top_window_at(x, y) else {
        return;
    };
    let mut pid = 0u32;
    unsafe {
        GetWindowThreadProcessId(top, Some(&mut pid));
    }
    if !has_child_pid(pid) {
        return;
    }
    unsafe {
        let _ = PostMessageW(Some(top), WM_APP_POINT, WPARAM(x as u32 as usize), LPARAM(y as isize));
    }
}

/// The top-level window under the screen point, if any: the pointer goes to the
/// window it is over, never to one it is merely inside the rectangle of (a
/// covered window must not take a drag it cannot show).
fn top_window_at(x: i32, y: i32) -> Option<HWND> {
    unsafe {
        let w = WindowFromPoint(POINT { x, y });
        if w.is_invalid() {
            return None;
        }
        let root = GetAncestor(w, GA_ROOT);
        (!root.is_invalid()).then_some(root)
    }
}

/// The mouse is over this window at the screen point (x, y): put the host's
/// pointer on the same point of the display this window shows, so the window
/// being dragged is under the mouse and not off by the gap it crossed.
pub(super) fn hand_pointer_in(x: i32, y: i32) {
    let win = crate::window::current_instance();
    if game_mouse::active() {
        return;
    }
    if !input() {
        // A window that may not move the pointer can still be the one the point
        // is over — a viewer whose control was switched off while its display
        // windows kept it. Pass the point on rather than swallow it.
        if parent_hwnd() == 0 {
            relay_pointer(x, y);
        }
        return;
    }
    let me = win.window.load(Ordering::Relaxed);
    if me == 0 {
        return;
    }
    // The window on top at that point takes it; a window covered by another
    // application's leaves the host pointer alone.
    let on_top = top_window_at(x, y) == Some(HWND(me as *mut _));
    let pic = picture();
    let mut p = POINT { x, y };
    let mut c = RECT::default();
    unsafe {
        let _ = ScreenToClient(pic, &mut p);
        let _ = GetClientRect(pic, &mut c);
    }
    c.top = super::video_top_px(pic);
    if !on_top || outside(p.x, p.y, c) {
        if parent_hwnd() == 0 {
            relay_pointer(x, y);
        }
        return;
    }
    let lparam = LPARAM(((p.x as u32 & 0xffff) as isize) | (((p.y as u32 & 0xffff) as isize) << 16));
    let Some((sx, sy, _)) = to_stream(pic, lparam) else { return };
    // A sibling's drag supersedes our last local point, even if it returns to the sibling.
    super::invalidate_absolute_position();
    set_host_cursor(None);
    send(Msg::MouseMove { x: sx, y: sy });
}

/// Whether the window on top at the screen point can take a drag from this one:
/// a session window — the one that opened this, or a display window beside it —
/// or a display window this process opened. Any other window cannot carry a drag
/// it did not start, so the point stays with the window that did.
pub(super) fn hands_off_to(x: i32, y: i32, mine: HWND) -> bool {
    let Some(top) = top_window_at(x, y) else {
        return false;
    };
    if top == mine {
        return false;
    }
    // A popped-out window runs in a process of its own, so neither its parent
    // nor its own list of children holds its siblings. Match by both session
    // window class and the shared root session group property so drags never
    // stall when crossing another remote host's session window.
    if parent_hwnd() != 0 && is_same_session_group(top) {
        return true;
    }
    if !crate::window::current_instance().detached.has_children.load(Ordering::Acquire) {
        return false;
    }
    let mut pid = 0u32;
    unsafe {
        GetWindowThreadProcessId(top, Some(&mut pid));
    }
    has_child_pid(pid)
}

/// Checks whether the OS foreground window currently belongs to one of this
/// primary window's live popped-out display windows, returning
/// `(sibling_is_foreground, has_detached_windows)`.
pub(super) fn sibling_foreground_state(input_ok: bool) -> (bool, bool) {
    let win = crate::window::current_instance();
    if parent_hwnd() != 0 {
        return (false, false);
    }
    let my_hwnd = win.window.load(Ordering::Relaxed);
    let has_siblings = win.detached.has_children.load(Ordering::Acquire);
    if !input_ok || !has_siblings || my_hwnd == 0 {
        return (false, has_siblings);
    }
    let fg = unsafe { GetForegroundWindow() };
    if fg.is_invalid() || fg.0 as isize == my_hwnd {
        return (false, true);
    }
    if unsafe { IsIconic(fg) }.as_bool() || !is_same_session_group(fg) {
        return (false, true);
    }
    let mut pid = 0u32;
    unsafe {
        GetWindowThreadProcessId(fg, Some(&mut pid));
    }
    if pid == 0 {
        return (false, true);
    }
    let mut g = win.detached.children.lock().unwrap_or_else(|e| e.into_inner());
    let alive = g.iter_mut().any(|d| d.child.id() == pid && matches!(d.child.try_wait(), Ok(None)));
    (alive, !g.is_empty())
}

/// Find this parent's session HWND, not a titled warning/toolbar in the same process.
fn window_of(pid: u32) -> Option<HWND> {
    let mut found = (pid, HWND::default());
    unsafe {
        let _ = EnumWindows(Some(own_window), LPARAM(&mut found as *mut (u32, HWND) as isize));
    }
    (!found.1.0.is_null()).then_some(found.1)
}

/// EnumWindows callback: only the tracked process's verified session window.
unsafe extern "system" fn own_window(hwnd: HWND, lparam: LPARAM) -> BOOL {
    let found = unsafe { &mut *(lparam.0 as *mut (u32, HWND)) };
    let mut pid = 0u32;
    unsafe { GetWindowThreadProcessId(hwnd, Some(&mut pid)) };
    if pid != found.0 || !unsafe { IsWindowVisible(hwnd) }.as_bool() || !is_same_session_group(hwnd) {
        return BOOL(1);
    }
    found.1 = hwnd;
    BOOL(0)
}

/// A job that ends its processes when this process exits: when this process
/// goes away its last handle closes, which kills them all.
fn job() -> isize {
    let win = crate::window::current_instance();
    *win.detached.job.get_or_init(|| unsafe {
        let Ok(h) = CreateJobObjectW(None, None) else {
            return 0;
        };
        let mut info = JOBOBJECT_EXTENDED_LIMIT_INFORMATION::default();
        info.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
        let r = SetInformationJobObject(
            h,
            JobObjectExtendedLimitInformation,
            &info as *const _ as *const _,
            std::mem::size_of::<JOBOBJECT_EXTENDED_LIMIT_INFORMATION>() as u32,
        );
        if r.is_err() {
            let _ = CloseHandle(h);
            return 0;
        }
        h.0 as isize
    })
}

#[cfg(test)]
mod tests {
    use super::{
        FAILED_SHOW, clear_session_group, display_prop, failed, failed_ids,
        preparing_display, set_display_prop, set_session_group, window_session_group,
    };
    use std::time::{Duration, Instant};
    use windows::Win32::UI::WindowsAndMessaging::GetPropW;
    use windows::core::HSTRING;

    #[test]
    #[ignore = "opens a disposable native window; needs an interactive Windows desktop"]
    fn private_popout_native_wait_window_can_cancel() {
        use windows::Win32::Foundation::{LPARAM, WPARAM};
        use windows::Win32::UI::WindowsAndMessaging::{FindWindowW, IDCANCEL, IsWindowVisible, PostMessageW, WM_COMMAND};
        let title = format!("Remote Control private pop-out test {}", std::process::id());
        preparing_display(&title, |cancelled| {
            let deadline = Instant::now() + Duration::from_secs(5);
            let hwnd = loop {
                if let Ok(w) = unsafe { FindWindowW(None, &HSTRING::from(&title)) } {
                    if unsafe { IsWindowVisible(w) }.as_bool() {
                        break w;
                    }
                }
                assert!(Instant::now() < deadline, "native waiting window never appeared");
                std::thread::sleep(Duration::from_millis(25));
            };
            unsafe {
                PostMessageW(Some(hwnd), WM_COMMAND, WPARAM(IDCANCEL.0 as usize), LPARAM(0))?;
            }
            while !cancelled() {
                assert!(Instant::now() < deadline, "cancel did not reach the worker");
                std::thread::sleep(Duration::from_millis(25));
            }
            Ok(())
        })
        .unwrap();
    }

    #[test]
    fn a_window_that_could_not_be_opened_is_said_so_for_a_moment() {
        let win = crate::window::current_instance();
        let just = "test-display-failed-now";
        let stale = "test-display-failed-long-ago";
        failed(just);
        win.detached
            .failed
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .push((stale.to_string(), Instant::now() - FAILED_SHOW - Duration::from_secs(1)));
        let ids = failed_ids();
        assert!(ids.contains(&just.to_string()), "{ids:?}");
        assert!(!ids.contains(&stale.to_string()), "{ids:?}");
    }

    #[test]
    fn process_exit_reaps_without_ui_polling_and_preserves_failure_status() {
        use std::{process::{Command, Stdio}, sync::{Arc, atomic::Ordering}};
        use crate::{popout_link::ParentHub, window::{ViewerWindowHandle, WindowInstance}};

        let win = Arc::new(WindowInstance::empty());
        ViewerWindowHandle(win.clone()).with(|| {
            let hub = ParentHub::default();
            let launch = |cmd: &str| {
                let mut child = Command::new("cmd.exe").args(["/d", "/c", cmd])
                    .stdin(Stdio::piped()).stdout(Stdio::null()).spawn().unwrap();
                let pipe = hub.writer(child.stdin.take().unwrap()).unwrap();
                (child, pipe)
            };
            let (mut exited, pipe) = launch("exit /b 3");
            assert_eq!(exited.wait().unwrap().code(), Some(3));
            super::track_detached("early".into(), exited, pipe);
            assert!(!win.detached.has_children.load(Ordering::Acquire));
            assert_eq!(failed_ids(), ["early"]);

            // sort blocks on our pipe until EOF, so registration cannot race this part of the test.
            let (child, pipe) = launch("sort >nul & exit /b 7");
            super::track_detached("later".into(), child, pipe);
            assert_eq!(super::detached_display_ids(), ["later"]);
            hub.close();
            let deadline = Instant::now() + Duration::from_secs(5);
            // Observe the mirror, never a method that polls or prunes the children.
            while win.detached.has_children.load(Ordering::Acquire) {
                assert!(Instant::now() < deadline, "exit callback never ran");
                std::thread::sleep(Duration::from_millis(5));
            }
            assert!(win.detached.children.lock().unwrap().is_empty());
            assert_eq!(failed_ids(), ["early", "later"]);
        });
    }

    // No live host, input injection or visible windows. The child runs the actual
    // popout reader and message loop; the parent owns a real Child, HWND and Pipe.
    #[test]
    fn dock_closes_live_child_only_after_its_own_host_confirmation() {
        use std::{io::{BufRead, BufReader}, process::{Command, Stdio}};
        use crate::{audio::config::AudioSession, proto::MonitorDesc, quality::QualitySession, view::CtrlTx, window};
        use windows::Win32::{Foundation::{HWND, LPARAM, RECT, WPARAM}, UI::WindowsAndMessaging::{IsWindow, SendMessageW, WM_MOVING}};
        const NAME: &str = "window::detached::tests::dock_closes_live_child_only_after_its_own_host_confirmation";
        const GROUP: &str = "RC_DOCK_TEST_GROUP";
        let dir = std::env::temp_dir().join(format!("rc-dock-{}-{}", std::process::id(),
            std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap().as_nanos()));
        std::fs::create_dir(&dir).unwrap();
        let quality = QualitySession::at(dir.join("q"), "dock-fixture", None, None);
        let audio = AudioSession::at(dir.join("a"), "dock-fixture");
        let (tx, mut rx) = tokio::sync::mpsc::unbounded_channel();
        let state = window::WindowState::new(CtrlTx::new(tx, Instant::now()), (180, 100), false, false);
        if let Ok(group) = std::env::var(GROUP) {
            window::set_session_group_token(group.parse().unwrap());
            window::set_detached("live");
            let instance = window::current_instance();
            instance.bind_sessions(quality, audio).unwrap();
            window::open_on_ui(state, "dock child", (180, 100), false).unwrap();
            let list = ["live", "other"].map(|id| MonitorDesc { id: id.into(), ..Default::default() });
            window::set_monitors(0, &list);
            // The independent CLI display viewer may choose; a child owned by a parent may not.
            window::select_monitor_index(1);
            assert!(std::iter::from_fn(|| rx.try_recv().ok()).any(|s| matches!(s.msg, crate::proto::Msg::SelectMonitor { index: 1 })));
            window::set_monitors(1, &list);
            window::select_monitor_index(0);
            window::set_monitors(0, &list);
            while rx.try_recv().is_ok() {}
            window::set_parent(std::env::var("RC_DOCK_TEST_PARENT").unwrap().parse().unwrap());
            window::select_monitor_index(1);
            assert!(!std::iter::from_fn(|| rx.try_recv().ok()).any(|s| matches!(s.msg, crate::proto::Msg::SelectMonitor { .. })));
            assert_eq!(window::pinned_display().as_deref(), Some("live"));
            let hwnd = HWND(window::this_window() as _);
            let stale = instance.detached.arm_dock();
            // A second native move to a non-target sends no proposal. Even an already queued
            // confirmation of the first drop must not close this viewer on UI dispatch.
            let mut bounds = RECT::default();
            unsafe {
                SendMessageW(hwnd, WM_MOVING, None, Some(LPARAM(&mut bounds as *mut _ as _)));
                SendMessageW(hwnd, window::WM_APP_DOCK_CLOSE, Some(WPARAM(stale)), None);
                assert!(IsWindow(Some(hwnd)).as_bool());
            }
            let ticket = instance.detached.arm_dock();
            assert_ne!(ticket, stale);
            crate::popout_link::start_reader().unwrap();
            println!("DOCK_TEST_WINDOW={} {ticket}", window::this_window());
            std::thread::spawn(|| { std::thread::sleep(Duration::from_secs(15)); window::close(); });
            window::run_loop();
            std::fs::remove_dir_all(dir).unwrap();
            return;
        }

        let _lock = window::test_ui_host_lock();
        let parent = window::launch_instance(state, quality, audio, "dock owner", (180, 100), false).unwrap();
        let mut child = Command::new(std::env::current_exe().unwrap()).args(["--exact", NAME, "--nocapture"])
            .env(GROUP, parent.with(window::session_group_token).to_string())
            .env("RC_DOCK_TEST_PARENT", parent.with(window::this_window).to_string())
            .stdin(Stdio::piped()).stdout(Stdio::piped()).spawn().unwrap();
        let pid = child.id();
        let hub = crate::popout_link::ParentHub::default();
        let pipe = hub.writer(child.stdin.take().unwrap()).unwrap();
        let out = BufReader::new(child.stdout.take().unwrap());
        let mut lines = out.lines().map(Result::unwrap);
        let (hwnd, ticket): (isize, usize) = lines.find_map(|s| {
            let (h, t) = s.split_once("DOCK_TEST_WINDOW=")?.1.split_once(' ')?;
            Some((h.parse().unwrap(), t.parse().unwrap()))
        }).unwrap();
        parent.with(|| {
            window::track_detached_with_token("launch-id".into(), child, pipe, 7);
            let candidate = |token, id: &str| super::DockChild {
                hwnd, owner: window::this_window(), pid, token, ticket, display: id.into(), since: Instant::now(),
            };
            let list: Vec<_> = ["main", "live", "other"].iter().map(|id| MonitorDesc {
                id: (*id).into(), ..Default::default()
            }).collect();
            let selected = |rx: &mut tokio::sync::mpsc::UnboundedReceiver<crate::view::StampedMsg>| {
                std::iter::from_fn(|| rx.try_recv().ok()).filter_map(|s| match s.msg {
                    crate::proto::Msg::SelectMonitor { index } => Some(index),
                    crate::proto::Msg::VirtualDisplayClose { .. } => panic!("dock deleted a display"),
                    _ => None,
                }).collect::<Vec<_>>()
            };
            let pair = ["main", "launch-id"].map(|id| MonitorDesc { id: id.into(), ..Default::default() });
            window::set_monitors(0, &pair);
            assert_eq!(
                window::displays::tab_monitor_labels().iter().map(|c| c.index).collect::<Vec<_>>(),
                [0]
            );
            assert!(!window::displays::tab_screen_available(0, "main"));
            assert!(!window::displays::tab_screen_available(1, "launch-id"));
            window::set_monitors(0, &list);
            assert!(!candidate(7, "launch-id").matches());
            window::displays::dock_display(candidate(8, "live"));
            assert!(selected(&mut rx).is_empty());
            window::displays::dock_display(candidate(7, "live"));
            assert_eq!(selected(&mut rx), [1]);
            window::invalidate_dock_roster(); // a switch begun on the old connection is cancelled
            window::set_monitors(1, &list);
            window::invalidate_dock_roster(); // cached B is not confirmation on the new connection
            assert_eq!(window::monitors_list().0, 1); // no UI flicker
            assert!(!window::displays::can_dock_display("live"));
            window::displays::dock_display(candidate(7, "live"));
            assert!(selected(&mut rx).is_empty());
            window::set_monitors(0, &list);
            assert!(window::displays::can_dock_display("live"));
            window::displays::dock_display(candidate(7, "live"));
            assert_eq!(selected(&mut rx), [1]);
            window::set_monitors(0, &list); // rejected: a later unsolicited select must not close it
            window::set_monitors(1, &list);
            window::set_monitors(0, &list);
            window::displays::dock_display(candidate(7, "live"));
            window::select_monitor_index(2);
            assert_eq!(selected(&mut rx), [1, 2]);
            window::set_monitors(1, &list);
            window::set_monitors(2, &list);
            assert!(candidate(7, "live").matches());
            window::displays::dock_display(candidate(7, "live"));
            assert_eq!(selected(&mut rx), [1]);
            assert!(unsafe { IsWindow(Some(HWND(hwnd as _))) }.as_bool());
            window::set_monitors(1, &list);
            let deadline = Instant::now() + Duration::from_secs(3);
            while unsafe { IsWindow(Some(HWND(hwnd as _))) }.as_bool() {
                assert!(Instant::now() < deadline, "confirmed dock did not close the child");
                std::thread::sleep(Duration::from_millis(10));
            }
            assert!(!window::is_closed());
        });
        parent.close();
        parent.wait_closed();
        std::fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn session_group_property_isolates_different_hosts() {
        use windows::Win32::UI::WindowsAndMessaging::{
            CreateWindowExW, DestroyWindow, HWND_MESSAGE, WINDOW_EX_STYLE, WINDOW_STYLE,
        };
        use windows::core::w;

        let make_msg_wnd = || unsafe {
            CreateWindowExW(
                WINDOW_EX_STYLE::default(),
                w!("STATIC"),
                None,
                WINDOW_STYLE::default(),
                0,
                0,
                0,
                0,
                Some(HWND_MESSAGE),
                None,
                None,
                None,
            )
            .unwrap()
        };
        let host1_main = make_msg_wnd();
        let host1_popout = make_msg_wnd();
        let host2_main = make_msg_wnd();

        set_session_group(host1_main, host1_main.0 as isize);
        set_session_group(host1_popout, host1_main.0 as isize);
        set_session_group(host2_main, host2_main.0 as isize);

        assert_eq!(window_session_group(host1_popout), host1_main.0 as isize);
        assert_eq!(window_session_group(host1_main), window_session_group(host1_popout));
        assert_ne!(window_session_group(host1_popout), window_session_group(host2_main));

        // The same HWND survives a monitor switch; match its current target, not the original ID.
        let key2 = display_prop("virtual-2").unwrap();
        let key3 = display_prop("virtual-3").unwrap();
        set_display_prop(host1_popout, None, Some("virtual-2"));
        assert!(!unsafe { GetPropW(host1_popout, &key2) }.is_invalid());
        set_display_prop(host1_popout, Some("virtual-2"), Some("virtual-3"));
        assert!(unsafe { GetPropW(host1_popout, &key2) }.is_invalid());
        assert!(!unsafe { GetPropW(host1_popout, &key3) }.is_invalid());
        set_display_prop(host1_popout, Some("virtual-3"), None);
        clear_session_group(host1_popout);
        assert_eq!(window_session_group(host1_popout), 0);

        unsafe {
            let _ = DestroyWindow(host1_main);
            let _ = DestroyWindow(host1_popout);
            let _ = DestroyWindow(host2_main);
        }
    }
}
