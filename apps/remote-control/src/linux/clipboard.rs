//! Linux clipboard adapter for `clipsync` and the lobby.
//! - X11: native `arboard` / X11 CLIPBOARD text + image sync (host X11 continues
//!   to use `x11_clipboard` + `x11_clipfiles`).
//! - Wayland: native `smithay-clipboard` bound to winit's `wl_display` handle.
//!   Write on incoming remote text; read on viewer focus gain.

use std::{
    hash::{DefaultHasher, Hash, Hasher},
    path::PathBuf,
    sync::{Arc, Mutex, atomic::{AtomicBool, AtomicU64, Ordering}},
    thread::{JoinHandle, Thread},
    time::Duration,
};

use anyhow::{Result, bail};
use raw_window_handle::{HasDisplayHandle, RawDisplayHandle};
use winit::event_loop::OwnedDisplayHandle;
use tokio::sync::watch;

use crate::{
    clipsync::TabClipboard as TabOwner,
    clipfiles::{self, Entry, Source},
    log,
};

pub const MAX_TEXT: usize = 16 << 20;
pub const MAX_PIXELS: u64 = 40_000_000;
pub const MAX_TRANSFER: usize = 64 << 20;

pub const FORMAT_TEXT: u8 = 1;
pub const FORMAT_PNG: u8 = 2;
pub const FORMAT_FILES: u8 = 3;

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct Image {
    pub width: u32,
    pub height: u32,
    /// RGBA rows, top-down, straight alpha.
    pub rgba: Vec<u8>,
}

#[derive(Clone)]
pub struct Remote {
    pub src: Arc<Source>,
    pub entries: Arc<Vec<Entry>>,
}

impl std::fmt::Debug for Remote {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "Remote(copy {}, {})", self.src.seq, clipfiles::describe(&self.entries))
    }
}

impl PartialEq for Remote {
    fn eq(&self, o: &Remote) -> bool {
        Arc::ptr_eq(&self.src, &o.src)
    }
}

impl Eq for Remote {}

impl Hash for Remote {
    fn hash<H: Hasher>(&self, h: &mut H) {
        self.src.seq.hash(h);
        self.entries.hash(h);
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub enum Content {
    Text(String),
    Image(Image),
    Files(Vec<PathBuf>),
    Remote(Remote),
}

impl Content {
    pub fn describe(&self) -> String {
        match self {
            Content::Text(t) => format!("text ({} bytes)", t.len()),
            Content::Image(i) => format!("image {}x{}", i.width, i.height),
            Content::Files(p) => format!("{} copied files or folders", p.len()),
            Content::Remote(r) => clipfiles::describe(&r.entries),
        }
    }

    fn digest(&self) -> u64 {
        let mut h = DefaultHasher::new();
        self.hash(&mut h);
        h.finish()
    }

    pub fn encode(&self) -> Result<(u8, Vec<u8>)> {
        Ok(match self {
            Content::Text(t) => (FORMAT_TEXT, t.as_bytes().to_vec()),
            Content::Image(i) => (FORMAT_PNG, png_encode(i)?),
            Content::Files(_) | Content::Remote(_) => bail!("files are not sent as clipboard data"),
        })
    }

    pub fn decode(format: u8, data: &[u8]) -> Result<Content> {
        Ok(match format {
            FORMAT_TEXT => {
                if data.len() > MAX_TEXT {
                    bail!("text of {} bytes is too long", data.len());
                }
                Content::Text(String::from_utf8_lossy(data).into_owned())
            }
            FORMAT_PNG => Content::Image(png_decode(data)?),
            f => bail!("unknown clipboard format {f}"),
        })
    }
}

fn check_size(width: u64, height: u64) -> Result<()> {
    if width == 0 || height == 0 || width * height > MAX_PIXELS {
        bail!("image {width}x{height} is empty or larger than {MAX_PIXELS} pixels");
    }
    Ok(())
}

pub fn png_encode(img: &Image) -> Result<Vec<u8>> {
    let mut out = Vec::new();
    let mut enc = png::Encoder::new(&mut out, img.width, img.height);
    enc.set_color(png::ColorType::Rgba);
    enc.set_depth(png::BitDepth::Eight);
    enc.set_compression(png::Compression::Fast);
    enc.write_header()?.write_image_data(&img.rgba)?;
    Ok(out)
}

pub fn png_decode(data: &[u8]) -> Result<Image> {
    let mut dec = png::Decoder::new(std::io::Cursor::new(data));
    dec.set_transformations(png::Transformations::normalize_to_color8());
    let mut reader = dec.read_info()?;
    let info = reader.info();
    check_size(info.width as u64, info.height as u64)?;
    let mut buf = vec![0; reader.output_buffer_size()];
    let frame = reader.next_frame(&mut buf)?;
    let (w, h) = (frame.width, frame.height);
    let rgba = match frame.color_type {
        png::ColorType::Rgba => {
            buf.truncate(frame.buffer_size());
            buf
        },
        png::ColorType::Rgb => buf[..frame.buffer_size()]
            .chunks_exact(3)
            .flat_map(|p| [p[0], p[1], p[2], 255])
            .collect(),
        png::ColorType::GrayscaleAlpha => buf[..frame.buffer_size()]
            .chunks_exact(2)
            .flat_map(|p| [p[0], p[0], p[0], p[1]])
            .collect(),
        png::ColorType::Grayscale => buf[..frame.buffer_size()]
            .iter()
            .flat_map(|&g| [g, g, g, 255])
            .collect(),
        png::ColorType::Indexed => bail!("indexed png after normalization"),
    };
    Ok(Image { width: w, height: h, rgba })
}

fn is_wayland() -> bool {
    std::env::var_os("WAYLAND_DISPLAY").is_some_and(|v| !v.is_empty())
}

struct WaylandWorkerEntry {
    worker_id: u64,
    focus_sync: Arc<AtomicBool>,
    thread: Thread,
}

static WAYLAND_CLIPBOARD: Mutex<Option<smithay_clipboard::Clipboard>> = Mutex::new(None);
static WAYLAND_WORKERS: Mutex<Vec<WaylandWorkerEntry>> = Mutex::new(Vec::new());
static NEXT_WAYLAND_WORKER: AtomicU64 = AtomicU64::new(1);

/// One clipboard attachment per event loop, independent of its windows.
pub(crate) struct SharedClipboardOwner {
    _display: OwnedDisplayHandle,
}

impl SharedClipboardOwner {
    pub(crate) fn attach(display: OwnedDisplayHandle) -> Option<Self> {
        let RawDisplayHandle::Wayland(wl) = display.display_handle().ok()?.as_raw() else { return None };
        // SAFETY: the owned display outlives the clipboard, including during Drop.
        let cb = unsafe { smithay_clipboard::Clipboard::new(wl.display.as_ptr()) };
        *WAYLAND_CLIPBOARD.lock().unwrap_or_else(|e| e.into_inner()) = Some(cb);
        Some(Self { _display: display })
    }
}

impl Drop for SharedClipboardOwner {
    fn drop(&mut self) {
        let old = WAYLAND_CLIPBOARD.lock().unwrap_or_else(|e| e.into_inner()).take();
        drop(old);
    }
}

pub(crate) fn sync_on_focus() {
    if !is_wayland() {
        return;
    }
    let workers = WAYLAND_WORKERS.lock().unwrap_or_else(|e| e.into_inner());
    for entry in workers.iter() {
        entry.focus_sync.store(true, Ordering::Release);
        entry.thread.unpark();
    }
}

fn wayland_read_text() -> Option<String> {
    let text = WAYLAND_CLIPBOARD
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .as_ref()?
        .load()
        .ok()?;
    (!text.is_empty() && text.len() <= MAX_TEXT).then_some(text)
}

fn wayland_write_text(text: &str) -> Result<()> {
    let guard = WAYLAND_CLIPBOARD.lock().unwrap_or_else(|e| e.into_inner());
    let Some(cb) = guard.as_ref() else {
        bail!("Wayland clipboard is not attached to a window");
    };
    cb.store(text);
    Ok(())
}

static X11_CLIPBOARD: Mutex<Option<arboard::Clipboard>> = Mutex::new(None);

fn with_x11<T>(f: impl FnOnce(&mut arboard::Clipboard) -> Result<T>) -> Result<T> {
    let mut guard = X11_CLIPBOARD.lock().unwrap_or_else(|e| e.into_inner());
    if guard.is_none() {
        *guard = Some(arboard::Clipboard::new()?);
    }
    f(guard.as_mut().unwrap())
}

struct X11Watch {
    conn: x11rb::rust_connection::RustConnection,
    clipboard: x11rb::protocol::xproto::Atom,
}

impl X11Watch {
    fn open() -> Option<Self> {
        use x11rb::{
            connection::Connection,
            protocol::{
                xfixes::{ConnectionExt as _, SelectionEventMask},
                xproto::ConnectionExt as _,
            },
            rust_connection::RustConnection,
        };
        let (conn, screen_num) = RustConnection::connect(None).ok()?;
        let clipboard = conn.intern_atom(false, b"CLIPBOARD").ok()?.reply().ok()?.atom;
        conn.xfixes_query_version(1, 0).ok()?.reply().ok()?;
        let root = conn.setup().roots[screen_num].root;
        conn.xfixes_select_selection_input(root, clipboard, SelectionEventMask::SET_SELECTION_OWNER)
            .ok()?
            .check()
            .ok()?;
        Some(Self { conn, clipboard })
    }

    fn take_changed(&self) -> bool {
        use x11rb::{connection::Connection, protocol::Event};
        let mut changed = false;
        while let Ok(Some(ev)) = self.conn.poll_for_event() {
            if let Event::XfixesSelectionNotify(e) = ev
                && e.selection == self.clipboard
            {
                changed = true;
            }
        }
        changed
    }
}

pub(crate) fn get_text() -> Option<String> {
    if is_wayland() {
        return wayland_read_text();
    }
    let text = with_x11(|cb| Ok(cb.get_text().ok())).ok()??;
    (!text.is_empty() && text.len() <= MAX_TEXT).then_some(text)
}

pub(crate) fn set_text(text: String) -> Result<()> {
    if is_wayland() {
        return wayland_write_text(&text);
    }
    with_x11(|cb| {
        cb.set_text(text)?;
        Ok(())
    })
}

fn x11_read_image(cb: &mut arboard::Clipboard) -> Result<Option<Content>> {
    let img = match cb.get_image() {
        Ok(i) => i,
        Err(arboard::Error::ContentNotAvailable) => return Ok(None),
        Err(e) => return Err(e.into()),
    };
    let (w, h) = (u32::try_from(img.width)?, u32::try_from(img.height)?);
    check_size(u64::from(w), u64::from(h))?;
    Ok(Some(Content::Image(Image { width: w, height: h, rgba: img.bytes.into_owned() })))
}

fn x11_read_text(cb: &mut arboard::Clipboard) -> Result<Option<Content>> {
    let t = match cb.get_text() {
        Ok(t) => t,
        Err(arboard::Error::ContentNotAvailable) => return Ok(None),
        Err(e) => return Err(e.into()),
    };
    Ok((!t.is_empty() && t.len() <= MAX_TEXT).then_some(Content::Text(t)))
}

fn x11_read(cb: &mut arboard::Clipboard, prefer_image: bool) -> Result<Option<Content>> {
    let read: [fn(&mut arboard::Clipboard) -> Result<Option<Content>>; 2] = if prefer_image {
        [x11_read_image, x11_read_text]
    } else {
        [x11_read_text, x11_read_image]
    };
    let first = read[0](cb);
    if matches!(first, Ok(Some(_))) { return first; }
    match read[1](cb) {
        Ok(None) => first,
        other => other,
    }
}

pub struct Clipboard {
    pending: Arc<Mutex<Option<(Content, u64)>>>,
    stop: Arc<AtomicBool>,
    thread: Option<JoinHandle<()>>,
}

impl Clipboard {
    pub fn start(changed: watch::Sender<Mutex<Option<(Content, u64)>>>, service: bool) -> Result<Clipboard> {
        Self::start_with_owner(changed, service, None)
    }

    pub(crate) fn start_with_owner(
        changed: watch::Sender<Mutex<Option<(Content, u64)>>>,
        _service: bool,
        owner: Option<TabOwner>,
    ) -> Result<Clipboard> {
        let pending = Arc::new(Mutex::new(None));
        let incoming = pending.clone();
        let stop = Arc::new(AtomicBool::new(false));
        let stop_bg = stop.clone();
        let wayland = is_wayland();
        let watch = if wayland { None } else { X11Watch::open() };
        let read = |prefer_image| with_x11(|cb| x11_read(cb, prefer_image));
        // Bind on this thread: never publish what was already on the clipboard.
        let mut baseline = wayland;
        let mut initial_digest = None;
        if !wayland && let Ok(initial) = read(watch.is_some()) {
            initial_digest = initial.as_ref().map(Content::digest);
            baseline = true;
        }
        let thread = std::thread::Builder::new().name("clipboard".into()).spawn(move || {
            // Every hosted tab observes the same OS clipboard. A tab gaining focus
            // must not forward a previous tab's remote write as a fresh local copy.
            static HOSTED_DIGEST: Mutex<Option<u64>> = Mutex::new(None);
            let private_digest = Mutex::new(initial_digest);
            let synced = if owner.is_some() { &HOSTED_DIGEST } else { &private_digest };
            if !wayland && owner.as_ref().is_some_and(TabOwner::is_active) {
                *synced.lock().unwrap() = initial_digest;
            }
            let wayland_entry = if wayland {
                let worker_id = NEXT_WAYLAND_WORKER.fetch_add(1, Ordering::Relaxed);
                let focus_sync = Arc::new(AtomicBool::new(false));
                WAYLAND_WORKERS.lock().unwrap_or_else(|e| e.into_inner()).push(WaylandWorkerEntry {
                    worker_id,
                    focus_sync: Arc::clone(&focus_sync),
                    thread: std::thread::current(),
                });
                Some((worker_id, focus_sync))
            } else {
                None
            };
            while !stop_bg.load(Ordering::Acquire) {
                let epoch = owner.as_ref().map_or(Some(0), TabOwner::epoch);
                let next = incoming.lock().unwrap().take();
                if let Some((c, write_epoch)) = next {
                    let mut synced = synced.lock().unwrap();
                    // Re-check tab ownership immediately before native clipboard write so late
                    // queued writes from backgrounded tabs are dropped cleanly.
                    if owner.as_ref().is_none_or(|tab| tab.epoch() == Some(write_epoch)) {
                        let res = match &c {
                            Content::Text(t) => if wayland {
                                wayland_write_text(t)
                            } else {
                                with_x11(|cb| Ok(cb.set_text(t.as_str())?))
                            },
                            Content::Image(i) => copy_image((), i),
                            Content::Files(_) | Content::Remote(_) => {
                                Err(anyhow::anyhow!("file selections are not supported by the Linux viewer clipboard"))
                            }
                        };
                        match res {
                            Ok(()) => {
                                baseline = true;
                                *synced = Some(c.digest());
                                log!("clipboard: set {}", c.describe());
                            }
                            Err(e) => log!("clipboard: {e:#}"),
                        }
                    }
                }
                if let Some((_, focus_sync)) = &wayland_entry {
                    if focus_sync.swap(false, Ordering::AcqRel)
                        && let Some(epoch) = epoch
                        && let Some(c) = wayland_read_text().map(Content::Text)
                    {
                        let digest = Some(c.digest());
                        let mut synced = synced.lock().unwrap();
                        if digest != *synced && owner.as_ref().is_none_or(|tab| tab.epoch() == Some(epoch)) {
                            *synced = digest;
                            if changed.send(Mutex::new(Some((c, epoch)))).is_err() {
                                break;
                            }
                        }
                    }
                    std::thread::park();
                } else {
                    if let Some(epoch) = epoch
                        && watch.as_ref().is_none_or(|w| w.take_changed())
                        && let Ok(current) = read(watch.is_some())
                    {
                        let digest = current.as_ref().map(Content::digest);
                        let mut synced = synced.lock().unwrap();
                        if (!baseline || digest != *synced) && owner.as_ref().is_none_or(|tab| tab.epoch() == Some(epoch)) {
                            let publish = baseline || watch.is_some(); // A real owner event is post-bind.
                            baseline = true;
                            *synced = digest;
                            if publish && let Some(c) = current && changed.send(Mutex::new(Some((c, epoch)))).is_err() {
                                break;
                            }
                        }
                    }
                    std::thread::park_timeout(Duration::from_millis(300));
                }
            }
            if let Some((worker_id, _)) = wayland_entry {
                WAYLAND_WORKERS
                    .lock()
                    .unwrap_or_else(|e| e.into_inner())
                    .retain(|e| e.worker_id != worker_id);
            }
        })?;
        Ok(Clipboard { pending, stop, thread: Some(thread) })
    }

    pub fn set(&self, c: Content, epoch: u64) {
        *self.pending.lock().unwrap() = Some((c, epoch));
        self.thread.as_ref().unwrap().thread().unpark();
    }
}

impl Drop for Clipboard {
    fn drop(&mut self) {
        self.stop.store(true, Ordering::Release);
        if let Some(t) = self.thread.take() {
            t.thread().unpark();
            let _ = t.join();
        }
    }
}

pub fn copy_image<W>(_window: W, img: &Image) -> Result<()> {
    if is_wayland() {
        bail!("image clipboard is not supported natively on Wayland viewer");
    }
    with_x11(|cb| {
        cb.set_image(arboard::ImageData {
            width: img.width as usize,
            height: img.height as usize,
            bytes: std::borrow::Cow::Borrowed(&img.rgba),
        })?;
        Ok(())
    })
}
