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
use tokio::sync::{mpsc, watch};
use tokio_util::sync::CancellationToken;

const MAX_RETAINED_JOBS: usize = 64;

#[derive(Clone)]
pub struct FileTransferHandle(mpsc::UnboundedSender<FileCommand>);

impl FileTransferHandle {
    pub fn channel() -> (Self, mpsc::UnboundedReceiver<FileCommand>) {
        let (send, recv) = mpsc::unbounded_channel();
        (Self(send), recv)
    }

    pub fn request(&self, command: FileCommand) -> anyhow::Result<()> {
        self.0.send(command).map_err(|_| anyhow::anyhow!("file transfer worker stopped"))
    }
}

#[derive(Debug, Clone)]
pub enum FileCommand {
    Send { peer: EndpointId, sources: Vec<PathBuf> },
    SendText { peer: EndpointId, text: String },
    Cancel { job_id: String },
    Retry { job_id: String },
}

#[derive(Debug, Clone)]
pub enum FileUiEvent {
    Jobs(Vec<TransferJobSnapshot>),
    Text { from: String, text: String },
    Error { message: String },
}

#[derive(Debug, Clone)]
pub struct RetryEntry {
    pub peer: EndpointId,
    pub sources: Vec<PathBuf>,
    pub batch_id: [u8; 16],
}

#[derive(Default)]
struct HubInner {
    jobs: Vec<TransferJobSnapshot>,
    cancels: HashMap<String, (Option<EndpointId>, CancellationToken)>,
    retries: HashMap<String, RetryEntry>,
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

    pub fn register_retry(&self, job_id: String, peer: EndpointId, sources: Vec<PathBuf>, batch_id: [u8; 16]) {
        self.inner
            .lock()
            .unwrap()
            .retries
            .insert(job_id, RetryEntry { peer, sources, batch_id });
    }

    pub fn get_retry(&self, job_id: &str) -> Option<RetryEntry> {
        self.inner.lock().unwrap().retries.get(job_id).cloned()
    }

    pub fn begin_retry(&self, job_id: &str) -> Option<(RetryEntry, CancellationToken)> {
        let (entry, cancel, next) = {
            let mut inner = self.inner.lock().unwrap();
            if inner.cancels.contains_key(job_id) {
                return None;
            }
            let entry = inner.retries.get(job_id)?.clone();
            let job = inner.jobs.iter_mut().find(|j| j.job_id == job_id)?;
            if !job.can_retry || matches!(job.phase, Phase::Preparing | Phase::Transferring | Phase::Reconnecting) {
                return None;
            }
            job.phase = Phase::Preparing;
            job.can_retry = false;
            job.can_cancel = true;
            job.speed_bps = 0.0;
            job.eta_secs = None;
            job.error_message = None;
            job.updated_at_ms = TransferJobSnapshot::now_ms();
            let cancel = CancellationToken::new();
            inner.cancels.insert(job_id.to_owned(), (Some(entry.peer), cancel.clone()));
            (entry, cancel, inner.jobs.clone())
        };
        self.tx.send_replace(next);
        Some((entry, cancel))
    }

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

#[cfg(test)]
mod tests {
    use super::*;

    fn sample_snap(job_id: &str, peer: EndpointId, phase: Phase, can_retry: bool) -> TransferJobSnapshot {
        TransferJobSnapshot {
            job_id: job_id.to_owned(),
            peer_id: peer.to_string(),
            direction: Direction::Send,
            phase,
            title: "file.bin".into(),
            files_done: 0,
            files_total: 1,
            bytes_done: 0,
            bytes_total: 100,
            speed_bps: 0.0,
            eta_secs: None,
            primary_saved_path: None,
            saved_dir: None,
            error_message: None,
            can_retry,
            can_cancel: false,
            updated_at_ms: TransferJobSnapshot::now_ms(),
        }
    }

    #[test]
    fn begin_retry_guards_against_concurrent_and_non_retryable() {
        let hub = TransferHub::new();
        let peer = iroh::SecretKey::from_bytes(&[9; 32]).public();
        let job_id = "job-retry-guard".to_owned();
        let batch_id = [5u8; 16];

        hub.upsert(sample_snap(&job_id, peer, Phase::Failed, true));
        hub.register_retry(job_id.clone(), peer, vec![PathBuf::from("a.bin")], batch_id);

        let (entry, token) = hub.begin_retry(&job_id).expect("first retry must succeed");
        assert_eq!(entry.peer, peer);
        assert_eq!(entry.batch_id, batch_id);

        // Concurrent or duplicate retry while active must be rejected.
        assert!(hub.begin_retry(&job_id).is_none());

        let jobs = hub.subscribe().borrow().clone();
        assert_eq!(jobs[0].phase, Phase::Preparing);
        assert!(!jobs[0].can_retry);
        assert!(jobs[0].can_cancel);

        // Cancel reaches the token registered atomically by begin_retry.
        assert!(hub.cancel(&job_id));
        assert!(token.is_cancelled());

        // Non-retryable completed job cannot be retried.
        hub.upsert(sample_snap(&job_id, peer, Phase::Completed, false));
        assert!(hub.begin_retry(&job_id).is_none());
    }
}
