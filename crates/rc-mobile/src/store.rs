//! Persistent device key, saved computers, and claimed self-hosted relays on Android.

use std::{
    collections::BTreeMap,
    fs::{self, File},
    io::{ErrorKind, Write},
    net::SocketAddr,
    path::{Path, PathBuf},
    sync::{Arc, Mutex, atomic::{AtomicU64, Ordering}},
};

use anyhow::{Context, Result};
use iroh::{EndpointId, RelayUrl, SecretKey};
use serde::{Deserialize, Serialize};

mod mobile_prefs;
pub use mobile_prefs::*;
pub use rc_viewer::audio::AudioPref;

fn default_true() -> bool {
    true
}
fn default_vdisp_w() -> u16 {
    1920
}
fn default_vdisp_h() -> u16 {
    1080
}
fn default_vdisp_hz() -> u16 {
    60
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct VdisplayPref {
    #[serde(default)]
    pub last_display_id: String,
    #[serde(default)]
    pub has_auto: bool,
    #[serde(default = "default_true")]
    pub auto_mode: bool,
    #[serde(default = "default_vdisp_w")]
    pub custom_w: u16,
    #[serde(default = "default_vdisp_h")]
    pub custom_h: u16,
    #[serde(default = "default_vdisp_hz")]
    pub custom_hz: u16,
    #[serde(default)]
    pub auto_privacy: bool,
    #[serde(default = "default_true")]
    pub privacy_overlay: bool,
    #[serde(default)]
    pub lock_on_disconnect: bool,
    #[serde(default)]
    pub remember_monitor_dpi: bool,
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub monitor_dpi: BTreeMap<String, u16>,
}

impl Default for VdisplayPref {
    fn default() -> Self {
        Self {
            last_display_id: String::new(),
            has_auto: false,
            auto_mode: true,
            custom_w: 1920,
            custom_h: 1080,
            custom_hz: 60,
            auto_privacy: false,
            privacy_overlay: true,
            lock_on_disconnect: false,
            remember_monitor_dpi: false,
            monitor_dpi: BTreeMap::new(),
        }
    }
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct SavedDevice {
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub addrs: Vec<String>,
    #[serde(default)]
    pub home_relays: Vec<String>,
    #[serde(default)]
    pub remembered: bool,
    #[serde(default)]
    pub tell_remember: bool,
    /// `rc_proto::proto::FORM_*` (0 = unknown, 1 = desktop, 2 = laptop, 3 = phone, 4 = tablet).
    #[serde(default)]
    pub form: u8,
    /// Last platform reported by a meet handshake. Older records are generic PC (0).
    #[serde(default)]
    pub platform: u8,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct OwnRelayEntry {
    pub urls: Vec<String>,
    pub enabled: bool,
    #[serde(skip)]
    pub pending_remove: Option<std::time::Instant>,
    #[serde(skip)]
    pub rtt: Option<Option<u32>>,
    #[serde(skip)]
    pub guest_ok: Option<bool>,
}

impl OwnRelayEntry {
    fn new(urls: Vec<String>) -> Self {
        Self { urls, enabled: true, pending_remove: None, rtt: None, guest_ok: None }
    }

    pub fn active(&self) -> bool {
        self.enabled && self.pending_remove.is_none()
    }

    pub fn parsed(&self) -> Vec<RelayUrl> {
        self.urls.iter().filter_map(|u| u.parse().ok()).collect()
    }
}

fn read_own_relays<'de, D: serde::Deserializer<'de>>(d: D) -> Result<Vec<OwnRelayEntry>, D::Error> {
    #[derive(Deserialize)]
    #[serde(untagged)]
    enum Row { Legacy(Vec<String>), Current(OwnRelayEntry) }
    Ok(Vec::<Row>::deserialize(d)?.into_iter().map(|row| match row {
        Row::Legacy(urls) => OwnRelayEntry::new(urls),
        Row::Current(entry) => entry,
    }).collect())
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct StoreData {
    #[serde(default)]
    pub devices: Vec<SavedDevice>,
    /// Each entry is one self-hosted relay (1..=4 URLs: IPv4 / IPv6 / domain).
    #[serde(default, deserialize_with = "read_own_relays")]
    pub own_relays: Vec<OwnRelayEntry>,
    #[serde(default = "default_true")]
    pub public_relays: bool,
    /// The primary relay (its first URL, one of `own_relays`), or none: then
    /// every connection takes the best relay.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub primary_relay: Option<String>,
    #[serde(default)]
    pub forgotten: Vec<String>,
    /// Local user-chosen display aliases keyed by peer `EndpointId` string.
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub aliases: BTreeMap<String, String>,
    #[serde(default)]
    pub vdisplay_prefs: BTreeMap<String, VdisplayPref>,
    #[serde(default)]
    pub audio_prefs: BTreeMap<String, AudioPref>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub mobile_prefs: Option<MobilePrefs>,
}

impl Default for StoreData {
    fn default() -> Self {
        Self { devices: vec![], own_relays: vec![], public_relays: true, primary_relay: None,
            forgotten: vec![], aliases: BTreeMap::new(), vdisplay_prefs: BTreeMap::new(),
            audio_prefs: BTreeMap::new(), mobile_prefs: None }
    }
}

pub struct Store {
    pub relay_revision: u64,
    pub probe_running: bool,
    pub probe_watch: bool,
    pub removed_groups: Vec<Vec<RelayUrl>>,
    dir: PathBuf,
    pub data: StoreData,
    // Revisions are assigned under the engine's store lock. The disk lock also
    // fences synchronous trust changes against already dispatched snapshots.
    disk: Arc<StoreDisk>,
}

#[derive(Default)]
struct StoreDisk {
    latest: AtomicU64,
    writing: Mutex<()>,
}

const DEVICE_KEY: &str = "device.key";

// Callers serialize writes to a given name, including recovery of a stale temporary file.
fn write_file_atomic(dir: &Path, name: &str, bytes: &[u8]) -> Result<()> {
    let tmp = dir.join(format!("{name}.tmp"));
    let mut options = File::options();
    options.write(true).create_new(true);
    #[cfg(unix)]
    if name == DEVICE_KEY {
        use std::os::unix::fs::OpenOptionsExt;
        options.mode(0o600);
    }
    let mut file = match options.open(&tmp) {
        Err(err) if err.kind() == ErrorKind::AlreadyExists => {
            fs::remove_file(&tmp)?;
            options.open(&tmp)?
        }
        result => result?,
    };
    let written = file.write_all(bytes).and_then(|_| file.sync_all());
    drop(file);
    if let Err(err) = written.and_then(|_| fs::rename(&tmp, dir.join(name))) {
        fs::remove_file(&tmp)
            .with_context(|| format!("remove {} after write failure: {err}", tmp.display()))?;
        return Err(err.into());
    }
    #[cfg(unix)]
    File::open(dir)?.sync_all()?;
    Ok(())
}

impl Store {
    #[cfg(test)]
    pub fn load(dir: &Path) -> Result<(SecretKey, Self)> {
        Self::load_with_notice(dir, |message| panic!("{message}"))
    }

    pub fn load_with_notice(dir: &Path, notice: impl FnOnce(&str)) -> Result<(SecretKey, Self)> {
        fs::create_dir_all(dir)
            .with_context(|| format!("create files dir {}", dir.display()))?;
        // Engine startup runs before the store mutex exists.
        static KEY_INIT: std::sync::Mutex<()> = std::sync::Mutex::new(());
        let guard = KEY_INIT.lock().unwrap();
        let key_path = dir.join(DEVICE_KEY);
        let key = match File::open(&key_path) {
            Ok(mut file) => {
                use std::io::Read;
                let meta = file.metadata().with_context(|| format!("stat {}", key_path.display()))?;
                anyhow::ensure!(meta.len() == 32, "device.key must be 32 bytes");
                let mut arr = [0; 32];
                file.read_exact(&mut arr).with_context(|| format!("read {}", key_path.display()))?;
                #[cfg(unix)]
                {
                    use std::os::unix::fs::PermissionsExt;
                    if meta.permissions().mode() & 0o777 != 0o600
                        && let Err(err) = file.set_permissions(fs::Permissions::from_mode(0o600))
                    {
                        tracing::warn!("Could not restrict {}: {err}", key_path.display());
                    }
                }
                SecretKey::from_bytes(&arr)
            }
            Err(err) if err.kind() == ErrorKind::NotFound => {
                let k = SecretKey::generate();
                write_file_atomic(dir, DEVICE_KEY, &k.to_bytes())
                    .with_context(|| format!("write {}", key_path.display()))?;
                k
            }
            Err(err) => {
                return Err(err).with_context(|| format!("read {}", key_path.display()));
            }
        };
        drop(guard);

        let store_path = dir.join("store.json");
        let data = match fs::read(&store_path) {
            Ok(bytes) => match serde_json::from_slice(&bytes) {
                Ok(data) => data,
                Err(err) => {
                    let mut backup = dir.join("store.json.bad");
                    let mut suffix = 1;
                    while backup.try_exists()? {
                        backup = dir.join(format!("store.json.bad.{suffix}"));
                        suffix += 1;
                    }
                    fs::rename(&store_path, &backup)
                        .with_context(|| format!("preserve unreadable store as {}", backup.display()))?;
                    notice(&format!("Could not read saved devices and relays ({err}). The original file is at {}.", backup.display()));
                    StoreData::default()
                }
            },
            Err(err) if err.kind() == ErrorKind::NotFound => StoreData::default(),
            Err(err) => return Err(err).with_context(|| format!("read {}", store_path.display())),
        };

        Ok((
            key,
            Self {
                dir: dir.to_path_buf(),
                relay_revision: 0, probe_running: false, probe_watch: false, removed_groups: Vec::new(),
                disk: Arc::default(),
                data,
            },
        ))
    }

    /// Written to a temporary file and renamed over `store.json`, so the app
    /// being killed mid-write never leaves an empty or cut-off store behind.
    pub fn save(&self) {
        if let Err(err) = self.write_atomic() {
            tracing::error!("Could not save {}: {err:#}", self.dir.join("store.json").display());
        }
    }

    fn write_atomic(&self) -> Result<()> {
        self.disk.latest.fetch_add(1, Ordering::Relaxed);
        let _guard = self.disk.writing.lock().unwrap();
        write_file_atomic(&self.dir, "store.json", &serde_json::to_vec_pretty(&self.data)?)
    }

    fn metadata_snapshot(&self) -> impl FnOnce() + Send + 'static {
        let revision = self.disk.latest.fetch_add(1, Ordering::Relaxed) + 1;
        let (data, dir, disk) = (self.data.clone(), self.dir.clone(), self.disk.clone());
        move || {
            let _guard = disk.writing.lock().unwrap();
            if disk.latest.load(Ordering::Relaxed) == revision {
                let result = serde_json::to_vec_pretty(&data).map_err(anyhow::Error::from)
                    .and_then(|bytes| write_file_atomic(&dir, "store.json", &bytes));
                if let Err(err) = result {
                    tracing::error!("Could not save {}: {err:#}", dir.join("store.json").display());
                }
            }
        }
    }

    pub fn own_relay_urls(&self) -> Vec<RelayUrl> {
        self.own_relay_groups().into_iter().flatten().collect()
    }

    pub fn disabled_relay_urls(&self) -> Vec<RelayUrl> {
        self.data.own_relays.iter().filter(|g| !g.active()).flat_map(OwnRelayEntry::parsed).collect()
    }

    pub fn peer_relays(&self, urls: &[RelayUrl]) -> Vec<RelayUrl> {
        let mut allowed = crate::net_util::filter_disabled_relays(urls, &self.disabled_relay_urls());
        if !self.data.public_relays {
            allowed.retain(|u| crate::net_util::public_index(u).is_none());
        }
        allowed
    }

    /// One URL per self-hosted relay group, matching Windows `own_map`, so
    /// iroh never opens duplicate connections with the same device key to a
    /// multi-URL relay: the address `active` holds for it (see
    /// [`rc_node::peer_book::active_url`]), else its first URL.
    pub fn own_relay_map_urls(&self, active: &BTreeMap<String, RelayUrl>) -> Vec<RelayUrl> {
        self.own_relay_groups()
            .iter()
            .filter_map(|g| rc_node::peer_book::active_url(g, active))
            .collect()
    }

    pub fn own_relay_groups(&self) -> Vec<Vec<RelayUrl>> {
        self.data.own_relays.iter().filter(|g| g.active()).map(OwnRelayEntry::parsed)
            .filter(|g| !g.is_empty()).collect()
    }

    fn group_matches(group: &[String], target: &str) -> bool {
        if group.iter().any(|s| s == target) {
            return true;
        }
        let Ok(t) = target.parse::<RelayUrl>() else {
            return false;
        };
        group.iter().any(|s| {
            s.parse::<RelayUrl>()
                .is_ok_and(|u| crate::net_util::same_relay(&u, &t))
        })
    }

    /// The primary relay's addresses, if one is set and still listed.
    pub fn primary_group(&self) -> Option<Vec<RelayUrl>> {
        let p = self.data.primary_relay.as_ref()?;
        self.data.own_relays.iter().find(|g| g.active() && Self::group_matches(&g.urls, p)).map(OwnRelayEntry::parsed)
    }

    pub fn is_primary_group(&self, group: &[String]) -> bool {
        self.data.primary_relay.as_deref().is_some_and(|p| Self::group_matches(group, p))
    }

    fn index(&self, url: &str) -> Result<usize> {
        self.data.own_relays.iter().position(|g| Self::group_matches(&g.urls, url))
            .context("unknown relay")
    }

    pub fn set_primary(&mut self, url: Option<&str>) -> Result<bool> {
        let next = match url {
            None => None,
            Some(u) => {
                let g = &self.data.own_relays[self.index(u)?];
                anyhow::ensure!(g.active(), "relay is disabled or pending removal");
                g.urls.first().cloned()
            }
        };
        if self.data.primary_relay == next { return Ok(false); }
        self.data.primary_relay = next;
        self.save();
        Ok(true)
    }

    pub fn add_own_relay(&mut self, urls: &[RelayUrl]) {
        if urls.is_empty() { return; }
        let row = OwnRelayEntry::new(urls.iter().map(ToString::to_string).collect());
        if let Some(i) = self.data.own_relays.iter().position(|g| row.urls.iter().any(|s| Self::group_matches(&g.urls, s))) {
            if self.is_primary_group(&self.data.own_relays[i].urls) {
                self.data.primary_relay = row.urls.first().cloned();
            }
            self.data.own_relays[i] = row;
        } else {
            self.data.own_relays.insert(0, row);
        }
        self.relay_revision += 1;
        self.save();
    }

    pub fn set_own_relay_enabled(&mut self, url: &str, enabled: bool) -> Result<bool> {
        let i = self.index(url)?;
        let g = &self.data.own_relays[i];
        anyhow::ensure!(g.pending_remove.is_none(), "relay is pending removal");
        if g.enabled == enabled { return Ok(false); }
        if !enabled && self.is_primary_group(&g.urls) { self.data.primary_relay = None; }
        let g = &mut self.data.own_relays[i];
        g.enabled = enabled;
        g.rtt = None;
        g.guest_ok = None;
        self.relay_revision += 1;
        self.save();
        Ok(true)
    }

    pub fn mark_removal(&mut self, url: &str, deadline: Option<std::time::Instant>) -> Result<bool> {
        let i = self.index(url)?;
        let row = &mut self.data.own_relays[i];
        if row.pending_remove.is_some() == deadline.is_some() { return Ok(false); }
        row.pending_remove = deadline;
        row.rtt = None;
        row.guest_ok = None;
        self.relay_revision += 1;
        Ok(true)
    }

    /// None flushes on background. A timer from an undone removal cannot expire a newer deadline.
    pub fn commit_removals(&mut self, now: Option<std::time::Instant>) -> bool {
        let n = self.data.own_relays.len();
        self.data.own_relays.retain(|g| {
            if g.pending_remove.is_some_and(|d| now.is_none_or(|t| d <= t)) {
                if self.data.primary_relay.as_deref().is_some_and(|p| Self::group_matches(&g.urls, p)) {
                    self.data.primary_relay = None;
                }
                self.removed_groups.push(g.parsed());
                false
            } else { true }
        });
        if self.data.own_relays.len() == n { return false; }
        // Pending rows were already excluded: keep any in-flight bind of that active set.
        self.save();
        true
    }

    pub fn upsert_device(
        &mut self,
        id: &EndpointId,
        name: Option<&str>,
        direct: Option<SocketAddr>,
        home: &[RelayUrl],
        remembered: Option<bool>,
        form: u8,
    ) {
        self.update_device(id, name, direct, home, remembered, form, None, false);
    }

    pub(crate) fn refresh_metadata(&mut self, id: &EndpointId, name: Option<&str>, direct: Option<SocketAddr>, home: &[RelayUrl], form: u8, platform: Option<u8>) {
        self.update_device(id, name, direct, home, None, form, platform, true);
    }

    pub(crate) fn update_device(&mut self, id: &EndpointId, name: Option<&str>, direct: Option<SocketAddr>, home: &[RelayUrl], remembered: Option<bool>, form: u8, platform: Option<u8>, metadata: bool) {
        let id_str = id.to_string();
        // A new entry counts as changed.
        let (entry, before) = match self.data.devices.iter_mut().find(|d| d.id == id_str) {
            Some(d) => {
                let before = Some(d.clone());
                (d, before)
            }
            None => {
                self.data.devices.push(SavedDevice {
                    id: id_str,
                    ..Default::default()
                });
                (self.data.devices.last_mut().unwrap(), None)
            }
        };
        if let Some(n) = name
            && !n.is_empty()
        {
            entry.name = n.to_string();
        }
        if let Some(a) = direct.filter(|a| !a.ip().to_canonical().is_loopback()) {
            let mut parsed: Vec<SocketAddr> = entry.addrs.iter().filter_map(|s| s.parse().ok()).collect();
            if rc_net::net::remember_direct_addr(&mut parsed, a) {
                entry.addrs = parsed.into_iter().map(|x| x.to_string()).collect();
            }
        }
        if !home.is_empty() {
            entry.home_relays = home.iter().map(ToString::to_string).collect();
        }
        if let Some(r) = remembered {
            entry.remembered = r;
            if !r {
                entry.tell_remember = false;
            }
        }
        if form != 0 {
            entry.form = form;
        }
        if let Some(platform) = platform {
            entry.platform = platform;
        }
        let changed = before.as_ref() != Some(&*entry);
        let id_check = id.to_string();
        let forgotten_before = self.data.forgotten.len();
        self.data.forgotten.retain(|x| x != &id_check);
        // An online computer reports the same details again and again: only a real
        // change rewrites (and syncs) the file.
        let cleared_tombstone = self.data.forgotten.len() != forgotten_before;
        if changed && metadata && before.is_some() && !cleared_tombstone {
            tokio::task::spawn_blocking(self.metadata_snapshot());
        } else if changed || cleared_tombstone {
            self.save();
        }
    }

    /// Drops persisted direct addresses for `id` (e.g. after an active QUIC
    /// handshake abort from a stale IP hitting an unrelated QUIC service).
    pub fn clear_addrs(&mut self, id: &EndpointId) -> bool {
        let id_str = id.to_string();
        let Some(entry) = self.data.devices.iter_mut().find(|d| d.id == id_str) else {
            return false;
        };
        if entry.addrs.is_empty() {
            return false;
        }
        entry.addrs.clear();
        self.save();
        true
    }

    pub fn alias_for(&self, id: &str) -> Option<&str> {
        self.data
            .aliases
            .get(id)
            .map(String::as_str)
            .filter(|s| !s.is_empty())
    }

    /// Sets or clears a local display alias for peer `id`. Blank clears the alias
    /// so the peer's own reported hostname shows again. Returns whether anything changed.
    pub fn set_alias(&mut self, id: &str, alias: &str) -> bool {
        let trimmed = crate::qr_pairing::normalize_alias(alias);
        let changed = if trimmed.is_empty() {
            self.data.aliases.remove(id).is_some()
        } else if self.data.aliases.get(id).map(String::as_str) == Some(trimmed.as_str()) {
            false
        } else {
            self.data.aliases.insert(id.to_string(), trimmed);
            true
        };
        if changed {
            self.save();
        }
        changed
    }

    pub fn is_remembered(&self, id: &EndpointId) -> bool {
        let id_str = id.to_string();
        self.data
            .devices
            .iter()
            .any(|d| d.id == id_str && d.remembered)
    }

    pub fn set_tell_remember(&mut self, id: &EndpointId, tell: bool) {
        let id_str = id.to_string();
        if let Some(d) = self.data.devices.iter_mut().find(|d| d.id == id_str)
            && d.tell_remember != tell
        {
            d.tell_remember = tell;
            self.save();
        }
    }

    pub fn is_forgotten(&self, id: &EndpointId) -> bool {
        let id_str = id.to_string();
        self.data.forgotten.iter().any(|x| x == &id_str)
    }

    pub fn mark_forgotten(&mut self, id: &EndpointId) {
        let id_str = id.to_string();
        self.data.devices.retain(|d| d.id != id_str);
        self.data.aliases.remove(&id_str);
        if !self.data.forgotten.iter().any(|x| x == &id_str) {
            self.data.forgotten.push(id_str);
        }
        self.save();
    }

    pub fn clear_forgotten(&mut self, id: &EndpointId) {
        let id_str = id.to_string();
        let before = self.data.forgotten.len();
        self.data.forgotten.retain(|x| x != &id_str);
        if self.data.forgotten.len() != before {
            self.save();
        }
    }

    pub fn remove_device(&mut self, id: &EndpointId) {
        let id_str = id.to_string();
        self.data.devices.retain(|d| d.id != id_str);
        self.data.aliases.remove(&id_str);
        self.data.forgotten.retain(|x| x != &id_str);
        self.save();
    }

    pub fn vdisplay_pref(&self, device_id: &str) -> VdisplayPref {
        self.data
            .vdisplay_prefs
            .get(device_id)
            .cloned()
            .unwrap_or_default()
    }

    pub fn save_vdisplay_pref(
        &mut self,
        device_id: &str,
        f: impl FnOnce(&mut VdisplayPref),
    ) -> VdisplayPref {
        let mut p = self.vdisplay_pref(device_id);
        let before = p.clone();
        f(&mut p);
        if p != before {
            self.data.vdisplay_prefs.insert(device_id.to_string(), p.clone());
            self.save();
        }
        p
    }

    pub fn audio_pref(&self, id: &str) -> AudioPref {
        self.data
            .audio_prefs
            .get(id)
            .cloned()
            .unwrap_or_default()
            .normalized()
    }

    pub fn save_audio_pref(
        &mut self,
        id: &str,
        f: impl FnOnce(&mut AudioPref),
    ) -> AudioPref {
        let mut p = self.audio_pref(id);
        let before = p.clone();
        f(&mut p);
        p = p.normalized();
        if p != before {
            self.data.audio_prefs.insert(id.to_string(), p.clone());
            self.save();
        }
        p
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn active_url_honors_override_in_group_only() {
        let u_v6: RelayUrl = "https://[240e::1]:8443/".parse().unwrap();
        let u_v4: RelayUrl = "https://1.2.3.4:8443/".parse().unwrap();
        let u_stale: RelayUrl = "https://9.9.9.9:8443/".parse().unwrap();
        let g = vec![u_v6.clone(), u_v4.clone()];
        let mut active = BTreeMap::new();
        assert_eq!(rc_node::peer_book::active_url(&g, &active), Some(u_v6.clone()));
        active.insert(u_v6.to_string(), u_v4.clone());
        assert_eq!(rc_node::peer_book::active_url(&g, &active), Some(u_v4));
        active.insert(u_v6.to_string(), u_stale);
        assert_eq!(rc_node::peer_book::active_url(&g, &active), Some(u_v6));
    }

    #[test]
    fn delayed_metadata_never_restores_forgotten_trust() {
        let dir = std::env::temp_dir().join(format!("rc-store-order-{}", SecretKey::generate().public()));
        let (secret, mut store) = Store::load(&dir).unwrap();
        let id = secret.public();
        store.upsert_device(&id, None, None, &[], Some(true), 0);
        let old = store.metadata_snapshot();
        store.remove_device(&id);
        old();
        assert!(!Store::load(&dir).unwrap().1.is_remembered(&id));
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn save_is_atomic_and_leaves_no_tmp_file() {
        let dir = std::env::temp_dir().join(format!("rc_android_atomic_store_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        {
            let (_, mut store) = Store::load(&dir).unwrap();
            let u: RelayUrl = "https://1.2.3.4:8443/".parse().unwrap();
            store.add_own_relay(&[u]);
            store.save();
            assert!(!dir.join("store.json.tmp").exists());
            assert!(dir.join("store.json").exists());
        }
        let (_, reloaded) = Store::load(&dir).unwrap();
        assert_eq!(reloaded.own_relay_urls().len(), 1);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn corrupt_store_is_preserved_and_a_failed_save_leaves_the_last_good_file() {
        let dir = std::env::temp_dir().join(format!("rc-store-{}", SecretKey::generate().public()));
        fs::create_dir(&dir).unwrap();
        let path = dir.join("store.json");
        let tmp = dir.join("store.json.tmp");
        let bad = dir.join("store.json.bad");
        fs::write(&path, [0xff]).unwrap();
        let mut notice = String::new();
        let (_, mut store) = Store::load_with_notice(&dir, |msg| notice = msg.to_owned()).unwrap();
        assert!(notice.contains("store.json.bad"));
        assert_eq!(fs::read(&bad).unwrap(), [0xff]);
        assert!(!path.exists());
        fs::write(&tmp, b"interrupted write").unwrap();
        store.data.forgotten.push("one".into());
        store.write_atomic().unwrap();
        assert!(!tmp.exists());
        fs::create_dir(&tmp).unwrap();
        store.data.forgotten.push("two".into());
        assert!(store.write_atomic().is_err());
        let (_, saved) = Store::load(&dir).unwrap();
        assert_eq!(saved.data.forgotten, ["one"]);
        assert_eq!(fs::read(&bad).unwrap(), [0xff]);
        fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn legacy_store_migrates_in_place_and_reclaim_keeps_order_and_primary() {
        let dir = std::env::temp_dir().join(format!("rc-relay-migrate-{}", SecretKey::generate().public()));
        fs::create_dir(&dir).unwrap();
        let a: RelayUrl = "https://relay-a.example/".parse().unwrap();
        let b: RelayUrl = "https://relay-b.example/".parse().unwrap();
        let u = |r: &RelayUrl| r.to_string();
        let legacy = serde_json::json!({"own_relays":[[u(&a)],[u(&b)]],"primary_relay":u(&b),"forgotten":["keep"]});
        fs::write(dir.join("store.json"), legacy.to_string()).unwrap();
        let (_, mut st) = Store::load(&dir).unwrap();
        assert!(!dir.join("store.json.bad").exists());
        assert!(StoreData::default().public_relays && st.data.public_relays);
        assert_eq!(st.own_relay_groups(), [vec![a.clone()], vec![b.clone()]]);
        let alias: RelayUrl = "https://relay-alt.example/".parse().unwrap();
        st.add_own_relay(&[alias.clone(), b.clone()]);
        assert_eq!(st.data.primary_relay.as_deref(), Some(alias.as_str()));
        assert_eq!(st.data.own_relays[0].urls, [u(&a)]);
        assert!(st.set_primary(Some("https://missing.example/")).is_err());
        assert_eq!(st.primary_group(), Some(vec![alias.clone(), b.clone()]));
        st.set_own_relay_enabled(b.as_str(), false).unwrap();
        st.set_primary(Some(a.as_str())).unwrap();
        assert!(st.set_primary(Some(b.as_str())).is_err());
        assert_eq!(st.primary_group(), Some(vec![a.clone()]));
        assert!(st.peer_relays(&[alias, b.clone()]).is_empty());
        assert!(st.removed_groups.is_empty());
        st.add_own_relay(std::slice::from_ref(&b));
        assert_eq!(st.own_relay_groups(), [vec![a.clone()], vec![b]]);
        st.data.public_relays = false;
        st.save();
        let (_, loaded) = Store::load(&dir).unwrap();
        assert!(!loaded.data.public_relays);
        assert_eq!(loaded.data.forgotten, ["keep"]);
        assert_eq!(loaded.primary_group(), Some(vec![a]));
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn undo_restores_same_position_and_stale_timer_cannot_commit_new_removal() {
        let dir = std::env::temp_dir().join(format!("rc-relay-undo-{}", SecretKey::generate().public()));
        let (_, mut st) = Store::load(&dir).unwrap();
        let a: RelayUrl = "https://relay-a.example/".parse().unwrap();
        let b: RelayUrl = "https://relay-b.example/".parse().unwrap();
        st.add_own_relay(std::slice::from_ref(&a));
        st.add_own_relay(std::slice::from_ref(&b));
        st.set_primary(Some(a.as_str())).unwrap();
        let now = std::time::Instant::now();
        st.mark_removal(a.as_str(), Some(now)).unwrap();
        assert_eq!(st.own_relay_urls(), [b.clone()]);
        assert!(st.primary_group().is_none());
        assert!(st.removed_groups.is_empty());
        st.mark_removal(a.as_str(), None).unwrap();
        assert_eq!(st.own_relay_urls(), [b.clone(), a.clone()]);
        assert_eq!(st.primary_group(), Some(vec![a.clone()]));
        st.mark_removal(a.as_str(), Some(now + std::time::Duration::from_secs(5))).unwrap();
        assert!(!st.commit_removals(Some(now)));
        assert!(st.commit_removals(None));
        assert_eq!(st.removed_groups, [vec![a]]);
        assert_eq!(Store::load(&dir).unwrap().1.own_relay_urls(), [b]);
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn remove_own_relay_deletes_matching_group_and_clears_primary() {
        let dir = std::env::temp_dir().join(format!("rc-store-relay-{}", SecretKey::generate().public()));
        let (_, mut store) = Store::load(&dir).unwrap();
        let a: RelayUrl = "https://relay-a.example.com:7843/".parse().unwrap();
        let a_alt: RelayUrl = "https://198.51.100.10:7843/".parse().unwrap();
        let b: RelayUrl = "https://relay-b.example.com:7843/".parse().unwrap();
        store.add_own_relay(&[a.clone(), a_alt.clone()]);
        store.add_own_relay(std::slice::from_ref(&b));
        assert!(store.set_primary(Some(a.as_str())).unwrap());
        let deadline = std::time::Instant::now();
        assert!(store.mark_removal("https://missing.example.com:7843/", Some(deadline)).is_err());
        assert!(store.mark_removal(a_alt.as_str(), Some(deadline)).unwrap());
        assert!(store.commit_removals(Some(deadline)));
        let (_, reloaded) = Store::load(&dir).unwrap();
        assert_eq!(reloaded.data.own_relays.len(), 1);
        assert_eq!(reloaded.data.own_relays[0].urls, [b.to_string()]);
        assert!(reloaded.primary_group().is_none());
        assert!(store.mark_removal(b.as_str(), Some(deadline)).unwrap());
        assert!(store.commit_removals(None));
        assert!(store.data.own_relays.is_empty());
        fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn upsert_device_saves_only_changes() {
        let dir = std::env::temp_dir().join(format!("rc_android_upsert_store_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let (_, mut store) = Store::load(&dir).unwrap();
        let id = SecretKey::generate().public();
        let a: SocketAddr = "192.168.1.5:7000".parse().unwrap();
        let file = dir.join("store.json");

        store.upsert_device(&id, Some("PC"), Some(a), &[], Some(true), rc_proto::proto::FORM_DESKTOP);
        assert!(file.exists(), "a new entry is saved");

        std::fs::remove_file(&file).unwrap();
        store.upsert_device(&id, Some("PC"), Some(a), &[], None, rc_proto::proto::FORM_DESKTOP);
        assert!(!file.exists(), "the same details again are not saved");

        store.upsert_device(&id, None, Some("192.168.1.6:7000".parse().unwrap()), &[], None, 0);
        assert!(file.exists(), "a new address is saved");
        assert_eq!(store.data.devices[0].form, rc_proto::proto::FORM_DESKTOP);

        std::fs::remove_file(&file).unwrap();
        store.mark_forgotten(&id);
        std::fs::remove_file(&file).unwrap();
        store.data.devices.push(SavedDevice { id: id.to_string(), ..Default::default() });
        store.upsert_device(&id, None, None, &[], None, 0);
        assert!(file.exists(), "leaving the forgotten list is saved");
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn alias_and_form_round_trip() {
        let dir = std::env::temp_dir().join(format!("rc_android_alias_store_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let id = SecretKey::generate().public();
        let id_str = id.to_string();
        {
            let (_, mut store) = Store::load(&dir).unwrap();
            store.upsert_device(&id, Some("DESKTOP-1"), None, &[], Some(true), rc_proto::proto::FORM_LAPTOP);
            assert!(store.set_alias(&id_str, "  客厅笔记本\n "));
            assert!(!store.set_alias(&id_str, "客厅笔记本"));
            assert_eq!(store.alias_for(&id_str), Some("客厅笔记本"));
        }
        let (_, mut reloaded) = Store::load(&dir).unwrap();
        assert_eq!(reloaded.data.devices[0].form, rc_proto::proto::FORM_LAPTOP);
        assert_eq!(reloaded.alias_for(&id_str), Some("客厅笔记本"));
        assert!(reloaded.set_alias(&id_str, "   "));
        assert_eq!(reloaded.alias_for(&id_str), None);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn loopback_forward_never_survives_a_store_reload() {
        let id = SecretKey::generate().public();
        let dir = std::env::temp_dir().join(format!("rc-room-store-{id}"));
        let (_, mut store) = Store::load(&dir).unwrap();
        let real = "192.168.1.55:4222";
        for addr in [real, "127.0.0.1:99", "[::1]:99", "[::ffff:127.0.0.1]:99"] {
            store.upsert_device(&id, Some("PC"), Some(addr.parse().unwrap()), &[], Some(true), 0);
        }
        let (_, restored) = Store::load(&dir).unwrap();
        assert_eq!(restored.data.devices[0].addrs, [real]);
        std::fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn clear_addrs_and_bucket_replacement_work() {
        let dir = std::env::temp_dir().join(format!("rc_android_clear_addrs_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let id = SecretKey::generate().public();
        {
            let (_, mut store) = Store::load(&dir).unwrap();
            store.upsert_device(&id, Some("PC"), Some("203.0.113.5:36968".parse().unwrap()), &[], Some(true), 0);
            store.upsert_device(&id, None, Some("203.0.113.5:52004".parse().unwrap()), &[], None, 0);
            store.upsert_device(&id, None, Some("[2001:db8::1]:63529".parse().unwrap()), &[], None, 0);
            assert_eq!(store.data.devices[0].addrs, vec!["[2001:db8::1]:63529", "203.0.113.5:52004"]);
            assert!(store.clear_addrs(&id));
            assert!(!store.clear_addrs(&id));
            assert!(store.data.devices[0].addrs.is_empty());
        }
        let (_, reloaded) = Store::load(&dir).unwrap();
        assert!(reloaded.data.devices[0].addrs.is_empty());
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn device_key_is_staged_before_publication_and_reused() {
        let dir = std::env::temp_dir().join(format!("rc-key-{}", SecretKey::generate().public()));
        let key_path = dir.join("device.key");
        let tmp = dir.join("device.key.tmp");
        fs::create_dir_all(&tmp).unwrap();
        assert!(Store::load(&dir).is_err());
        assert!(!key_path.exists());

        fs::remove_dir(&tmp).unwrap();
        fs::write(&tmp, b"interrupted").unwrap();
        let (key, _) = Store::load(&dir).unwrap();
        assert!(!tmp.exists());
        assert_eq!(fs::read(&key_path).unwrap(), key.to_bytes());
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            assert_eq!(fs::metadata(&key_path).unwrap().permissions().mode() & 0o777, 0o600);
        }
        assert_eq!(Store::load(&dir).unwrap().0.public(), key.public());
        fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn failed_device_key_rename_cleans_up_tmp() {
        let dir = std::env::temp_dir().join(format!("rc-key-{}", SecretKey::generate().public()));
        fs::create_dir_all(dir.join("device.key")).unwrap();
        assert!(write_file_atomic(&dir, DEVICE_KEY, &[0; 32]).is_err());
        assert!(!dir.join("device.key.tmp").exists());
        assert!(dir.join("device.key").is_dir());
        fs::remove_dir_all(&dir).unwrap();
    }

    #[cfg(unix)]
    #[test]
    fn existing_device_key_permissions_are_tightened_on_load() {
        use std::os::unix::fs::PermissionsExt;
        let dir = std::env::temp_dir().join(format!("rc-key-perm-{}", SecretKey::generate().public()));
        fs::create_dir_all(&dir).unwrap();
        let original = SecretKey::generate();
        let key_path = dir.join("device.key");
        fs::write(&key_path, original.to_bytes()).unwrap();
        fs::set_permissions(&key_path, fs::Permissions::from_mode(0o644)).unwrap();
        assert_eq!(fs::metadata(&key_path).unwrap().permissions().mode() & 0o777, 0o644);

        let (loaded, _) = Store::load(&dir).unwrap();
        assert_eq!(loaded.public(), original.public());
        assert_eq!(fs::metadata(&key_path).unwrap().permissions().mode() & 0o777, 0o600);
        fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn unreadable_device_key_is_not_overwritten() {
        let dir = std::env::temp_dir().join(format!("rc_android_key_io_err_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        let key_path = dir.join("device.key");
        std::fs::create_dir_all(&key_path).unwrap();
        let err = Store::load(&dir).err().expect("directory at device.key must fail load");
        assert!(err.to_string().contains("device.key"), "unexpected error: {err:#}");
        assert!(key_path.is_dir(), "existing path must not be overwritten");
        let _ = std::fs::remove_dir_all(&dir);
    }
}
