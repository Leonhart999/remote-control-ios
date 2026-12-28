//! Mobile lobby discovery, peer handshakes, relay management and device-list publication.

use super::*;
use iroh::Watcher;

impl Engine {
    /// Publishes the current lobby state after the app has swapped its callback table.
    pub fn refresh_devices(&self) {
        self.inner.devices_dispatch.lock().unwrap().last = None;
        emit_devices(&self.inner);
        self.trigger_scan();
    }

    pub fn set_broadcast_addrs(&self, addrs: Vec<Ipv4Addr>) {
        *self.inner.broadcasts.lock().unwrap() = addrs;
    }

    pub fn trigger_scan(&self) {
        let inner = self.inner.clone();
        self.rt.spawn(async move {
            scan_once(&inner).await;
        });
    }

    /// Sets the primary relay (one of the own relays, by any of its URLs), or
    /// clears it with an empty `url`: then every connection takes the best relay.
    pub fn set_primary_relay(&self, url: &str) -> Result<()> {
        {
            let mut st = self.inner.store.lock().unwrap();
            if !st.set_primary((!url.is_empty()).then_some(url))? { return Ok(()); }
            rc_net::select::set_primary(st.primary_group().unwrap_or_default());
        }
        redial_all(&self.inner);
        emit_devices(&self.inner);
        Ok(())
    }

    fn routes_changed(&self, restrictive: bool) {
        let inner = self.inner.clone();
        {
            let st = inner.store.lock().unwrap();
            rc_net::select::set_primary(st.primary_group().unwrap_or_default());
        }
        inner.relay_changes.send_replace(());
        inner.guests_wake.notify_one();
        emit_devices(&inner);
        self.rt.spawn(async move {
            if let Err(err) = rebuild_endpoint(&inner, restrictive).await {
                tracing::warn!("rebuild after relay change failed: {err:#}");
            }
            inner.fallback_wake.notify_one();
        });
    }

    pub fn set_public_relays(&self, enabled: bool) {
        {
            let mut st = self.inner.store.lock().unwrap();
            if st.data.public_relays == enabled { return; }
            st.data.public_relays = enabled;
            st.relay_revision += 1;
            st.save();
        }
        self.routes_changed(!enabled);
    }

    pub fn set_own_relay_enabled(&self, url: &str, enabled: bool) -> Result<()> {
        if self.inner.store.lock().unwrap().set_own_relay_enabled(url, enabled)? {
            self.routes_changed(!enabled);
        }
        Ok(())
    }

    pub fn remove_own_relay(&self, url: &str) -> Result<()> {
        let deadline = Instant::now() + Duration::from_millis(6500);
        if self.inner.store.lock().unwrap().mark_removal(url, Some(deadline))? {
            let inner = self.inner.clone();
            self.routes_changed(true);
            if inner.is_background() {
                commit_pending_relays(&inner, None);
            } else {
                self.rt.spawn(async move {
                    tokio::time::sleep_until(deadline.into()).await;
                    commit_pending_relays(&inner, Some(Instant::now()));
                });
            }
        }
        Ok(())
    }

    pub fn undo_remove_own_relay(&self, url: &str) -> Result<()> {
        if self.inner.store.lock().unwrap().mark_removal(url, None)? { self.routes_changed(false); }
        Ok(())
    }

    pub fn probe_own_relays(&self, watch: Option<bool>) {
        if let Some(watch) = watch { self.inner.store.lock().unwrap().probe_watch = watch; }
        if watch != Some(false) { self.inner.fallback_wake.notify_one(); }
    }

    pub fn claim_own_relay(&self, text: &str) -> Result<(String, String)> {
        let code = RelayCode::find(text.trim()).ok_or_else(|| anyhow!(tr("需要自建中转码（rcr1）", "Expected an rcr1 relay code")))?;
        self.claim_relay(&code)
    }

    fn claim_relay(&self, code: &RelayCode) -> Result<(String, String)> {
        let inner = &self.inner;
        let name = inner.device_name.lock().unwrap().clone();
        let urls = self.rt.block_on(async {
            tokio::time::timeout(CODE_NET_TIMEOUT,
                rc_relay::client::claim(code, &inner.secret, &name, &rc_relay::tls::ca()))
                .await.map_err(|_| anyhow!(relay_timeout_for(is_english())))?
        })?;
        let u = urls.first().ok_or_else(|| anyhow!("relay returned no addresses"))?;
        inner.store.lock().unwrap().add_own_relay(&urls);
        self.routes_changed(false);
        Ok((u.to_string(), relay_host(u)))
    }

    /// The phone's default network changed (Wi-Fi ⇄ mobile data, VPN on/off,
    /// new addresses). Android gives native code no such signal, so the app
    /// calls this from a `ConnectivityManager` callback.
    pub fn network_changed(&self) {
        self.inner.invalidate_network();
        if !self.inner.is_background() {
            self.rt.spawn(refresh_network(self.inner.clone(), false));
        }
    }

    pub fn paste_code(&self, text: &str) -> PasteResult {
        let trimmed = text.trim();
        if trimmed.is_empty() {
            return paste_input_error_for(true, is_english());
        }

        // 1. Self-hosted relay code (`rcr1...`)
        if let Some(rc) = RelayCode::find(trimmed) {
            return match self.claim_relay(&rc) {
                Ok(_) => PasteResult {
                    ok: true,
                    kind: "relay".into(),
                    message: tr("已加入自建中转服务器", "Joined the self-hosted relay.").into(),
                    device_id: None,
                },
                Err(e) => PasteResult {
                    ok: false,
                    kind: "relay".into(),
                    message: format!("{}: {e:#}", tr("加入自建中转失败", "Could not join the self-hosted relay")),
                    device_id: None,
                },
            };
        }

        // 2. Computer connection code (`rc1...`)
        if let Some((cc, _)) = ConnCode::find(trimmed) {
            if cc.device == self.inner.me {
                return PasteResult {
                    ok: false,
                    kind: "conn".into(),
                    message: tr("这是当前手机自己的连接码", "This is your own device's connection code.").into(),
                    device_id: None,
                };
            }
            let inner = self.inner.clone();
            let target = cc.device;
            let my_name = inner.device_name.lock().unwrap().clone();
            let previous = inner.peers.lock().unwrap().get(&target).map(PeerState::pairing_key);
            let res = self.rt.block_on(async move {
                let mut invite_relays = Vec::new();
                let mut home_relays = Vec::new();
                let mut meet = Ok(());
                match &cc.find {
                    Find::Relay(urls) => {
                        let urls = inner.store.lock().unwrap().peer_relays(urls);
                        rc_relay::tls::learn_all(&urls);
                        meet = tokio::time::timeout(
                            CODE_NET_TIMEOUT,
                            rc_relay::client::meet(
                                &urls,
                                &inner.secret,
                                &my_name,
                                &rc_relay::tls::ca(),
                                cc.device,
                                cc.token,
                            ),
                        )
                        .await
                        .unwrap_or_else(|_| Err(rc_relay::client::RelayUnreachable.into()));
                        invite_relays = urls.clone();
                        home_relays = urls.clone();
                    }
                    Find::Public(n) => {
                        if inner.store.lock().unwrap().data.public_relays && let Some(u) = net_util::public_relay(*n) {
                            home_relays.push(u);
                        }
                    }
                    Find::Nowhere => {}
                }

                let ttl = inner.lan_ttl();
                let has_direct = meet.is_err() && (
                    inner.peers.lock().unwrap().get(&target).and_then(|p| p.lan_addr_with_ttl(ttl)).is_some()
                    || !net_util::usable_here(cc.addrs.clone()).is_empty()
                );
                let feedback = pairing_feedback(meet, has_direct)?;
                let wake = {
                    let mut st = inner.store.lock().unwrap();
                    let mut peers = inner.peers.lock().unwrap();
                    if PeerState::paste_superseded(peers.get(&target), previous) {
                        return Err(anyhow!(tr("设备状态已更新，请重新粘贴连接码", "The device status changed. Paste the code again.")));
                    }
                    st.upsert_device(
                        &target,
                        None,
                        cc.addrs.first().copied(),
                        &home_relays,
                        None,
                        FORM_UNKNOWN,
                    );
                    peers.entry(target).or_insert_with(PeerState::new)
                        .replace_code(cc.token, cc.addrs, invite_relays, &home_relays)
                };
                inner.guests_wake.notify_one();
                emit_devices(&inner);
                wake.notify_one();
                Ok::<_, anyhow::Error>(feedback)
            });
            return match res {
                Ok(message) => {
                    ensure_peer_loop(&self.rt, self.inner.clone(), target);
                    PasteResult {
                        ok: true,
                        kind: "conn".into(),
                        message: message.into(),
                        device_id: Some(target.to_string()),
                    }
                }
                Err(e) => PasteResult {
                    ok: false,
                    kind: "conn".into(),
                    message: e.to_string(),
                    device_id: None,
                },
            };
        }

        paste_input_error_for(false, is_english())
    }

    pub fn remember_device(&self, id_hex: &str) {
        let Ok(target) = id_hex.trim().parse::<EndpointId>() else {
            return;
        };
        enum Act {
            None,
            Both,
            Asked(Arc<Notify>),
        }
        let act = {
            let mut st = self.inner.store.lock().unwrap();
            if st.is_remembered(&target) {
                Act::None
            } else {
                st.clear_forgotten(&target);
                let mut peers = self.inner.peers.lock().unwrap();
                match peers.get_mut(&target) {
                    Some(p) if p.ask == Ask::In => {
                        befriend(&mut st, p, target, true, &self.inner.guests_wake);
                        Act::Both
                    }
                    Some(p) => {
                        p.ask = Ask::Out;
                        p.say_no = false;
                        Act::Asked(p.wake.clone())
                    }
                    None => Act::None,
                }
            }
        };
        match act {
            Act::Both => {
                let name = shown_name(&self.inner, &target);
                self.inner.cb.on_notice(0, &remembered_text_for(&name, is_english()));
                emit_devices(&self.inner);
            }
            Act::Asked(wake) => {
                wake.notify_one();
                emit_devices(&self.inner);
            }
            Act::None => {}
        }
    }

    pub fn agree_remember(&self, id_hex: &str) {
        let Ok(target) = id_hex.trim().parse::<EndpointId>() else {
            return;
        };
        {
            let mut st = self.inner.store.lock().unwrap();
            let mut peers = self.inner.peers.lock().unwrap();
            let Some(p) = peers.get_mut(&target).filter(|p| p.ask == Ask::In) else { return };
            befriend(&mut st, p, target, true, &self.inner.guests_wake);
        }
        let name = shown_name(&self.inner, &target);
        self.inner.cb.on_notice(0, &remembered_text_for(&name, is_english()));
        emit_devices(&self.inner);
    }

    pub fn refuse_remember(&self, id_hex: &str) {
        let Ok(target) = id_hex.trim().parse::<EndpointId>() else {
            return;
        };
        let wake = {
            let mut peers = self.inner.peers.lock().unwrap();
            peers
                .get_mut(&target)
                .filter(|p| p.ask == Ask::In)
                .map(|p| {
                    p.ask = Ask::None;
                    p.say_no = true;
                    p.wake.clone()
                })
        };
        if let Some(w) = wake {
            w.notify_one();
            emit_devices(&self.inner);
        }
    }

    pub fn cancel_remember(&self, id_hex: &str) {
        let Ok(target) = id_hex.trim().parse::<EndpointId>() else {
            return;
        };
        let wake = {
            let mut peers = self.inner.peers.lock().unwrap();
            peers
                .get_mut(&target)
                .filter(|p| p.ask == Ask::Out)
                .map(|p| {
                    p.ask = Ask::None;
                    p.say_no = true;
                    p.wake.clone()
                })
        };
        if let Some(w) = wake {
            w.notify_one();
            emit_devices(&self.inner);
        }
    }

    pub fn retry_device(&self, id_hex: &str) {
        let Ok(target) = id_hex.trim().parse::<EndpointId>() else {
            return;
        };
        let wake = {
            let mut peers = self.inner.peers.lock().unwrap();
            peers.get_mut(&target).map(|p| {
                if let Some(c) = p.conn.take() {
                    c.close(0u32.into(), b"retry");
                }
                p.status = PeerStatus::Checking;
                p.redial()
            })
        };
        if let Some(w) = wake {
            w.notify_one();
            emit_devices(&self.inner);
        }
    }

    pub fn set_language(&self, lang: &str) {
        rc_proto::i18n::set_lang(lang);
        // Refresh fallback device names and refusals without repeating the handshake.
        emit_devices(&self.inner);
    }

    /// Rename this phone. Computers learn names during the meet handshake, so every
    /// live meet connection is redialed to show the new name right away.
    pub fn set_device_name(&self, name: &str) {
        let name = name.trim();
        if name.is_empty() {
            return;
        }
        {
            let mut cur = self.inner.device_name.lock().unwrap();
            if *cur == name {
                return;
            }
            *cur = name.to_string();
        }
        let wakes: Vec<_> = {
            let mut peers = self.inner.peers.lock().unwrap();
            peers
                .values_mut()
                .filter_map(|p| {
                    let c = p.conn.take()?;
                    c.close(0u32.into(), b"rename");
                    Some(p.redial())
                })
                .collect()
        };
        for w in wakes {
            w.notify_one();
        }
    }

    /// Sets this Android device's hardware form factor (`FORM_PHONE` or `FORM_TABLET`)
    /// so peers show the right icon. Redials live meet connections if it changed.
    pub fn set_self_form(&self, form: u8) {
        let normalized = match form {
            FORM_TABLET => FORM_TABLET,
            _ => FORM_PHONE,
        };
        let prev = self.inner.self_form.swap(normalized, Ordering::Relaxed);
        if prev == normalized {
            return;
        }
        let wakes: Vec<_> = {
            let mut peers = self.inner.peers.lock().unwrap();
            peers
                .values_mut()
                .filter_map(|p| {
                    let c = p.conn.take()?;
                    c.close(0u32.into(), b"form");
                    Some(p.redial())
                })
                .collect()
        };
        for w in wakes {
            w.notify_one();
        }
    }

    /// Sets or clears a local display alias for peer `id_hex`.
    pub fn rename_device(&self, id_hex: &str, alias: &str) {
        let Ok(target) = id_hex.trim().parse::<EndpointId>() else {
            return;
        };
        let id_str = target.to_string();
        let changed = self.inner.store.lock().unwrap().set_alias(&id_str, alias);
        if changed {
            emit_devices(&self.inner);
        }
    }

    pub fn forget_device(&self, id_hex: &str) {
        let Ok(target) = id_hex.trim().parse::<EndpointId>() else {
            return;
        };
        let wake = {
            let mut st = self.inner.store.lock().unwrap();
            let was_remembered = st.is_remembered(&target);
            if was_remembered {
                st.mark_forgotten(&target);
            } else {
                st.remove_device(&target);
            }
            let mut peers = self.inner.peers.lock().unwrap();
            self.inner.file_manager.cancel_peer(&self.inner, target);
            if was_remembered {
                peers.get_mut(&target).map(|p| {
                    p.pairing_gen = p.pairing_gen.wrapping_add(1);
                    p.remembered = false;
                    p.tell_remember = false;
                    p.ask = Ask::None;
                    p.say_no = false;
                    p.keeper = None;
                    p.token = None;
                    p.invite_relays.clear();
                    // Close an incoming connection opened by the peer (matching Windows
                    // `drop_guest`) so it redials, receives REFUSE_FORGOTTEN, and drops us.
                    if let Some(c) = p.conn.take_if(|c| c.side().is_server()) {
                        c.close(0u32.into(), b"forgotten");
                        p.conn_since = None;
                        p.status = PeerStatus::Offline;
                    }
                    p.redial()
                })
            } else {
                if let Some(p) = peers.get_mut(&target) {
                    reset_peer_for_lan(p);
                    if p.lan_addr_with_ttl(self.inner.lan_ttl()).is_none() {
                        if let Some(c) = p.conn.take() {
                            c.close(0u32.into(), b"removed");
                        }
                        peers.remove(&target);
                    }
                }
                None
            }
        };
        if let Some(w) = wake {
            w.notify_one();
        }
        self.inner.guests_wake.notify_one();
        emit_devices(&self.inner);
    }
}

fn relay_host(url: &RelayUrl) -> String {
    url.host_str().map(|s| s.trim_end_matches('.').to_owned()).unwrap_or_else(|| url.to_string())
}

pub(super) fn commit_pending_relays(inner: &Arc<Inner>, now: Option<Instant>) {
    if inner.store.lock().unwrap().commit_removals(now) {
        inner.guests_wake.notify_one();
        emit_devices(inner);
    }
}

/// The own relays the lobby endpoint is at, each at its active address.
pub(super) fn own_map_urls(inner: &Inner) -> Vec<RelayUrl> {
    let active = inner.relay_active.lock().unwrap().clone();
    inner.store.lock().unwrap().own_relay_map_urls(&active)
}

async fn rebuild_endpoint(inner: &Arc<Inner>, restrictive: bool) -> Result<()> {
    let _guard = inner.rebuild_lock.lock().await;
    let result = rebuild_endpoint_locked(inner, inner.detoured.load(Ordering::SeqCst), None).await;
    if restrictive && result.is_err() {
        // A failed rebind must not leave a revoked route carrying traffic.
        let old = inner.endpoint.lock().unwrap().take();
        if let Some(ep) = old { ep.close().await; }
    }
    result.map(|_| ())
}

pub(super) async fn rebuild_endpoint_locked(
    inner: &Arc<Inner>,
    detoured: bool,
    sample_gen: Option<u64>,
) -> Result<bool> {
    // A bind error must leave the old endpoint, its peers and its fallback state intact.
    let active = inner.relay_active.lock().unwrap().clone();
    let (own, public, revision) = {
        let st = inner.store.lock().unwrap();
        (st.own_relay_map_urls(&active), st.data.public_relays, st.relay_revision)
    };
    let dns_gen = net_util::ohos_dns_gen();
    let new_ep = net_util::create_endpoint(inner.secret.clone(), &own, detoured, public, inner.et_ports.clone()).await?;
    let committed = {
        let st = inner.store.lock().unwrap();
        let mut peers = inner.peers.lock().unwrap();
        if revision != st.relay_revision || sample_gen.is_some_and(|g| !inner.current_network(g)) {
            None
        } else {
            let old = inner.endpoint.lock().unwrap().replace(new_ep.clone());
            inner.detoured.store(detoured, Ordering::SeqCst);
            inner.dns_gen.store(dns_gen, Ordering::SeqCst);
            inner.fallback.store(false, Ordering::SeqCst);
            let wakes: Vec<_> = peers.values_mut().map(|p| {
                p.conn = None;
                p.conn_since = None;
                p.keeper = None;
                p.redial()
            }).collect();
            Some((old, wakes))
        }
    };
    let Some((old, wakes)) = committed else {
        if tokio::time::timeout(ENDPOINT_CLOSE_TIMEOUT, new_ep.close()).await.is_err() {
            tracing::warn!("discarded lobby endpoint close timed out");
        }
        return Ok(false);
    };
    // Retire the old registration promptly: both use the same device key.
    if let Some(ep) = old
        && tokio::time::timeout(ENDPOINT_CLOSE_TIMEOUT, ep.close()).await.is_err()
    {
        tracing::warn!("old lobby endpoint close timed out");
    }
    spawn_endpoint_loops_current(inner.clone(), new_ep);
    for w in wakes {
        w.notify_one();
    }
    Ok(true)
}

/// Every computer is tried again now instead of after its backoff, and so is
/// a keeper that did not get through (on another network a relay that did
/// not answer may answer now).
fn redial_all(inner: &Arc<Inner>) {
    let wakes: Vec<Arc<Notify>> = inner
        .peers
        .lock()
        .unwrap()
        .values_mut()
        .map(PeerState::redial)
        .collect();
    for w in wakes {
        w.notify_one();
    }
}

pub(super) async fn refresh_network(inner: Arc<Inner>, foreground: bool) {
    let generation = inner.network_gen.load(Ordering::SeqCst);
    let rebuilt = recheck_v6(&inner).await;
    if !inner.current_network(generation) {
        return;
    }
    // Wake the redial only once the shared endpoint can use the new network.
    if let Some(s) = inner.session.lock().unwrap().as_ref() {
        s.network_change();
        if foreground {
            s.check_relays();
        }
    }
    if !rebuilt {
        let ep = inner.endpoint.lock().unwrap().clone();
        if let Some(ep) = ep {
            ep.network_change().await;
            if foreground {
                ep.check_relays().await;
            }
        }
        if !inner.current_network(generation) {
            return;
        }
        redial_all(&inner);
    }
    inner.guests_wake.notify_one();
    scan_once(&inner).await;
}

pub(super) async fn recheck_v6(inner: &Arc<Inner>) -> bool {
    let generation = inner.network_gen.load(Ordering::SeqCst);
    let _rebuild_guard = inner.rebuild_lock.lock().await;
    if !inner.current_network(generation) {
        return false;
    }
    // Sample after queueing. A switch during bind also invalidates the sample at commit.
    let now = net_util::ipv6_detour_async().await.is_some();
    let missing = inner.endpoint.lock().unwrap().as_ref().is_none_or(Endpoint::is_closed);
    let dns_changed = net_util::ohos_dns_gen() != inner.dns_gen.load(Ordering::SeqCst);
    // Defer only a downgrade. An automatic session redials on this same endpoint,
    // and network_change alone cannot restore its missing IPv6 transport.
    if !missing && !dns_changed && (now == inner.detoured.load(Ordering::SeqCst)
        || (now && inner.session.lock().unwrap().is_some()))
    {
        return false;
    }
    match rebuild_endpoint_locked(inner, now, Some(generation)).await {
        Ok(rebuilt) => rebuilt,
        Err(err) => {
            tracing::warn!("rebuild lobby endpoint after network change failed: {err:#}");
            false
        }
    }
}

/// `home`'s self-hosted relays (the computer's home as last heard), if any.
pub(super) fn their_relay(home: &[RelayUrl]) -> Option<Vec<RelayUrl>> {
    let own: Vec<RelayUrl> = home
        .iter()
        .filter(|u| net_util::public_index(u).is_none())
        .cloned()
        .collect();
    (!own.is_empty()).then_some(own)
}

/// Parks while the app is in the background.
/// Returns `Some(false)` if already foreground, `Some(true)` after waking from
/// a background pause, or `None` if the watch channel closed.
pub(super) async fn wait_foreground(bg_rx: &mut watch::Receiver<bool>) -> Option<bool> {
    if !*bg_rx.borrow_and_update() {
        return Some(false);
    }
    bg_rx.wait_for(|&bg| !bg).await.ok().map(|_| true)
}

/// Sleeps for `dur` while the app remains in the foreground.
/// Returns `Some(true)` if the full duration completed in the foreground,
/// `Some(false)` if the app entered the background first, or `None` if closed.
pub(super) async fn sleep_while_foreground(dur: Duration, bg_rx: &mut watch::Receiver<bool>) -> Option<bool> {
    tokio::select! {
        biased;
        res = bg_rx.wait_for(|&bg| bg) => res.ok().map(|_| false),
        _ = tokio::time::sleep(dur) => Some(true),
    }
}

/// iroh keeps a relay that is not its home only while it sends through it,
/// and idles its connection there out after 60 s. So while a computer whose
/// home is a self-hosted relay is online, this phone stays at that relay too
/// (the computer dials this phone through its own relay), without making it
/// its home or telling others of it. The meet connection usually has a path
/// through it; when it has none (the relay restarted, the phone changed
/// networks), a keeper opens one: a second meet connection that says no
/// hello. Tried again later and later while it does not get through. Same
/// rule as the Windows app (`node::keep_loop`).
pub(super) async fn keep_loop(inner: Arc<Inner>) {
    let mut bg_rx = inner.bg_tx.subscribe();
    let mut desktop = inner.desktop.subscribe();
    let mut other_due = Instant::now();
    loop {
        let target = desktop.borrow_and_update().filter(|s| s.active).map(|s| s.target);
        match tokio::select! {
            biased;
            r = sleep_while_foreground(KEEP_EVERY, &mut bg_rx) => r,
            _ = desktop.wait_for(|s| s.filter(|s| s.active).map(|s| s.target) != target) => Some(true),
        } {
            None => break,
            Some(false) => {
                if wait_foreground(&mut bg_rx).await.is_none() {
                    break;
                }
                continue;
            }
            Some(true) => {}
        }
        let Some(ep) = inner.endpoint.lock().unwrap().clone() else {
            continue;
        };
        let mut dial = Vec::new();
        let target = desktop.borrow().filter(|s| s.active).map(|s| s.target);
        let check_all = target.is_none() || Instant::now() >= other_due;
        if check_all { other_due = Instant::now() + OTHER_PEER_INTERVAL; }
        {
            let st = inner.store.lock().unwrap();
            let at_own = connected_to_own(&ep, &st.own_relay_urls());
            let mut peers = inner.peers.lock().unwrap();
            let now = Instant::now();
            for (id, p) in peers.iter_mut() {
                if !check_all && target != Some(*id) { continue; }
                let main = p
                    .conn
                    .as_ref()
                    .filter(|c| c.close_reason().is_none())
                    .cloned();
                let prev = p.main_since;
                p.main_since = main.as_ref().map(|c| match prev {
                    Some((sid, t)) if sid == c.stable_id() => (sid, t),
                    _ => (c.stable_id(), now),
                });
                let id_str = id.to_string();
                let listed_or_code =
                    st.data.devices.iter().any(|d| d.id == id_str) || p.token.is_some();
                let want = match &main {
                    Some(c) if !at_own && listed_or_code => their_relay(&st.peer_relays(&p.home_relays)).filter(|r| {
                        keep_wanted(
                            net_util::through_relay(c, r),
                            p.main_since.map(|(_, t)| t.elapsed()),
                        )
                    }),
                    _ => None,
                };
                if let (Some(r), Some(k)) = (&want, &mut p.keeper)
                    && k.relay == *r
                {
                    let state = keeper_state(
                        k.conn.close_reason().is_none(),
                        net_util::through_relay(&k.conn, r),
                        k.since.elapsed(),
                    );
                    match state {
                        KeeperState::Holds => {
                            if !k.held {
                                k.held = true;
                                p.keep_wait = KEEP_WAIT;
                            }
                            continue;
                        }
                        KeeperState::Opening => continue,
                        KeeperState::Failed => {}
                    }
                }
                // Not wanted any more (offline, at a public relay, the main
                // connection got its path back) or failed: dropping closes it.
                p.keeper = None;
                if let Some(r) = want
                    && p.keep_after.is_none_or(|t| now >= t)
                {
                    p.keep_after = Some(now + p.keep_wait);
                    p.keep_wait = rc_node::peer_book::keep_wait(p.keep_wait);
                    dial.push((*id, r, p.dial_key()));
                }
            }
        }
        for (id, relay, key) in dial {
            tokio::spawn(keep_dial(inner.clone(), ep.clone(), id, relay, key));
        }
    }
}

/// Opens a keeper to `id` over `relay` only (see `keep_loop`).
async fn keep_dial(inner: Arc<Inner>, ep: Endpoint, id: EndpointId, relay: Vec<RelayUrl>, key: (Arc<Notify>, u64)) {
    rc_relay::tls::learn_all(&relay);
    let target = net_util::endpoint_addr(id, &[], &relay);
    let Ok(Ok(conn)) = tokio::time::timeout(KEEP_CONNECT_WAIT, ep.connect(target, MEET_ALPN)).await
    else {
        return;
    };
    let mut peers = inner.peers.lock().unwrap();
    match peers.get_mut(&id) {
        Some(p) if p.matches_dial(&key) && p.keeper.is_none() => {
            p.keeper = Some(Keeper {
                conn,
                relay,
                since: Instant::now(),
                held: false,
            })
        }
        _ => conn.close(0u32.into(), b"bye"),
    }
}

pub(super) fn guest_roster(st: &Store) -> Option<Vec<Guest>> {
    st.data.devices.iter().map(|d| {
        let id = d.id.parse::<EndpointId>().ok()?;
        let kind = if d.remembered { GuestKind::Trusted } else { GuestKind::Temp };
        Some(Guest::new(id, d.name.clone(), kind).with_form(d.form))
    }).collect()
}

/// Pushes the device list to all own self-hosted relays, returns `true` when
/// every relay accepted it. Kicked guests returned by a relay are forgotten.
async fn sync_own_relay_guests(inner: &Arc<Inner>) -> bool {
    let (relay_groups, revision, guests, mut sent) = {
        let st = inner.store.lock().unwrap();
        let groups = st.own_relay_groups();
        if groups.is_empty() { return true; }
        let Some(guests) = guest_roster(&st) else {
            tracing::warn!("cannot sync guests: invalid device ID in local roster");
            return false;
        };
        let peers = inner.peers.lock().unwrap();
        let sent: BTreeMap<_, _> = guests.iter().filter_map(|g| {
            peers.get(&g.id).map(|p| (g.id, p.dial_key()))
        }).collect();
        (groups, st.relay_revision, guests, sent)
    };
    let ca = rc_relay::tls::ca();
    let mut all_ok = true;
    let mut dropped_any = Vec::new();
    for g in relay_groups {
        let result = rc_relay::client::set_guests(&g, &inner.secret, &ca, &guests).await;
        {
            let mut st = inner.store.lock().unwrap();
            if revision != st.relay_revision { return false; }
            if let Some(row) = st.data.own_relays.iter_mut().find(|r| r.urls.first().is_some_and(|s| s == g[0].as_str())) {
                row.guest_ok = Some(result.is_ok());
            }
        }
        match result {
            Ok(dropped) => dropped_any.extend(dropped),
            Err(e) => {
                tracing::info!("sync guests to {} failed: {e:#}", g[0]);
                all_ok = false;
            }
        }
    }
    if !dropped_any.is_empty() {
        for id in dropped_any {
            let name = shown_name(inner, &id);
            {
                let mut st = inner.store.lock().unwrap();
                let mut peers = inner.peers.lock().unwrap();
                let Some(key) = sent.remove(&id) else { continue };
                if peers.get(&id).is_none_or(|p| !p.matches_dial(&key)) { continue; }
                forget_peer_local(&mut st, &mut peers, &id, &inner.guests_wake);
            }
            let notice = if is_english() {
                format!("The relay removed “{name}”.")
            } else {
                format!("中转服务器已移除了「{name}」")
            };
            inner.cb.on_notice(0, &notice);
        }
        emit_devices(inner);
    }
    all_ok
}

/// Keeps own self-hosted relays' guest rosters in sync: runs on startup,
/// whenever the device list or network changes, and retries every `GUESTS_RETRY`
/// while any relay failed (matching Windows `guests_loop`).
pub(super) async fn guests_loop(inner: Arc<Inner>) {
    loop {
        let removed = std::mem::take(&mut inner.store.lock().unwrap().removed_groups);
        for group in removed {
            let reclaimed = inner.store.lock().unwrap().data.own_relays.iter().any(|row|
                row.parsed().iter().any(|u| group.iter().any(|old| net_util::same_relay(old, u))));
            if !reclaimed && let Err(e) = rc_relay::client::set_guests(&group, &inner.secret, &rc_relay::tls::ca(), &[]).await {
                tracing::warn!("clear deleted relay guests: {e:#}");
                inner.store.lock().unwrap().removed_groups.push(group);
            }
        }
        if inner.is_background() {
            inner.guests_wake.notified().await;
            continue;
        }
        let ok = sync_own_relay_guests(&inner).await
            && inner.store.lock().unwrap().removed_groups.is_empty();
        emit_devices(&inner);
        if ok {
            inner.guests_wake.notified().await;
        } else {
            tokio::select! {
                _ = inner.guests_wake.notified() => {}
                _ = tokio::time::sleep(GUESTS_RETRY) => {}
            }
        }
    }
}

/// Time /ping, but only trust an address after its actual relay upgrade succeeded.
pub(super) async fn probe_relay_group(urls: &[RelayUrl], known: Option<&RelayUrl>) -> Option<(RelayUrl, u32)> {
    let wait = RELAY_PROBE_TIMEOUT;
    let ca = rc_relay::tls::ca();
    let probe = async {
        if let Some(known) = known {
            let (url, rtt) = rc_relay::client::ping_rtt_url(urls, &ca, wait).await.ok()?;
            if &url == known { return Some((url, rtt)); }
        }
        let (url, result) = rc_relay::client::race(urls, |url| async move {
            let one = std::slice::from_ref(&url);
            let rtt = rc_relay::client::ping_rtt(one, &rc_relay::tls::ca(), wait).await?;
            rc_node::doctor::probe_ws_upgrade(one, rc_relay::tls::ca()).await
                .map_err(|e| anyhow!("relay upgrade: {e:?}"))?;
            Ok(Ok(rtt))
        }).await.ok()?;
        Some((url, result.ok()?))
    };
    tokio::time::timeout(wait, probe).await.ok()?.map(|(u, t)| (u, t.as_millis().clamp(1, u32::MAX as u128) as u32))
}

fn connected_home_relays(ep: &Endpoint) -> impl Iterator<Item = RelayUrl> {
    ep.home_relay_status().get().into_iter().filter(|s| s.is_connected()).map(|s| s.url().clone())
}

fn connected_to_own(ep: &Endpoint, urls: &[RelayUrl]) -> bool {
    ep.connected_relays().into_iter().any(|h| urls.iter().any(|u| net_util::same_relay(u, &h)))
}

/// Temporarily adds public relays when no own home relay is connected for
/// `FALLBACK_AFTER`, and removes them once one reconnects. While the endpoint
/// is at none of its own relays, each one is asked at all its addresses, and
/// one answering at another address than the one in use (an IPv6 address on
/// IPv4-only Wi-Fi) moves there, as on Windows.
pub(super) async fn fallback_loop(inner: Arc<Inner>) {
    let mut bg_rx = inner.bg_tx.subscribe();
    let mut down_since: Option<Instant> = None;
    let mut pending = BTreeMap::new();
    let mut verified = BTreeMap::<String, RelayUrl>::new();
    let mut last_epoch = None;
    let mut immediate = true;
    loop {
        if wait_foreground(&mut bg_rx).await.is_none() { break; }
        if inner.store.lock().unwrap().own_relay_groups().is_empty() {
            down_since = None;
            pending.clear();
            inner.fallback.store(false, Ordering::SeqCst);
            tokio::select! {
                _ = inner.fallback_wake.notified() => {}
                _ = bg_rx.changed() => {}
            }
            immediate = true;
            continue;
        }
        let forced = if std::mem::take(&mut immediate) { true } else {
            tokio::select! {
                r = sleep_while_foreground(FALLBACK_EVERY, &mut bg_rx) => match r {
                    None => break,
                    Some(false) => { down_since = None; pending.clear(); immediate = true; continue; }
                    Some(true) => false,
                },
                _ = inner.fallback_wake.notified() => true,
            }
        };
        let (groups, revision, public, watch) = {
            let st = inner.store.lock().unwrap();
            (st.own_relay_groups(), st.relay_revision, st.data.public_relays, st.probe_watch)
        };
        let network_gen = inner.network_gen.load(Ordering::SeqCst);
        let epoch = (revision, network_gen);
        if last_epoch != Some(epoch) {
            down_since = None;
            pending.clear();
            verified.clear();
            last_epoch = Some(epoch);
        }
        if groups.is_empty() { continue; }
        let Some(ep) = inner.endpoint.lock().unwrap().clone() else {
            pending.clear();
            continue;
        };
        let fallback = inner.fallback.load(Ordering::SeqCst);
        let on_own = || connected_to_own(&ep, &own_map_urls(&inner));
        if !fallback && (inner.session.lock().unwrap().is_some() || (!forced && !watch))
            && on_own()
        {
            down_since = None;
            pending.clear();
            continue;
        }
        let active = inner.relay_active.lock().unwrap().clone();
        let mut probes = tokio::task::JoinSet::new();
        let background_gen = inner.background_gen.load(Ordering::SeqCst);
        inner.store.lock().unwrap().probe_running = true;
        emit_devices(&inner);
        for g in groups.iter().cloned() {
            let cur = rc_node::peer_book::active_url(&g, &active).unwrap();
            let key = g[0].to_string();
            let known = verified.get(&key).cloned();
            probes.spawn(async move {
                let result = probe_relay_group(&g, known.as_ref()).await;
                let alternative = match &result {
                    Some((url, _)) if *url != cur => {
                        let dead = probe_relay_group(std::slice::from_ref(&cur), None).await.is_none();
                        Some((cur, url.clone(), dead))
                    }
                    _ => None,
                };
                (key, result, alternative)
            });
        }
        let mut seen = BTreeMap::new();
        let mut moved = Vec::new();
        while let Some(res) = probes.join_next().await {
            let Ok((key, result, alternative)) = res else { continue; };
            let rtt = result.map(|(url, ms)| { verified.insert(key.clone(), url); ms });
            if rtt.is_none() { verified.remove(&key); }
            if let Some((cur, at)) = relay_switch(&mut pending, &key, alternative) {
                moved.push((key.clone(), cur, at));
            }
            seen.insert(key, rtt);
        }
        let _rebuild = inner.rebuild_lock.lock().await;
        let current = {
            let mut st = inner.store.lock().unwrap();
            st.probe_running = false;
            let current = st.relay_revision == revision && inner.current_network(network_gen)
                && background_gen == inner.background_gen.load(Ordering::SeqCst) && !ep.is_closed();
            if current {
                for row in &mut st.data.own_relays {
                    if let Some(rtt) = row.urls.first().and_then(|u| seen.get(u)) { row.rtt = Some(*rtt); }
                }
            }
            current
        };
        emit_devices(&inner);
        if !current {
            verified.clear();
            pending.clear();
            down_since = None;
            continue;
        }
        let mut changed = !moved.is_empty();
        for (key, cur, at) in moved {
            tracing::info!("relay {key}: switching endpoint address {cur} -> {at}");
            inner.relay_active.lock().unwrap().insert(key, at.clone());
            ep.remove_relay(&cur).await;
            ep.insert_relay(at.clone(), Arc::new(iroh::RelayConfig::from(at).keep_connected())).await;
        }
        if on_own() {
            down_since = None;
            if fallback {
                tracing::info!("an own home relay reconnected: removing temporary public relays");
                for u in net_util::public_relays() {
                    ep.remove_relay(&u).await;
                }
                inner.fallback.store(false, Ordering::SeqCst);
                changed = true;
            }
        } else if public && !fallback {
            let since = *down_since.get_or_insert_with(Instant::now);
            if since.elapsed() >= FALLBACK_AFTER {
                tracing::info!(
                    "no own relay connected for {} s: temporarily adding public relays",
                    since.elapsed().as_secs()
                );
                for u in net_util::public_relays() {
                    ep.insert_relay(u.clone(), Arc::new(iroh::RelayConfig::from(u))).await;
                }
                inner.fallback.store(true, Ordering::SeqCst);
                changed = true;
            }
        }
        if changed {
            redial_all(&inner);
        }
    }
}

#[cfg(test)]
#[tokio::test]
async fn answering_probe_without_a_home_connection_keeps_fallback() {
    use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};

    let dir = std::env::temp_dir().join(format!("rc-liveness-{}", SecretKey::generate().public()));
    let inner = super::keep_tests::offline_inner(&dir);
    let ep = Endpoint::builder(iroh::endpoint::presets::Minimal)
        .relay_mode(iroh::RelayMode::Disabled).bind().await.unwrap();
    *inner.endpoint.lock().unwrap() = Some(ep.clone());
    inner.fallback.store(true, Ordering::SeqCst);

    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let url = format!("http://{}/", listener.local_addr().unwrap()).parse().unwrap();
    inner.store.lock().unwrap().add_own_relay(&[url]);
    let server = tokio::spawn(async move {
        for path in ["/ping", "/ping", "/relay"] {
            let mut io = BufReader::new(listener.accept().await.unwrap().0);
            let mut head = String::new();
            while !head.ends_with("\r\n\r\n") { assert_ne!(io.read_line(&mut head).await.unwrap(), 0); }
            assert!(head.starts_with(&format!("GET {path} ")));
            let reply = if path == "/relay" {
                "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: s3pPLMBiTxaQ9kYGzzhZRbK+xOo=\r\n\r\n"
            } else { "HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Length: 0\r\n\r\n" };
            io.get_mut().write_all(reply.as_bytes()).await.unwrap();
        }
    });
    let task = tokio::spawn(fallback_loop(inner.clone()));
    tokio::time::timeout(FALLBACK_EVERY, async {
        server.await.unwrap();
        while inner.store.lock().unwrap().data.own_relays[0].rtt.flatten().is_none() {
            tokio::time::sleep(Duration::from_millis(10)).await;
        }
        let _applied = inner.rebuild_lock.lock().await;
        assert!(inner.fallback.load(Ordering::SeqCst), "probe RTT is not a home connection");
    }).await.unwrap();
    task.abort();
    ep.close().await;
    std::fs::remove_dir_all(dir).unwrap();
}

pub(super) async fn lan_discovery_loop(inner: Arc<Inner>) {
    let mut bg_rx = inner.bg_tx.subscribe();
    let mut desktop = inner.desktop.subscribe();
    let mut immediate = true;
    loop {
        let Some(resumed) = wait_foreground(&mut bg_rx).await else { break };
        let interval = scan_interval(*desktop.borrow_and_update());
        // Foreground and manual refresh already issue one independent scan.
        if interval.is_some() && immediate && !resumed {
            scan_once(&inner).await;
            immediate = false;
            continue;
        }
        immediate = tokio::select! {
            biased;
            _ = bg_rx.wait_for(|&bg| bg) => false,
            r = desktop.wait_for(|s| scan_interval(*s) != interval) => {
                if r.is_err() { break; }
                true
            }
            _ = async {
                match interval {
                    Some(delay) => tokio::time::sleep(delay).await,
                    None => std::future::pending().await,
                }
            } => true,
        };
    }
}

async fn scan_once(inner: &Arc<Inner>) {
    let generation = inner.network_gen.load(Ordering::SeqCst);
    if inner.is_background() {
        return;
    }
    let live_ifaces = net_util::local_lan_v4_ifaces();
    let iface_key: Vec<(Ipv4Addr, u8)> = live_ifaces.iter().map(|&(ip, p, _)| (ip, p)).collect();
    let ifaces_changed = {
        let mut last = inner.last_lan_ifaces.lock().unwrap();
        if !inner.current_network(generation) {
            return;
        }
        let changed = last.as_ref().is_some_and(|prev| prev != &iface_key);
        *last = Some(iface_key);
        changed
    };
    // Tethering / hotspot toggles do not trigger ConnectivityManager's default network callback;
    // when local LAN interfaces appear or vanish while no desktop session runs, refresh iroh too.
    if ifaces_changed && inner.session.lock().unwrap().is_none() {
        let ep = inner.endpoint.lock().unwrap().clone();
        if let Some(ep) = ep {
            ep.network_change().await;
        }
    }

    let ifaces: Vec<(Ipv4Addr, Ipv4Addr)> = live_ifaces
        .iter()
        .map(|&(ip, _, bcast)| (ip, bcast))
        .collect();
    let broadcasts = inner.broadcasts.lock().unwrap().clone();
    let found = match discovery::scan_ifaces(LAN_SCAN_WAIT, &inner.me, &ifaces, &broadcasts).await {
        Ok(v) => v,
        Err(err) => {
            tracing::warn!("lan scan_ifaces failed: {err:#}");
            return;
        }
    };
    let now = Instant::now();
    let mut new_ids = Vec::new();
    let mut try_direct = Vec::new();
    let mut changed = false;
    {
        let mut st = inner.store.lock().unwrap();
        let mut peers = inner.peers.lock().unwrap();
        if !inner.current_network(generation) {
            return;
        }
        let desktop = *inner.desktop.borrow();
        for f in found {
            if matches!(f.form, rc_proto::proto::FORM_PHONE | rc_proto::proto::FORM_TABLET) {
                continue;
            }
            let forgotten = st.is_forgotten(&f.id);
            let p = peers.entry(f.id).or_insert_with(|| {
                if !forgotten {
                    changed = true;
                }
                PeerState { met_lan: !forgotten, ..PeerState::new() }
            });
            if p.name.is_empty() && !f.name.is_empty() {
                p.name = f.name.clone();
                if !forgotten {
                    changed = true;
                }
            }
            if f.form != FORM_UNKNOWN && p.form != f.form {
                p.form = f.form;
                if !forgotten {
                    changed = true;
                }
                let id_str = f.id.to_string();
                if st.data.devices.iter().any(|d| d.id == id_str) {
                    st.refresh_metadata(&f.id, None, None, &[], f.form, None);
                }
            }
            let was_seen = p.lan.is_some();
            let addr_changed = p.lan.is_none_or(|(a, _)| a != f.addr);
            p.lan = Some((f.addr, now));
            let probe = !other_desktop(desktop, f.id);
            let no_direct = probe && p
                .conn
                .as_ref()
                .filter(|c| c.close_reason().is_none())
                .is_some_and(|c| !net_util::has_direct_route(&inner.et_ports, c));
            if probe && p.conn.as_ref().is_some_and(|c| c.close_reason().is_none())
                && (!was_seen || addr_changed || no_direct)
            {
                try_direct.push((f.id, f.addr));
            }
            let lan_upgrade = no_direct
                && (!was_seen
                    || addr_changed
                    || p.last_lan_upgrade
                        .is_none_or(|t| t.elapsed() >= RELAY_UPGRADE_COOLDOWN));
            if lan_upgrade {
                p.last_lan_upgrade = Some(now);
            }
            if addr_changed || lan_upgrade || (probe && matches!(p.status, PeerStatus::Offline)) || forgotten {
                if addr_changed && !forgotten {
                    changed = true;
                }
                // It answered on the LAN: worth a dial now, whatever the backoff. For a
                // pending-delete (`forgotten`) peer, waking lets `peer_loop` deliver
                // `EVENT_FORGET` and clear the tombstone (matching Windows `discovery_loop`).
                p.fails = 0;
                p.wake.notify_one();
            }
            if !p.running {
                p.running = true;
                new_ids.push((f.id, p.wake.clone()));
            }
        }
        // Expire stale LAN-only peers that are no longer online.
        // An explicit scan while periodic scans are paused still expires peers that missed it.
        let ttl = lan_ttl(desktop).unwrap_or(LAN_FORGET);
        for p in peers.values_mut() {
            if p.lan.is_some_and(|(_, t)| t.elapsed() >= ttl) {
                p.lan = None;
                changed = true;
            }
        }
        // A computer only met on the LAN goes with it (as on Windows), unless
        // it is connected or asking.
        peers.retain(|_, p| {
            let gone = p.is_lan_only_temp()
                && p.lan.is_none()
                && p.et_seen.is_none()
                && matches!(p.ask, Ask::None)
                && p.conn.as_ref().is_none_or(|c| c.close_reason().is_some());
            if gone {
                p.wake.notify_one();
                changed = true;
            }
            !gone
        });
        if !try_direct.is_empty()
            && let Some(ep) = inner.endpoint.lock().unwrap().as_ref()
        {
            for (id, addr) in try_direct {
                ep.try_direct_addr(id, addr);
            }
        }
    }
    for (id, wake) in new_ids {
        tokio::spawn(peer_loop(inner.clone(), id, wake));
    }
    if changed {
        emit_devices(inner);
    }
}

pub(super) fn spawn_endpoint_loops(rt: &Runtime, inner: Arc<Inner>, ep: Endpoint) {
    let _guard = rt.enter();
    spawn_endpoint_loops_current(inner, ep);
}

fn spawn_endpoint_loops_current(inner: Arc<Inner>, ep: Endpoint) {
    let accept_inner = inner.clone();
    let accept_ep = ep.clone();
    tokio::spawn(async move {
        accept_loop(accept_inner, accept_ep).await;
    });
    tokio::spawn(async move {
        let r = discovery::respond_until_closed(ep, move |_asker| {
            if inner.is_background() {
                return None;
            }
            let name = inner.device_name.lock().unwrap().clone();
            let form = inner.self_form.load(Ordering::Relaxed);
            Some((name, form))
        })
        .await;
        if let Err(e) = r {
            tracing::info!("LAN discovery responder off: UDP port {}: {e}", discovery::PORT);
        }
    });
}

async fn accept_loop(inner: Arc<Inner>, ep: Endpoint) {
    while let Some(incoming) = ep.accept().await {
        let inner = inner.clone();
        tokio::spawn(async move {
            let Ok(conn) = incoming.await else {
                return;
            };
            if conn.alpn() == MEET_ALPN {
                serve_meet(inner, conn).await;
            } else if conn.alpn() == rc_proto::files::FILES_ALPN {
                files::serve_incoming(inner, conn).await;
            } else {
                conn.close(0u32.into(), b"unsupported");
            }
        });
    }
}

async fn next_hi(
    conn: &Connection,
) -> Result<Option<((String, String, Option<[u8; 8]>, u8, u8, u8), iroh::endpoint::SendStream)>> {
    let (send, mut recv) = match conn.accept_bi().await {
        Ok(s) => s,
        Err(_) => return Ok(None),
    };
    let msg = tokio::time::timeout(INCOMING_HI_TIMEOUT, read_msg(&mut recv)).await??;
    match msg {
        Msg::MeetHi {
            name,
            home,
            token,
            event,
            platform,
            form,
            ..
        } => Ok(Some(((name, home, token, event, platform, form), send))),
        _ => Err(anyhow!("unexpected meet message")),
    }
}

async fn serve_meet(inner: Arc<Inner>, conn: Connection) {
    let from = conn.remote_id();
    if from == inner.me {
        conn.close(0u32.into(), b"self");
        return;
    }
    loop {
        match next_hi(&conn).await {
            Ok(Some(((name, home, token, event, platform, form), mut send))) => {
                let forget = event == EVENT_FORGET && token.is_none();
                let wait_lan = !forget && token.is_none() && net_util::lan_addr(&conn).is_none() && {
                    let st = inner.store.lock().unwrap();
                    let peers = inner.peers.lock().unwrap();
                    !st.is_remembered(&from)
                        && !st.is_forgotten(&from)
                        && !peers.get(&from).is_some_and(|p| !p.is_lan_only_temp())
                };
                if wait_lan {
                    let _ = net_util::wait_lan_addr(&conn, INCOMING_LAN_ADDR_WAIT).await;
                }
                let reply = on_hi(&inner, from, &conn, name, home, event, platform, form, forget);
                let refused_forgotten =
                    matches!(reply, Msg::MeetRefuse { reason } if reason == REFUSE_FORGOTTEN);
                if send.write_all(&reply.encode()).await.is_err() {
                    break;
                }
                let _ = send.finish();
                if refused_forgotten {
                    let mut st = inner.store.lock().unwrap();
                    if !st.is_forgotten(&from) { break; }
                    st.clear_forgotten(&from);
                    let mut peers = inner.peers.lock().unwrap();
                    if let Some(p) = peers.get_mut(&from) {
                        reset_peer_for_lan(p);
                        if p.lan_addr_with_ttl(inner.lan_ttl()).is_none() {
                            p.conn = None;
                            p.conn_since = None;
                            peers.remove(&from);
                        }
                    }
                }
                emit_devices(&inner);
                if forget || refused_forgotten {
                    break;
                }
            }
            _ => break,
        }
    }
    let mut changed = false;
    {
        let mut peers = inner.peers.lock().unwrap();
        if let Some(p) = peers.get_mut(&from)
            && p.conn
                .as_ref()
                .is_some_and(|c| c.stable_id() == conn.stable_id())
        {
            p.conn = None;
            p.status = PeerStatus::Offline;
            p.wake.notify_one();
            changed = true;
        }
    }
    if changed {
        emit_devices(&inner);
    }
}

fn home_str_for(inner: &Inner, ep: Option<&Endpoint>) -> String {
    let st = inner.store.lock().unwrap();
    let own = st.own_relay_urls();
    if !own.is_empty() {
        net_util::url_list(&own)
    } else if st.data.public_relays && let Some(ep) = ep {
        connected_home_relays(ep)
            .find(|u| net_util::public_index(u).is_some())
            .map(|u| u.to_string())
            .unwrap_or_default()
    } else {
        String::new()
    }
}

fn shown_name(inner: &Inner, id: &EndpointId) -> String {
    let id_str = id.to_string();
    if let Some(alias) = inner.store.lock().unwrap().alias_for(&id_str) {
        return alias.to_string();
    }
    if let Some(p) = inner.peers.lock().unwrap().get(id)
        && !p.name.is_empty()
    {
        return p.name.clone();
    }
    id_str.chars().take(8).collect()
}

fn wish_for(st: &Store, id: &EndpointId, p: &PeerState) -> u8 {
    p.ask.wish(st.is_forgotten(id), st.is_remembered(id) || p.remembered, p.tell_remember, p.say_no)
}

fn befriend(st: &mut Store, p: &mut PeerState, id: EndpointId, tell: bool, guests: &Notify) {
    p.remembered = true;
    p.tell_remember = tell;
    p.ask = Ask::None;
    p.say_no = false;
    st.update_device(&id, Some(&p.name), p.reached_at, &p.home_relays, Some(true), p.form, Some(p.platform), false);
    st.set_tell_remember(&id, tell);
    p.wake.notify_one();
    guests.notify_one();
}

/// Clears stale cached direct addresses for `id` (both in memory and persisted
/// store) after an active QUIC handshake abort from a poisoned IP, while
/// keeping any fresh live LAN discovery address intact.
pub(super) fn purge_cached_addrs(inner: &Inner, id: &EndpointId, key: &(Arc<Notify>, u64)) -> bool {
    let mut st = inner.store.lock().unwrap();
    let mut peers = inner.peers.lock().unwrap();
    let Some(p) = peers.get_mut(id).filter(|p| p.matches_dial(key)) else { return false };
    let changed = st.clear_addrs(id) || !p.saved_addrs.is_empty() || !p.code_addrs.is_empty() || p.reached_at.is_some();
    p.saved_addrs.clear();
    p.code_addrs.clear();
    p.reached_at = None;
    changed
}

pub(super) fn reset_peer_for_lan(p: &mut PeerState) {
    p.pairing_gen = p.pairing_gen.wrapping_add(1);
    p.remembered = false;
    p.tell_remember = false;
    p.ask = Ask::None;
    p.say_no = false;
    p.code_addrs.clear();
    p.saved_addrs.clear();
    p.home_relays.clear();
    p.invite_relays.clear();
    p.token = None;
    p.reached_at = None;
    p.keeper = None;
    p.met_lan = true;
    p.redial().notify_one();
}

fn forget_peer_local(st: &mut Store, peers: &mut BTreeMap<EndpointId, PeerState>, id: &EndpointId, guests: &Notify) {
    st.remove_device(id);
    if let Some(p) = peers.get_mut(id) {
        reset_peer_for_lan(p);
        if p.lan_addr().is_none() {
            if let Some(c) = p.conn.take() {
                c.close(0u32.into(), b"forgotten");
            }
            peers.remove(id);
        }
    }
    guests.notify_one();
}

// Commit the handshake under the same store → peers locks as its dial check.
// UI callbacks run only after both locks are released.
fn heard(
    st: &mut Store,
    peers: &mut BTreeMap<EndpointId, PeerState>,
    from: EndpointId,
    event: u8,
    guests: &Notify,
) -> Option<String> {
    let p = peers.get_mut(&from)?;
    let listed = st.is_remembered(&from) || p.remembered;
    let ask = p.ask;
    let name = || if p.name.is_empty() { from.to_string().chars().take(8).collect() } else { p.name.clone() };
    match ask.heard(event, listed, p.say_no) {
        Remember::Tell => {
            if !p.tell_remember {
                p.tell_remember = true;
                st.set_tell_remember(&from, true);
                p.wake.notify_one();
            }
        }
        Remember::Accept => {
            let name = name();
            befriend(st, p, from, event == EVENT_ASK, guests);
            return Some(if event == EVENT_ASK {
                remembered_text_for(&name, is_english())
            } else if is_english() {
                format!("“{name}” accepted. Both devices now remember each other.")
            } else {
                format!("「{name}」同意了，已互相记住")
            });
        }
        Remember::Prompt => {
            p.ask = Ask::In;
            return Some(if is_english() {
                format!("“{}” wants to remember this device.", name())
            } else {
                format!("「{}」想记住这台手机", name())
            });
        }
        Remember::Declined => {
            p.ask = Ask::None;
            if listed {
                st.remove_device(&from);
                p.remembered = false;
                p.tell_remember = false;
                guests.notify_one();
            }
            if ask == Ask::Out || listed {
                return Some(if is_english() {
                    format!("“{}” declined the request.", name())
                } else {
                    format!("「{}」没有同意", name())
                });
            }
        }
        Remember::Forget => {
            let name = name();
            forget_peer_local(st, peers, &from, guests);
            return Some(forgotten_text_for(&name, is_english()));
        }
        Remember::Ignore => {}
    }
    None
}

pub(super) fn on_hi(
    inner: &Arc<Inner>,
    from: EndpointId,
    conn: &Connection,
    name: String,
    home: String,
    event: u8,
    platform: u8,
    form: u8,
    forget: bool,
) -> Msg {
    let ep = inner.endpoint.lock().unwrap().clone();
    let home_reply = home_str_for(inner, ep.as_ref());
    let shown = shown_name(inner, &from);
    let my_form = inner.self_form.load(Ordering::Relaxed);

    if forget {
        let notify = {
            let mut st = inner.store.lock().unwrap();
            let mut peers = inner.peers.lock().unwrap();
            let had = st.is_remembered(&from);
            forget_peer_local(&mut st, &mut peers, &from, &inner.guests_wake);
            had
        };
        if notify {
            inner.cb.on_notice(0, &forgotten_text_for(&shown, is_english()));
        }
        return Msg::MeetWelcome {
            name: inner.device_name.lock().unwrap().clone(),
            home: home_reply,
            event: EVENT_NONE,
            platform: PLATFORM_ANDROID,
            form: my_form,
            version: env!("CARGO_PKG_VERSION").into(),
            direct_wan_candidates: Vec::new(),
        };
    }

    if rc_proto::proto::is_mobile(platform, form) {
        return Msg::MeetRefuse {
            reason: REFUSE_UNKNOWN,
        };
    }

    let mut st = inner.store.lock().unwrap();
    if st.is_forgotten(&from) {
        return Msg::MeetRefuse {
            reason: REFUSE_FORGOTTEN,
        };
    }

    let lan_direct = net_util::lan_addr(conn);
    let ttl = inner.lan_ttl();
    let mut peers = inner.peers.lock().unwrap();
    let known_or_lan = st.is_remembered(&from)
        || peers
            .get(&from)
            .is_some_and(|p| p.lan_addr_with_ttl(ttl).is_some() || !p.is_lan_only_temp())
        || lan_direct.is_some();
    if !known_or_lan {
        return Msg::MeetRefuse {
            reason: REFUSE_UNKNOWN,
        };
    }

    let parsed_home = net_util::parse_relay_urls(&home);
    let direct = net_util::direct_addr(conn);
    let sample = net_util::room_path_sample(&inner.et_ports, conn);
    let peer_form = normalize_form(platform, form);
    let mut spawn_id = None;
    let mut wake_existing = None;
    {
        let p = peers.entry(from).or_insert_with(|| PeerState {
            met_lan: lan_direct.is_some(),
            ..PeerState::new()
        });
        if let Some(a) = lan_direct {
            p.lan = Some((a, Instant::now()));
        }
        if !name.is_empty() {
            p.name = name.clone();
        }
        p.platform = platform;
        if peer_form != FORM_UNKNOWN {
            p.form = peer_form;
        }
        rc_relay::tls::learn_all(&st.peer_relays(&parsed_home));
        if !parsed_home.is_empty() {
            p.home_relays = parsed_home.clone();
        }
        if let Some(a) = direct {
            p.record_direct(a);
        }
        p.fails = 0;
        if p.conn.as_ref().is_none_or(|c| c.close_reason().is_some()) {
            p.conn = Some(conn.clone());
            p.conn_since = Some(Instant::now());
            p.rtt_filter.reset();
            let (kind, rtt) = p.rtt_filter.sample(sample);
            p.status = PeerStatus::Online {
                rtt_ms: rtt.round() as i32,
                path: kind,
            };
            if p.running {
                wake_existing = Some(p.wake.clone());
            }
        }
        if !p.running {
            p.running = true;
            spawn_id = Some(p.wake.clone());
        }
    }
    let id_str = from.to_string();
    if st.data.devices.iter().any(|d| d.id == id_str) {
        st.refresh_metadata(&from, Some(&name), direct, &parsed_home, peer_form, Some(platform));
    }
    let notice = heard(&mut st, &mut peers, from, event, &inner.guests_wake);
    let mine = if let Some(p) = peers.get_mut(&from) {
        let mine = wish_for(&st, &from, p);
        if mine == EVENT_NO { p.say_no = false; }
        mine
    } else {
        EVENT_NONE
    };
    drop(peers);
    drop(st);
    if let Some(w) = wake_existing {
        w.notify_one();
    }
    if let Some(wake) = spawn_id {
        tokio::spawn(peer_loop(inner.clone(), from, wake));
    }
    if let Some(msg) = notice {
        inner.cb.on_notice(0, &msg);
    }

    Msg::MeetWelcome {
        name: inner.device_name.lock().unwrap().clone(),
        home: home_reply,
        event: mine,
        platform: PLATFORM_ANDROID,
        form: my_form,
        version: env!("CARGO_PKG_VERSION").into(),
        direct_wan_candidates: Vec::new(),
    }
}

pub(super) fn ensure_peer_loop(rt: &Runtime, inner: Arc<Inner>, id: EndpointId) {
    let wake = {
        let mut peers = inner.peers.lock().unwrap();
        let Some(p) = peers.get_mut(&id).filter(|p| !p.running) else { return };
        p.running = true;
        p.wake.clone()
    };
    rt.spawn(peer_loop(inner, id, wake));
}

// Only periodic work slows down. Pairing, forgetting, socket closure and
// explicit requests still use the peer's existing wake/connection branches.
pub(super) async fn peer_tick(desktop: &mut watch::Receiver<Option<Desktop>>, id: EndpointId, usual: Duration) -> bool {
    loop {
        let slow = other_desktop(*desktop.borrow_and_update(), id);
        tokio::select! {
            _ = tokio::time::sleep(if slow { usual.max(OTHER_PEER_INTERVAL) } else { usual }) => return slow,
            _ = desktop.wait_for(|s| other_desktop(*s, id) != slow) => {
                if slow { return false; }
            }
        }
    }
}

pub(super) async fn peer_loop(inner: Arc<Inner>, id: EndpointId, wake: Arc<Notify>) {
    let mut settled_path: Option<(usize, PathKind)> = None;
    // The connection this loop dialed. A computer answers hellos only on
    // connections it accepted, so one it dialed in (`on_hi`) shows the card
    // but is never used for a hello.
    let mut own: Option<usize> = None;
    let mut desktop = inner.desktop.subscribe();
    let mut bg_rx = inner.bg_tx.subscribe();

    loop {
        if wait_foreground(&mut bg_rx).await.is_none() {
            return;
        }
        let (ep, existing_conn, mut token, mut key, mut event) = {
            let st = inner.store.lock().unwrap();
            let peers = inner.peers.lock().unwrap();
            // Gone, or deleted and added again (that entry has its own loop).
            let Some(p) = peers.get(&id).filter(|p| Arc::ptr_eq(&p.wake, &wake)) else { return };
            (
                inner.endpoint.lock().unwrap().clone(),
                p.conn
                    .as_ref()
                    .filter(|c| c.close_reason().is_none() && own == Some(c.stable_id()))
                    .cloned(),
                p.token,
                p.dial_key(),
                wish_for(&st, &id, p),
            )
        };

        let Some(ep) = ep else {
            peer_tick(&mut desktop, id, MISSING_ENDPOINT_RETRY).await;
            continue;
        };
        let conn = match existing_conn {
            Some(c) => c,
            None => {
                let active = inner.relay_active.lock().unwrap().clone();
                let (addrs, relays, lan_fallback) = {
                    let st = inner.store.lock().unwrap();
                    let peers = inner.peers.lock().unwrap();
                    let Some(p) = peers.get(&id).filter(|p| Arc::ptr_eq(&p.wake, &wake)) else { return };
                    let ttl = inner.lan_ttl();
                    let relays = p.dial_relays(&st.own_relay_map_urls(&active), &st);
                    let lan_fallback: Vec<SocketAddr> = if relays.is_empty() {
                        p.lan_addr_with_ttl(ttl).into_iter().collect()
                    } else {
                        Vec::new()
                    };
                    token = p.token;
                    key = p.dial_key();
                    event = wish_for(&st, &id, p);
                    let mut addrs = p.candidate_addrs_with_ttl(ttl);
                    if let Some(port) = room_port(*inner.desktop.borrow(), &inner.et_ports.lock().unwrap(), id) {
                        let addr: SocketAddr = (Ipv4Addr::LOCALHOST, port).into();
                        if !addrs.contains(&addr) {
                            addrs.push(addr);
                        }
                    }
                    (addrs, relays, lan_fallback)
                };
                if addrs.is_empty() && relays.is_empty() {
                    // Keep a pending deletion until an authenticated reply, even off-LAN.
                    if event != EVENT_FORGET {
                        let changed = {
                            let mut peers = inner.peers.lock().unwrap();
                            if let Some(p) = peers.get_mut(&id).filter(|p| Arc::ptr_eq(&p.wake, &wake))
                                && p.status == PeerStatus::Checking
                                && p.conn.as_ref().is_none_or(|c| c.close_reason().is_some())
                            {
                                p.status = PeerStatus::Offline;
                                true
                            } else {
                                false
                            }
                        };
                        if changed {
                            emit_devices(&inner);
                        }
                    }
                    tokio::select! {
                        _ = wake.notified() => {}
                        _ = peer_tick(&mut desktop, id, NO_CANDIDATES_RETRY) => {}
                    }
                    continue;
                }
                // The peer's relays may be pinned self-signed ones (`?rc-cert=`).
                rc_relay::tls::learn_all(&relays);
                tracing::info!("dialing {} ({} addresses, {} relays)", id.fmt_short(), addrs.len(), relays.len());
                let outcome = tokio::select! {
                    biased;
                    _ = bg_rx.wait_for(|&bg| bg) => continue,
                    outcome = rc_net::net::connect_with_fallback(
                        &ep, id, &addrs, &relays, &lan_fallback, MEET_ALPN, MEET_TIMEOUT, || None,
                    ) => outcome,
                };
                if outcome.poisoned_addrs && purge_cached_addrs(&inner, &id, &key) {
                    tracing::info!(
                        "{}: purged stale cached direct addresses after handshake abort",
                        id.fmt_short()
                    );
                }
                match outcome.result {
                    rc_net::net::DialResult::Connected(c) => {
                        if !inner.peers.lock().unwrap().get(&id).is_some_and(|p| p.matches_dial(&key)) {
                            c.close(0u32.into(), b"superseded");
                            continue;
                        }
                        own = Some(c.stable_id());
                        c
                    }
                    other => {
                        match other {
                            rc_net::net::DialResult::Failed(e) => tracing::info!("{} not reached: {e:#}", id.fmt_short()),
                            _ => tracing::info!("{} not reached within {} s", id.fmt_short(), MEET_TIMEOUT.as_secs()),
                        }
                        let wait = {
                            let mut peers = inner.peers.lock().unwrap();
                            let Some(p) = peers.get_mut(&id).filter(|p| p.matches_dial(&key)) else { continue };
                            // An incoming connection established meanwhile still shows the card.
                            if p.conn.as_ref().is_none_or(|c| c.close_reason().is_some()) {
                                p.status = PeerStatus::Offline;
                                p.rtt_filter.reset();
                                p.conn = None;
                            }
                            p.fails = p.fails.saturating_add(1);
                            rc_node::peer_book::redial_wait(p.fails)
                        };
                        emit_devices(&inner);
                        // LAN discovery, an incoming hello, a tap, the app coming
                        // to the foreground or a network change wake it early.
                        tokio::select! {
                            _ = wake.notified() => {}
                            _ = peer_tick(&mut desktop, id, wait) => {}
                        }
                        continue;
                    }
                }
            }
        };

        if inner.is_background() {
            continue;
        }
        let home_str = home_str_for(&inner, Some(&ep));

        let hi = Msg::MeetHi {
            name: inner.device_name.lock().unwrap().clone(),
            home: home_str,
            token,
            event,
            platform: PLATFORM_ANDROID,
            form: inner.self_form.load(Ordering::Relaxed),
            version: env!("CARGO_PKG_VERSION").into(),
            direct_wan_candidates: Vec::new(),
        };

        match meet_ask(&conn, &hi).await {
            Ok(Msg::MeetWelcome {
                name,
                home,
                event: reply_ev,
                platform,
                form,
                ..
            }) => {
                if event == EVENT_FORGET || rc_proto::proto::is_mobile(platform, form) {
                    {
                        let mut st = inner.store.lock().unwrap();
                        let mut peers = inner.peers.lock().unwrap();
                        let Some(p) = peers.get_mut(&id).filter(|p| p.matches_dial(&key)) else { continue };
                        if event == EVENT_FORGET && !st.is_forgotten(&id) { continue; }
                        p.conn = None;
                        p.conn_since = None;
                        if event == EVENT_FORGET {
                            p.status = PeerStatus::Checking;
                            forget_peer_local(&mut st, &mut peers, &id, &inner.guests_wake);
                        } else if st.is_remembered(&id) {
                            p.status = PeerStatus::Offline;
                        } else {
                            peers.remove(&id);
                        }
                    }
                    conn.close(0u32.into(), if event == EVENT_FORGET { b"forgotten" } else { b"mobile" });
                    emit_devices(&inner);
                    continue;
                }

                let sample = net_util::room_path_sample(&inner.et_ports, &conn);
                let direct = net_util::direct_addr(&conn);
                let parsed_home = net_util::parse_relay_urls(&home);
                let peer_form = normalize_form(platform, form);
                let (is_remembered, has_lan, path_kind, rtt_ms, notice) = {
                    let mut st = inner.store.lock().unwrap();
                    let mut peers = inner.peers.lock().unwrap();
                    let Some(p) = peers.get_mut(&id).filter(|p| p.matches_dial(&key)) else { continue };
                    if !name.is_empty() {
                        p.name = name.clone();
                    }
                    p.platform = platform;
                    if peer_form != FORM_UNKNOWN {
                        p.form = peer_form;
                    }
                    rc_relay::tls::learn_all(&st.peer_relays(&parsed_home));
                    if !parsed_home.is_empty() {
                        p.home_relays = parsed_home.clone();
                    }
                    if let Some(a) = direct {
                        p.record_direct(a);
                    }
                    p.token = None;
                    p.invite_relays.clear();
                    if event == EVENT_REMEMBER {
                        p.tell_remember = false;
                    }
                    if event == EVENT_NO {
                        p.say_no = false;
                    }
                    if p.conn.as_ref().is_none_or(|c| c.stable_id() != conn.stable_id()) {
                        p.rtt_filter.reset();
                        p.conn_since = Some(Instant::now());
                    }
                    p.fails = 0;
                    p.conn = Some(conn.clone());
                    let has_direct = net_util::has_direct_route(&inner.et_ports, &conn);
                    let (path_kind, shown_rtt) = p.rtt_filter.sample(sample);
                    let stuck = path_kind == PathKind::Public
                        && !has_direct
                        && p.conn_since.is_some_and(|t| t.elapsed() >= UNREACHABLE_AFTER);
                    p.status = if stuck {
                        PeerStatus::Unreachable
                    } else {
                        PeerStatus::Online { rtt_ms: shown_rtt.round() as i32, path: path_kind }
                    };
                    let flags = (p.remembered, p.lan_addr_with_ttl(inner.lan_ttl()).is_some());
                    if event == EVENT_REMEMBER {
                        st.set_tell_remember(&id, false);
                    }
                    let notice = heard(&mut st, &mut peers, id, reply_ev, &inner.guests_wake);
                    let in_store = st.data.devices.iter().any(|d| d.id == id.to_string());
                    if in_store {
                        st.refresh_metadata(&id, Some(&name), direct, &parsed_home, peer_form, Some(platform));
                    }
                    (flags.0, flags.1, path_kind, sample.map_or(0.0, |(_, _, ms)| ms), notice)
                };
                if let Some(msg) = notice {
                    inner.cb.on_notice(0, &msg);
                }
                emit_devices(&inner);
                if reply_ev == EVENT_FORGET { continue; }

                let mut last_settle = Instant::now();
                // Once per connection and path: a path that really is slow
                // stays slow, and settling it again at every hello only adds
                // a burst of datagrams every ~12 s.
                let path = (conn.stable_id(), path_kind);
                if rtt_ms > INITIAL_RTT_SETTLE_MS && settled_path != Some(path) {
                    settled_path = Some(path);
                    tokio::spawn(rc_net::net::settle_rtt(conn.clone()));
                }

                // Warmup ticks: poll every 500 ms for the first 4 s (8 rounds), then every 2 s.
                // Total idle period stays ~12 s for normal peers (~6 s for untrusted LAN peers).
                let warmup_rounds = PEER_WARMUP_ROUNDS;
                let steady_rounds = if !is_remembered && has_lan { 1u32 } else { 4u32 };
                let total_rounds = warmup_rounds + steady_rounds;
                let mut rounds = 0u32;
                loop {
                    let interval = if rounds < warmup_rounds {
                        PEER_WARMUP_TICK
                    } else {
                        PEER_STEADY_TICK
                    };
                    tokio::select! {
                        biased;
                        _ = bg_rx.wait_for(|&bg| bg) => break,
                        reason = conn.closed() => {
                            tracing::info!("meet connection to {} closed: {reason}", id.fmt_short());
                            {
                                let mut peers = inner.peers.lock().unwrap();
                                if let Some(p) = peers.get_mut(&id).filter(|p| p.matches_dial(&key))
                                    && p.conn.as_ref().is_some_and(|c| c.stable_id() == conn.stable_id())
                                {
                                    p.conn = None;
                                    p.rtt_filter.reset();
                                    p.status = PeerStatus::Offline;
                                }
                            }
                            emit_devices(&inner);
                            break;
                        }
                        _ = wake.notified() => {
                            let st = inner.store.lock().unwrap();
                            let peers = inner.peers.lock().unwrap();
                            if peers.get(&id).is_none_or(|p| {
                                !p.matches_dial(&key) || p.token.is_some() || p.conn.is_none() || wish_for(&st, &id, p) != EVENT_NONE
                            }) {
                                break;
                            }
                        }
                        slowed = peer_tick(&mut desktop, id, interval) => {
                            let sample = net_util::room_path_sample(&inner.et_ports, &conn);
                            let has_direct = net_util::has_direct_route(&inner.et_ports, &conn);
                            let direct_now = net_util::direct_addr(&conn);
                            if sample.is_some_and(|(_, _, rtt)| rtt > RTT_SETTLE_MS) && last_settle.elapsed() >= RTT_SETTLE_COOLDOWN {
                                last_settle = Instant::now();
                                tokio::spawn(rc_net::net::settle_rtt(conn.clone()));
                            }
                            let own_now = own_map_urls(&inner);
                            let mut changed = false;
                            let mut upgrade_relay = false;
                            {
                                let mut st = inner.store.lock().unwrap();
                                let mut peers = inner.peers.lock().unwrap();
                                let Some(p) = peers.get_mut(&id).filter(|p| p.matches_dial(&key)) else { break };
                                if p.conn.as_ref().is_none_or(|c| c.stable_id() != conn.stable_id()) { break; }
                                let (kind, rtt) = p.rtt_filter.sample(sample);
                                if let Some(a) = direct_now
                                    && p.reached_at != Some(a)
                                {
                                    p.record_direct(a);
                                    if p.remembered {
                                        st.refresh_metadata(&id, None, Some(a), &[], FORM_UNKNOWN, None);
                                    }
                                }
                                let elapsed = p.conn_since.map(|t| t.elapsed()).unwrap_or(Duration::ZERO);
                                let stuck = kind == PathKind::Public
                                    && !has_direct
                                    && elapsed >= UNREACHABLE_AFTER;
                                let peer_has_self_hosted =
                                    net_util::has_self_hosted_relay(&[], &st.peer_relays(&p.candidate_relays()));
                                let own_has_self_hosted =
                                    net_util::has_self_hosted_relay(&own_now, &[]);
                                let cooldown_ok = p
                                    .last_relay_upgrade
                                    .is_none_or(|t| t.elapsed() >= RELAY_UPGRADE_COOLDOWN);
                                if should_upgrade_public_relay(
                                    kind,
                                    has_direct,
                                    elapsed,
                                    peer_has_self_hosted,
                                    own_has_self_hosted,
                                    cooldown_ok,
                                ) {
                                    p.last_relay_upgrade = Some(Instant::now());
                                    p.conn = None;
                                    p.conn_since = None;
                                    p.fails = 0;
                                    upgrade_relay = true;
                                } else {
                                    let shown_rtt = rtt.round() as i32;
                                    let next = if stuck {
                                        PeerStatus::Unreachable
                                    } else {
                                        PeerStatus::Online { rtt_ms: shown_rtt, path: kind }
                                    };
                                    if p.status != next {
                                        p.status = next;
                                        changed = true;
                                    }
                                }
                            }
                            if upgrade_relay {
                                tracing::info!(
                                    "{} stuck on public relay while self-hosted relay exists: redialing",
                                    id.fmt_short()
                                );
                                conn.close(0u32.into(), b"upgrade_relay");
                                break;
                            }
                            if changed {
                                emit_devices(&inner);
                            }
                            rounds += 1;
                            if slowed || rounds >= total_rounds {
                                break;
                            }
                        }
                    }
                }
            }
            Ok(Msg::MeetRefuse { reason }) => {
                tracing::info!(
                    "{} refused the hello: {}",
                    id.fmt_short(),
                    rc_node::peer_book::refusal_text(reason)
                );
                conn.close(0u32.into(), b"refused");
                let mut notice = None;
                let wait = {
                    let mut st = inner.store.lock().unwrap();
                    let mut peers = inner.peers.lock().unwrap();
                    let Some(p) = peers.get_mut(&id).filter(|p| p.matches_dial(&key)) else { continue };
                    if event == EVENT_FORGET && !st.is_forgotten(&id) { continue; }
                    p.conn = None;
                    p.conn_since = None;
                    if event == EVENT_FORGET || reason == REFUSE_FORGOTTEN {
                        if event != EVENT_FORGET && st.is_remembered(&id) {
                            let name = st.alias_for(&id.to_string()).unwrap_or(&p.name);
                            notice = Some(forgotten_text_for(name, is_english()));
                        }
                        p.status = PeerStatus::Checking;
                        forget_peer_local(&mut st, &mut peers, &id, &inner.guests_wake);
                        peers.contains_key(&id).then_some(FORGOTTEN_PEER_RETRY)
                    } else {
                        p.token = None;
                        p.ask = Ask::None;
                        p.status = PeerStatus::Refused(reason);
                        p.fails = p.fails.saturating_add(1);
                        Some(rc_node::peer_book::redial_wait(p.fails).max(REFUSED_PEER_MIN_RETRY))
                    }
                };
                if let Some(msg) = notice {
                    inner.cb.on_notice(0, &msg);
                }
                emit_devices(&inner);
                let Some(wait) = wait else {
                    return;
                };
                tokio::select! {
                    _ = wake.notified() => {}
                    _ = peer_tick(&mut desktop, id, wait) => {}
                }
            }
            other => {
                match &other {
                    Err(e) => tracing::info!("hello to {} failed: {e:#}", id.fmt_short()),
                    Ok(_) => tracing::info!("hello to {}: unexpected answer", id.fmt_short()),
                }
                let wait = {
                    let mut peers = inner.peers.lock().unwrap();
                    let Some(p) = peers.get_mut(&id).filter(|p| p.matches_dial(&key)) else { continue };
                    if p.conn.as_ref().is_none_or(|c| c.stable_id() == conn.stable_id() || c.close_reason().is_some()) {
                        p.conn = None;
                        p.status = PeerStatus::Offline;
                    }
                    p.fails = p.fails.saturating_add(1);
                    rc_node::peer_book::redial_wait(p.fails)
                };
                emit_devices(&inner);
                tokio::select! {
                    _ = wake.notified() => {}
                    _ = peer_tick(&mut desktop, id, wait) => {}
                }
            }
        }
    }
}

async fn meet_ask(conn: &Connection, hi: &Msg) -> Result<Msg> {
    let (mut send, mut recv) = conn.open_bi().await?;
    send.write_all(&hi.encode()).await?;
    let _ = send.finish();
    let msg = tokio::time::timeout(MEET_TIMEOUT, read_msg(&mut recv)).await??;
    Ok(msg)
}

pub(super) fn emit_devices(inner: &Arc<Inner>) {
    let mut state = inner.devices_dispatch.lock().unwrap();
    if state.sending {
        state.pending = true;
        return;
    }
    state.sending = true;
    loop {
        drop(state);
        let json = devices_json(inner);
        state = inner.devices_dispatch.lock().unwrap();
        if state.last.as_deref() != Some(&json) {
            let json = Arc::new(json);
            state.last = Some(json.clone());
            drop(state);
            inner.cb.on_devices_updated(&json);
            state = inner.devices_dispatch.lock().unwrap();
        }
        if !std::mem::take(&mut state.pending) {
            state.sending = false;
            return;
        }
    }
}

pub(super) fn devices_json(inner: &Inner) -> String {
    let (public_relays, relay_probe_running, own_relay_count, own_relays, relay_list) = {
        let st = inner.store.lock().unwrap();
        let groups = &st.data.own_relays;
        let stand_in = groups.iter().filter(|g| g.active() && g.guest_ok != Some(false))
            .filter_map(|g| Some((g.rtt.flatten()?, g.urls.first()?))).min_by_key(|(ms, _)| *ms);
        let rows = groups.iter().filter_map(|g| {
            let u = g.urls.first()?;
            let primary = g.active() && st.is_primary_group(&g.urls);
            let state = match (g.active(), g.guest_ok, g.rtt) {
                (false, _, _) => "off",
                (_, Some(false), _) => "fail",
                (_, _, None) => "wait",
                (_, _, Some(Some(_))) => if primary { "home" } else { "on" },
                (_, _, Some(None)) => if primary { "pdown" } else { "down" },
            };
            Some(OwnRelayJson { url: u.clone(), host: u.parse().map(|u| relay_host(&u)).unwrap_or_else(|_| u.clone()),
                enabled: g.enabled, pending_remove: g.pending_remove.is_some(), primary, state,
                rtt_ms: g.rtt.flatten(),
                via: if state == "pdown" {
                    stand_in.map(|(_, u)| u.parse().map(|u| relay_host(&u)).unwrap_or_else(|_| u.clone()))
                } else { None } })
        }).collect();
        (st.data.public_relays, st.probe_running, groups.iter().filter(|g| g.active()).count(), st.own_relay_urls(), rows)
    };
    let mut list = Vec::new();
    {
        let st = inner.store.lock().unwrap();
        let peers = inner.peers.lock().unwrap();
        for (id, p) in peers.iter() {
            if st.is_forgotten(id) {
                continue;
            }
            let (status, rtt_ms, path, error) = match &p.status {
                PeerStatus::Checking => ("checking".into(), 0, "none".into(), String::new()),
                PeerStatus::Online { rtt_ms, path } => {
                    ("online".into(), *rtt_ms, path.as_str().into(), String::new())
                }
                PeerStatus::Unreachable => ("unreachable".into(), 0, "none".into(), String::new()),
                PeerStatus::Offline => ("offline".into(), 0, "none".into(), String::new()),
                PeerStatus::Refused(reason) => (
                    "refused".into(), 0, "none".into(), rc_node::peer_book::refusal_text(*reason).into(),
                ),
            };
            let id_str = id.to_string();
            let short_id = id_str.chars().take(8).collect::<String>();
            let display_name = if let Some(alias) = st.alias_for(&id_str) {
                alias.to_string()
            } else if p.name.is_empty() {
                format!("{} {short_id}", tr("电脑", "Computer"))
            } else {
                p.name.clone()
            };
            let has_self_hosted_relay =
                net_util::has_self_hosted_relay(&own_relays, &st.peer_relays(&p.candidate_relays()));
            let vm = crate::state::device_vm::DeviceVm { id: &id_str, name: &display_name, platform: p.platform, form: p.form, remembered: p.remembered };
            let unlock_settings = vm.shows_windows_unlock_settings();
            list.push(DeviceItemJson {
                unlock_settings,
                id: id_str,
                short_id,
                name: display_name,
                form: form_word(p.form).to_string(),
                status,
                rtt_ms,
                path,
                on_lan: p.lan_addr_with_ttl(inner.lan_ttl()).is_some(),
                remembered: p.remembered,
                has_self_hosted_relay,
                ask: p.ask.as_str().into(),
                error,
            });
        }
    }
    // Incoming asks first, then online, then checking, then unreachable/offline.
    list.sort_by(|a, b| {
        let ask_rank = |x: &str| if x == "in" { 0 } else { 1 };
        let rank = |s: &str, p: &str| match (s, p) {
            ("online", "public") => 1,
            ("online", _) => 0,
            ("checking", _) => 1,
            ("unreachable", _) => 2,
            _ => 3,
        };
        ask_rank(&a.ask)
            .cmp(&ask_rank(&b.ask))
            .then_with(|| rank(&a.status, &a.path).cmp(&rank(&b.status, &b.path)))
            .then_with(|| b.on_lan.cmp(&a.on_lan))
            .then_with(|| a.name.cmp(&b.name))
    });
    let payload = DevicesPayloadJson {
        device_id: inner.me.to_string(),
        public_relays,
        relay_probe_running,
        own_relay_count,
        own_relays: relay_list,
        devices: list,
    };
    serde_json::to_string(&payload).expect("device snapshot contains only JSON primitives")
}
