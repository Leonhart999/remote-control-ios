//! macOS: the session window's status (link quality, statistics). The Mac
//! viewer shows it in the window's title and its menu bar menus instead of
//! the Windows viewer's drawn toolbar.

#![allow(dead_code)]

use std::sync::Mutex;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Default)]
pub enum Tone {
    #[default]
    Good,
    Fair,
    Bad,
}

#[derive(Default, Clone)]
pub struct Info {
    pub tone: Tone,
    pub badge: String,
    pub rows: Vec<(String, String)>,
    pub hold: bool,
    pub closed: Option<String>,
}

#[derive(Default)]
pub(crate) struct ToolbarInstance {
    info: Mutex<Info>,
    file_peer: Mutex<Option<(iroh::EndpointId, crate::files::FileTransferHandle)>>,
    file_jobs: Mutex<Vec<crate::files::TransferJobSnapshot>>,
}

pub fn info() -> Info {
    crate::window::current_instance().toolbar.info.lock().unwrap().clone()
}

/// Once a second from the statistics loop.
pub fn update(tone: Tone, badge: String, rows: Vec<(String, String)>, hold: bool) {
    {
        let bar = &crate::window::current_instance().toolbar;
        let mut g = bar.info.lock().unwrap();
        let closed = g.closed.take();
        *g = Info { tone, badge, rows, hold, closed };
    }
    refresh();
}

/// The session ended: why, until the window closes.
pub fn closed(why: &str) {
    {
        let bar = &crate::window::current_instance().toolbar;
        let mut g = bar.info.lock().unwrap();
        g.tone = Tone::Bad;
        g.closed = Some(why.to_string());
    }
    refresh();
}

/// Something the menus show changed.
pub fn refresh() {
    crate::window::refresh_chrome();
}

pub fn set_file_transfer(target: Option<(iroh::EndpointId, crate::files::FileTransferHandle)>) {
    let empty = target.is_none();
    let bar = &crate::window::current_instance().toolbar;
    *bar.file_peer.lock().unwrap() = target;
    if empty {
        bar.file_jobs.lock().unwrap().clear();
    }
    refresh();
}

pub fn has_file_peer() -> bool {
    crate::window::current_instance().toolbar.file_peer.lock().unwrap().is_some()
}

pub fn set_file_jobs(jobs: Vec<crate::files::TransferJobSnapshot>) {
    *crate::window::current_instance().toolbar.file_jobs.lock().unwrap() = jobs;
    refresh();
}

pub fn file_jobs() -> Vec<crate::files::TransferJobSnapshot> {
    crate::window::current_instance().toolbar.file_jobs.lock().unwrap().clone()
}

pub fn send_files(sources: Vec<std::path::PathBuf>) {
    if sources.is_empty() || !crate::window::input() {
        return;
    }
    let bar = &crate::window::current_instance().toolbar;
    if let Some((peer, handle)) = bar.file_peer.lock().unwrap().clone() {
        let _ = handle.request(crate::files::FileCommand::Send { peer, sources });
    }
}

pub fn cancel_file_job(job_id: String) {
    let bar = &crate::window::current_instance().toolbar;
    if let Some((_, handle)) = bar.file_peer.lock().unwrap().clone() {
        let _ = handle.request(crate::files::FileCommand::Cancel { job_id });
    }
}

pub fn retry_file_job(job_id: String) {
    let bar = &crate::window::current_instance().toolbar;
    if let Some((_, handle)) = bar.file_peer.lock().unwrap().clone() {
        let _ = handle.request(crate::files::FileCommand::Retry { job_id });
    }
}
