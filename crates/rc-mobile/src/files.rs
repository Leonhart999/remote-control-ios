//! Minimal V2 mobile file-transfer core built on `rc-files` (`rc/files/2`).
//! Online direct push/receive only; public relays never carry file data.

use super::{Engine, Inner, PeerStatus, own_map_urls};
use crate::net_util;
use anyhow::{Context, Result, bail, ensure};
use iroh::{EndpointId, RelayUrl, SecretKey, endpoint::Connection};
use rc_files::{
    Direction, Phase, RecvOutcome, RecvTracker, TransferJobSnapshot, collect_sources,
    format_progress_line, recv_batch, send_batch, send_text,
};
use rc_proto::files::{FILES_ALPN, validate_text};
use rc_proto::i18n::{is_english, tr, tr_for};
use serde::Serialize;
use serde_json::{Value, json};
use std::{
    collections::HashMap,
    path::PathBuf,
    sync::{Arc, Mutex, atomic::{AtomicBool, Ordering}},
    time::{Duration, Instant},
};
use tokio::sync::mpsc;
use tokio_util::sync::CancellationToken;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Operation {
    SendFiles,
    SendText,
    CancelTransfer,
    RetryTransfer,
}

pub const PENDING_CALLBACK: &str = "onFilePending";
pub const TRANSFERS_CALLBACK: &str = "onFileTransfersUpdated";

const EMIT_THROTTLE: Duration = Duration::from_millis(250);
const MAX_HISTORY_JOBS: usize = 64;
const PATH_ERR: &str = "仅支持直连或自建中转，公网中转不传输文件";


fn new_bytes16() -> [u8; 16] {
    SecretKey::generate().to_bytes()[..16].try_into().unwrap()
}

fn new_job_id() -> String {
    let mut s = String::with_capacity(32);
    for b in new_bytes16() {
        use std::fmt::Write;
        let _ = write!(&mut s, "{b:02x}");
    }
    s
}

fn filter_file_relays(urls: impl IntoIterator<Item = RelayUrl>) -> Vec<RelayUrl> {
    urls.into_iter().filter(|u| rc_net::net::public_index(u).is_none()).collect()
}

fn unavailable_msg(offline: bool, en: bool) -> &'static str {
    if offline {
        tr_for(en, "目标电脑未在线，请开机后再发", "This computer is offline. Turn it on before sending.")
    } else {
        tr_for(en, "当前未连上目标电脑，请稍后重试", "Not connected to this computer yet. Try again.")
    }
}

fn parse_job_id(value: &Value) -> Result<String> {
    value
        .get("job_id")
        .or_else(|| value.get("id"))
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_owned)
        .context("missing job_id")
}

fn is_active(phase: Phase) -> bool {
    matches!(phase, Phase::Preparing | Phase::Transferring | Phase::Reconnecting)
}

#[derive(Serialize)]
struct SnapshotJson<'a> {
    #[serde(flatten)]
    snap: &'a TransferJobSnapshot,
    progress_line: String,
}

struct RetrySpec {
    peer: EndpointId,
    batch_id: [u8; 16],
    sources: Vec<PathBuf>,
}

struct JobRecord {
    snap: TransferJobSnapshot,
    last_emitted_phase: Option<Phase>,
    cancel: Option<CancellationToken>,
    retry: Option<RetrySpec>,
}

impl JobRecord {
    fn mark_cancelled(&mut self) {
        if let Some(tok) = self.cancel.take() {
            tok.cancel();
        }
        self.snap.phase = Phase::Cancelled;
        self.snap.can_cancel = false;
        self.snap.can_retry = self.retry.is_some();
        self.snap.speed_bps = 0.0;
        self.snap.eta_secs = None;
        self.snap.updated_at_ms = TransferJobSnapshot::now_ms();
    }
}

struct QueuedSend {
    job_id: String,
    batch_id: [u8; 16],
    sources: Vec<PathBuf>,
    cancel: CancellationToken,
}

#[derive(Default)]
struct ManagerState {
    jobs: Vec<JobRecord>,
    peer_queues: HashMap<EndpointId, mpsc::UnboundedSender<QueuedSend>>,
    recv_cancels: HashMap<String, CancellationToken>,
    last_emit: Option<Instant>,
}

pub(super) struct FileManager {
    dest_dir: Mutex<PathBuf>,
    tracker: RecvTracker,
    state: Mutex<ManagerState>,
}

impl FileManager {
    pub(super) fn new(dest_dir: PathBuf) -> Self {
        Self { dest_dir: Mutex::new(dest_dir), tracker: RecvTracker::default(), state: Mutex::default() }
    }

    #[cfg(test)]
    pub(super) fn set_dest_dir(&self, dir: PathBuf) {
        *self.dest_dir.lock().unwrap() = dir;
    }

    pub(super) fn emit_now(&self, inner: &Inner) {
        let payload = serialize_and_mark(&mut self.state.lock().unwrap());
        inner.cb.on_file_transfers_updated(&payload);
    }

    fn update_snapshot(&self, inner: &Inner, snap: TransferJobSnapshot) {
        let maybe_payload = {
            let mut st = self.state.lock().unwrap();
            let terminal = !is_active(snap.phase);
            let idx = st.jobs.iter().position(|r| r.snap.job_id == snap.job_id).unwrap_or_else(|| {
                let cancel = st.recv_cancels.get(&snap.job_id).cloned();
                st.jobs.push(JobRecord { snap: snap.clone(), last_emitted_phase: None, cancel, retry: None });
                st.jobs.len() - 1
            });
            if st.jobs[idx].snap.phase == Phase::Cancelled && !terminal {
                return;
            }
            let phase_changed = st.jobs[idx].last_emitted_phase != Some(snap.phase);
            let job_id_key = snap.job_id.clone();
            let phase = snap.phase;
            st.jobs[idx].snap = snap;
            st.jobs[idx].snap.can_retry &= st.jobs[idx].retry.is_some();
            if terminal {
                st.jobs[idx].cancel = None;
                st.recv_cancels.remove(&job_id_key);
                trim_history(&mut st.jobs);
            }
            let should_emit = phase_changed
                || phase != Phase::Transferring
                || st.last_emit.is_none_or(|t| t.elapsed() >= EMIT_THROTTLE);
            should_emit.then(|| serialize_and_mark(&mut st))
        };
        if let Some(payload) = maybe_payload {
            inner.cb.on_file_transfers_updated(&payload);
        }
    }

    fn enqueue_send(
        &self,
        inner: &Arc<Inner>,
        rt: &tokio::runtime::Handle,
        peer: EndpointId,
        job_id: String,
        batch_id: [u8; 16],
        sources: Vec<PathBuf>,
    ) {
        let cancel = CancellationToken::new();
        let title = sources.first().and_then(|p| p.file_name()?.to_str()).unwrap_or("file").to_owned();
        let snap = TransferJobSnapshot {
            job_id: job_id.clone(),
            peer_id: peer.to_string(),
            direction: Direction::Send,
            phase: Phase::Preparing,
            title,
            files_done: 0,
            files_total: sources.len() as u32,
            bytes_done: 0,
            bytes_total: 0,
            speed_bps: 0.0,
            eta_secs: None,
            primary_saved_path: None,
            saved_dir: None,
            error_message: None,
            can_retry: false,
            can_cancel: true,
            updated_at_ms: TransferJobSnapshot::now_ms(),
        };
        let payload = {
            let mut st = self.state.lock().unwrap();
            let retry = Some(RetrySpec { peer, batch_id, sources: sources.clone() });
            if let Some(rec) = st.jobs.iter_mut().find(|r| r.snap.job_id == job_id) {
                rec.snap = snap;
                rec.cancel = Some(cancel.clone());
                rec.retry = retry;
            } else {
                st.jobs.push(JobRecord { snap, last_emitted_phase: None, cancel: Some(cancel.clone()), retry });
            }
            let tx = st.peer_queues.entry(peer).or_insert_with(|| {
                let (tx, rx) = mpsc::unbounded_channel();
                rt.spawn(peer_send_worker(inner.clone(), peer, rx));
                tx
            });
            let _ = tx.send(QueuedSend { job_id, batch_id, sources, cancel });
            serialize_and_mark(&mut st)
        };
        inner.cb.on_file_transfers_updated(&payload);
    }

    pub(super) fn cancel_job(&self, inner: &Inner, job_id: &str) -> Result<()> {
        let payload = {
            let mut st = self.state.lock().unwrap();
            st.recv_cancels.remove(job_id);
            let rec = st.jobs.iter_mut().find(|r| r.snap.job_id == job_id).context("unknown transfer job")?;
            if is_active(rec.snap.phase) {
                rec.mark_cancelled();
                Some(serialize_and_mark(&mut st))
            } else {
                None
            }
        };
        if let Some(payload) = payload {
            inner.cb.on_file_transfers_updated(&payload);
        }
        Ok(())
    }

    pub(super) fn retry_job(&self, inner: &Arc<Inner>, rt: &tokio::runtime::Handle, job_id: &str) -> Result<()> {
        let (peer, batch_id, sources) = {
            let st = self.state.lock().unwrap();
            let rec = st.jobs.iter().find(|r| r.snap.job_id == job_id).context("unknown transfer job")?;
            ensure!(rec.snap.can_retry, "transfer cannot be retried");
            let spec = rec.retry.as_ref().context("no retry source for transfer")?;
            (spec.peer, spec.batch_id, spec.sources.clone())
        };
        ensure_peer_online(inner, peer)?;
        self.enqueue_send(inner, rt, peer, job_id.to_owned(), batch_id, sources);
        Ok(())
    }

    pub(super) fn cancel_peer(&self, inner: &Inner, peer: EndpointId) {
        let peer_str = peer.to_string();
        let payload = {
            let mut st = self.state.lock().unwrap();
            st.peer_queues.remove(&peer);
            let mut changed = false;
            for rec in &mut st.jobs {
                if rec.snap.peer_id == peer_str && is_active(rec.snap.phase) {
                    rec.mark_cancelled();
                    changed = true;
                }
            }
            changed.then(|| serialize_and_mark(&mut st))
        };
        if let Some(payload) = payload {
            inner.cb.on_file_transfers_updated(&payload);
        }
    }
}

fn serialize_and_mark(st: &mut ManagerState) -> String {
    st.last_emit = Some(Instant::now());
    for rec in &mut st.jobs {
        rec.last_emitted_phase = Some(rec.snap.phase);
    }
    let items: Vec<SnapshotJson<'_>> = st
        .jobs
        .iter()
        .map(|rec| SnapshotJson {
            snap: &rec.snap,
            progress_line: format_progress_line(rec.snap.bytes_done, rec.snap.bytes_total, rec.snap.speed_bps),
        })
        .collect();
    serde_json::to_string(&items).unwrap_or_else(|_| "[]".into())
}

fn trim_history(jobs: &mut Vec<JobRecord>) {
    while jobs.len() > MAX_HISTORY_JOBS {
        if let Some(pos) = jobs.iter().position(|r| !is_active(r.snap.phase)) {
            jobs.remove(pos);
        } else {
            break;
        }
    }
}

fn ensure_peer_online(inner: &Inner, peer: EndpointId) -> Result<()> {
    let peers = inner.peers.lock().unwrap();
    let p = peers.get(&peer).context("unknown file peer")?;
    if !matches!(p.status, PeerStatus::Online { .. }) || p.conn.as_ref().is_none_or(|c| c.close_reason().is_some()) {
        bail!(unavailable_msg(matches!(p.status, PeerStatus::Offline), is_english()));
    }
    Ok(())
}

impl Engine {
    pub fn file_operation(&self, operation: Operation, json: &str) -> Result<()> {
        let mut value: Value = serde_json::from_str(json)?;
        match operation {
            Operation::SendFiles => {
                let peer = value["peer"].as_str().context("missing peer")?.parse::<EndpointId>()?;
                let raw_sources = value.get_mut("sources").context("missing sources")?.take();
                let inputs: Vec<PathBuf> = serde_json::from_value(raw_sources)?;
                ensure!(!inputs.is_empty() && inputs.iter().all(|p| p.is_absolute()), "expected local file paths");
                ensure_peer_online(&self.inner, peer)?;
                let job_id = parse_job_id(&value).unwrap_or_else(|_| new_job_id());
                self.inner.file_manager.enqueue_send(&self.inner, self.rt.handle(), peer, job_id, new_bytes16(), inputs);
                Ok(())
            }
            Operation::SendText => {
                let peer = value["peer"].as_str().context("missing peer")?.parse::<EndpointId>()?;
                let text: String = serde_json::from_value(value["text"].take())?;
                validate_text(&text)?;
                ensure_peer_online(&self.inner, peer)?;
                let inner = self.inner.clone();
                self.rt.handle().spawn(async move {
                    let result = async {
                        let conn = dial_file_peer(&inner, peer, true).await?;
                        send_text(&conn, &text).await
                    }.await;
                    let message = match result {
                        Ok(()) => tr("已发送文字", "Text sent").to_owned(),
                        Err(e) => format!("{}: {}", tr("文字未发送", "Text not sent"), text_send_error(&e)),
                    };
                    inner.cb.on_notice(0, &message);
                });
                Ok(())
            }
            Operation::CancelTransfer => self.inner.file_manager.cancel_job(&self.inner, &parse_job_id(&value)?),
            Operation::RetryTransfer => {
                self.inner.file_manager.retry_job(&self.inner, self.rt.handle(), &parse_job_id(&value)?)
            }
        }
    }
}

fn text_send_error(error: &anyhow::Error) -> String {
    if let Some(iroh::endpoint::ConnectionError::ApplicationClosed(close)) =
        error.root_cause().downcast_ref::<iroh::endpoint::ConnectionError>()
    {
        return match u32::try_from(close.error_code.into_inner()).ok() {
            Some(rc_proto::proto::CLOSE_DENIED) => tr("对方未接受文字", "The recipient did not accept the text.").to_owned(),
            Some(rc_proto::proto::CLOSE_LOCKED) => tr("对方锁屏了", "Remote PC is locked").to_owned(),
            _ => tr("对方已关闭连接", "The recipient closed the connection").to_owned(),
        };
    }
    format!("{error:#}")
}

async fn dial_file_peer(inner: &Arc<Inner>, peer: EndpointId, text: bool) -> Result<Connection> {
    use rc_net::net::DialResult;
    let endpoint = inner.endpoint.lock().unwrap().clone().context(tr("网络尚未就绪", "network not ready"))?;
    let own = filter_file_relays(own_map_urls(inner));
    let (addrs, relays, lan) = {
        let peers = inner.peers.lock().unwrap();
        let p = peers.get(&peer).context("unknown file peer")?;
        let live = p.conn.as_ref().filter(|c| c.close_reason().is_none()).and_then(net_util::direct_addr);
        let addrs = net_util::merge_live_addrs(live, p.lan_addr(), &p.candidate_addrs());
        let relays = filter_file_relays(p.dial_relays(&own));
        (addrs, relays, p.lan_addr())
    };
    rc_relay::tls::learn_all(&relays);
    let fallback = if relays.is_empty() { lan.as_slice() } else { &[] };
    let outcome = net_util::connect_with_fallback(
        &endpoint, peer, &addrs, &relays, fallback, FILES_ALPN, Duration::from_secs(15), || None,
    ).await;
    let conn = match outcome.result {
        DialResult::Connected(c) => c,
        DialResult::Failed(e) => bail!("{e}"),
        DialResult::TimedOut => bail!("{}", tr("文件传输连接超时", "file connection timed out")),
    };
    ensure!(conn.remote_id() == peer, tr("设备身份不符", "file peer mismatch"));
    ensure!(rc_net::net::is_file_path_allowed(&conn), "{PATH_ERR}");
    rc_net::net::send_file_identity(&conn, if text { "text:" } else { "" }).await?;
    Ok(conn)
}

async fn peer_send_worker(inner: Arc<Inner>, peer: EndpointId, mut rx: mpsc::UnboundedReceiver<QueuedSend>) {
    while let Some(item) = rx.recv().await {
        if item.cancel.is_cancelled() {
            continue;
        }
        let paths = item.sources.clone();
        let sources = match tokio::task::spawn_blocking(move || collect_sources(&paths)).await {
            Ok(Ok(s)) => s,
            Ok(Err(e)) => {
                mark_failed(&inner, &item.job_id, true, e.to_string());
                continue;
            }
            Err(e) => {
                mark_failed(&inner, &item.job_id, true, e.to_string());
                continue;
            }
        };
        let (dial_inner, snap_inner) = (inner.clone(), inner.clone());
        let _ = send_batch(
            move || {
                let dial_inner = dial_inner.clone();
                async move { dial_file_peer(&dial_inner, peer, false).await }
            },
            peer.to_string(),
            item.job_id,
            item.batch_id,
            sources,
            item.cancel,
            move |snap| snap_inner.file_manager.update_snapshot(&snap_inner, snap),
        )
        .await;
    }
}

fn mark_failed(inner: &Inner, job_id: &str, can_retry: bool, err: String) {
    let prev = inner.file_manager.state.lock().unwrap().jobs.iter().find(|r| r.snap.job_id == job_id).map(|r| r.snap.clone());
    if let Some(mut snap) = prev
        && is_active(snap.phase)
    {
        snap.phase = Phase::Failed;
        snap.can_cancel = false;
        snap.can_retry = can_retry;
        snap.speed_bps = 0.0;
        snap.eta_secs = None;
        snap.error_message = Some(err);
        snap.updated_at_ms = TransferJobSnapshot::now_ms();
        inner.file_manager.update_snapshot(inner, snap);
    }
}

async fn recv_text(conn: &Connection, inner: &Inner, peer_id: &str) -> Result<()> {
    use rc_proto::files::{MAX_MSG, WireMsg, decode_msg, encode_msg};

    ensure!(rc_net::net::is_file_path_allowed(conn), "{PATH_ERR}");
    let (mut send, mut recv) = conn.accept_bi().await?;
    let mut len_buf = [0u8; 4];
    recv.read_exact(&mut len_buf).await?;
    let len = u32::from_be_bytes(len_buf) as usize;
    ensure!(len <= MAX_MSG, "file control message too large");
    let mut body = vec![0u8; len];
    recv.read_exact(&mut body).await?;
    let text = match decode_msg(&body)? {
        WireMsg::TextPush { text } => text,
        other => {
            if let Ok(buf) = encode_msg(&WireMsg::Error {
                message: "file transfer not allowed on text connection".into(),
            }) {
                let _ = send.write_all(&buf).await;
                let _ = send.finish();
                let _ = tokio::time::timeout(Duration::from_millis(200), send.stopped()).await;
            }
            conn.close(rc_proto::proto::CLOSE_DENIED.into(), b"text only");
            bail!("unexpected message on text connection: {other:?}");
        }
    };
    validate_text(&text)?;
    let payload = json!({
        "type": "text",
        "peer": peer_id,
        "text": text,
        "updated_at_ms": TransferJobSnapshot::now_ms(),
    });
    inner.cb.on_file_pending(&payload.to_string());
    send.write_all(&encode_msg(&WireMsg::BatchDone)?).await?;
    let _ = send.finish();
    let _ = tokio::time::timeout(Duration::from_secs(2), send.stopped()).await;
    Ok(())
}

pub(super) async fn serve_incoming(inner: Arc<Inner>, conn: Connection) {
    if !rc_net::net::is_file_path_allowed(&conn) {
        conn.close(0u32.into(), b"public-relay");
        return;
    }
    let Ok(proof) = rc_net::net::read_file_identity(&conn).await else {
        conn.close(rc_proto::proto::CLOSE_NOT_MET.into(), b"invalid file identity");
        return;
    };
    let (is_text, identity) = match proof.strip_prefix("text:") {
        Some(rest) => (true, rest),
        None => (false, proof.as_str()),
    };
    let peer = if identity.is_empty() {
        conn.remote_id()
    } else if let Ok(p) = rc_ident::proof::DeviceProof::check(identity, &conn.remote_id(), rc_ident::proof::unix_now()) {
        p.device
    } else {
        conn.close(rc_proto::proto::CLOSE_NOT_MET.into(), b"invalid file identity");
        return;
    };
    if peer == inner.me {
        conn.close(0u32.into(), b"self");
        return;
    }
    let trusted = {
        let st = inner.store.lock().unwrap();
        st.is_remembered(&peer) && !st.is_forgotten(&peer)
    };
    if !trusted {
        conn.close(rc_proto::proto::CLOSE_DENIED.into(), b"untrusted peer");
        return;
    }
    let peer_id = peer.to_string();
    if is_text {
        while conn.close_reason().is_none() {
            if recv_text(&conn, &inner, &peer_id).await.is_err() {
                break;
            }
        }
        return;
    }
    while conn.close_reason().is_none() {
        let job_id = new_job_id();
        let cancel = CancellationToken::new();
        inner.file_manager.state.lock().unwrap().recv_cancels.insert(job_id.clone(), cancel.clone());
        let dest = inner.file_manager.dest_dir.lock().unwrap().clone();
        let (snap_inner, conn_text) = (inner.clone(), conn.clone());
        let started = Arc::new(AtomicBool::new(false));
        let started_c = started.clone();
        let res = recv_batch(
            &conn,
            peer_id.clone(),
            job_id.clone(),
            &dest,
            &inner.file_manager.tracker,
            cancel,
            move |snap| {
                started_c.store(true, Ordering::Relaxed);
                snap_inner.file_manager.update_snapshot(&snap_inner, snap);
            },
            move |_text| {
                conn_text.close(rc_proto::proto::CLOSE_DENIED.into(), b"files only");
                bail!("text push not allowed on file connection")
            },
        )
        .await;
        inner.file_manager.state.lock().unwrap().recv_cancels.remove(&job_id);
        match res {
            Ok(RecvOutcome::Files(_) | RecvOutcome::Text(_)) => {}
            Err(e) => {
                if started.load(Ordering::Relaxed) {
                    mark_failed(&inner, &job_id, false, e.to_string());
                }
                break;
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::super::PeerState;
    use super::*;
    use iroh::{Endpoint, EndpointAddr, RelayMode, endpoint::presets::Minimal};
    use tokio::time::timeout;

    async fn until(
        events: &mut mpsc::UnboundedReceiver<(&'static str, String)>,
        want: &str,
        mut pred: impl FnMut(&Value) -> bool,
    ) -> Value {
        timeout(Duration::from_secs(10), async {
            loop {
                let (tag, payload) = events.recv().await.expect("event channel closed");
                if tag == want {
                    let v: Value = serde_json::from_str(&payload).unwrap();
                    if pred(&v) {
                        return v;
                    }
                }
            }
        })
        .await
        .expect("timed out waiting for file event")
    }

    #[test]
    fn public_relays_are_filtered_out() {
        let mut urls = net_util::public_relays();
        let custom: RelayUrl = "https://my-relay.example.com".parse().unwrap();
        urls.push(custom.clone());
        assert_eq!(filter_file_relays(urls), vec![custom]);
    }

    #[test]
    fn offline_and_text_validation() -> Result<()> {
        let dir = std::env::temp_dir().join(format!("rc-files-val-{}", new_job_id()));
        let inner = super::super::keep_tests::offline_inner(&dir);
        let peer = SecretKey::generate().public();
        let mut state = PeerState::new();
        state.status = PeerStatus::Offline;
        inner.peers.lock().unwrap().insert(peer, state);
        let eng = Engine {
            rt: tokio::runtime::Builder::new_current_thread().enable_all().build()?,
            inner,
        };
        let send_json = json!({ "peer": peer.to_string(), "sources": [dir.join("a.txt")] }).to_string();
        assert!(eng.file_operation(Operation::SendFiles, &send_json).is_err());

        let too_long = "a".repeat(rc_proto::files::MAX_TEXT + 1);
        let text_json = json!({ "peer": peer.to_string(), "text": too_long }).to_string();
        assert!(eng.file_operation(Operation::SendText, &text_json).unwrap_err().to_string().contains("64 KiB"));
        let _ = std::fs::remove_dir_all(&dir);
        Ok(())
    }

    #[test]
    fn text_send_waits_for_receipt_and_reports_rejection() -> Result<()> {
        use rc_proto::files::{WireMsg, decode_msg, encode_msg};

        let dir = std::env::temp_dir().join(format!("rc-text-result-{}", new_job_id()));
        let (events, mut inbox) = mpsc::unbounded_channel();
        let eng = Engine {
            rt: tokio::runtime::Builder::new_current_thread().enable_all().build()?,
            inner: super::super::keep_tests::offline_inner_with_file_events(&dir, Some(events)),
        };
        eng.rt.block_on(async {
            let bind = || Endpoint::builder(Minimal).relay_mode(RelayMode::Disabled)
                .clear_ip_transports().bind_addr("127.0.0.1:0").unwrap()
                .alpns(vec![FILES_ALPN.to_vec()]).bind();
            let (mobile, peer) = tokio::try_join!(bind(), bind())?;
            let addr = peer.bound_sockets()[0];
            let (presence, _peer_presence) = tokio::join!(
                mobile.connect(EndpointAddr::new(peer.id()).with_ip_addr(addr), FILES_ALPN),
                async { peer.accept().await.unwrap().await.unwrap() },
            );
            let mut state = PeerState::new();
            state.conn = Some(presence?);
            state.status = PeerStatus::Online { rtt_ms: 1, path: super::super::PathKind::Direct };
            state.lan = Some((addr, Instant::now()));
            eng.inner.peers.lock().unwrap().insert(peer.id(), state);
            *eng.inner.endpoint.lock().unwrap() = Some(mobile.clone());

            let failed = tr("文字未发送", "Text not sent");
            for (reply, expected) in [
                (Some(WireMsg::BatchDone), tr("已发送文字", "Text sent").to_owned()),
                (Some(WireMsg::Error { message: "declined".into() }), format!("{failed}: declined")),
                (None, format!("{failed}: {}", tr("对方未接受文字", "The recipient did not accept the text."))),
            ] {
                let operation = json!({ "peer": peer.id().to_string(), "text": "test" });
                eng.file_operation(Operation::SendText, &operation.to_string())?;
                let conn = timeout(Duration::from_secs(5), peer.accept()).await?.unwrap().await?;
                assert_eq!(rc_net::net::read_file_identity(&conn).await?, "text:");
                let (mut send, mut recv) = conn.accept_bi().await?;
                let bytes = recv.read_to_end(128).await?;
                assert_eq!(decode_msg(&bytes[4..])?, WireMsg::TextPush { text: "test".into() });
                assert!(matches!(inbox.try_recv(), Err(mpsc::error::TryRecvError::Empty)));
                if let Some(reply) = reply {
                    send.write_all(&encode_msg(&reply)?).await?;
                    send.finish()?;
                } else {
                    conn.close(rc_proto::proto::CLOSE_DENIED.into(), b"text unavailable");
                }
                assert_eq!(timeout(Duration::from_secs(5), inbox.recv()).await?, Some(("notice", expected)));
            }
            mobile.close().await;
            peer.close().await;
            anyhow::Ok(())
        })?;
        std::fs::remove_dir_all(dir)?;
        Ok(())
    }

    #[tokio::test]
    async fn loopback_send_receive_files_text_and_cancel_retry() -> Result<()> {
        let dir = std::env::temp_dir().join(format!("rc-mobile-v2-{}", new_job_id()));
        let recv_dir = dir.join("recv");
        std::fs::create_dir_all(&dir)?;
        let src_file = dir.join("hello.txt");
        std::fs::write(&src_file, b"hello mobile v2")?;

        let (tx_ev, mut rx_ev) = mpsc::unbounded_channel();
        let inner = super::super::keep_tests::offline_inner_with_file_events(&dir, Some(tx_ev));
        inner.file_manager.set_dest_dir(recv_dir);

        let mk = || {
            Endpoint::builder(Minimal).relay_mode(RelayMode::Disabled).clear_ip_transports().bind_addr("127.0.0.1:0").unwrap()
        };
        let ep_mobile = mk().alpns(vec![FILES_ALPN.to_vec()]).bind().await?;
        let ep_peer = mk().alpns(vec![FILES_ALPN.to_vec()]).bind().await?;
        let peer_addr = ep_peer.bound_sockets()[0];
        let mobile_addr = EndpointAddr::new(ep_mobile.id()).with_ip_addr(ep_mobile.bound_sockets()[0]);

        let mut pstate = PeerState::new();
        pstate.status = PeerStatus::Online { rtt_ms: 1, path: super::super::PathKind::Direct };
        pstate.lan = Some((peer_addr, Instant::now()));
        let (c_res, _p_conn) = tokio::join!(
            ep_mobile.connect(EndpointAddr::new(ep_peer.id()).with_ip_addr(peer_addr), FILES_ALPN),
            async { ep_peer.accept().await.unwrap().await.unwrap() },
        );
        pstate.conn = Some(c_res?);
        inner.peers.lock().unwrap().insert(ep_peer.id(), pstate);
        inner.store.lock().unwrap().upsert_device(&ep_peer.id(), Some("peer"), None, &[], Some(true), 0);
        *inner.endpoint.lock().unwrap() = Some(ep_mobile.clone());

        let spawn_peer_recv = |ep: Endpoint, dst: PathBuf| {
            tokio::spawn(async move {
                let conn = ep.accept().await.unwrap().await.unwrap();
                assert_eq!(rc_net::net::read_file_identity(&conn).await.unwrap(), "");
                recv_batch(&conn, "mobile".into(), "p".into(), &dst, &RecvTracker::default(), CancellationToken::new(), |_| {}, |_| Ok(()))
                    .await
                    .unwrap()
            })
        };

        // 1. Mobile sends file to peer.
        let peer_recv_task = spawn_peer_recv(ep_peer.clone(), dir.join("peer_recv"));
        inner.file_manager.enqueue_send(&inner, &tokio::runtime::Handle::current(), ep_peer.id(), "job-send-1".into(), new_bytes16(), vec![src_file]);
        let done = until(&mut rx_ev, "jobs", |v| {
            v.as_array().is_some_and(|a| a.iter().any(|j| j["job_id"] == "job-send-1" && j["phase"] == "Completed"))
        }).await;
        let job = done.as_array().unwrap().iter().find(|j| j["job_id"] == "job-send-1").unwrap();
        assert_eq!(job["direction"], "Send");
        assert!(job["progress_line"].as_str().unwrap().starts_with("100%"));
        assert_eq!(job["can_cancel"], false);
        peer_recv_task.await?;
        assert_eq!(std::fs::read(dir.join("peer_recv/hello.txt"))?, b"hello mobile v2");

        // 2. Peer pushes text to mobile -> serve_incoming -> on_file_pending.
        let (inner_srv, ep_mobile_c) = (inner.clone(), ep_mobile.clone());
        let mobile_srv = tokio::spawn(async move {
            let conn = ep_mobile_c.accept().await.unwrap().await.unwrap();
            serve_incoming(inner_srv, conn).await;
        });
        let conn_to_mobile = ep_peer.connect(mobile_addr, FILES_ALPN).await?;
        rc_net::net::send_file_identity(&conn_to_mobile, "text:").await?;
        send_text(&conn_to_mobile, "hello from desktop").await?;
        conn_to_mobile.close(0u32.into(), b"done");
        mobile_srv.await?;
        let text_ev = until(&mut rx_ev, "pending", |v| v["type"] == "text").await;
        assert_eq!(text_ev["text"], "hello from desktop");

        // 3. CancelTransfer on queued/active job transitions to Cancelled with can_retry = true.
        let missing = dir.join("retry.txt");
        inner.file_manager.enqueue_send(&inner, &tokio::runtime::Handle::current(), ep_peer.id(), "job-cancel-1".into(), new_bytes16(), vec![missing.clone()]);
        inner.file_manager.cancel_job(&inner, "job-cancel-1")?;
        let cancelled = until(&mut rx_ev, "jobs", |v| {
            v.as_array().is_some_and(|a| a.iter().any(|j| j["job_id"] == "job-cancel-1" && j["phase"] == "Cancelled"))
        }).await;
        let cjob = cancelled.as_array().unwrap().iter().find(|j| j["job_id"] == "job-cancel-1").unwrap();
        assert_eq!(cjob["can_retry"], true);

        // 4. RetryTransfer after creating file completes cleanly.
        std::fs::write(&missing, b"retried ok")?;
        let peer_recv2 = spawn_peer_recv(ep_peer.clone(), dir.join("peer_recv2"));
        inner.file_manager.retry_job(&inner, &tokio::runtime::Handle::current(), "job-cancel-1")?;
        until(&mut rx_ev, "jobs", |v| {
            v.as_array().is_some_and(|a| a.iter().any(|j| j["job_id"] == "job-cancel-1" && j["phase"] == "Completed"))
        }).await;
        peer_recv2.await?;
        assert_eq!(std::fs::read(dir.join("peer_recv2/retry.txt"))?, b"retried ok");

        ep_peer.close().await;
        ep_mobile.close().await;
        let _ = std::fs::remove_dir_all(&dir);
        Ok(())
    }

    async fn assert_closed_denied(conn: &Connection) {
        let err = timeout(Duration::from_secs(5), conn.closed())
            .await
            .expect("timed out waiting for connection close");
        match err {
            iroh::endpoint::ConnectionError::ApplicationClosed(close) => {
                assert_eq!(
                    u32::try_from(close.error_code.into_inner()).ok(),
                    Some(rc_proto::proto::CLOSE_DENIED),
                    "expected CLOSE_DENIED, got {close:?}"
                );
            }
            other => panic!("expected ApplicationClosed(CLOSE_DENIED), got {other:?}"),
        }
    }

    #[tokio::test]
    async fn untrusted_and_forgotten_peers_are_rejected() -> Result<()> {
        let dir = std::env::temp_dir().join(format!("rc-mobile-trust-{}", new_job_id()));
        let recv_dir = dir.join("recv");
        std::fs::create_dir_all(&dir)?;

        let (tx_ev, mut rx_ev) = mpsc::unbounded_channel();
        let inner = super::super::keep_tests::offline_inner_with_file_events(&dir, Some(tx_ev));
        inner.file_manager.set_dest_dir(recv_dir.clone());

        let mk = || {
            Endpoint::builder(Minimal).relay_mode(RelayMode::Disabled).clear_ip_transports().bind_addr("127.0.0.1:0").unwrap()
        };
        let ep_mobile = mk().alpns(vec![FILES_ALPN.to_vec()]).bind().await?;
        let ep_peer = mk().bind().await?;
        let mobile_addr = EndpointAddr::new(ep_mobile.id()).with_ip_addr(ep_mobile.bound_sockets()[0]);

        // 1. Untrusted (never remembered) peer is rejected with CLOSE_DENIED and writes no files.
        let (inner_srv, ep_mobile_c) = (inner.clone(), ep_mobile.clone());
        let srv = tokio::spawn(async move {
            let conn = ep_mobile_c.accept().await.unwrap().await.unwrap();
            serve_incoming(inner_srv, conn).await;
        });
        let conn = ep_peer.connect(mobile_addr.clone(), FILES_ALPN).await?;
        rc_net::net::send_file_identity(&conn, "").await?;
        assert_closed_denied(&conn).await;
        srv.await?;
        assert!(!recv_dir.exists());

        // 2. Forgotten peer is also rejected with CLOSE_DENIED and delivers nothing.
        inner.store.lock().unwrap().upsert_device(&ep_peer.id(), Some("peer"), None, &[], Some(true), 0);
        inner.store.lock().unwrap().mark_forgotten(&ep_peer.id());
        let (inner_srv, ep_mobile_c) = (inner.clone(), ep_mobile.clone());
        let srv = tokio::spawn(async move {
            let conn = ep_mobile_c.accept().await.unwrap().await.unwrap();
            serve_incoming(inner_srv, conn).await;
        });
        let conn = ep_peer.connect(mobile_addr, FILES_ALPN).await?;
        rc_net::net::send_file_identity(&conn, "text:").await?;
        assert_closed_denied(&conn).await;
        srv.await?;
        assert!(!recv_dir.exists());
        assert!(matches!(rx_ev.try_recv(), Err(mpsc::error::TryRecvError::Empty)));

        ep_peer.close().await;
        ep_mobile.close().await;
        let _ = std::fs::remove_dir_all(&dir);
        Ok(())
    }

    #[tokio::test]
    async fn text_and_file_connections_are_strictly_isolated() -> Result<()> {
        use rc_proto::files::{Entry, WireMsg, decode_msg, encode_msg};

        let dir = std::env::temp_dir().join(format!("rc-mobile-iso-{}", new_job_id()));
        let recv_dir = dir.join("recv");
        std::fs::create_dir_all(&dir)?;

        let (tx_ev, mut rx_ev) = mpsc::unbounded_channel();
        let inner = super::super::keep_tests::offline_inner_with_file_events(&dir, Some(tx_ev));
        inner.file_manager.set_dest_dir(recv_dir.clone());

        let mk = || {
            Endpoint::builder(Minimal).relay_mode(RelayMode::Disabled).clear_ip_transports().bind_addr("127.0.0.1:0").unwrap()
        };
        let ep_mobile = mk().alpns(vec![FILES_ALPN.to_vec()]).bind().await?;
        let ep_peer = mk().bind().await?;
        let mobile_addr = EndpointAddr::new(ep_mobile.id()).with_ip_addr(ep_mobile.bound_sockets()[0]);
        inner.store.lock().unwrap().upsert_device(&ep_peer.id(), Some("peer"), None, &[], Some(true), 0);

        // 1. A `text:` connection cannot send files (BatchHeader is rejected, no files written).
        let (inner_srv, ep_mobile_c) = (inner.clone(), ep_mobile.clone());
        let srv = tokio::spawn(async move {
            let conn = ep_mobile_c.accept().await.unwrap().await.unwrap();
            serve_incoming(inner_srv, conn).await;
        });
        let conn = ep_peer.connect(mobile_addr.clone(), FILES_ALPN).await?;
        rc_net::net::send_file_identity(&conn, "text:").await?;
        let (mut send, mut recv) = conn.open_bi().await?;
        let hdr = WireMsg::BatchHeader {
            batch_id: [1u8; 16],
            entries: vec![Entry { relative: "blocked.txt".into(), size: 4, is_dir: false }],
        };
        send.write_all(&encode_msg(&hdr)?).await?;
        let reply = recv.read_to_end(1024).await?;
        assert!(matches!(decode_msg(&reply[4..])?, WireMsg::Error { .. }));
        drop((send, recv));
        assert_closed_denied(&conn).await;
        srv.await?;
        assert!(!recv_dir.exists());

        // 2. A non-`text:` file connection cannot deliver text (TextPush is rejected, no pending event).
        let (inner_srv, ep_mobile_c) = (inner.clone(), ep_mobile.clone());
        let srv = tokio::spawn(async move {
            let conn = ep_mobile_c.accept().await.unwrap().await.unwrap();
            serve_incoming(inner_srv, conn).await;
        });
        let conn = ep_peer.connect(mobile_addr, FILES_ALPN).await?;
        rc_net::net::send_file_identity(&conn, "").await?;
        assert!(send_text(&conn, "sneaky text").await.is_err());
        assert_closed_denied(&conn).await;
        srv.await?;
        assert!(matches!(rx_ev.try_recv(), Err(mpsc::error::TryRecvError::Empty)));

        ep_peer.close().await;
        ep_mobile.close().await;
        let _ = std::fs::remove_dir_all(&dir);
        Ok(())
    }
}
