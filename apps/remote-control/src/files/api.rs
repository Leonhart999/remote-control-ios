use std::{
    collections::HashMap,
    path::PathBuf,
    sync::Mutex,
};

use iroh::EndpointId;
#[allow(unused_imports)]
pub use rc_files::{
    Direction, Phase, TransferJobSnapshot, format_bytes, format_progress_line, format_speed,
};
#[cfg(any(feature = "desktop", test))]
use tokio::sync::mpsc;
use tokio::sync::watch;
use tokio_util::sync::CancellationToken;

const MAX_RETAINED_JOBS: usize = 64;

#[cfg(any(feature = "desktop", test))]
#[derive(Clone)]
pub struct FileTransferHandle(mpsc::UnboundedSender<FileCommand>);

#[cfg(any(feature = "desktop", test))]
impl FileTransferHandle {
    pub fn channel() -> (Self, mpsc::UnboundedReceiver<FileCommand>) {
        let (send, recv) = mpsc::unbounded_channel();
        (Self(send), recv)
    }

    pub fn request(&self, command: FileCommand) -> anyhow::Result<()> {
        self.0.send(command).map_err(|_| anyhow::anyhow!("file transfer worker stopped"))
    }
}

#[cfg(any(feature = "desktop", test))]
#[derive(Debug, Clone)]
pub enum FileCommand {
    Send { peer: EndpointId, sources: Vec<PathBuf> },
    SendText { peer: EndpointId, text: String },
    Cancel { job_id: String },
    Retry { job_id: String },
}

#[cfg(any(feature = "desktop", test))]
#[derive(Debug, Clone)]
pub enum FileUiEvent {
    Jobs(Vec<TransferJobSnapshot>),
    Text { from: String, text: String },
    Error { message: String },
}

#[derive(Default)]
struct HubInner {
    jobs: Vec<TransferJobSnapshot>,
    cancels: HashMap<String, (Option<EndpointId>, CancellationToken)>,
    retries: HashMap<String, (EndpointId, Vec<PathBuf>, [u8; 16])>,
}

/// Single transfer state hub shared by file workers and UI subscribers.
pub struct TransferHub {
    tx: watch::Sender<Vec<TransferJobSnapshot>>,
    tracker: rc_files::RecvTracker,
    inner: Mutex<HubInner>,
}

impl Default for TransferHub {
    fn default() -> Self {
        Self::new()
    }
}

impl TransferHub {
    pub fn new() -> Self {
        let (tx, _) = watch::channel(Vec::new());
        Self {
            tx,
            tracker: rc_files::RecvTracker::default(),
            inner: Mutex::default(),
        }
    }

    #[cfg(any(feature = "desktop", test))]
    pub fn subscribe(&self) -> watch::Receiver<Vec<TransferJobSnapshot>> {
        self.tx.subscribe()
    }

    pub fn tracker(&self) -> &rc_files::RecvTracker {
        &self.tracker
    }

    pub fn register_cancel(&self, job_id: String, peer: Option<EndpointId>, token: CancellationToken) {
        self.inner.lock().unwrap().cancels.insert(job_id, (peer, token));
    }

    pub fn finish_cancel(&self, job_id: &str) {
        self.inner.lock().unwrap().cancels.remove(job_id);
    }

    #[cfg(any(feature = "desktop", test))]
    pub fn register_retry(&self, job_id: String, peer: EndpointId, sources: Vec<PathBuf>, batch_id: [u8; 16]) {
        self.inner.lock().unwrap().retries.insert(job_id, (peer, sources, batch_id));
    }

    #[cfg(any(feature = "desktop", test))]
    pub fn get_retry(&self, job_id: &str) -> Option<(EndpointId, Vec<PathBuf>, [u8; 16])> {
        self.inner.lock().unwrap().retries.get(job_id).cloned()
    }

    #[cfg(any(feature = "desktop", test))]
    pub fn cancel(&self, job_id: &str) -> bool {
        if let Some((_, token)) = self.inner.lock().unwrap().cancels.get(job_id) {
            token.cancel();
            true
        } else {
            false
        }
    }

    pub fn cancel_peer(&self, peer: EndpointId) {
        let inner = self.inner.lock().unwrap();
        for (p, token) in inner.cancels.values() {
            if *p == Some(peer) {
                token.cancel();
            }
        }
    }

    pub fn cancel_all(&self) {
        let inner = self.inner.lock().unwrap();
        for (_, token) in inner.cancels.values() {
            token.cancel();
        }
    }

    pub fn upsert(&self, snap: TransferJobSnapshot) {
        let terminal = matches!(snap.phase, Phase::Completed | Phase::Cancelled | Phase::Failed);
        let id = snap.job_id.clone();

        let next = {
            let mut inner = self.inner.lock().unwrap();
            if terminal {
                inner.cancels.remove(&id);
                if !snap.can_retry {
                    inner.retries.remove(&id);
                }
            }
            if let Some(existing) = inner.jobs.iter_mut().find(|j| j.job_id == snap.job_id) {
                *existing = snap;
            } else {
                inner.jobs.insert(0, snap);
            }
            while inner.jobs.len() > MAX_RETAINED_JOBS {
                if let Some(idx) = inner.jobs.iter().rposition(|j| {
                    matches!(j.phase, Phase::Completed | Phase::Cancelled | Phase::Failed)
                }) {
                    let removed = inner.jobs.remove(idx);
                    inner.retries.remove(&removed.job_id);
                } else {
                    break;
                }
            }
            inner.jobs.clone()
        };
        self.tx.send_replace(next);
    }
}
