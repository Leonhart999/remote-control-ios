use crate::{
    metrics::{Direction, Meter, Phase, TransferJobSnapshot},
    paths::{SourceEntry, batch_title, join_validated, part_path, unique_target_path},
};
use anyhow::{Context, Result, anyhow, bail, ensure};
use iroh::endpoint::{Connection, RecvStream, SendStream};
use rc_proto::files::{
    CHUNK_SIZE, DONE_OFFSET, Entry, MAX_ENTRIES, MAX_MSG, WireMsg, decode_msg, encode_msg,
    validate_relative_path, validate_text,
};
use std::{
    collections::{HashMap, HashSet, VecDeque},
    future::Future,
    path::{Path, PathBuf},
    sync::{Arc, Mutex},
    time::{Duration, Instant},
};
use tokio::io::{AsyncReadExt, AsyncSeekExt, AsyncWriteExt};
use tokio_util::sync::CancellationToken;

const BACKOFF_SECS: &[u64] = &[1, 2, 4, 8, 15, 15];
const ACK_INTERVAL: Duration = Duration::from_millis(250);
const PATH_ERR: &str = "仅支持直连或自建中转，公网中转不传输文件";
const CANCEL_STREAM_CODE: u32 = u32::from_be_bytes(*b"RCCN");

/// Tracks completed entry indices per batch in memory so auto-reconnect skips already-published files.
#[derive(Clone, Default)]
pub struct RecvTracker {
    inner: Arc<Mutex<TrackerState>>,
}

struct ActiveBatch {
    epoch: u64,
    preempt: CancellationToken,
    lock: Arc<tokio::sync::Mutex<()>>,
}

#[derive(Default)]
struct TrackerState {
    order: VecDeque<[u8; 16]>,
    done: HashMap<[u8; 16], HashSet<usize>>,
    active: HashMap<[u8; 16], ActiveBatch>,
    next_epoch: u64,
}

struct BatchLease {
    tracker: RecvTracker,
    batch_id: [u8; 16],
    epoch: u64,
    preempt: CancellationToken,
    guard: Option<tokio::sync::OwnedMutexGuard<()>>,
}

impl Drop for BatchLease {
    fn drop(&mut self) {
        self.guard.take();
        let mut st = self.tracker.inner.lock().unwrap();
        if st.active.get(&self.batch_id).is_some_and(|a| a.epoch == self.epoch) {
            st.active.remove(&self.batch_id);
        }
    }
}

impl RecvTracker {
    async fn acquire_batch(&self, batch_id: [u8; 16]) -> BatchLease {
        let (epoch, preempt, lock) = {
            let mut st = self.inner.lock().unwrap();
            st.next_epoch = st.next_epoch.wrapping_add(1);
            let epoch = st.next_epoch;
            let preempt = CancellationToken::new();
            let lock = match st.active.get(&batch_id) {
                Some(prev) => {
                    prev.preempt.cancel();
                    prev.lock.clone()
                }
                None => Arc::new(tokio::sync::Mutex::new(())),
            };
            st.active.insert(
                batch_id,
                ActiveBatch {
                    epoch,
                    preempt: preempt.clone(),
                    lock: lock.clone(),
                },
            );
            (epoch, preempt, lock)
        };
        struct PendingCleanup<'a> {
            tracker: &'a RecvTracker,
            batch_id: [u8; 16],
            epoch: u64,
            armed: bool,
        }
        impl Drop for PendingCleanup<'_> {
            fn drop(&mut self) {
                if self.armed {
                    let mut st = self.tracker.inner.lock().unwrap();
                    if st.active.get(&self.batch_id).is_some_and(|a| a.epoch == self.epoch) {
                        st.active.remove(&self.batch_id);
                    }
                }
            }
        }
        let mut cleanup = PendingCleanup {
            tracker: self,
            batch_id,
            epoch,
            armed: true,
        };
        let guard = lock.lock_owned().await;
        cleanup.armed = false;
        BatchLease {
            tracker: self.clone(),
            batch_id,
            epoch,
            preempt,
            guard: Some(guard),
        }
    }

    fn is_done(&self, batch_id: &[u8; 16], idx: usize) -> bool {
        self.inner
            .lock()
            .unwrap()
            .done
            .get(batch_id)
            .is_some_and(|s| s.contains(&idx))
    }

    fn mark_done(&self, batch_id: [u8; 16], idx: usize) {
        let mut st = self.inner.lock().unwrap();
        if !st.done.contains_key(&batch_id) {
            if st.order.len() >= 64
                && let Some(old) = st.order.pop_front()
            {
                st.done.remove(&old);
            }
            st.order.push_back(batch_id);
        }
        st.done.entry(batch_id).or_default().insert(idx);
    }

    fn clear_batch(&self, batch_id: &[u8; 16]) {
        self.inner.lock().unwrap().done.remove(batch_id);
    }
}

pub enum RecvOutcome {
    Files(TransferJobSnapshot),
    Text(String),
}

async fn write_msg(send: &mut SendStream, msg: &WireMsg) -> Result<()> {
    let buf = encode_msg(msg)?;
    send.write_all(&buf).await?;
    Ok(())
}

async fn read_msg(recv: &mut RecvStream) -> Result<WireMsg> {
    let mut len_buf = [0u8; 4];
    recv.read_exact(&mut len_buf).await?;
    let len = u32::from_be_bytes(len_buf) as usize;
    ensure!(len <= MAX_MSG, "file control message too large");
    let mut body = vec![0u8; len];
    recv.read_exact(&mut body).await?;
    decode_msg(&body)
}

pub async fn send_text(conn: &Connection, text: &str) -> Result<()> {
    validate_text(text)?;
    ensure!(rc_net::net::is_file_path_allowed(conn), "{PATH_ERR}");
    let (mut send, mut recv) = conn.open_bi().await?;
    write_msg(&mut send, &WireMsg::TextPush { text: text.to_owned() }).await?;
    let _ = send.finish();
    match read_msg(&mut recv).await? {
        WireMsg::BatchDone => Ok(()),
        WireMsg::Error { message } => bail!("{message}"),
        other => bail!("unexpected text reply: {other:?}"),
    }
}

/// Sends a batch of files/folders with automatic disconnect-resume (`Reconnecting`).
/// Never uses public relays; fails immediately on `PathKind::Public` or `cancel`.
pub async fn send_batch<D, DFut, F>(
    mut dial: D,
    peer_id: String,
    job_id: String,
    batch_id: [u8; 16],
    sources: Vec<SourceEntry>,
    cancel: CancellationToken,
    mut on_snap: F,
) -> Result<TransferJobSnapshot>
where
    D: FnMut() -> DFut,
    DFut: Future<Output = Result<Connection>>,
    F: FnMut(TransferJobSnapshot) + Send,
{
    let entries: Vec<Entry> = sources.iter().map(|s| s.entry.clone()).collect();
    let files_total = entries.iter().filter(|e| !e.is_dir).count() as u32;
    let bytes_total: u64 = entries.iter().filter(|e| !e.is_dir).map(|e| e.size).sum();
    let title = batch_title(&entries);

    let mut snap = TransferJobSnapshot {
        job_id,
        peer_id,
        direction: Direction::Send,
        phase: Phase::Preparing,
        title,
        files_done: 0,
        files_total,
        bytes_done: 0,
        bytes_total,
        speed_bps: 0.0,
        eta_secs: None,
        primary_saved_path: None,
        saved_dir: None,
        error_message: None,
        can_retry: false,
        can_cancel: true,
        updated_at_ms: TransferJobSnapshot::now_ms(),
    };
    on_snap(snap.clone());

    let mut meter = Meter::default();
    let mut attempt = 0usize;

    loop {
        if cancel.is_cancelled() {
            return finish_snap(&mut snap, Phase::Cancelled, None, &mut on_snap);
        }

        let conn = match tokio::select! {
            biased;
            _ = cancel.cancelled() => return finish_snap(&mut snap, Phase::Cancelled, None, &mut on_snap),
            res = dial() => res,
        } {
            Ok(c) => c,
            Err(e) => {
                if attempt >= BACKOFF_SECS.len() {
                    return finish_snap(&mut snap, Phase::Failed, Some(e.to_string()), &mut on_snap);
                }
                if !wait_reconnect(&mut snap, &mut meter, attempt, &cancel, &mut on_snap).await {
                    return finish_snap(&mut snap, Phase::Cancelled, None, &mut on_snap);
                }
                attempt += 1;
                continue;
            }
        };

        if !rc_net::net::is_file_path_allowed(&conn) {
            return finish_snap(&mut snap, Phase::Failed, Some(PATH_ERR.into()), &mut on_snap);
        }

        match send_once(&conn, batch_id, &sources, &entries, &cancel, &mut meter, &mut snap, &mut on_snap).await {
            Ok(()) => {
                snap.bytes_done = bytes_total;
                snap.files_done = files_total;
                snap.speed_bps = 0.0;
                snap.eta_secs = Some(0);
                return finish_snap(&mut snap, Phase::Completed, None, &mut on_snap);
            }
            Err(SendErr::Cancelled) => {
                return finish_snap(&mut snap, Phase::Cancelled, None, &mut on_snap);
            }
            Err(SendErr::Fatal(msg)) => {
                return finish_snap(&mut snap, Phase::Failed, Some(msg), &mut on_snap);
            }
            Err(SendErr::Network(msg)) => {
                if attempt >= BACKOFF_SECS.len() {
                    return finish_snap(&mut snap, Phase::Failed, Some(msg), &mut on_snap);
                }
                if !wait_reconnect(&mut snap, &mut meter, attempt, &cancel, &mut on_snap).await {
                    return finish_snap(&mut snap, Phase::Cancelled, None, &mut on_snap);
                }
                attempt += 1;
            }
        }
    }
}

enum SendErr {
    Cancelled,
    Fatal(String),
    Network(String),
}

async fn send_once<F>(
    conn: &Connection,
    batch_id: [u8; 16],
    sources: &[SourceEntry],
    entries: &[Entry],
    cancel: &CancellationToken,
    meter: &mut Meter,
    snap: &mut TransferJobSnapshot,
    on_snap: &mut F,
) -> std::result::Result<(), SendErr>
where
    F: FnMut(TransferJobSnapshot),
{
    let (mut send, mut recv) = tokio::select! {
        biased;
        _ = cancel.cancelled() => return Err(SendErr::Cancelled),
        res = conn.open_bi() => res.map_err(|e| SendErr::Network(e.to_string()))?,
    };

    let header = WireMsg::BatchHeader {
        batch_id,
        entries: entries.to_vec(),
    };
    tokio::select! {
        biased;
        _ = cancel.cancelled() => {
            let _ = send.reset(CANCEL_STREAM_CODE.into());
            return Err(SendErr::Cancelled);
        }
        res = write_msg(&mut send, &header) => res.map_err(|e| SendErr::Network(e.to_string()))?,
    };

    let reply = tokio::select! {
        biased;
        _ = cancel.cancelled() => {
            let _ = send.reset(CANCEL_STREAM_CODE.into());
            return Err(SendErr::Cancelled);
        }
        res = read_msg(&mut recv) => res.map_err(|e| SendErr::Network(e.to_string()))?,
    };
    let offsets = match reply {
        WireMsg::ResumeReply { offsets } if offsets.len() == entries.len() => offsets,
        WireMsg::BatchCancel => return Err(SendErr::Cancelled),
        WireMsg::Error { message } => return Err(SendErr::Fatal(message)),
        other => return Err(SendErr::Fatal(format!("unexpected handshake reply: {other:?}"))),
    };

    let mut base_done: u64 = 0;
    let mut files_done: u32 = 0;
    for (entry, &off) in entries.iter().zip(&offsets) {
        if entry.is_dir {
            continue;
        }
        if off == DONE_OFFSET {
            base_done += entry.size;
            files_done += 1;
        } else {
            base_done += off.min(entry.size);
        }
    }
    meter.update(Instant::now(), base_done, snap.bytes_total);
    snap.phase = Phase::Transferring;
    snap.bytes_done = base_done;
    snap.files_done = files_done;
    snap.updated_at_ms = TransferJobSnapshot::now_ms();
    on_snap(snap.clone());

    let (ack_tx, mut ack_rx) = tokio::sync::mpsc::channel::<WireMsg>(16);
    let reader = tokio::spawn(async move {
        loop {
            match read_msg(&mut recv).await {
                Ok(msg) => {
                    let stop = matches!(msg, WireMsg::BatchDone | WireMsg::BatchCancel | WireMsg::Error { .. });
                    let _ = ack_tx.send(msg).await;
                    if stop {
                        break;
                    }
                }
                Err(_) => break,
            }
        }
    });

    let mut buf = vec![0u8; CHUNK_SIZE];
    let mut last_path_check = Instant::now();

    for (idx, (src, &off)) in sources.iter().zip(&offsets).enumerate() {
        if src.entry.is_dir || off == DONE_OFFSET {
            continue;
        }
        let path = src
            .local_path
            .as_ref()
            .ok_or_else(|| SendErr::Fatal(format!("missing path for entry {idx}")))?;
        let mut file = tokio::fs::File::open(path)
            .await
            .map_err(|e| SendErr::Fatal(format!("open {}: {e}", path.display())))?;
        let start_off = off.min(src.entry.size);
        if start_off > 0 {
            file.seek(std::io::SeekFrom::Start(start_off))
                .await
                .map_err(|e| SendErr::Fatal(e.to_string()))?;
        }
        let mut remaining = src.entry.size - start_off;
        while remaining > 0 {
            if cancel.is_cancelled() {
                return Err(cancel_send_stream(&mut send, &mut ack_rx, reader).await);
            }
            if let Err(e) = drain_acks(&mut ack_rx, meter, snap, on_snap) {
                reader.abort();
                return Err(e);
            }
            if last_path_check.elapsed() >= Duration::from_millis(500) {
                if !rc_net::net::is_file_path_allowed(conn) {
                    reader.abort();
                    return Err(SendErr::Fatal(PATH_ERR.into()));
                }
                last_path_check = Instant::now();
            }
            let want = (remaining as usize).min(buf.len());
            let n = file
                .read(&mut buf[..want])
                .await
                .map_err(|e| { reader.abort(); SendErr::Fatal(format!("read {}: {e}", path.display())) })?;
            if n == 0 {
                reader.abort();
                return Err(SendErr::Fatal(format!("source file shrank: {}", src.entry.relative)));
            }
            let mut written = 0usize;
            while written < n {
                tokio::select! {
                    biased;
                    _ = cancel.cancelled() => {
                        return Err(cancel_send_stream(&mut send, &mut ack_rx, reader).await);
                    }
                    maybe = ack_rx.recv() => match maybe {
                        Some(WireMsg::ProgressAck { bytes_done, files_done }) => {
                            apply_ack(meter, snap, bytes_done, files_done, on_snap);
                        }
                        Some(WireMsg::BatchCancel) => {
                            reader.abort();
                            return Err(SendErr::Cancelled);
                        }
                        Some(WireMsg::Error { message }) => {
                            reader.abort();
                            return Err(SendErr::Fatal(message));
                        }
                        Some(_) => {}
                        None => {
                            reader.abort();
                            return Err(SendErr::Network("connection closed before completion".into()));
                        }
                    },
                    res = send.write(&buf[written..n]) => match res {
                        Ok(k) => written += k,
                        Err(e) => {
                            let err = wait_peer_reason(&mut ack_rx, e.to_string()).await;
                            reader.abort();
                            return Err(err);
                        }
                    },
                }
            }
            remaining -= n as u64;
        }
    }

    if let Err(e) = write_msg(&mut send, &WireMsg::BatchDone).await {
        let err = wait_peer_reason(&mut ack_rx, e.to_string()).await;
        reader.abort();
        return Err(err);
    }
    let _ = send.finish();

    loop {
        tokio::select! {
            biased;
            _ = cancel.cancelled() => {
                reader.abort();
                return Err(SendErr::Cancelled);
            }
            maybe = ack_rx.recv() => match maybe {
                Some(WireMsg::ProgressAck { bytes_done, files_done }) => {
                    apply_ack(meter, snap, bytes_done, files_done, on_snap);
                }
                Some(WireMsg::BatchDone) => {
                    reader.abort();
                    return Ok(());
                }
                Some(WireMsg::BatchCancel) => {
                    reader.abort();
                    return Err(SendErr::Cancelled);
                }
                Some(WireMsg::Error { message }) => {
                    reader.abort();
                    return Err(SendErr::Fatal(message));
                }
                None => {
                    reader.abort();
                    return Err(SendErr::Network("connection closed before completion".into()));
                }
                _ => {}
            }
        }
    }
}

async fn cancel_send_stream(
    send: &mut SendStream,
    ack_rx: &mut tokio::sync::mpsc::Receiver<WireMsg>,
    reader: tokio::task::JoinHandle<()>,
) -> SendErr {
    let _ = send.reset(CANCEL_STREAM_CODE.into());
    let _ = tokio::time::timeout(Duration::from_millis(500), async {
        while ack_rx.recv().await.is_some() {}
    })
    .await;
    reader.abort();
    SendErr::Cancelled
}

async fn wait_peer_reason(
    ack_rx: &mut tokio::sync::mpsc::Receiver<WireMsg>,
    fallback: String,
) -> SendErr {
    let deadline = tokio::time::Instant::now() + Duration::from_millis(500);
    loop {
        match tokio::time::timeout_at(deadline, ack_rx.recv()).await {
            Ok(Some(WireMsg::BatchCancel)) => return SendErr::Cancelled,
            Ok(Some(WireMsg::Error { message })) => return SendErr::Fatal(message),
            Ok(Some(_)) => continue,
            Ok(None) | Err(_) => return SendErr::Network(fallback),
        }
    }
}

fn drain_acks<F>(
    ack_rx: &mut tokio::sync::mpsc::Receiver<WireMsg>,
    meter: &mut Meter,
    snap: &mut TransferJobSnapshot,
    on_snap: &mut F,
) -> std::result::Result<(), SendErr>
where
    F: FnMut(TransferJobSnapshot),
{
    while let Ok(msg) = ack_rx.try_recv() {
        match msg {
            WireMsg::ProgressAck { bytes_done, files_done } => {
                apply_ack(meter, snap, bytes_done, files_done, on_snap);
            }
            WireMsg::BatchCancel => return Err(SendErr::Cancelled),
            WireMsg::Error { message } => return Err(SendErr::Fatal(message)),
            _ => {}
        }
    }
    Ok(())
}

fn apply_ack<F>(
    meter: &mut Meter,
    snap: &mut TransferJobSnapshot,
    bytes_done: u64,
    files_done: u32,
    on_snap: &mut F,
) where
    F: FnMut(TransferJobSnapshot),
{
    let (speed_bps, eta_secs) = meter.update(Instant::now(), bytes_done, snap.bytes_total);
    snap.bytes_done = bytes_done;
    snap.files_done = files_done;
    snap.speed_bps = speed_bps;
    snap.eta_secs = eta_secs;
    snap.updated_at_ms = TransferJobSnapshot::now_ms();
    on_snap(snap.clone());
}

async fn wait_reconnect<F>(
    snap: &mut TransferJobSnapshot,
    meter: &mut Meter,
    attempt: usize,
    cancel: &CancellationToken,
    on_snap: &mut F,
) -> bool
where
    F: FnMut(TransferJobSnapshot),
{
    meter.reset();
    snap.phase = Phase::Reconnecting;
    snap.speed_bps = 0.0;
    snap.eta_secs = None;
    snap.updated_at_ms = TransferJobSnapshot::now_ms();
    on_snap(snap.clone());
    tokio::select! {
        biased;
        _ = cancel.cancelled() => false,
        _ = tokio::time::sleep(Duration::from_secs(BACKOFF_SECS[attempt])) => true,
    }
}

fn finish_snap<F>(
    snap: &mut TransferJobSnapshot,
    phase: Phase,
    error: Option<String>,
    on_snap: &mut F,
) -> Result<TransferJobSnapshot>
where
    F: FnMut(TransferJobSnapshot),
{
    snap.phase = phase;
    snap.can_cancel = false;
    snap.can_retry = snap.direction == Direction::Send && matches!(phase, Phase::Failed | Phase::Cancelled);
    snap.error_message = error.clone();
    snap.updated_at_ms = TransferJobSnapshot::now_ms();
    on_snap(snap.clone());
    match phase {
        Phase::Completed | Phase::Cancelled => Ok(snap.clone()),
        _ => Err(anyhow!("{}", error.unwrap_or_else(|| "transfer failed".into()))),
    }
}

/// Receives a single incoming file batch or text push on an accepted connection.
pub async fn recv_batch<F, T>(
    conn: &Connection,
    peer_id: String,
    job_id: String,
    dest_root: &Path,
    tracker: &RecvTracker,
    cancel: CancellationToken,
    mut on_snap: F,
    on_text: T,
) -> Result<RecvOutcome>
where
    F: FnMut(TransferJobSnapshot),
    T: FnOnce(&str) -> Result<()>,
{
    ensure!(rc_net::net::is_file_path_allowed(conn), "{PATH_ERR}");
    let (mut send, mut recv) = conn.accept_bi().await?;
    let first = read_msg(&mut recv).await?;

    let (batch_id, entries) = match first {
        WireMsg::TextPush { text } => {
            validate_text(&text)?;
            on_text(&text)?;
            write_msg(&mut send, &WireMsg::BatchDone).await?;
            let _ = send.finish();
            let _ = tokio::time::timeout(Duration::from_secs(2), send.stopped()).await;
            return Ok(RecvOutcome::Text(text));
        }
        WireMsg::BatchHeader { batch_id, entries } => (batch_id, entries),
        other => bail!("unexpected initial message: {other:?}"),
    };

    ensure!(!entries.is_empty() && entries.len() <= MAX_ENTRIES, "invalid entry count");
    for e in &entries {
        validate_relative_path(&e.relative)?;
    }

    let lease = tokio::select! {
        biased;
        _ = cancel.cancelled() => {
            let _ = write_msg(&mut send, &WireMsg::BatchCancel).await;
            let _ = send.finish();
            bail!("transfer cancelled");
        }
        lease = tracker.acquire_batch(batch_id) => lease,
    };
    if lease.preempt.is_cancelled() {
        bail!("batch preempted");
    }

    tokio::fs::create_dir_all(dest_root)
        .await
        .with_context(|| format!("create {}", dest_root.display()))?;

    let mut primary_saved_path: Option<PathBuf> = None;
    for e in &entries {
        if e.is_dir {
            let dir_path = join_validated(dest_root, &e.relative)?;
            tokio::fs::create_dir_all(&dir_path).await?;
            if primary_saved_path.is_none() {
                primary_saved_path = Some(dir_path);
            }
        }
    }

    let mut offsets = Vec::with_capacity(entries.len());
    let mut bytes_done: u64 = 0;
    let mut files_done: u32 = 0;
    for (idx, e) in entries.iter().enumerate() {
        if e.is_dir {
            offsets.push(DONE_OFFSET);
            continue;
        }
        if tracker.is_done(&batch_id, idx) {
            offsets.push(DONE_OFFSET);
            bytes_done += e.size;
            files_done += 1;
            continue;
        }
        let p = part_path(dest_root, &batch_id, idx);
        let off = match tokio::fs::metadata(&p).await {
            Ok(m) if m.len() <= e.size => m.len(),
            Ok(_) => {
                let _ = tokio::fs::remove_file(&p).await;
                0
            }
            Err(_) => 0,
        };
        offsets.push(off);
        bytes_done += off;
    }

    write_msg(&mut send, &WireMsg::ResumeReply { offsets: offsets.clone() }).await?;

    let files_total = entries.iter().filter(|e| !e.is_dir).count() as u32;
    let bytes_total: u64 = entries.iter().filter(|e| !e.is_dir).map(|e| e.size).sum();
    let mut snap = TransferJobSnapshot {
        job_id,
        peer_id,
        direction: Direction::Receive,
        phase: Phase::Transferring,
        title: batch_title(&entries),
        files_done,
        files_total,
        bytes_done,
        bytes_total,
        speed_bps: 0.0,
        eta_secs: None,
        primary_saved_path: primary_saved_path.clone(),
        saved_dir: Some(dest_root.to_path_buf()),
        error_message: None,
        can_retry: false,
        can_cancel: true,
        updated_at_ms: TransferJobSnapshot::now_ms(),
    };
    on_snap(snap.clone());

    enum RecvStep {
        Completed,
        Cancelled,
        Preempted,
    }

    let body: Result<RecvStep> = async {
        let mut meter = Meter::default();
        meter.update(Instant::now(), bytes_done, bytes_total);
        let mut buf = vec![0u8; CHUNK_SIZE];
        let mut last_ack = Instant::now();

        for (idx, (entry, &off)) in entries.iter().zip(&offsets).enumerate() {
            if entry.is_dir || off == DONE_OFFSET {
                continue;
            }
            if lease.preempt.is_cancelled() {
                return Ok(RecvStep::Preempted);
            }
            let p = part_path(dest_root, &batch_id, idx);
            let mut file = tokio::fs::OpenOptions::new()
                .create(true)
                .write(true)
                .open(&p)
                .await?;
            file.set_len(off).await?;
            file.seek(std::io::SeekFrom::Start(off)).await?;

            let mut remaining = entry.size - off;
            while remaining > 0 {
                let want = (remaining as usize).min(buf.len());
                let n = tokio::select! {
                    biased;
                    _ = lease.preempt.cancelled() => {
                        let _ = file.flush().await;
                        drop(file);
                        return Ok(RecvStep::Preempted);
                    }
                    _ = cancel.cancelled() => {
                        let _ = file.flush().await;
                        drop(file);
                        let _ = tokio::fs::remove_file(&p).await;
                        let _ = write_msg(&mut send, &WireMsg::BatchCancel).await;
                        let _ = send.finish();
                        let _ = tokio::time::timeout(Duration::from_millis(500), send.stopped()).await;
                        tracker.clear_batch(&batch_id);
                        return Ok(RecvStep::Cancelled);
                    }
                    res = recv.read(&mut buf[..want]) => match res {
                        Ok(n) => n,
                        Err(iroh::endpoint::ReadError::Reset(code)) if code == CANCEL_STREAM_CODE.into() => {
                            let _ = file.flush().await;
                            drop(file);
                            let _ = tokio::fs::remove_file(&p).await;
                            tracker.clear_batch(&batch_id);
                            return Ok(RecvStep::Cancelled);
                        }
                        Err(e) => return Err(e.into()),
                    },
                };
                let Some(n) = n else {
                    bail!("peer closed stream mid-file");
                };
                file.write_all(&buf[..n]).await?;
                remaining -= n as u64;
                bytes_done += n as u64;

                if last_ack.elapsed() >= ACK_INTERVAL {
                    if !rc_net::net::is_file_path_allowed(conn) {
                        let _ = write_msg(&mut send, &WireMsg::Error { message: PATH_ERR.into() }).await;
                        let _ = send.finish();
                        let _ = tokio::time::timeout(Duration::from_millis(500), send.stopped()).await;
                        bail!("{PATH_ERR}");
                    }
                    let _ = write_msg(&mut send, &WireMsg::ProgressAck { bytes_done, files_done }).await;
                    apply_ack(&mut meter, &mut snap, bytes_done, files_done, &mut on_snap);
                    last_ack = Instant::now();
                }
            }
            file.flush().await?;
            drop(file);

            let target = unique_target_path(dest_root, &entry.relative)?;
            if let Some(parent) = target.parent() {
                tokio::fs::create_dir_all(parent).await?;
            }
            tokio::fs::rename(&p, &target).await?;
            tracker.mark_done(batch_id, idx);
            files_done += 1;
            if primary_saved_path.is_none() {
                primary_saved_path = Some(target);
            }
            let _ = write_msg(&mut send, &WireMsg::ProgressAck { bytes_done, files_done }).await;
            apply_ack(&mut meter, &mut snap, bytes_done, files_done, &mut on_snap);
            last_ack = Instant::now();
        }

        let done_msg = tokio::select! {
            biased;
            _ = lease.preempt.cancelled() => return Ok(RecvStep::Preempted),
            _ = cancel.cancelled() => {
                let _ = write_msg(&mut send, &WireMsg::BatchCancel).await;
                let _ = send.finish();
                let _ = tokio::time::timeout(Duration::from_millis(500), send.stopped()).await;
                tracker.clear_batch(&batch_id);
                return Ok(RecvStep::Cancelled);
            }
            res = read_msg(&mut recv) => res?,
        };
        match done_msg {
            WireMsg::BatchDone => {}
            WireMsg::BatchCancel => {
                tracker.clear_batch(&batch_id);
                return Ok(RecvStep::Cancelled);
            }
            other => bail!("expected BatchDone, got {other:?}"),
        }

        write_msg(&mut send, &WireMsg::BatchDone).await?;
        let _ = send.finish();
        let _ = tokio::time::timeout(Duration::from_secs(2), send.stopped()).await;
        Ok(RecvStep::Completed)
    }
    .await;

    match body {
        Ok(RecvStep::Completed) => {
            tracker.clear_batch(&batch_id);
            drop(lease);
            snap.primary_saved_path = primary_saved_path;
            snap.bytes_done = bytes_total;
            snap.files_done = files_total;
            snap.speed_bps = 0.0;
            snap.eta_secs = Some(0);
            Ok(RecvOutcome::Files(finish_snap(&mut snap, Phase::Completed, None, &mut on_snap)?))
        }
        Ok(RecvStep::Cancelled) => {
            drop(lease);
            Ok(RecvOutcome::Files(finish_snap(&mut snap, Phase::Cancelled, None, &mut on_snap)?))
        }
        Ok(RecvStep::Preempted) => {
            drop(lease);
            snap.speed_bps = 0.0;
            snap.eta_secs = None;
            Ok(RecvOutcome::Files(finish_snap(&mut snap, Phase::Cancelled, None, &mut on_snap)?))
        }
        Err(_) if lease.preempt.is_cancelled() => {
            drop(lease);
            snap.speed_bps = 0.0;
            snap.eta_secs = None;
            Ok(RecvOutcome::Files(finish_snap(&mut snap, Phase::Cancelled, None, &mut on_snap)?))
        }
        Err(e) => {
            drop(lease);
            snap.speed_bps = 0.0;
            snap.eta_secs = None;
            Err(finish_snap(&mut snap, Phase::Failed, Some(e.to_string()), &mut on_snap).unwrap_err())
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::paths::collect_sources;
    use iroh::{Endpoint, EndpointAddr};

    async fn loopback_pair() -> (Endpoint, Endpoint, EndpointAddr) {
        use iroh::endpoint::{RelayMode, presets};
        let mk = || {
            Endpoint::builder(presets::Minimal)
                .relay_mode(RelayMode::Disabled)
                .clear_ip_transports()
                .bind_addr("127.0.0.1:0")
                .unwrap()
        };
        let a = mk().bind().await.unwrap();
        let b = mk()
            .alpns(vec![rc_proto::files::FILES_ALPN.to_vec()])
            .bind()
            .await
            .unwrap();
        let addr_b = EndpointAddr::new(b.id()).with_ip_addr(b.bound_sockets()[0]);
        (a, b, addr_b)
    }

    #[tokio::test]
    async fn loopback_folder_collision_and_empty_dir() {
        let tmp = std::env::temp_dir().join(format!("rc-files-test-{}", TransferJobSnapshot::now_ms()));
        let src = tmp.join("src/my_folder");
        let dst = tmp.join("dst");
        std::fs::create_dir_all(src.join("sub")).unwrap();
        std::fs::create_dir_all(src.join("empty_sub")).unwrap();
        let payload: Vec<u8> = (0..(512 * 1024)).map(|i| (i % 251) as u8).collect();
        std::fs::write(src.join("hello.txt"), b"hi").unwrap();
        std::fs::write(src.join("sub/data.bin"), &payload).unwrap();

        let (ep_a, ep_b, addr_b) = loopback_pair().await;
        let tracker = RecvTracker::default();

        for run in 0..2 {
            let dst_c = dst.clone();
            let tr_c = tracker.clone();
            let ep_b_c = ep_b.clone();
            let recv_task = tokio::spawn(async move {
                let inc = ep_b_c.accept().await.unwrap();
                let conn = inc.await.unwrap();
                recv_batch(&conn, "peer".into(), format!("r{run}"), &dst_c, &tr_c, CancellationToken::new(), |_| {}, |_| Ok(())).await.unwrap()
            });

            let sources = collect_sources(&[src.clone()]).unwrap();
            let ep_a_c = ep_a.clone();
            let addr_c = addr_b.clone();
            let snap = send_batch(
                move || {
                    let ep = ep_a_c.clone();
                    let addr = addr_c.clone();
                    async move { Ok(ep.connect(addr, rc_proto::files::FILES_ALPN).await?) }
                },
                "peer".into(),
                format!("s{run}"),
                [run as u8 + 1; 16],
                sources,
                CancellationToken::new(),
                |_| {},
            )
            .await
            .unwrap();
            assert_eq!(snap.phase, Phase::Completed);
            let RecvOutcome::Files(rsnap) = recv_task.await.unwrap() else { panic!() };
            assert_eq!(rsnap.phase, Phase::Completed);
        }

        assert_eq!(std::fs::read(dst.join("my_folder/hello.txt")).unwrap(), b"hi");
        assert_eq!(std::fs::read(dst.join("my_folder/hello (1).txt")).unwrap(), b"hi");
        assert_eq!(std::fs::read(dst.join("my_folder/sub/data.bin")).unwrap(), payload);
        assert_eq!(std::fs::read(dst.join("my_folder/sub/data (1).bin")).unwrap(), payload);
        assert!(dst.join("my_folder/empty_sub").is_dir());
        let _ = std::fs::remove_dir_all(&tmp);
    }

    #[tokio::test]
    async fn loopback_resume_from_existing_part() {
        let tmp = std::env::temp_dir().join(format!("rc-files-resume-{}", TransferJobSnapshot::now_ms()));
        let src_file = tmp.join("big.bin");
        let dst = tmp.join("dst");
        std::fs::create_dir_all(&dst).unwrap();
        let payload: Vec<u8> = (0..(768 * 1024)).map(|i| ((i * 7) % 253) as u8).collect();
        std::fs::write(&src_file, &payload).unwrap();

        let batch_id = [42u8; 16];
        // Pre-seed half-written .rcpart as if an earlier attempt dropped mid-transfer.
        let part = part_path(&dst, &batch_id, 0);
        std::fs::write(&part, &payload[..300 * 1024]).unwrap();

        let (ep_a, ep_b, addr_b) = loopback_pair().await;
        let tracker = RecvTracker::default();
        let dst_c = dst.clone();
        let ep_b_c = ep_b.clone();
        let recv_task = tokio::spawn(async move {
            let conn = ep_b_c.accept().await.unwrap().await.unwrap();
            recv_batch(&conn, "peer".into(), "r".into(), &dst_c, &tracker, CancellationToken::new(), |_| {}, |_| Ok(())).await.unwrap()
        });

        let sources = collect_sources(&[src_file]).unwrap();
        let snap = send_batch(
            move || {
                let ep = ep_a.clone();
                let addr = addr_b.clone();
                async move { Ok(ep.connect(addr, rc_proto::files::FILES_ALPN).await?) }
            },
            "peer".into(),
            "s".into(),
            batch_id,
            sources,
            CancellationToken::new(),
            |_| {},
        )
        .await
        .unwrap();
        assert_eq!(snap.phase, Phase::Completed);
        recv_task.await.unwrap();
        assert_eq!(std::fs::read(dst.join("big.bin")).unwrap(), payload);
        assert!(!part.exists());
        let _ = std::fs::remove_dir_all(&tmp);
    }

    #[tokio::test]
    async fn loopback_sender_cancel_mid_file_no_corrupt() {
        let tmp = std::env::temp_dir().join(format!("rc-files-scancel-{}", TransferJobSnapshot::now_ms()));
        let src_file = tmp.join("large.bin");
        let dst = tmp.join("dst");
        std::fs::create_dir_all(&dst).unwrap();
        let payload = vec![0xABu8; 32 * 1024 * 1024];
        std::fs::write(&src_file, &payload).unwrap();

        let batch_id = [77u8; 16];
        let part = part_path(&dst, &batch_id, 0);
        let (ep_a, ep_b, addr_b) = loopback_pair().await;
        let tracker = RecvTracker::default();
        let dst_c = dst.clone();
        let ep_b_c = ep_b.clone();
        let recv_task = tokio::spawn(async move {
            let conn = ep_b_c.accept().await.unwrap().await.unwrap();
            recv_batch(&conn, "peer".into(), "r".into(), &dst_c, &tracker, CancellationToken::new(), |_| {}, |_| Ok(())).await.unwrap()
        });

        let send_cancel = CancellationToken::new();
        let cancel_trigger = send_cancel.clone();
        let part_watch = part.clone();
        let watcher = tokio::spawn(async move {
            for _ in 0..5000 {
                if std::fs::metadata(&part_watch).is_ok_and(|m| m.len() > 0) {
                    cancel_trigger.cancel();
                    return;
                }
                tokio::time::sleep(Duration::from_millis(1)).await;
            }
            cancel_trigger.cancel();
        });

        let sources = collect_sources(&[src_file]).unwrap();
        let snap = send_batch(
            move || {
                let ep = ep_a.clone();
                let addr = addr_b.clone();
                async move { Ok(ep.connect(addr, rc_proto::files::FILES_ALPN).await?) }
            },
            "peer".into(),
            "s".into(),
            batch_id,
            sources,
            send_cancel,
            |_| {},
        )
        .await
        .unwrap();
        watcher.await.unwrap();

        assert_eq!(snap.phase, Phase::Cancelled);
        assert!(snap.can_retry);
        let RecvOutcome::Files(rsnap) = recv_task.await.unwrap() else { panic!() };
        assert_eq!(rsnap.phase, Phase::Cancelled);
        assert!(!rsnap.can_retry);
        assert!(!dst.join("large.bin").exists());
        assert!(!part.exists());
        let _ = std::fs::remove_dir_all(&tmp);
    }

    #[tokio::test]
    async fn loopback_receiver_cancel_mid_file_stops_sender() {
        use std::sync::atomic::{AtomicUsize, Ordering};

        let tmp = std::env::temp_dir().join(format!("rc-files-rcancel-{}", TransferJobSnapshot::now_ms()));
        let src_file = tmp.join("large.bin");
        let dst = tmp.join("dst");
        std::fs::create_dir_all(&dst).unwrap();
        let payload = vec![0xCDu8; 32 * 1024 * 1024];
        std::fs::write(&src_file, &payload).unwrap();

        let batch_id = [88u8; 16];
        let part = part_path(&dst, &batch_id, 0);
        let (ep_a, ep_b, addr_b) = loopback_pair().await;
        let tracker = RecvTracker::default();
        let recv_cancel = CancellationToken::new();
        let cancel_trigger = recv_cancel.clone();
        let part_watch = part.clone();
        let watcher = tokio::spawn(async move {
            for _ in 0..5000 {
                if std::fs::metadata(&part_watch).is_ok_and(|m| m.len() > 0) {
                    cancel_trigger.cancel();
                    return;
                }
                tokio::time::sleep(Duration::from_millis(1)).await;
            }
            cancel_trigger.cancel();
        });

        let dst_c = dst.clone();
        let ep_b_c = ep_b.clone();
        let recv_task = tokio::spawn(async move {
            let conn = ep_b_c.accept().await.unwrap().await.unwrap();
            recv_batch(&conn, "peer".into(), "r".into(), &dst_c, &tracker, recv_cancel, |_| {}, |_| Ok(())).await.unwrap()
        });

        let dial_count = Arc::new(AtomicUsize::new(0));
        let dial_count_c = dial_count.clone();
        let sources = collect_sources(&[src_file]).unwrap();
        let snap = send_batch(
            move || {
                dial_count_c.fetch_add(1, Ordering::SeqCst);
                let ep = ep_a.clone();
                let addr = addr_b.clone();
                async move { Ok(ep.connect(addr, rc_proto::files::FILES_ALPN).await?) }
            },
            "peer".into(),
            "s".into(),
            batch_id,
            sources,
            CancellationToken::new(),
            |_| {},
        )
        .await
        .unwrap();
        watcher.await.unwrap();

        assert_eq!(snap.phase, Phase::Cancelled);
        assert!(snap.can_retry);
        assert_eq!(dial_count.load(Ordering::SeqCst), 1);
        let RecvOutcome::Files(rsnap) = recv_task.await.unwrap() else { panic!() };
        assert_eq!(rsnap.phase, Phase::Cancelled);
        assert!(!rsnap.can_retry);
        assert!(!dst.join("large.bin").exists());
        assert!(!part.exists());
        let _ = std::fs::remove_dir_all(&tmp);
    }

    #[tokio::test]
    async fn loopback_recv_preemption_preserves_part_and_completes() {
        let tmp = std::env::temp_dir().join(format!("rc-files-preempt-{}", TransferJobSnapshot::now_ms()));
        let src_file = tmp.join("resume.bin");
        let dst = tmp.join("dst");
        std::fs::create_dir_all(&dst).unwrap();
        let payload: Vec<u8> = (0..(1024 * 1024)).map(|i| ((i * 13) % 251) as u8).collect();
        std::fs::write(&src_file, &payload).unwrap();

        let batch_id = [91u8; 16];
        let part = part_path(&dst, &batch_id, 0);
        let (ep_a, ep_b, addr_b) = loopback_pair().await;
        let tracker = RecvTracker::default();

        // Connection 1 starts receiving and writes 256 KiB, then stalls while staying alive.
        let dst1 = dst.clone();
        let tr1 = tracker.clone();
        let ep_b1 = ep_b.clone();
        let recv1 = tokio::spawn(async move {
            let conn = ep_b1.accept().await.unwrap().await.unwrap();
            recv_batch(&conn, "peer".into(), "r1".into(), &dst1, &tr1, CancellationToken::new(), |_| {}, |_| Ok(())).await
        });

        let conn1 = ep_a.connect(addr_b.clone(), rc_proto::files::FILES_ALPN).await.unwrap();
        let (mut send1, mut recv_s1) = conn1.open_bi().await.unwrap();
        let entries = vec![Entry { relative: "resume.bin".into(), size: payload.len() as u64, is_dir: false }];
        write_msg(&mut send1, &WireMsg::BatchHeader { batch_id, entries }).await.unwrap();
        let WireMsg::ResumeReply { offsets } = read_msg(&mut recv_s1).await.unwrap() else { panic!() };
        assert_eq!(offsets, vec![0]);
        send1.write_all(&payload[..256 * 1024]).await.unwrap();

        for _ in 0..5000 {
            if std::fs::metadata(&part).is_ok_and(|m| m.len() >= 256 * 1024) {
                break;
            }
            tokio::time::sleep(Duration::from_millis(1)).await;
        }
        assert!(std::fs::metadata(&part).is_ok_and(|m| m.len() >= 256 * 1024));

        // Connection 2 reconnects with the same batch_id while connection 1 is still open.
        let dst2 = dst.clone();
        let tr2 = tracker.clone();
        let ep_b2 = ep_b.clone();
        let recv2 = tokio::spawn(async move {
            let conn = ep_b2.accept().await.unwrap().await.unwrap();
            recv_batch(&conn, "peer".into(), "r2".into(), &dst2, &tr2, CancellationToken::new(), |_| {}, |_| Ok(())).await
        });

        let sources = collect_sources(&[src_file]).unwrap();
        let ep_a2 = ep_a.clone();
        let addr2 = addr_b.clone();
        let ssnap = tokio::time::timeout(
            Duration::from_secs(5),
            send_batch(
                move || {
                    let ep = ep_a2.clone();
                    let addr = addr2.clone();
                    async move { Ok(ep.connect(addr, rc_proto::files::FILES_ALPN).await?) }
                },
                "peer".into(),
                "s2".into(),
                batch_id,
                sources,
                CancellationToken::new(),
                |_| {},
            ),
        )
        .await
        .unwrap()
        .unwrap();
        assert_eq!(ssnap.phase, Phase::Completed);

        let RecvOutcome::Files(rsnap1) = tokio::time::timeout(Duration::from_secs(5), recv1)
            .await
            .unwrap()
            .unwrap()
            .unwrap()
        else {
            panic!();
        };
        assert_eq!(rsnap1.phase, Phase::Cancelled);

        let RecvOutcome::Files(rsnap2) = tokio::time::timeout(Duration::from_secs(5), recv2)
            .await
            .unwrap()
            .unwrap()
            .unwrap()
        else {
            panic!();
        };
        assert_eq!(rsnap2.phase, Phase::Completed);
        assert_eq!(std::fs::read(dst.join("resume.bin")).unwrap(), payload);
        assert!(!part.exists());

        drop((send1, recv_s1, conn1));
        let _ = std::fs::remove_dir_all(&tmp);
    }

    #[tokio::test]
    async fn loopback_recv_mid_transfer_error_emits_failed_snapshot() {
        let tmp = std::env::temp_dir().join(format!("rc-files-recverr-{}", TransferJobSnapshot::now_ms()));
        let dst = tmp.join("dst");
        std::fs::create_dir_all(&dst).unwrap();

        let (ep_a, ep_b, addr_b) = loopback_pair().await;
        let tracker = RecvTracker::default();
        let phases = Arc::new(Mutex::new(Vec::<Phase>::new()));
        let phases_c = phases.clone();
        let dst_c = dst.clone();
        let ep_b_c = ep_b.clone();
        let recv_task = tokio::spawn(async move {
            let conn = ep_b_c.accept().await.unwrap().await.unwrap();
            recv_batch(
                &conn,
                "peer".into(),
                "r-err".into(),
                &dst_c,
                &tracker,
                CancellationToken::new(),
                move |s| phases_c.lock().unwrap().push(s.phase),
                |_| Ok(()),
            )
            .await
        });

        let conn = ep_a.connect(addr_b, rc_proto::files::FILES_ALPN).await.unwrap();
        let (mut send, mut recv) = conn.open_bi().await.unwrap();
        let entries = vec![Entry { relative: "partial.bin".into(), size: 64 * 1024, is_dir: false }];
        write_msg(&mut send, &WireMsg::BatchHeader { batch_id: [92u8; 16], entries }).await.unwrap();
        let WireMsg::ResumeReply { .. } = read_msg(&mut recv).await.unwrap() else { panic!() };
        send.write_all(&[0x55u8; 8 * 1024]).await.unwrap();
        let _ = send.finish();
        drop(send);

        let res = tokio::time::timeout(Duration::from_secs(5), recv_task)
            .await
            .unwrap()
            .unwrap();
        assert!(res.is_err());

        let recorded = phases.lock().unwrap().clone();
        assert!(recorded.contains(&Phase::Transferring));
        assert_eq!(recorded.last(), Some(&Phase::Failed));
        assert_eq!(recorded.iter().filter(|&&p| p == Phase::Failed).count(), 1);
        let _ = std::fs::remove_dir_all(&tmp);
    }

    #[tokio::test]
    async fn loopback_send_handshake_cancel_stops_immediately() {
        let tmp = std::env::temp_dir().join(format!("rc-files-hscancel-{}", TransferJobSnapshot::now_ms()));
        std::fs::create_dir_all(&tmp).unwrap();
        let src_file = tmp.join("small.bin");
        std::fs::write(&src_file, b"hello").unwrap();

        let (ep_a, ep_b, addr_b) = loopback_pair().await;
        let _ep_a_keep = ep_a.clone();
        let (hdr_tx, hdr_rx) = tokio::sync::oneshot::channel();
        let server = tokio::spawn(async move {
            let conn = ep_b.accept().await.unwrap().await.unwrap();
            let (_send, mut recv) = conn.accept_bi().await.unwrap();
            let _ = read_msg(&mut recv).await.unwrap();
            let _ = hdr_tx.send(());
            // Stall handshake without sending ResumeReply; wait for sender reset.
            let mut buf = [0u8; 16];
            let err = recv.read(&mut buf).await;
            (conn, err)
        });

        let cancel = CancellationToken::new();
        let cancel_trigger = cancel.clone();
        tokio::spawn(async move {
            let _ = hdr_rx.await;
            cancel_trigger.cancel();
        });

        let held_conn = Arc::new(Mutex::new(None));
        let held_conn_c = held_conn.clone();
        let sources = collect_sources(&[src_file]).unwrap();
        let snap = tokio::time::timeout(
            Duration::from_secs(2),
            send_batch(
                move || {
                    let ep = ep_a.clone();
                    let addr = addr_b.clone();
                    let held = held_conn_c.clone();
                    async move {
                        let c = ep.connect(addr, rc_proto::files::FILES_ALPN).await?;
                        *held.lock().unwrap() = Some(c.clone());
                        Ok(c)
                    }
                },
                "peer".into(),
                "s-hs".into(),
                [93u8; 16],
                sources,
                cancel,
                |_| {},
            ),
        )
        .await
        .unwrap()
        .unwrap();
        assert_eq!(snap.phase, Phase::Cancelled);

        let (_conn, srv_res) = tokio::time::timeout(Duration::from_secs(2), server)
            .await
            .unwrap()
            .unwrap();
        assert!(matches!(
            srv_res,
            Err(iroh::endpoint::ReadError::Reset(code)) if code == CANCEL_STREAM_CODE.into()
        ));
        drop(held_conn);
        let _ = std::fs::remove_dir_all(&tmp);
    }
}
