//! Linux lobby tray (`ksni` StatusNotifierItem) and single-instance IPC over
//! Unix domain sockets (`pipe.rs`).
//! When no StatusNotifier watcher is available (e.g. stock GNOME without
//! AppIndicator), `has_tray()` is false so closing the window quits cleanly
//! instead of stranding the user without a control surface.

use std::{
    cell::Cell,
    path::{Path, PathBuf},
    sync::{
        Mutex, OnceLock,
        atomic::{AtomicBool, Ordering},
    },
    time::Duration,
};

use ksni::blocking::TrayMethods;

use crate::{hotkeys::Hotkey, i18n::tr};

pub(crate) fn profile_id(key: &Path) -> u64 {
    use sha2::{Digest, Sha256};
    let dir = crate::store::data_dir(key);
    let digest = Sha256::digest(dir.as_os_str().as_encoded_bytes());
    u64::from_be_bytes(digest[..8].try_into().unwrap())
}

fn lobby_pipe(profile: u64) -> String {
    format!("rc-l-{profile:016x}")
}

static KEY_PATH: OnceLock<PathBuf> = OnceLock::new();
static DRAWABLE: AtomicBool = AtomicBool::new(false);
static NOTIFYING: AtomicBool = AtomicBool::new(false);
static QUITTING: AtomicBool = AtomicBool::new(false);
static WANT_VISIBLE: AtomicBool = AtomicBool::new(false);

struct Handlers {
    shown: Box<dyn Fn() + Send + Sync>,
    disconnect: Box<dyn Fn() + Send + Sync>,
    quit: Box<dyn Fn() + Send + Sync>,
}

#[derive(Clone, Debug, Default, PartialEq, Eq)]
struct TrayStatus {
    hosting: Option<String>,
    online: bool,
    en: bool,
}

static STATUS: Mutex<TrayStatus> = Mutex::new(TrayStatus {
    hosting: None,
    online: false,
    en: false,
});

fn peer_label(name: &str) -> String {
    let mut chars = name.trim().chars().filter(|c| {
        !c.is_control()
            && !matches!(c, '\u{061c}' | '\u{200e}' | '\u{200f}' | '\u{202a}'..='\u{202e}' | '\u{2066}'..='\u{2069}')
    });
    let mut short: String = chars.by_ref().take(24).collect();
    if chars.next().is_some() {
        short.push('…');
    }
    short
}

fn tray_tooltip(hosting: Option<&str>, online: bool, en: bool) -> String {
    if let Some(name) = hosting {
        let name = peer_label(name);
        let active = if en { "Remote control active" } else { "正在被远程控制" };
        return if name.is_empty() { active.into() } else { format!("{active} · {name}") };
    }
    match (online, en) {
        (true, true) => "Remote Control · Online".into(),
        (true, false) => "Remote Control · 在线".into(),
        (false, true) => "Remote Control · Offline".into(),
        (false, false) => "Remote Control · 离线".into(),
    }
}

fn disconnect_label(name: &str, en: bool) -> String {
    let name = peer_label(name);
    let label = if en { "Disconnect" } else { "断开控制" };
    if name.is_empty() {
        label.into()
    } else if en {
        format!("{label} ({name})")
    } else {
        format!("{label}（{name}）")
    }
}

fn open_received_folder() {
    let key = KEY_PATH.get().cloned();
    let _ = std::thread::Builder::new().name("tray-open-received".into()).spawn(move || {
        if let Err(e) = crate::files::open_host_transfer_dir(false, key.as_deref()) {
            crate::log!("tray: open received folder: {e:#}");
        }
    });
}

pub(super) fn sync_status(hosting: Option<String>, _service: bool, online: bool) {
    let next = TrayStatus {
        hosting,
        online,
        en: crate::i18n::is_en(),
    };
    {
        let mut cur = STATUS.lock().unwrap_or_else(|e| e.into_inner());
        if *cur == next {
            return;
        }
        *cur = next.clone();
    }
    if let Some(handle) = TRAY_HANDLE.lock().unwrap().clone() {
        handle.update(move |tray| {
            tray.hosting = next.hosting;
            tray.online = next.online;
        });
    }
}

static HANDLERS: OnceLock<Handlers> = OnceLock::new();

#[derive(Clone, Copy, Debug)]
pub enum Cmd {
    Show,
    Hide,
    WatcherLost,
}

static HOST: OnceLock<Box<dyn Fn(Cmd) + Send + Sync>> = OnceLock::new();
static TRAY_HANDLE: Mutex<Option<ksni::blocking::Handle<LinuxTray>>> = Mutex::new(None);
static TRAY_PIXMAPS: OnceLock<Vec<ksni::Icon>> = OnceLock::new();

const APP_ICON_ICO: &[u8] = include_bytes!("../../assets/icon.ico");
const PNG_SIG: &[u8; 8] = b"\x89PNG\r\n\x1a\n";

fn ico_png_entries(ico: &[u8]) -> impl Iterator<Item = (u32, u32, &[u8])> {
    let count = if ico.len() >= 6 && u16::from_le_bytes([ico[0], ico[1]]) == 0 && u16::from_le_bytes([ico[2], ico[3]]) == 1 {
        u16::from_le_bytes([ico[4], ico[5]]) as usize
    } else {
        0
    };
    (0..count).filter_map(move |i| {
        let off = 6 + i * 16;
        let entry = ico.get(off..off + 16)?;
        let w = if entry[0] == 0 { 256 } else { entry[0] as u32 };
        let h = if entry[1] == 0 { 256 } else { entry[1] as u32 };
        let size = u32::from_le_bytes([entry[8], entry[9], entry[10], entry[11]]) as usize;
        let data_off = u32::from_le_bytes([entry[12], entry[13], entry[14], entry[15]]) as usize;
        let slice = ico.get(data_off..data_off.checked_add(size)?)?;
        slice.starts_with(PNG_SIG).then_some((w, h, slice))
    })
}

fn decode_png_rgba(data: &[u8]) -> Option<(u32, u32, Vec<u8>)> {
    let mut dec = png::Decoder::new(std::io::Cursor::new(data));
    dec.set_transformations(png::Transformations::normalize_to_color8());
    let mut reader = dec.read_info().ok()?;
    let mut buf = vec![0u8; reader.output_buffer_size()];
    let frame = reader.next_frame(&mut buf).ok()?;
    let bytes = &buf[..frame.buffer_size()];
    let rgba = match frame.color_type {
        png::ColorType::Rgba => bytes.to_vec(),
        png::ColorType::Rgb => bytes.chunks_exact(3).flat_map(|p| [p[0], p[1], p[2], 255]).collect(),
        png::ColorType::GrayscaleAlpha => bytes.chunks_exact(2).flat_map(|p| [p[0], p[0], p[0], p[1]]).collect(),
        png::ColorType::Grayscale => bytes.iter().flat_map(|&g| [g, g, g, 255]).collect(),
        _ => return None,
    };
    Some((frame.width, frame.height, rgba))
}

pub(super) fn app_icon_rgba(preferred: u32) -> Option<(u32, u32, Vec<u8>)> {
    let entries: Vec<_> = ico_png_entries(APP_ICON_ICO).collect();
    let chosen = entries
        .iter()
        .find(|&&(w, h, _)| w == preferred && h == preferred)
        .or_else(|| entries.iter().filter(|&&(w, _, _)| w <= 64).max_by_key(|&&(w, _, _)| w))
        .or_else(|| entries.first())?;
    decode_png_rgba(chosen.2)
}

fn tray_icon_pixmaps() -> &'static [ksni::Icon] {
    TRAY_PIXMAPS.get_or_init(|| {
        const TRAY_SIZES: &[u32] = &[16, 24, 32, 48, 64];
        ico_png_entries(APP_ICON_ICO)
            .filter(|&(w, h, _)| w == h && TRAY_SIZES.contains(&w))
            .filter_map(|(_, _, png_bytes)| {
                let (w, h, rgba) = decode_png_rgba(png_bytes)?;
                let mut data = Vec::with_capacity(rgba.len());
                for px in rgba.chunks_exact(4) {
                    // StatusNotifierItem expects ARGB32 in network byte order (big-endian).
                    data.extend_from_slice(&[px[3], px[0], px[1], px[2]]);
                }
                Some(ksni::Icon { width: w as i32, height: h as i32, data })
            })
            .collect()
    })
}

struct LinuxTray {
    watcher_online: Cell<bool>,
    hosting: Option<String>,
    online: bool,
}

impl ksni::Tray for LinuxTray {
    fn id(&self) -> String {
        "remote-control".into()
    }
    fn icon_name(&self) -> String {
        if tray_icon_pixmaps().is_empty() { "computer".into() } else { String::new() }
    }
    fn icon_pixmap(&self) -> Vec<ksni::Icon> {
        tray_icon_pixmaps().to_vec()
    }
    fn title(&self) -> String {
        tray_tooltip(self.hosting.as_deref(), self.online, crate::i18n::is_en())
    }
    fn activate(&mut self, _: i32, _: i32) {
        show();
    }
    fn watcher_online(&self) {
        self.watcher_online.set(true);
    }
    fn watcher_offline(&self, _: ksni::OfflineReason) -> bool {
        self.watcher_online.set(false);
        tell_host(Cmd::WatcherLost);
        true
    }
    fn menu(&self) -> Vec<ksni::MenuItem<Self>> {
        use ksni::menu::StandardItem;
        let en = crate::i18n::is_en();
        let mut items: Vec<ksni::MenuItem<Self>> = Vec::new();
        if let Some(name) = self.hosting.as_deref() {
            items.push(
                StandardItem {
                    label: disconnect_label(name, en),
                    activate: Box::new(|_: &mut Self| {
                        std::thread::spawn(|| {
                            if let Some(hs) = HANDLERS.get() {
                                (hs.disconnect)();
                            }
                        });
                    }),
                    ..Default::default()
                }
                .into(),
            );
            items.push(ksni::MenuItem::Separator);
        }
        items.push(
            StandardItem {
                label: tr("打开 Remote Control", "Open Remote Control").into(),
                activate: Box::new(|_: &mut Self| show()),
                ..Default::default()
            }
            .into(),
        );
        items.push(
            StandardItem {
                label: tr("打开接收文件夹", "Open received files folder").into(),
                activate: Box::new(|_: &mut Self| open_received_folder()),
                ..Default::default()
            }
            .into(),
        );
        items.push(ksni::MenuItem::Separator);
        items.push(
            StandardItem {
                label: tr("退出", "Quit").into(),
                activate: Box::new(|_: &mut Self| {
                    std::thread::spawn(quit);
                }),
                ..Default::default()
            }
            .into(),
        );
        items
    }
}

pub(crate) fn has_tray() -> bool {
    // ksni holds its tray lock through re-registration, including the failure callback.
    // Read under that lock so a new watcher name alone doesn't count as a working icon.
    let handle = TRAY_HANDLE.lock().unwrap().clone();
    handle.and_then(|h| h.update(|tray| tray.watcher_online.get())).unwrap_or(false)
}

pub(super) fn set_drawable(drawable: bool) {
    DRAWABLE.store(drawable, Ordering::Relaxed);
}

// No clipboard/file contents, peer names or user strings in notification previews.
pub(super) fn notify_text() {
    notify(tr(
        "收到新文字，请打开大厅查看",
        "New text received. Open the lobby to view it.",
    ));
}

pub(super) fn notify_transfer() {
    notify(tr(
        "有新的传输会话，请打开大厅查看",
        "A transfer session has started. Open the lobby to view it.",
    ));
}

fn notify(body: &'static str) {
    if HANDLERS.get().is_none()
        || DRAWABLE.load(Ordering::Relaxed)
        || QUITTING.load(Ordering::Relaxed)
        || NOTIFYING.swap(true, Ordering::AcqRel)
    {
        return;
    }
    let started = std::thread::Builder::new().name("lobby-notify".into()).spawn(move || {
        let result = std::process::Command::new("notify-send")
            .args(["--app-name=Remote Control", "Remote Control", body])
            .status();
        if !result.is_ok_and(|s| s.success()) {
            crate::log!("lobby: notification unavailable");
        }
        NOTIFYING.store(false, Ordering::Release);
    });
    if started.is_err() {
        NOTIFYING.store(false, Ordering::Release);
    }
}

pub(crate) fn set_host(f: impl Fn(Cmd) + Send + Sync + 'static) {
    let _ = HOST.set(Box::new(f));
}

fn tell_host(c: Cmd) {
    if let Some(h) = HOST.get() {
        h(c);
    }
}

pub fn want_visible() -> bool {
    WANT_VISIBLE.load(Ordering::SeqCst)
}

pub fn show() {
    WANT_VISIBLE.store(true, Ordering::SeqCst);
    tell_host(Cmd::Show);
}

pub(crate) fn notify_shown() {
    if let Some(hs) = HANDLERS.get() {
        (hs.shown)();
    }
}

pub(super) fn restore_if_hidden() {
    if !QUITTING.load(Ordering::SeqCst) {
        show();
    }
}

pub fn hide() {
    if !has_tray() {
        quit();
        return;
    }
    WANT_VISIBLE.store(false, Ordering::SeqCst);
    set_drawable(false);
    tell_host(Cmd::Hide);
}

pub fn quit() {
    if QUITTING.swap(true, Ordering::SeqCst) {
        return;
    }
    tell_host(Cmd::Hide);
    if let Some(handle) = TRAY_HANDLE.lock().unwrap().take() {
        handle.shutdown();
    }
    match HANDLERS.get() {
        Some(hs) => (hs.quit)(),
        None => std::process::exit(0),
    }
}

pub fn open_running(key: &Path) -> bool {
    crate::pipe::call(&lobby_pipe(profile_id(key)), "show", Duration::from_millis(500)).is_ok_and(|a| a == "ok")
}

pub fn spawn(
    key: &Path,
    shown: impl Fn() + Send + Sync + 'static,
    disconnect: impl Fn() + Send + Sync + 'static,
    quit_fn: impl Fn() + Send + Sync + 'static,
) {
    let profile = profile_id(key);
    let _ = KEY_PATH.set(key.to_path_buf());
    let _ = HANDLERS.set(Handlers {
        shown: Box::new(shown),
        disconnect: Box::new(disconnect),
        quit: Box::new(quit_fn),
    });
    let _ = std::thread::Builder::new().name("lobby-show".into()).spawn(move || {
        let r = crate::pipe::serve(&lobby_pipe(profile), crate::pipe::Access::Owner, |req| {
            if QUITTING.load(Ordering::SeqCst) {
                return "no".into();
            }
            match req {
                "show" => show(),
                _ => return "no".into(),
            }
            "ok".into()
        });
        crate::log!("lobby show socket: {r:?}");
    });
}

pub(crate) fn install() {
    if HANDLERS.get().is_none() || TRAY_HANDLE.lock().unwrap().is_some() {
        return;
    }
    let initial = STATUS.lock().unwrap_or_else(|e| e.into_inner()).clone();
    match (LinuxTray {
        watcher_online: Cell::new(true),
        hosting: initial.hosting,
        online: initial.online,
    })
    .spawn()
    {
        Ok(handle) => {
            *TRAY_HANDLE.lock().unwrap() = Some(handle);
        }
        Err(e) => {
            crate::log!("lobby: StatusNotifier tray unavailable, closing window will quit: {e:#}");
        }
    }
}

pub(super) fn boss_registered() -> bool {
    false
}

pub(super) fn set_boss_key(_key: Option<Hotkey>) -> anyhow::Result<()> {
    Ok(())
}

pub(super) fn reload_hotkeys() {}