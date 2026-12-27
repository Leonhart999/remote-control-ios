use std::sync::atomic::{AtomicBool, Ordering};

use super::*;
use rc_node::peer_book::{KEEP_OPEN, KeeperState, keep_wanted, keeper_state, relay_switch};

/// No own relay connected for this long: the public relays help (if allowed).
const FALLBACK_AFTER: Duration = Duration::from_secs(10);
/// How often each own relay is asked for its round trip (`fallback_loop`),
/// and how long it has to answer.
const RELAY_PROBE_EVERY: Duration = Duration::from_secs(5);
const HEALTHY_PROBE_EVERY: Duration = Duration::from_secs(30);
const RELAY_PROBE_WAIT: Duration = Duration::from_secs(3);
/// How often `keep_loop` looks at the devices.
const KEEP_EVERY: Duration = Duration::from_secs(5);
const GUEST_CHECK_EVERY: Duration = Duration::from_secs(2);
const IDLE_RECHECK: Duration = Duration::from_secs(60);
const STALE_PROBE_BACKOFF: Duration = Duration::from_millis(150);

fn relay_interval(active: bool, period: Duration) -> Duration {
    if active { period } else { IDLE_RECHECK }
}

async fn wait_relay(wake: &Notify, interval: Duration) {
    let _ = tokio::time::timeout(interval, wake.notified()).await;
}

#[test]
fn issue111_relay_deadlines() {
    assert_eq!(relay_interval(true, GUEST_CHECK_EVERY), Duration::from_secs(2));
    assert_eq!(relay_interval(true, KEEP_EVERY), Duration::from_secs(5));
    assert!(relay_interval(false, GUEST_CHECK_EVERY) >= Duration::from_secs(30));
    assert!(relay_interval(false, KEEP_EVERY) >= Duration::from_secs(30));
    assert!((Duration::from_millis(50)..Duration::from_secs(1)).contains(&STALE_PROBE_BACKOFF));
}

#[tokio::test]
async fn issue111_idle_relay_consumes_pending_wake() {
    let wake = Notify::new();
    wake.notify_one();
    tokio::time::timeout(Duration::from_secs(1), wait_relay(&wake, IDLE_RECHECK)).await.unwrap();
}

/// Every own relay gets the guest list (`guests_loop`), and the endpoint is
/// at all of them.
pub(super) fn relays_of(s: &Settings, active: &BTreeMap<String, RelayUrl>) -> net::Relays {
    net::Relays {
        own: own_map(&s.active_relays(), active).unwrap_or_default(),
        public: s.public_relays,
        keep: true,
        ..Default::default()
    }
}

/// The relays in the endpoint's map for `r` (public fallback aside).
pub(super) fn map_urls(r: &net::Relays) -> Vec<RelayUrl> {
    if !r.own.is_empty() {
        r.own.clone()
    } else if r.public {
        net::public_relays()
    } else {
        Vec::new()
    }
}

impl Shared {
    /// The devices this computer lets use its own relay (`target-plan` 5.2):
    /// the device list (我的电脑 or 信任设备), and the devices met with a
    /// connection code while the lobby is open and the software is not going
    /// away (temporary: forgotten when the window closes).
    pub(super) fn guests(&self, st: &St) -> Vec<Guest> {
        let mut m: BTreeMap<EndpointId, Guest> = st
            .store
            .listed()
            .map(|d| (d.id, Guest::new(d.id, d.name.clone(), if d.auto_accept { GuestKind::Mine } else { GuestKind::Trusted }).with_phone(d.phone).with_form(d.form)))
            .collect();
        if self.lobby_open(st) && !self.is_stopped() && !self.leaving.load(std::sync::atomic::Ordering::SeqCst) {
            for (id, p) in &st.peers {
                if p.met == Some(Met::Code) {
                    m.entry(*id).or_insert_with(|| Guest::new(*id, p.name.clone(), GuestKind::Temp).with_phone(p.phone).with_form(p.form));
                }
            }
        }
        m.into_values().collect()
    }

    /// The connection codes not used yet, for the own relays (none while
    /// the lobby is closed or the software is going away).
    fn invites(&self, st: &St) -> Vec<Invite> {
        if !self.lobby_open(st) || self.is_stopped() || self.leaving.load(std::sync::atomic::Ordering::SeqCst) {
            return Vec::new();
        }
        st.codes.iter().filter(|c| c.by.is_none() && !c.expired()).map(|c| Invite { token: c.token, expires: c.expires }).collect()
    }

    /// Replaces this computer's invites on `relay` (its addresses).
    pub(super) async fn send_invites(&self, relay: &[RelayUrl], invites: &[Invite]) -> Result<()> {
        rc_relay::client::set_invites(relay, &self.secret, &rc_relay::tls::ca(), invites).await.map_err(relay_error)?;
        log!("connection codes on {}: {} not used yet", relay[0], invites.len());
        Ok(())
    }

    /// Removes `id` from the device list or active temporary peers and tells
    /// it to forget this computer too.
    pub(super) fn drop_guest(self: &Arc<Self>, id: EndpointId, why: &str) -> Result<bool> {
        let mut st = self.st.lock().unwrap();
        let cancelled = self.clear_pending(&mut st, &id)?;
        let deleted = if st.store.forget(&id) {
            log!("{why}: deleted {} from the device list", id.fmt_short());
            true
        } else if let Some(name) = st.peers.get(&id).filter(|p| p.met == Some(Met::Code)).map(|p| p.name.clone()) {
            // Kept as deleted until it knows, like a device of the list.
            st.store.add(id).name = name;
            st.store.forget(&id);
            log!("{why}: deleted {} (met with a code)", id.fmt_short());
            true
        } else {
            false
        };
        if deleted {
            st.cancel_remember_prompt(id);
            self.save(&mut st);
            if let Some(p) = st.peers.get_mut(&id) {
                p.wan_hints = None;
                p.met = None;
                p.token = None;
                p.invite = None;
                p.ask = Ask::None;
                p.say_no = false;
                // A connection it opened: closed now, so it calls again, is
                // refused and drops its card. Over this computer's own
                // connection the woken task tells it instead.
                if let Some(c) = p.conn.take_if(|c| c.side().is_server()) {
                    c.close(0u32.into(), b"forgotten");
                    p.status = Status::Offline;
                    p.since = None;
                }
            }
            self.ensure(&mut st, id);
        }
        if deleted { self.revoke_file_offers(&mut st, id); }
        // Local removal, explicit revocation and relay removal all come here.
        // Even an unsaved temporary peer may still be in its approved session.
        self.disconnect_hosted_device(st, id);
        Ok(deleted || cancelled)
    }

    /// Replaces this computer's guest list on `relay` (its addresses),
    /// returning any guest IDs the relay kicked and asked this computer to drop.
    /// The error is the relay's own (a `Refusal`, see `relay_error`).
    pub(super) async fn send_guests(&self, relay: &[RelayUrl], guests: &[Guest]) -> Result<Vec<EndpointId>> {
        let dropped = rc_relay::client::set_guests(relay, &self.secret, &rc_relay::tls::ca(), guests).await?;
        log!("guest list on {}: {} device(s)", relay[0], guests.len());
        Ok(dropped)
    }

    /// Brings the token of `owner`'s connection code to the owner's relay,
    /// so the relay lets the two reach each other (see the module comment).
    /// Done once the relay answers; tried again with the next dial if not.
    pub(super) async fn bring_code(&self, owner: EndpointId, relay: &[RelayUrl], token: [u8; 8], round: u32) {
        let ca = rc_relay::tls::ca();
        let name = self.st.lock().unwrap().settings.shown_name();
        let meet = rc_relay::client::meet(relay, &self.secret, &name, &ca, owner, token);
        let r = tokio::time::timeout(Duration::from_secs(5), meet).await.unwrap_or_else(|_| Err(anyhow!("no answer within 5 s")));
        let done = match r {
            Ok(()) => {
                log!("brought the connection code of {} to its relay {}", owner.fmt_short(), relay[0]);
                true
            }
            // The issuer uploads asynchronously. UnknownInvite can race that
            // upload, unlike a definitive refusal; retry with the next dial.
            Err(e) if matches!(e.downcast_ref::<Refusal>(), Some(r) if !matches!(r, Refusal::UnknownInvite)) => {
                log!("the connection code of {} at its relay {}: {e:#}", owner.fmt_short(), relay[0]);
                true
            }
            Err(e) => {
                if round <= 1 {
                    log!("the connection code of {} at its relay {}: {e:#}", owner.fmt_short(), relay[0]);
                }
                false
            }
        };
        if done {
            let mut st = self.st.lock().unwrap();
            let disabled = st.settings.disabled_relay_urls();
            if let Some(p) = st.peers.get_mut(&owner)
                && p.token == Some(token)
                && p.invite.as_deref().is_some_and(|inv| rc_net::net::filter_disabled_relays(inv, &disabled) == relay)
            {
                p.invite = None;
            }
        }
    }

    /// Meet and both code formats advertise the current home first. A removed
    /// relay can still be reported by iroh while its removal is in flight.
    pub(super) fn home_list(&self, st: &St) -> Vec<RelayUrl> {
        advertised_relays(&st.settings, &st.relay_active, net::home_relay(&self.ep()))
    }

    pub(super) async fn sync_relays(&self) {
        let mut applied = self.applied_relays.lock().await;
        self.apply_relays(&mut applied).await;
    }

    pub(super) async fn apply_relays(&self, applied: &mut Vec<RelayUrl>) {
        if self.is_stopped() {
            return;
        }
        let (settings, fallback) = {
            let st = self.st.lock().unwrap();
            (relays_of(&st.settings, &st.relay_active), st.fallback)
        };
        let mut desired = map_urls(&settings);
        if fallback && settings.public && !settings.own.is_empty() {
            desired.extend(net::public_relays());
        }
        if desired == *applied {
            return;
        }
        let ep = self.ep();
        for u in applied.iter().filter(|u| !desired.contains(u)) {
            ep.remove_relay(u).await;
        }
        for u in desired.iter().filter(|u| !applied.contains(u)) {
            let c = RelayConfig::from(u.clone());
            let c = if settings.own.contains(u) { c.keep_connected() } else { c };
            ep.insert_relay(u.clone(), Arc::new(c)).await;
        }
        log!("relays now: {}", url_list(&desired));
        *applied = desired;
        wake_all(self);
    }
}

fn advertised_relays(s: &Settings, active: &BTreeMap<String, RelayUrl>, home: Option<RelayUrl>) -> Vec<RelayUrl> {
    let active_groups = s.active_relays();
    let mut urls: Vec<_> = home.into_iter().filter(|h| {
        if net::public_index(h).is_some() { s.public_relays } else { active_groups.iter().any(|g| g.contains(h)) }
    }).collect();
    // One active candidate per group before secondary URLs: codes only fit eight.
    for u in own_map(&active_groups, active).unwrap_or_default().iter().chain(active_groups.iter().flatten()) {
        if (s.public_relays || net::public_index(u).is_none()) && !urls.contains(u) {
            urls.push(u.clone());
        }
    }
    urls
}

/// Whether `u` is an address of the relay at `urls`: the same certificate pin.
pub(super) fn same_relay(u: &RelayUrl, urls: &[RelayUrl]) -> bool {
    rc_relay::tls::pin_of(u).is_some_and(|p| urls.iter().any(|v| rc_relay::tls::pin_of(v) == Some(p)))
}

/// What a failed call to the own relay means to the user.
pub(super) fn relay_error(e: anyhow::Error) -> anyhow::Error {
    match e.downcast_ref::<Refusal>() {
        Some(Refusal::UnknownKey) => anyhow!("{}", crate::i18n::tr(
            "这个中转码已经在中转上删掉了，请向中转的管理者要一个新的",
            "This relay code was deleted on the relay; ask the relay admin for a new one",
        )),
        Some(Refusal::NotOwner) => anyhow!("{}", crate::i18n::tr(
            "这台电脑已经被移出这台中转，请重新贴一次中转码",
            "This computer was removed from this relay; please paste a relay code again",
        )),
        Some(Refusal::Clock) => anyhow!("{}", crate::i18n::tr(
            "这台电脑的时间和中转相差太多，请先校准时间",
            "This computer's clock differs too much from the relay; please sync your clock",
        )),
        Some(r) => {
            if crate::i18n::is_en() {
                anyhow!("Relay refused ({})", r.word())
            } else {
                anyhow!("中转拒绝了（{}）", r.word())
            }
        }
        None => {
            let prefix = crate::i18n::tr("连不上中转：", "Cannot reach relay: ");
            anyhow!("{prefix}{e:#}")
        }
    }
}

/// One list `guests_loop` keeps on one relay.
pub(super) struct Track<T> {
    sent: Option<T>,
    failed: Option<T>,
    synced_at: Option<Instant>,
    pub(super) retry_at: Option<Instant>,
    last_error: String,
}

impl<T: Clone + PartialEq> Track<T> {
    pub(super) fn new(sent: Option<T>) -> Self {
        Track { sent, failed: None, synced_at: None, retry_at: None, last_error: String::new() }
    }

    /// Whether `list` should go out now (`refresh` also re-syncs periodically
    /// when unchanged so relay-side kicks reach this computer).
    pub(super) fn due(&self, list: &T, refresh: Option<Duration>) -> bool {
        if let Some(at) = self.retry_at && self.failed.as_ref() == Some(list) {
            return Instant::now() >= at;
        }
        self.sent.as_ref() != Some(list)
            || refresh.is_some_and(|every| self.synced_at.is_none_or(|at| at.elapsed() >= every))
    }

    /// Takes the outcome of sending `list`; true if it went through.
    pub(super) fn note(&mut self, r: Result<()>, relay: &[RelayUrl], what: &str, list: &T) -> bool {
        const RETRY: Duration = Duration::from_secs(30);
        match r {
            Ok(()) => {
                self.sent = Some(list.clone());
                self.failed = None;
                self.synced_at = Some(Instant::now());
                self.retry_at = None;
                self.last_error.clear();
                true
            }
            Err(e) => {
                let e = format!("{e:#}");
                if e != self.last_error {
                    log!("{what} on {}: {e}; trying again every {} s", relay[0], RETRY.as_secs());
                    self.last_error = e;
                }
                self.failed = Some(list.clone());
                self.retry_at = Some(Instant::now() + RETRY);
                false
            }
        }
    }
}

struct AbortOnDrop(tokio::task::JoinHandle<()>);

impl Drop for AbortOnDrop {
    fn drop(&mut self) {
        self.0.abort();
    }
}

/// Keeps this computer's guest list and connection codes on every own
/// relay: each active relay gets its own single-writer worker (`relay_worker`)
/// so a slow or hung relay cannot stall healthy relays or shutdown.
pub(super) async fn guests_loop(sh: Arc<Shared>) {
    let mut workers: BTreeMap<Vec<RelayUrl>, AbortOnDrop> = BTreeMap::new();
    let (wake_tx, _) = watch::channel(0u64);
    let mut cleanups: BTreeMap<Vec<RelayUrl>, AbortOnDrop> = BTreeMap::new();
    loop {
        cleanups.retain(|_, h| !h.0.is_finished());
        if sh.is_stopped() || sh.leaving.load(Ordering::SeqCst) {
            return;
        }
        let relays = sh.st.lock().unwrap().settings.active_relays();
        let removed: Vec<Vec<RelayUrl>> = workers.keys().filter(|r| !relays.contains(r)).cloned().collect();
        for old in removed {
            workers.remove(&old);
            sh.st.lock().unwrap().relay_ok.remove(&old[0].to_string());
            sh.resync.lock().unwrap().remove(&old);
            // The same relay at other addresses (`choose_relay`) gets the
            // lists below: empty ones first would cut its guests off meanwhile.
            let moved = relays.iter().any(|g| old.iter().any(|u| same_relay(u, g)));
            if !moved {
                let sh = sh.clone();
                let key = old.clone();
                cleanups.insert(key, AbortOnDrop(tokio::spawn(async move {
                    let _ = tokio::time::timeout(Duration::from_secs(2), async {
                        let _ = tokio::join!(sh.send_guests(&old, &[]), sh.send_invites(&old, &[]));
                    }).await;
                })));
            }
        }
        for relay in &relays {
            if !workers.contains_key(relay) {
                cleanups.retain(|old, _| old != relay && !old.iter().any(|u| same_relay(u, relay)));
                workers.insert(
                    relay.clone(),
                    AbortOnDrop(tokio::spawn(relay_worker(sh.clone(), relay.clone(), wake_tx.subscribe()))),
                );
            }
        }
        wake_tx.send_modify(|n| *n = n.wrapping_add(1));
        // With any configured relay, time-based expiry and missed invalidations
        // must still revoke temporary guest access on the original cadence.
        wait_relay(&sh.guests_wake, relay_interval(!relays.is_empty(), GUEST_CHECK_EVERY)).await;
    }
}

/// Single-writer worker for one own relay: sends guest lists and connection
/// codes in order, owns its `watch_relay` task, and is aborted by `guests_loop`
/// when the relay is removed or the node stops.
async fn relay_worker(sh: Arc<Shared>, relay: Vec<RelayUrl>, mut wake_rx: watch::Receiver<u64>) {
    let mut g: Track<Vec<Guest>> = Track::new(None);
    let mut i: Track<Vec<Invite>> = Track::new(Some(Vec::new()));
    let watching = Arc::new(AtomicBool::new(false));
    let _watch = AbortOnDrop(tokio::spawn(watch_relay(sh.clone(), relay.clone(), watching.clone())));
    loop {
        let _ = wake_rx.borrow_and_update();
        if sh.is_stopped() || sh.leaving.load(Ordering::SeqCst) {
            return;
        }
        let asked = sh.resync.lock().unwrap().remove(&relay);
        let refresh = (!watching.load(Ordering::SeqCst)).then_some(GUEST_SYNC_EVERY);
        let guests = {
            let st = sh.st.lock().unwrap();
            sh.guests(&st)
        };
        if asked || g.due(&guests, refresh) {
            let r = sh.send_guests(&relay, &guests).await;
            let dropped = r.as_ref().ok().cloned().unwrap_or_default();
            let ok = g.note(r.map(|_| ()).map_err(relay_error), &relay, "guest list", &guests);
            if sh.st.lock().unwrap().relay_ok.insert(relay[0].to_string(), ok) != Some(false) && !ok {
                sh.fallback_wake.notify_one();
            }
            if !dropped.is_empty() {
                let mut changed = false;
                for id in dropped {
                    match sh.drop_guest(id, "kicked on relay") {
                        Ok(v) => changed |= v,
                        Err(e) => log!("persist relay removal: {e:#}"),
                    }
                }
                sh.guests_wake.notify_one();
                if changed {
                    sh.changed();
                    continue;
                }
            }
            sh.changed();
        }
        let invites = {
            let st = sh.st.lock().unwrap();
            sh.invites(&st)
        };
        if i.due(&invites, None) {
            let r = sh.send_invites(&relay, &invites).await;
            i.note(r, &relay, "connection codes", &invites);
        }
        if wake_rx.changed().await.is_err() {
            return;
        }
    }
}

/// Without a watch, how often the guest list goes to a relay to hear of kicks.
const GUEST_SYNC_EVERY: Duration = Duration::from_secs(15);

/// Keeps this computer's watch open on one own relay (see `rc_relay::api`):
/// each `sync` from it has `guests_loop` send the guest list now. Opened
/// again a second after it ends (the first `sync` of the new one covers what
/// came in between), more slowly while opening keeps failing; on a relay too
/// old for it, tried again every 10 minutes.
async fn watch_relay(sh: Arc<Shared>, relay: Vec<RelayUrl>, watching: Arc<AtomicBool>) {
    const NO_WATCH_RETRY: Duration = Duration::from_secs(600);
    let mut wait = Duration::from_secs(1);
    let mut last_err = String::new();
    loop {
        if sh.is_stopped() {
            return;
        }
        let sync = {
            let (sh, relay, watching) = (sh.clone(), relay.clone(), watching.clone());
            move || {
                watching.store(true, Ordering::SeqCst);
                sh.resync.lock().unwrap().insert(relay.clone());
                sh.guests_wake.notify_one();
            }
        };
        let r = rc_relay::client::watch(&relay, &sh.secret, &rc_relay::tls::ca(), sync).await;
        if watching.swap(false, Ordering::SeqCst) {
            wait = Duration::from_secs(1);
        }
        match r {
            Err(e) if e.downcast_ref::<rc_relay::client::NoWatch>().is_some() => {
                if last_err != "no watch" {
                    log!("{}: {e}; sending the guest list every {} s", relay[0], GUEST_SYNC_EVERY.as_secs());
                    last_err = "no watch".into();
                }
                tokio::time::sleep(NO_WATCH_RETRY).await;
                continue;
            }
            Err(e) => {
                let e = format!("{:#}", relay_error(e));
                if e != last_err {
                    log!("watch on {}: {e}; opening it again", relay[0]);
                    last_err = e;
                }
            }
            Ok(()) => {}
        }
        tokio::time::sleep(wait).await;
        wait = (wait * 2).min(Duration::from_secs(30));
    }
}

/// Race complete paths, not just /ping: a fast reverse proxy may reject /relay.
/// Keep the relay client's existing IPv6 head start and address ordering.
async fn probe_group(urls: &[RelayUrl], wait: Duration, known: Option<&RelayUrl>) -> Option<(RelayUrl, Duration)> {
    if let Some(known) = known {
        let ca = rc_relay::tls::ca();
        let ping = rc_relay::client::ping_rtt_url(urls, &ca, wait);
        let (winner, rtt) = tokio::time::timeout(wait, ping).await.ok()?.ok()?;
        if &winner == known { return Some((winner, rtt)); }
        // Address changed: race complete paths before publishing the new winner.
    }
    let probe = rc_relay::client::race(urls, |url| async move {
        let urls = std::slice::from_ref(&url);
        let rtt = rc_relay::client::ping_rtt(urls, &rc_relay::tls::ca(), wait).await?;
        #[cfg(feature = "desktop")]
        rc_node::doctor::probe_ws_upgrade(urls, rc_relay::tls::ca()).await
            .map_err(|e| anyhow!("relay upgrade: {e:?}"))?;
        Ok(Ok(rtt))
    });
    let (url, rtt) = tokio::time::timeout(wait, probe).await.ok()?.ok()?;
    Some((url, rtt.ok()?))
}

#[cfg(all(test, feature = "desktop"))]
#[tokio::test]
async fn ping_only_proxy_does_not_count_as_a_working_relay() {
    use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let url: RelayUrl = format!("http://{}/", listener.local_addr().unwrap()).parse().unwrap();
    let server = tokio::spawn(async move {
        for expected in ["/ping", "/ping", "/relay"] {
            let (socket, _) = listener.accept().await.unwrap();
            let mut io = BufReader::new(socket);
            let mut line = String::new();
            io.read_line(&mut line).await.unwrap();
            assert!(line.starts_with(&format!("GET {expected} ")), "{line}");
            loop {
                line.clear();
                assert!(io.read_line(&mut line).await.unwrap() > 0);
                if line == "\r\n" { break; }
            }
            io.get_mut().write_all(b"HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Length: 0\r\n\r\n").await.unwrap();
        }
    });
    assert!(probe_group(&[url], RELAY_PROBE_WAIT, None).await.is_none());
    tokio::time::timeout(RELAY_PROBE_WAIT, server).await.unwrap().unwrap();
}

#[cfg(all(test, feature = "desktop"))]
#[tokio::test]
async fn healthy_group_reuses_the_socket_and_skips_repeated_ws_upgrades() {
    use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let url: RelayUrl = format!("http://{}", listener.local_addr().unwrap()).parse().unwrap();
    let server = tokio::spawn(async move {
        let mut io = BufReader::new(listener.accept().await.unwrap().0);
        for _ in 0..4 {
            let mut line = String::new();
            io.read_line(&mut line).await.unwrap();
            assert!(line.starts_with("GET /ping "), "{line}");
            loop {
                line.clear();
                assert!(io.read_line(&mut line).await.unwrap() > 0);
                if line == "\r\n" { break; }
            }
            io.get_mut().write_all(b"HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n").await.unwrap();
        }
    });
    for _ in 0..2 {
        let (winner, _) = probe_group(std::slice::from_ref(&url), RELAY_PROBE_WAIT, Some(&url)).await.unwrap();
        assert_eq!(winner, url);
    }
    tokio::time::timeout(RELAY_PROBE_WAIT, server).await.unwrap().unwrap();
}

#[cfg(test)]
#[test]
fn advertised_home_survives_the_code_limit_and_respects_public_policy() {
    let all: Vec<RelayUrl> = (1..=9).map(|n| format!("https://127.0.0.1:77{n:02}/").parse().unwrap()).collect();
    let mut s = Settings { relays: all.chunks(3).map(|g| rc_node::peer_book::RelayGroup::new(g.to_vec())).collect(), public_relays: true, ..Default::default() };
    let active = BTreeMap::from([(all[3].to_string(), all[5].clone())]);
    let urls = advertised_relays(&s, &active, Some(all[8].clone()));
    assert_eq!(urls[0], all[8]);
    assert_eq!(urls[2], all[5]);
    assert_eq!(urls.len(), 9);
    let code = ConnCode { device: SecretKey::generate().public(), token: [0; 8], find: Find::Relay(urls), addrs: vec![] };
    let Find::Relay(decoded) = ConnCode::decode(&code.encode()).unwrap().find else { panic!("relay code expected") };
    assert_eq!(decoded.len(), 8);
    assert_eq!(decoded[0], all[8]);
    let public = net::public_relays()[0].clone();
    assert_eq!(advertised_relays(&s, &active, Some(public.clone()))[0], public);
    s.public_relays = false;
    assert!(!advertised_relays(&s, &active, Some(public.clone())).contains(&public));
    s.relays.clear();
    assert!(advertised_relays(&s, &active, Some(public)).is_empty());
    assert!(advertised_relays(&s, &active, Some(all[8].clone())).is_empty());
}

/// The endpoint stays at every own relay. Every `RELAY_PROBE_EVERY` each one
/// is asked for its round trip (shown in the lobby; the primary one not
/// answering is shown as such, with the relay carrying the data meanwhile).
/// If no own home relay is connected for `FALLBACK_AFTER`, the public relays
/// help (if allowed) until one reconnects. An RTT sample is not a connection.
pub(super) async fn fallback_loop(sh: Arc<Shared>) {
    const FAIL_RESYNC_COOLDOWN: Duration = Duration::from_secs(15);
    let mut down_since: Option<Instant> = None;
    let mut last_groups = Vec::new();
    let mut verified = BTreeMap::<String, RelayUrl>::new();
    let mut pending_switch: BTreeMap<String, RelayUrl> = BTreeMap::new();
    let mut last_fail_resync: BTreeMap<String, Instant> = BTreeMap::new();
    loop {
        if sh.is_stopped() {
            return;
        }
        let (groups, cur_active, prev_up) = {
            let st = sh.st.lock().unwrap();
            (st.settings.active_relays(), st.relay_active.clone(), st.relay_up.clone())
        };
        if last_groups != groups {
            down_since = None;
            pending_switch.clear();
            verified.clear();
            last_groups.clone_from(&groups);
        }
        if groups.is_empty() {
            wait_relay(&sh.fallback_wake, IDLE_RECHECK).await;
            continue;
        }
        let mut probes = tokio::task::JoinSet::new();
        for g in groups.iter().cloned() {
            let key = g[0].to_string();
            let cur = rc_node::peer_book::active_url(&g, &cur_active).unwrap_or_else(|| g[0].clone());
            let was_up = prev_up.get(&key).copied().flatten().is_some();
            let known = verified.get(&key).cloned();
            probes.spawn(async move {
                let res = probe_group(&g, RELAY_PROBE_WAIT, known.as_ref()).await;
                let switch = if let Some((winner, _)) = &res && *winner != cur {
                    let cur_dead = !was_up
                        || probe_group(std::slice::from_ref(&cur), Duration::from_secs(2), None).await.is_none();
                    Some((cur, winner.clone(), cur_dead))
                } else {
                    None
                };
                (key, res, switch)
            });
        }
        let mut seen = BTreeMap::new();
        let mut switches = Vec::new();
        while let Some(r) = probes.join_next().await {
            let (k, result, sw) = r.expect("relay group task failed");
            let v = result.map(|(url, d)| {
                verified.insert(k.clone(), url);
                d.as_millis().clamp(1, u32::MAX as u128) as u32
            });
            if v.is_none() { verified.remove(&k); }
            if let Some((cur, winner)) = relay_switch(&mut pending_switch, &k, sw) {
                switches.push((k.clone(), cur, winner));
            }
            seen.insert(k, v);
        }
        pending_switch.retain(|k, _| seen.contains_key(k));
        let mut resync_relays: Vec<Vec<RelayUrl>> = Vec::new();
        let applied = 'apply: {
            let mut st = sh.st.lock().unwrap();
            // An old probe must not publish health, change addresses, or override policy.
            if st.settings.active_relays() != groups || st.relay_active != cur_active {
                pending_switch.clear();
                verified.clear();
                break 'apply None;
            }
            let was: Vec<bool> = st.relay_up.values().map(Option::is_some).collect();
            let primary = st
                .settings
                .relays
                .first()
                .filter(|g| st.settings.primary && g.enabled)
                .and_then(|g| g.urls.first())
                .map(|u| u.to_string());
            if let Some(p) = &primary
                && st.relay_up.get(p).is_some_and(Option::is_some) != seen.get(p).is_some_and(Option::is_some)
            {
                let up = seen.get(p).is_some_and(Option::is_some);
                log!("the primary relay {p} {}", if up { "answers again" } else { "does not answer: connections take the best other relay" });
            }
            let now = Instant::now();
            for g in &groups {
                let key = g[0].to_string();
                let now_up = seen.get(&key).is_some_and(Option::is_some);
                let was_up = st.relay_up.get(&key).is_some_and(Option::is_some);
                let guest_failed = st.relay_ok.get(&key) == Some(&false);
                if !guest_failed {
                    last_fail_resync.remove(&key);
                }
                if now_up && !was_up {
                    last_fail_resync.remove(&key);
                    resync_relays.push(g.clone());
                } else if now_up
                    && guest_failed
                    && last_fail_resync.get(&key).is_none_or(|t| now.saturating_duration_since(*t) >= FAIL_RESYNC_COOLDOWN)
                {
                    last_fail_resync.insert(key, now);
                    resync_relays.push(g.clone());
                }
            }
            last_fail_resync.retain(|k, _| seen.contains_key(k));
            st.relay_up = seen;
            let mut changed = !switches.is_empty();
            for (key, cur, winner) in switches {
                log!("relay {key}: switching endpoint address {cur} -> {winner}");
                st.relay_active.insert(key, winner);
            }
            let on_own = sh.ep().connected_relays().iter().any(|h| groups.iter()
                .any(|g| rc_node::peer_book::active_url(g, &st.relay_active).as_ref() == Some(h)));
            let fallback = if on_own || !st.settings.public_relays {
                down_since = None;
                false
            } else {
                st.fallback || down_since.get_or_insert(now).elapsed() >= FALLBACK_AFTER
            };
            if st.fallback != fallback {
                log!("public relay fallback: {fallback}");
                st.fallback = fallback;
                changed = true;
            }
            if changed || was != st.relay_up.values().map(Option::is_some).collect::<Vec<_>>() {
                sh.changed();
            }
            let healthy = (on_own || !st.settings.public_relays) && !changed && pending_switch.is_empty() && st.relay_up.iter().all(|(key, up)|
                up.is_some() && st.relay_ok.get(key) != Some(&false));
            Some((changed, healthy))
        };
        let Some((map_changed, healthy)) = applied else {
            // Stale probe: release the state lock before backing off. A queued
            // settings notification must not bypass this limit.
            tokio::time::sleep(STALE_PROBE_BACKOFF).await;
            continue;
        };
        if !resync_relays.is_empty() {
            let mut resync = sh.resync.lock().unwrap();
            for g in resync_relays {
                resync.insert(g);
            }
            drop(resync);
            sh.guests_wake.notify_one();
        }
        if map_changed {
            sh.sync_relays().await;
        }
        tokio::select! {
            _ = tokio::time::sleep(if healthy { HEALTHY_PROBE_EVERY } else { RELAY_PROBE_EVERY }) => {}
            _ = sh.fallback_wake.notified() => verified.clear(),
        }
    }
}


/// Every device task says hello again (the home relay changed) or, if it is
/// waiting to retry, tries now.
pub(super) fn wake_all(sh: &Shared) {
    for p in sh.st.lock().unwrap().peers.values() {
        p.wake.notify_one();
    }
}

/// `p`'s self-hosted relay (its home as last heard), if it is at one.
pub(super) fn their_relay(p: &Peer, d: Option<&store::Device>, disabled: &[RelayUrl]) -> Option<Vec<RelayUrl>> {
    let home = if p.home.is_empty() { d.map(|d| d.relays.clone()).unwrap_or_default() } else { p.home.clone() };
    let own: Vec<RelayUrl> = rc_net::net::filter_disabled_relays(&home, disabled)
        .into_iter()
        .filter(|u| net::public_index(u).is_none())
        .collect();
    (!own.is_empty()).then_some(own)
}

/// Without an own relay in use (none, or none answers), this computer is
/// reachable only at public relays, which carry no video. So while a device
/// at a self-hosted relay is online, this computer stays at that relay too
/// (`target-plan` 5.2), without making it its home or telling others of it:
/// the relay only forwards between the two.
///
/// iroh keeps a relay that is not its home only while it sends through it,
/// so a meet connection with a path through the relay holds it there (each
/// path is pinged every few seconds). The device's own connection usually
/// has one; when it has none (the relay restarted, or the device moved to
/// another relay), a keeper opens one: a second meet connection that says no
/// hello. Tried again later and later while it does not get through.
pub(super) async fn keep_loop(sh: Arc<Shared>) {
    let mut changes = sh.generation.subscribe();
    loop {
        // Mark before reading state: an idle-to-active transition during the
        // scan is then visible to changed(), even before it starts waiting.
        let _ = changes.borrow_and_update();
        if sh.is_stopped() {
            return;
        }
        let ep = sh.ep();
        let mut dial = Vec::new();
        let mut active = false;
        {
            let mut guard = sh.st.lock().unwrap();
            let St { settings, store, peers, .. } = &mut *guard;
            let active_groups = settings.active_relays();
            let disabled = settings.disabled_relay_urls();
            let at_own = ep.connected_relays().iter().any(|h| rc_node::peer_book::group_of(&active_groups, h).is_some());
            for (id, p) in peers.iter_mut() {
                let main = p.conn.as_ref().filter(|c| c.close_reason().is_none());
                let want = main.filter(|_| !at_own).and_then(|c| {
                    let saved = store.get(id);
                    if saved.is_none() && p.met != Some(Met::Code) {
                        return None;
                    }
                    their_relay(p, saved, &disabled).filter(|r| {
                        // The connection can lose its relay path without a node event.
                        active = true;
                        keep_wanted(net::through_relay(c, r), p.since.map(|t| t.elapsed()))
                    })
                });
                if let (Some(r), Some(k)) = (&want, &mut p.keeper)
                    && k.relay == *r
                {
                    match keeper_state(k.conn.close_reason().is_none(), net::through_relay(&k.conn, r), k.since.elapsed()) {
                        KeeperState::Holds => {
                            if !k.held {
                                k.held = true;
                                p.keep_wait = KEEP_WAIT;
                                log!("staying at the relay of {} ({}) over a second connection", id.fmt_short(), r[0]);
                            }
                            continue;
                        }
                        KeeperState::Opening => continue,
                        KeeperState::Failed => {}
                    }
                }
                if let Some(k) = p.keeper.take() {
                    k.conn.close(0u32.into(), b"bye");
                    match &want {
                        Some(_) if k.held => log!("the second connection to {} lost its path through {}", id.fmt_short(), k.relay[0]),
                        Some(_) => log!("the second connection to {} got no path through {} within {} s", id.fmt_short(), k.relay[0], KEEP_OPEN.as_secs()),
                        None => {}
                    }
                }
                if let Some(r) = want
                    && p.keep_after.is_none_or(|t| Instant::now() >= t)
                {
                    p.keep_after = Some(Instant::now() + p.keep_wait);
                    p.keep_wait = rc_node::peer_book::keep_wait(p.keep_wait);
                    dial.push((*id, r));
                }
            }
        }
        for (id, relay) in dial {
            tokio::spawn(keep_dial(sh.clone(), ep.clone(), id, relay));
        }
        tokio::select! {
            _ = tokio::time::sleep(relay_interval(active, KEEP_EVERY)) => {}
            r = changes.changed(), if !active => if r.is_err() { return; },
        }
    }
}

/// Opens a keeper to `id` over `relay` (see `keep_loop`).
async fn keep_dial(sh: Arc<Shared>, ep: Endpoint, id: EndpointId, relay: Vec<RelayUrl>) {
    let target = net::dial_addr(id, &[], &relay);
    let r = tokio::time::timeout(CONNECT_WAIT, ep.connect(target, meet::ALPN)).await;
    let mut st = sh.st.lock().unwrap();
    match r {
        Ok(Ok(conn)) => match st.peers.get_mut(&id) {
            Some(p) if p.keeper.is_none() => p.keeper = Some(Keeper { conn, relay, since: Instant::now(), held: false }),
            _ => conn.close(0u32.into(), b"bye"),
        },
        Ok(Err(e)) => log!("second connection to {} over {}: {e:#}", id.fmt_short(), relay[0]),
        Err(_) => log!("second connection to {} over {}: no answer within {} s", id.fmt_short(), relay[0], CONNECT_WAIT.as_secs()),
    }
}

#[cfg(test)]
mod relay_worker_tests {
    use super::*;

    struct MockRelay {
        url: RelayUrl,
        guests_rx: tokio::sync::mpsc::UnboundedReceiver<Vec<EndpointId>>,
        invites_rx: tokio::sync::mpsc::UnboundedReceiver<usize>,
        _server: AbortOnDrop,
    }

    impl MockRelay {
        async fn recv_guests(&mut self) -> Vec<EndpointId> {
            tokio::time::timeout(Duration::from_secs(3), self.guests_rx.recv()).await.unwrap().unwrap()
        }

        async fn recv_invites(&mut self) -> usize {
            tokio::time::timeout(Duration::from_secs(3), self.invites_rx.recv()).await.unwrap().unwrap()
        }

        async fn wait_guests(&mut self, mut expected: Vec<EndpointId>) {
            expected.sort();
            tokio::time::timeout(Duration::from_secs(3), async {
                loop {
                    let mut got = self.guests_rx.recv().await.unwrap();
                    got.sort();
                    if got == expected {
                        break;
                    }
                }
            }).await.unwrap();
        }
    }

    async fn spawn_mock_relay(hang_guests: bool, kick_once: Option<EndpointId>) -> MockRelay {
        use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let url: RelayUrl = format!("http://{}/", listener.local_addr().unwrap()).parse().unwrap();
        let (guests_tx, guests_rx) = tokio::sync::mpsc::unbounded_channel();
        let (invites_tx, invites_rx) = tokio::sync::mpsc::unbounded_channel();
        let kick = Arc::new(Mutex::new(kick_once));
        let _server = AbortOnDrop(tokio::spawn(async move {
            while let Ok((socket, _)) = listener.accept().await {
                let (guests_tx, invites_tx, kick) = (guests_tx.clone(), invites_tx.clone(), kick.clone());
                tokio::spawn(async move {
                    let mut io = BufReader::new(socket);
                    loop {
                        let mut req_line = String::new();
                        match io.read_line(&mut req_line).await {
                            Ok(0) | Err(_) => break,
                            Ok(_) => {}
                        }
                        let path = req_line.split_whitespace().nth(1).unwrap_or("");
                        let mut rc_req = String::new();
                        loop {
                            let mut hdr = String::new();
                            match io.read_line(&mut hdr).await {
                                Ok(0) | Err(_) => return,
                                Ok(_) => {}
                            }
                            if hdr == "\r\n" || hdr == "\n" {
                                break;
                            }
                            if let Some((k, v)) = hdr.split_once(':')
                                && k.trim().eq_ignore_ascii_case(rc_relay::api::HEADER)
                            {
                                rc_req = v.trim().to_string();
                            }
                        }
                        match path {
                            p if p == rc_relay::api::GUESTS_PATH => {
                                let ids = rc_relay::api::GuestsRequest::decode(&rc_req)
                                    .map(|r| r.guests.into_iter().map(|g| g.id).collect::<Vec<_>>())
                                    .unwrap_or_default();
                                let _ = guests_tx.send(ids);
                                if hang_guests {
                                    std::future::pending::<()>().await;
                                }
                                let body = if let Some(drop_id) = kick.lock().unwrap().take() {
                                    format!("drop\t{drop_id}\n")
                                } else {
                                    "ok\n".to_string()
                                };
                                let resp = format!(
                                    "HTTP/1.1 200 OK\r\nContent-Length: {}\r\n\r\n{body}",
                                    body.len()
                                );
                                if io.get_mut().write_all(resp.as_bytes()).await.is_err() {
                                    break;
                                }
                            }
                            p if p == rc_relay::api::INVITES_PATH => {
                                let n = rc_relay::api::InvitesRequest::decode(&rc_req)
                                    .map(|r| r.invites.len())
                                    .unwrap_or(0);
                                let _ = invites_tx.send(n);
                                if io.get_mut().write_all(b"HTTP/1.1 200 OK\r\nContent-Length: 3\r\n\r\nok\n").await.is_err() {
                                    break;
                                }
                            }
                            p if p == rc_relay::api::WATCH_PATH => {
                                if io.get_mut().write_all(b"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n").await.is_err() {
                                    break;
                                }
                            }
                            "/ping" => {
                                if io.get_mut().write_all(b"HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n").await.is_err() {
                                    break;
                                }
                            }
                            _ => {
                                let _ = io.get_mut().write_all(b"HTTP/1.1 404 Not Found\r\nConnection: close\r\nContent-Length: 0\r\n\r\n").await;
                                break;
                            }
                        }
                    }
                });
            }
        }));
        MockRelay { url, guests_rx, invites_rx, _server }
    }

    async fn test_node_with_relays(name: &str, relays: &[RelayUrl], initial_peers: &[EndpointId]) -> (PathBuf, Node) {
        let dir = super::super::handoff_tests::temp_dir(name);
        let mut settings = String::from("public_relays=0\nlan_visible=0\n");
        for r in relays {
            settings.push_str(&format!("relay={r}\n"));
        }
        std::fs::write(dir.join("settings.txt"), settings).unwrap();
        if !initial_peers.is_empty() {
            let mut store = Store::empty(&store::devices_path(&dir.join("device.key")));
            for &id in initial_peers {
                store.add(id).auto_accept = true;
            }
            store.save().unwrap();
        }
        let mut opts = test_options();
        opts.key = dir.join("device.key");
        opts.lan = false;
        let node = Node::start(opts).await.unwrap();
        (dir, node)
    }

    #[test]
    fn track_bypasses_retry_backoff_when_payload_changes() {
        let relay = vec!["https://203.0.113.7:7843/".parse::<RelayUrl>().unwrap()];
        let list1 = vec![1u32];
        let list2 = vec![1u32, 2u32];
        let mut tr = Track::new(None);
        assert!(tr.due(&list1, None));
        assert!(!tr.note(Err(anyhow!("transient failure")), &relay, "guest list", &list1));
        assert!(!tr.due(&list1, None));
        assert!(!tr.due(&list1, Some(Duration::ZERO)));
        assert!(tr.due(&list2, None));
        assert!(tr.note(Ok(()), &relay, "guest list", &list2));
        assert!(tr.retry_at.is_none());
        assert!(!tr.due(&list2, None));
    }

    #[tokio::test]
    async fn slow_relay_does_not_block_healthy_relay_in_guests_loop() {
        let mut relay_a = spawn_mock_relay(true, None).await;
        let mut relay_b = spawn_mock_relay(false, None).await;
        let (dir, node) = test_node_with_relays("slow-relay-isolation", &[relay_a.url.clone(), relay_b.url.clone()], &[]).await;

        assert!(relay_a.recv_guests().await.is_empty());
        assert!(relay_b.recv_guests().await.is_empty());

        let p1 = SecretKey::from_bytes(&[91; 32]).public();
        let p2 = SecretKey::from_bytes(&[92; 32]).public();
        {
            let mut st = node.sh.st.lock().unwrap();
            st.store.add(p1).auto_accept = true;
        }
        node.sh.guests_wake.notify_one();
        relay_b.wait_guests(vec![p1]).await;

        {
            let mut st = node.sh.st.lock().unwrap();
            st.store.add(p2).auto_accept = true;
        }
        node.sh.guests_wake.notify_one();
        relay_b.wait_guests(vec![p1, p2]).await;

        node.stop_for_handoff().await;
        let _ = std::fs::remove_dir_all(dir);
    }

    #[tokio::test]
    async fn goodbye_preempts_inflight_worker_within_budget() {
        let mut relay_a = spawn_mock_relay(true, None).await;
        let mut relay_b = spawn_mock_relay(false, None).await;
        let (dir, node) = test_node_with_relays("goodbye-preempts", &[relay_a.url.clone(), relay_b.url.clone()], &[]).await;

        relay_a.recv_guests().await;
        relay_b.recv_guests().await;

        let temp_peer = SecretKey::from_bytes(&[93; 32]).public();
        {
            let mut st = node.sh.st.lock().unwrap();
            let mut p = Peer::new();
            p.met = Some(Met::Code);
            st.peers.insert(temp_peer, p);
        }
        node.issue_code().unwrap();

        relay_b.wait_guests(vec![temp_peer]).await;
        assert_eq!(relay_b.recv_invites().await, 1);

        let start = Instant::now();
        let ((), cleared_in) = tokio::join!(
            node.goodbye(net::CLOSE_STOPPED),
            async {
                let mut guests_cleared = false;
                let mut invites_cleared = false;
                tokio::time::timeout(Duration::from_millis(900), async {
                    while !guests_cleared || !invites_cleared {
                        tokio::select! {
                            Some(g) = relay_b.guests_rx.recv(), if !guests_cleared => {
                                if g.is_empty() {
                                    guests_cleared = true;
                                }
                            }
                            Some(n) = relay_b.invites_rx.recv(), if !invites_cleared => {
                                if n == 0 {
                                    invites_cleared = true;
                                }
                            }
                        }
                    }
                }).await.expect("healthy relay B must be cleared within GOODBYE_RELAYS_WAIT");
                start.elapsed()
            }
        );
        assert!(cleared_in < Duration::from_secs(1), "healthy relay B took {cleared_in:?}");
        assert!(start.elapsed() < super::super::lifecycle::GOODBYE_BUDGET + Duration::from_millis(300));
        let _ = std::fs::remove_dir_all(dir);

        // Verify stop_for_handoff stops workers without clearing relay lists.
        let mut relay_c = spawn_mock_relay(false, None).await;
        let (dir2, node2) = test_node_with_relays("handoff-keeps-lists", &[relay_c.url.clone()], &[]).await;
        relay_c.recv_guests().await;
        {
            let mut st = node2.sh.st.lock().unwrap();
            let mut p = Peer::new();
            p.met = Some(Met::Code);
            st.peers.insert(temp_peer, p);
        }
        node2.issue_code().unwrap();
        relay_c.wait_guests(vec![temp_peer]).await;
        assert_eq!(relay_c.recv_invites().await, 1);

        node2.stop_for_handoff().await;
        assert!(tokio::time::timeout(Duration::from_millis(150), relay_c.guests_rx.recv()).await.is_err());
        assert!(tokio::time::timeout(Duration::from_millis(150), relay_c.invites_rx.recv()).await.is_err());
        let _ = std::fs::remove_dir_all(dir2);
    }

    #[tokio::test]
    async fn kick_propagation_updates_both_current_and_other_relays() {
        let kicked = SecretKey::from_bytes(&[94; 32]).public();
        let kept = SecretKey::from_bytes(&[95; 32]).public();
        let mut relay_a = spawn_mock_relay(false, Some(kicked)).await;
        let mut relay_b = spawn_mock_relay(false, None).await;
        let (dir, node) = test_node_with_relays(
            "kick-propagation",
            &[relay_a.url.clone(), relay_b.url.clone()],
            &[kicked, kept],
        ).await;

        let first_a = relay_a.recv_guests().await;
        assert!(first_a.contains(&kicked) && first_a.contains(&kept));

        relay_a.wait_guests(vec![kept]).await;
        relay_b.wait_guests(vec![kept]).await;

        {
            let st = node.sh.st.lock().unwrap();
            assert!(st.store.get(&kicked).is_none());
            assert!(st.store.is_forgotten(&kicked));
            assert!(st.store.get(&kept).is_some());
        }

        node.stop_for_handoff().await;
        let _ = std::fs::remove_dir_all(dir);
    }
}
