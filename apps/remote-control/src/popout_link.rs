//! Private pop-out continuation and dock requests, carried by the child's inherited stdin.
//! Local hints choose what to ask for. Authentication and output validation stay on the host.
use std::{io::{BufRead, Read, Write}, sync::{Arc, LazyLock, Mutex, Weak, atomic::{AtomicBool, Ordering}, mpsc}};
#[cfg(unix)]
use std::{os::{fd::AsFd, unix::net::UnixStream}, sync::OnceLock};
use anyhow::Result;
use serde::{Deserialize, Serialize};

#[derive(Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub(crate) enum Mode {
    #[default] Waiting,
    Ordinary,
    Private(String),
}

#[derive(Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub(crate) struct Scope {
    pub mode: Mode,
    pub targets: Vec<String>,
}

#[derive(Clone, Default, Serialize, Deserialize)]
struct Update { revision: u64, scope: Scope }
const MAX_RECORD: usize = 64 * 1024;

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub(crate) enum ChildMsg {
    TryDock { display: String, x: f64, y: f64 },
    DockNow { display: String },
    DockPreview { display: String, x: f64, y: f64 },
    DockPreviewClear,
}

#[derive(Serialize, Deserialize)]
enum ParentMsg {
    Close(u64), // A dock confirmation echoes its child's proposal number.
    #[serde(untagged)] // Preserve the existing scope record.
    Scope(Update),
}

type PipeTx = mpsc::Sender<Option<ParentMsg>>;
type PipeRx = mpsc::Receiver<Option<ParentMsg>>;
#[derive(Default)]
struct Parent { last: Update, pipes: Vec<Weak<PipeTx>>, closed: bool }

/// Latest scope and subscriptions for one outbound viewer.
#[derive(Default)]
pub(crate) struct ParentHub(Mutex<Parent>);
static CHILD: LazyLock<Mutex<Option<Update>>> = LazyLock::new(Default::default);
static PARENT_PIPE: AtomicBool = AtomicBool::new(false);
static CHILD_ENDED: AtomicBool = AtomicBool::new(false);
pub(crate) fn has_parent_pipe() -> bool { PARENT_PIPE.load(Ordering::Acquire) && !ended() }
pub(crate) fn ended() -> bool { CHILD_ENDED.load(Ordering::Acquire) }

// Keep the pipe alive exactly as long as the tracked child. The UI never writes/block-waits on a pipe.
pub(crate) struct Pipe(Arc<PipeTx>);
impl Pipe {
    pub(crate) fn request_dock_close(&self, ticket: u64) -> bool {
        self.0.send(Some(ParentMsg::Close(ticket))).is_ok()
    }
}

fn write_record(out: &mut impl Write, msg: &impl Serialize) -> Result<()> {
    let mut record = serde_json::to_vec(msg)?;
    record.push(b'\n');
    anyhow::ensure!(record.len() < MAX_RECORD, "oversized popout record");
    Ok(out.write_all(&record)?)
}

fn read_record<T: serde::de::DeserializeOwned>(input: &mut impl BufRead, record: &mut Vec<u8>) -> Option<T> {
    record.clear();
    let n = input.take(MAX_RECORD as u64).read_until(b'\n', record).ok()?;
    if n == MAX_RECORD || record.last() != Some(&b'\n') { return None; }
    serde_json::from_slice(record).ok()
}

fn write_updates(rx: PipeRx, mut out: impl Write) {
    while let Ok(Some(msg)) = rx.recv() {
        if write_record(&mut out, &msg).is_err() { break; }
    }
}

impl ParentHub {
    #[cfg(windows)]
    pub(crate) fn writer(&self, stdin: std::process::ChildStdin) -> Result<Pipe> {
        self.start_writer(move |rx| write_updates(rx, stdin))
    }

    #[cfg(unix)]
    pub(crate) fn writer_duplex(
        &self, stream: UnixStream, mut on_msg: impl FnMut(u64, ChildMsg) + Send + 'static,
        on_eof: impl FnOnce() + Send + 'static,
    ) -> Result<Pipe> {
        let read = stream.try_clone()?;
        let pipe = self.start_writer(move |rx| {
            write_updates(rx, &stream);
            // The reader owns a duplicate. An actual parent shutdown must still deliver EOF.
            let _ = stream.shutdown(std::net::Shutdown::Both);
        })?;
        std::thread::Builder::new().name("popout-dock-reader".into()).spawn(crate::session_log::log_worker(move || {
            let mut input = std::io::BufReader::new(read);
            let mut record = Vec::new();
            while let Some((ticket, msg)) = read_record(&mut input, &mut record) {
                if ticket != 0 { on_msg(ticket, msg); }
            }
            on_eof();
        }))?;
        Ok(pipe)
    }

    fn start_writer(&self, write: impl FnOnce(PipeRx) + Send + 'static) -> Result<Pipe> {
        let (tx, rx) = mpsc::channel();
        let pipe = self.attach(tx)?;
        std::thread::Builder::new().name("popout-state-writer".into()).spawn(crate::session_log::log_worker(move || write(rx)))?;
        Ok(pipe)
    }

    fn attach(&self, tx: PipeTx) -> Result<Pipe> {
        let mut p = self.0.lock().unwrap();
        anyhow::ensure!(!p.closed, "popout parent closed");
        let tx = Arc::new(tx);
        tx.send(Some(ParentMsg::Scope(p.last.clone()))).map_err(|_| anyhow::anyhow!("popout receiver closed"))?;
        p.pipes.push(Arc::downgrade(&tx));
        Ok(Pipe(tx))
    }

    pub(crate) fn publish(&self, scope: Scope, confirmation: bool) {
        let mut p = self.0.lock().unwrap();
        if p.closed || (!confirmation && p.last.scope == scope) { return; }
        p.last.revision += 1;
        p.last.scope = scope;
        let Parent { last, pipes, .. } = &mut *p;
        pipes.retain(|w| w.upgrade().is_some_and(|tx| tx.send(Some(ParentMsg::Scope(last.clone()))).is_ok()));
    }

    /// Withdraw scope while leaving children attached.
    pub(crate) fn clear(&self) { self.publish(Scope::default(), false); }

    /// Terminal: end child stdin even if the window tracker still owns its Pipe.
    pub(crate) fn close(&self) {
        let mut p = self.0.lock().unwrap();
        p.closed = true;
        p.last = Update::default();
        for tx in p.pipes.drain(..).filter_map(|w| w.upgrade()) {
            let _ = tx.send(None); // A disconnected child is already closed.
        }
    }
}

impl Drop for ParentHub {
    fn drop(&mut self) { self.close(); }
}


type CloseHandler = Arc<dyn Fn(u64) + Send + Sync>;
static CLOSE: Mutex<(Option<u64>, Option<CloseHandler>)> = Mutex::new((None, None));

pub(crate) fn set_dock_close_handler(f: impl Fn(u64) + Send + Sync + 'static) {
    let f: CloseHandler = Arc::new(f);
    let pending = {
        let mut close = CLOSE.lock().unwrap();
        close.1 = Some(f.clone());
        close.0.take()
    };
    if let Some(ticket) = pending { f(ticket); }
}

fn receive_close(ticket: u64) {
    if ticket == 0 { return; }
    let handler = {
        let mut close = CLOSE.lock().unwrap();
        let Some(f) = &close.1 else { close.0 = Some(ticket); return };
        f.clone()
    };
    handler(ticket);
}

#[cfg(unix)]
static PARENT_SOCKET: OnceLock<Mutex<UnixStream>> = OnceLock::new();

#[cfg(unix)]
pub(crate) fn send_dock_request(msg: &ChildMsg) -> Option<u64> {
    use std::sync::atomic::AtomicU64;
    static NEXT: AtomicU64 = AtomicU64::new(1);
    let mut socket = PARENT_SOCKET.get()?.lock().unwrap();
    let ticket = NEXT.fetch_add(1, Ordering::Relaxed);
    write_record(&mut *socket, &(ticket, msg)).ok()?;
    Some(ticket)
}

pub(crate) fn start_reader() -> Result<()> {
    #[cfg(unix)]
    {
        let socket = UnixStream::from(std::io::stdin().as_fd().try_clone_to_owned()?);
        socket.peer_addr()?;
        anyhow::ensure!(PARENT_SOCKET.set(Mutex::new(socket)).is_ok(), "popout reader already started");
    }
    std::thread::Builder::new().name("popout-state-reader".into()).spawn(crate::session_log::log_worker(|| {
        let mut input = std::io::stdin().lock();
        let mut record = Vec::new();
        while let Some(msg) = read_record(&mut input, &mut record) {
            let update = match msg {
                ParentMsg::Scope(update) => update,
                ParentMsg::Close(ticket) => { receive_close(ticket); continue; }
            };
            if matches!(&update.scope.mode, Mode::Private(g) if g.parse::<iroh::EndpointId>().is_err()) { break; }
            let mut latest = CHILD.lock().unwrap();
            if latest.as_ref().is_some_and(|p| p.revision >= update.revision) { continue; }
            *latest = Some(update);
        }
        // Never interpret a broken parent pipe as permission to use an ordinary session.
        *CHILD.lock().unwrap() = None;
        CHILD_ENDED.store(true, Ordering::Release);
    }))?;
    PARENT_PIPE.store(true, Ordering::Release);
    Ok(())
}

pub(crate) fn revision() -> u64 { CHILD.lock().unwrap().as_ref().map_or(0, |u| u.revision) }

fn next_for(u: &Update, after: u64, target: &str) -> Option<(u64, Option<String>)> {
    if u.revision <= after || target.is_empty() || !u.scope.targets.iter().any(|id| id == target) { return None }
    match &u.scope.mode {
        Mode::Waiting => None,
        Mode::Ordinary => Some((u.revision, None)),
        Mode::Private(g) => Some((u.revision, Some(g.clone()))),
    }
}
pub(crate) fn next(after: u64, target: &str) -> Option<(u64, Option<String>)> {
    CHILD.lock().unwrap().as_ref().and_then(|u| next_for(u, after, target))
}

#[cfg(test)]
mod tests {
    use super::*;
    fn subscribe(hub: &ParentHub) -> (Pipe, PipeRx) {
        let (tx, rx) = mpsc::channel();
        (hub.attach(tx).unwrap(), rx)
    }

    fn update(rx: &PipeRx) -> Update {
        let Some(ParentMsg::Scope(update)) = rx.try_recv().unwrap() else { panic!("expected scope"); };
        update
    }

    fn single(id: &str) -> Scope { Scope { mode: Mode::Ordinary, targets: vec![id.into()] } }

    #[test]
    fn parent_scopes_never_cross_sessions_including_late_subscribers() {
        let a = ParentHub::default();
        let b = ParentHub::default();
        let (_ap, ar) = subscribe(&a);
        assert_eq!(update(&ar).revision, 0);
        a.publish(single("A"), false);
        b.publish(single("B"), false);
        assert!(update(&ar).scope == single("A"));
        assert!(matches!(ar.try_recv(), Err(mpsc::TryRecvError::Empty)));
        let (_late_a, la) = subscribe(&a);
        let (_late_b, lb) = subscribe(&b);
        assert!(update(&la).scope == single("A"));
        assert!(update(&lb).scope == single("B"));
        b.clear();
        let cleared = update(&lb);
        assert!(cleared.scope == Scope::default());
        assert_eq!(cleared.revision, 2);
        b.close();
        assert!(lb.try_recv().unwrap().is_none());
        assert!(b.attach(mpsc::channel().0).is_err());
        a.publish(single("A"), true);
        for rx in [ar, la] {
            let update = update(&rx);
            assert!(update.scope == single("A"));
            assert_eq!(update.revision, 2);
        }
    }

    #[test]
    fn dock_close_only_targets_one_child_and_preserves_its_subscription() {
        let hub = ParentHub::default();
        let (child, a) = subscribe(&hub);
        let (_other, b) = subscribe(&hub);
        update(&a); update(&b);
        assert!(child.request_dock_close(42));
        assert!(matches!(a.try_recv(), Ok(Some(ParentMsg::Close(42)))));
        assert!(matches!(b.try_recv(), Err(mpsc::TryRecvError::Empty)));
        hub.publish(single("same-parent"), true);
        for rx in [a, b] { assert!(update(&rx).scope == single("same-parent")); }
    }

    #[cfg(unix)]
    #[test]
    fn child_exit_notifies_its_owner_without_closing_the_parent_or_its_sibling() {
        let hub = ParentHub::default();
        let (events, rx) = mpsc::channel();
        let attach = |id| {
            let (parent, child) = UnixStream::pair().unwrap();
            let events = events.clone();
            let pipe = hub.writer_duplex(parent, |_, _| panic!("unexpected record"),
                move || events.send(id).unwrap()).unwrap();
            (child, pipe)
        };
        let (first, _a) = attach(1);
        let (second, _b) = attach(2);
        drop(first);
        assert_eq!(rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap(), 1);
        drop(second);
        assert_eq!(rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap(), 2);
    }

    #[test]
    fn popout_one_child_receives_private_and_ordinary_authorizations_on_the_same_pipe() {
        const NAME: &str = "popout_link::tests::popout_one_child_receives_private_and_ordinary_authorizations_on_the_same_pipe";
        const CHILD_TEST: &str = "RC_TEST_POPOUT_PIPE_CHILD";
        #[cfg(unix)]
        fn dock_msg(point: bool) -> ChildMsg {
            if point { ChildMsg::TryDock { display: "v2".into(), x: -1.5, y: 2.75 } }
            else { ChildMsg::DockNow { display: "v2".into() } }
        }
        const LATE_TICKET: u64 = 42;
        assert!(!has_parent_pipe());
        if std::env::var_os(CHILD_TEST).is_some() {
            start_reader().unwrap();
            assert!(has_parent_pipe());
            let (close_tx, close_rx) = mpsc::channel();
            let mut rev = 0;
            #[cfg(unix)]
            let mut first = None;
            for private in [true, false] {
                let start = std::time::Instant::now();
                let (n, grant) = loop {
                    if let Some(result) = next(rev, "v2") { break result; }
                    assert!(start.elapsed().as_secs() < 8, "scope was not received");
                    std::thread::sleep(std::time::Duration::from_millis(10));
                };
                assert_eq!(grant.is_some(), private);
                if !private {
                    // Close was sent before Ordinary on this ordered stream; registration is late.
                    let tx = close_tx.clone();
                    set_dock_close_handler(move |ticket| tx.send(ticket).unwrap());
                    assert_eq!(close_rx.recv_timeout(std::time::Duration::from_secs(8)).unwrap(), LATE_TICKET);
                    assert!(!ended());
                    assert_eq!(next(0, "v2"), Some((n, None)));
                }
                #[cfg(unix)]
                {
                    let (tx, rx) = mpsc::channel();
                    if !private { set_dock_close_handler(move |ticket| tx.send(ticket).unwrap()); }
                    if private {
                        write_record(&mut *PARENT_SOCKET.get().unwrap().lock().unwrap(), &(0_u64, dock_msg(true))).unwrap();
                    }
                    let ticket = send_dock_request(&dock_msg(private)).unwrap();
                    if let Some(a) = first {
                        assert_ne!(a, ticket);
                        // A late close for A must remain distinguishable after proposing B.
                        for expected in [a, ticket] {
                            assert_eq!(rx.recv_timeout(std::time::Duration::from_secs(8)).unwrap(), expected);
                        }
                    }
                    first = Some(ticket);
                }
                println!("POPOUT_ACK:{}", std::process::id());
                std::io::stdout().flush().unwrap();
                rev = n;
            }
            let start = std::time::Instant::now();
            while !ended() {
                assert!(start.elapsed().as_secs() < 8, "parent shutdown did not deliver EOF");
                std::thread::sleep(std::time::Duration::from_millis(10));
            }
            assert!(!has_parent_pipe());
            assert!(next(0, "v2").is_none());
            return;
        }
        use std::process::{Command, Stdio};
        let mut cmd = Command::new(std::env::current_exe().unwrap());
        cmd.args(["--exact", NAME, "--nocapture"]).env(CHILD_TEST, "1").stdout(Stdio::piped());
        #[cfg(windows)]
        cmd.stdin(Stdio::piped());
        #[cfg(unix)]
        let (socket, stdin) = UnixStream::pair().unwrap();
        #[cfg(unix)]
        cmd.stdin(std::os::fd::OwnedFd::from(stdin));
        let mut child = cmd.spawn().unwrap();
        drop(cmd);
        let hub = ParentHub::default();
        #[cfg(windows)]
        let pipe = hub.writer(child.stdin.take().unwrap()).unwrap();
        #[cfg(unix)]
        let (tx_dock, rx_dock) = mpsc::channel();
        #[cfg(unix)]
        let (tx_eof, rx_eof) = mpsc::channel();
        #[cfg(unix)]
        let pipe = hub.writer_duplex(socket, move |ticket, msg| tx_dock.send((ticket, msg)).unwrap(),
            move || tx_eof.send(()).unwrap()).unwrap();
        let stdout = child.stdout.take().unwrap();
        let (tx, rx) = mpsc::channel();
        std::thread::spawn(move || {
            for l in std::io::BufReader::new(stdout).lines().map_while(std::result::Result::ok) {
                if let Some((_, pid)) = l.split_once("POPOUT_ACK:") { let _ = tx.send(pid.to_owned()); }
            }
        });
        let ticket = iroh::SecretKey::generate().public().to_string();
        #[cfg(unix)]
        let mut first = None;
        for mode in [Mode::Private(ticket), Mode::Ordinary] {
            #[cfg(unix)]
            let proposal = dock_msg(mode != Mode::Ordinary);
            if mode == Mode::Ordinary {
                assert!(pipe.request_dock_close(LATE_TICKET));
                // An invalid record must not displace the genuine ticket before handler registration.
                pipe.0.send(Some(ParentMsg::Close(0))).unwrap();
            }
            hub.publish(Scope { mode, targets: vec!["v2".into()] }, true);
            #[cfg(unix)]
            {
                let (id, msg) = rx_dock.recv_timeout(std::time::Duration::from_secs(10)).unwrap();
                assert_ne!(id, 0);
                assert_eq!(msg, proposal);
                if let Some(a) = first {
                    assert!(pipe.request_dock_close(a));
                    assert!(pipe.request_dock_close(id));
                }
                first = Some(id);
            }
            assert_eq!(rx.recv_timeout(std::time::Duration::from_secs(10)).unwrap(), child.id().to_string());
        }
        hub.close(); // The tracker still owns the Pipe.
        assert!(child.wait().unwrap().success());
        #[cfg(unix)]
        rx_eof.recv_timeout(std::time::Duration::from_secs(10)).unwrap();
    }

    #[test]
    fn popout_scope_never_unparks_a_removed_or_unauthorized_target() {
        let u = |revision, mode, ids: &[&str]| Update { revision, scope: Scope {
            mode, targets: ids.iter().map(|x| (*x).into()).collect()
        }};
        let on = u(2, Mode::Private("ticket".into()), &["virt"]);
        assert_eq!(next_for(&on, 1, "virt"), Some((2,Some("ticket".into()))));
        assert_eq!(next_for(&on, 1, "physical"), None);
        assert_eq!(next_for(&on, 2, "virt"), None);
        assert_eq!(next_for(&u(3, Mode::Waiting, &["virt"]), 2, "virt"), None);
        let off = u(4, Mode::Ordinary, &["physical", "virt"]);
        assert_eq!(next_for(&off, 2, "physical"), Some((4,None)));
        assert_eq!(next_for(&off, 2, "removed"), None);
    }
}
