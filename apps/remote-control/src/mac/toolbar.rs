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

static INFO: Mutex<Option<Info>> = Mutex::new(None);

pub fn info() -> Info {
    INFO.lock().unwrap().clone().unwrap_or_default()
}

/// Once a second from the statistics loop.
pub fn update(tone: Tone, badge: String, rows: Vec<(String, String)>, hold: bool) {
    {
        let mut g = INFO.lock().unwrap();
        let closed = g.as_ref().and_then(|i| i.closed.clone());
        *g = Some(Info { tone, badge, rows, hold, closed });
    }
    refresh();
}

/// The session ended: why, until the window closes.
pub fn closed(why: &str) {
    {
        let mut g = INFO.lock().unwrap();
        let i = g.get_or_insert_with(Info::default);
        i.tone = Tone::Bad;
        i.closed = Some(why.to_string());
    }
    refresh();
}

/// Something the menus show changed.
pub fn refresh() {
    crate::window::refresh_chrome();
}

static FILE_PEER: Mutex<Option<(iroh::EndpointId, crate::files::FileTransferHandle)>> = Mutex::new(None);
static FILE_JOBS: Mutex<Vec<crate::files::TransferJobSnapshot>> = Mutex::new(Vec::new());

pub fn set_file_transfer(target: Option<(iroh::EndpointId, crate::files::FileTransferHandle)>) {
    let empty = target.is_none();
    *FILE_PEER.lock().unwrap() = target;
    if empty {
        FILE_JOBS.lock().unwrap().clear();
    }
    refresh();
}

pub fn has_file_peer() -> bool {
    FILE_PEER.lock().unwrap().is_some()
}

pub fn set_file_jobs(jobs: Vec<crate::files::TransferJobSnapshot>) {
    *FILE_JOBS.lock().unwrap() = jobs;
    refresh();
}

pub fn file_jobs() -> Vec<crate::files::TransferJobSnapshot> {
    FILE_JOBS.lock().unwrap().clone()
}

pub fn send_files(sources: Vec<std::path::PathBuf>) {
    if sources.is_empty() || !crate::window::input() {
        return;
    }
    if let Some((peer, handle)) = FILE_PEER.lock().unwrap().clone() {
        let _ = handle.request(crate::files::FileCommand::Send { peer, sources });
    }
}

pub fn cancel_file_job(job_id: String) {
    if let Some((_, handle)) = FILE_PEER.lock().unwrap().clone() {
        let _ = handle.request(crate::files::FileCommand::Cancel { job_id });
    }
}

pub fn retry_file_job(job_id: String) {
    if let Some((_, handle)) = FILE_PEER.lock().unwrap().clone() {
        let _ = handle.request(crate::files::FileCommand::Retry { job_id });
    }
}
