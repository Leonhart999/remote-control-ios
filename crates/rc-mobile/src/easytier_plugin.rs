//! A room is opt-in. Only the app-private, verified plugin at the fixed install path is loaded.
use anyhow::{Result, ensure};
use iroh::EndpointId;
use rc_net::easytier_room::{RoomError, RoomSpec, decode_code};
pub use rc_net::easytier_room::is_valid_peer_url;
use rc_net::select::EasyTierTransport;
use std::{collections::BTreeMap, path::Path, sync::{Arc, Mutex}};

/// Secure storage keeps RoomSpec JSON; the QR encoder alone has a capacity limit.
pub fn decode_room(input: &str) -> Result<RoomSpec, RoomError> {
    if input.trim_start().starts_with('{') {
        serde_json::from_str::<RoomSpec>(input).map_err(|_| RoomError::InvalidCode)?.normalized()
    } else {
        decode_code(input)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Forward {
    pub port: u16,
    pub transport: EasyTierTransport,
}
pub type RoomPorts = BTreeMap<EndpointId, Forward>;
pub type SharedRoomPorts = Arc<Mutex<RoomPorts>>;

/// A discovery-only member has no data transport or forward.
pub type RoomPeers = BTreeMap<EndpointId, Option<EasyTierTransport>>;

pub fn parse_status_peers(val: &serde_json::Value, me: EndpointId) -> Result<RoomPeers> {
    ensure!(val["running"].as_bool() == Some(true), "plugin is not running");
    let peers = val["peers"].as_array().ok_or_else(|| anyhow::anyhow!("plugin status missing peers"))?;
    let mut out = BTreeMap::new();
    for peer in peers {
        let Some(id) = peer["hostname"].as_str()
            .and_then(|h| h.strip_prefix("rc-")).and_then(|s| s.parse::<EndpointId>().ok())
        else { continue };
        if id == me { continue; }
        let path = match peer["path_kind"].as_str() {
            Some("direct_udp") => Some(EasyTierTransport::Udp),
            Some("direct_tcp") => Some(EasyTierTransport::Tcp),
            Some("self_hosted_relay") => Some(EasyTierTransport::SelfHostedRelay),
            _ => None,
        };
        out.insert(id, path);
    }
    Ok(out)
}

#[cfg(any(test, target_os = "android", target_env = "ohos", target_os = "ios"))]
pub(crate) fn room_forwards(
    peers: RoomPeers, cached: &RoomPorts, mut ensure: impl FnMut(EndpointId) -> Option<u16>,
) -> BTreeMap<EndpointId, Option<Forward>> {
    peers.into_iter().map(|(id, path)| {
        let forward = path.and_then(|transport| cached.get(&id).map(|f| f.port)
            .or_else(|| ensure(id)).map(|port| Forward { port, transport }));
        (id, forward)
    }).collect()
}

#[cfg(any(target_os = "android", target_env = "ohos"))]
mod native {
    use super::*;
    use std::{ffi::{CStr, CString, c_char}, sync::OnceLock};
    #[cfg(target_os = "android")]
    use std::os::unix::{ffi::OsStrExt, fs::MetadataExt};
    type Start = unsafe extern "C" fn(*const c_char) -> i32;
    type Stop = unsafe extern "C" fn() -> i32;
    type Status = unsafe extern "C" fn() -> *mut c_char;
    type Free = unsafe extern "C" fn(*mut c_char);
    pub struct Api { start: Start, stop: Stop, forward: Start, status: Status, free: Free }
    // One process-lifetime reference, including an unusable ABI. Never unload running Rust.
    static API: OnceLock<std::result::Result<(u64, Api), String>> = OnceLock::new();

    unsafe fn last_dlerror() -> String {
        let err = unsafe { libc::dlerror() };
        if err.is_null() {
            "unknown dlerror".to_string()
        } else {
            unsafe { CStr::from_ptr(err) }.to_string_lossy().into_owned()
        }
    }

    impl Api {
        pub fn load(path: &Path) -> Result<&'static Self> {
            #[cfg(target_os = "android")]
            let (cpath, inode) = {
                let cpath = CString::new(path.as_os_str().as_bytes())?;
                let meta = path.symlink_metadata()?;
                ensure!(meta.is_file() && meta.mode() & 0o222 == 0, "plugin missing or writable");
                (cpath, meta.ino())
            };
            #[cfg(target_env = "ohos")]
            let (cpath, inode) = {
                let _ = path;
                (CString::new("librc_easytier.so")?, 0u64)
            };
            let res = API.get_or_init(|| unsafe {
                let _ = libc::dlerror();
                let handle = libc::dlopen(cpath.as_ptr(), libc::RTLD_NOW | libc::RTLD_LOCAL);
                if handle.is_null() {
                    return Err(format!("dlopen failed: {}", last_dlerror()));
                }
                macro_rules! symbol {
                    ($name:expr, $ty:ty) => {{
                        let _ = libc::dlerror();
                        let p = libc::dlsym(handle, $name.as_ptr());
                        if p.is_null() {
                            return Err(format!("dlsym {:?} failed: {}", $name, last_dlerror()));
                        }
                        std::mem::transmute::<*mut libc::c_void, $ty>(p)
                    }}
                }
                Ok((inode, Api {
                    start: symbol!(c"rc_et_start", Start), stop: symbol!(c"rc_et_stop", Stop),
                    forward: symbol!(c"rc_et_ensure_forward", Start),
                    status: symbol!(c"rc_et_status_json", Status), free: symbol!(c"rc_et_free_string", Free),
                }))
            });
            match res {
                Ok((id, api)) if *id == inode => Ok(api),
                Ok(_) => anyhow::bail!("plugin load or ABI failure; restart after reinstall"),
                Err(e) => anyhow::bail!("plugin load or ABI failure: {e}"),
            }
        }

        pub fn start(&self, cfg: &str) -> Result<()> {
            let cfg = CString::new(cfg)?;
            let r = unsafe { (self.start)(cfg.as_ptr()) };
            if r != 0 {
                let detail = self
                    .status_value()
                    .ok()
                    .and_then(|v| v["error"].as_str().map(str::to_owned));
                match detail {
                    Some(msg) => anyhow::bail!("plugin start failed ({r}): {msg}"),
                    None => anyhow::bail!("plugin start failed ({r})"),
                }
            }
            let val = self.status_value()?;
            ensure!(val["running"].as_bool() == Some(true), "plugin is not running");
            Ok(())
        }

        pub fn ensure_forward(&self, target: &str) -> Result<u16> {
            let hostname = CString::new(target)?;
            let port = unsafe { (self.forward)(hostname.as_ptr()) };
            ensure!((1..=65535).contains(&port), "plugin forward failed");
            Ok(port as u16)
        }

        pub fn status_peers(&self, me: EndpointId) -> Result<RoomPeers> {
            let val = self.status_value()?;
            parse_status_peers(&val, me)
        }

        fn status_value(&self) -> Result<serde_json::Value> {
            let status = unsafe { (self.status)() };
            ensure!(!status.is_null(), "plugin status unavailable");
            let parsed = unsafe {
                let json = serde_json::from_slice::<serde_json::Value>(CStr::from_ptr(status).to_bytes());
                (self.free)(status);
                json
            };
            Ok(parsed?)
        }

        pub fn stop(&self) -> Result<()> {
            let r = unsafe { (self.stop)() };
            ensure!(r == 0, "plugin stop failed ({r})");
            Ok(())
        }
    }
}
#[cfg(target_os = "ios")]
mod native {
    use super::*;
    use std::ffi::{CStr, CString, c_char};

    unsafe extern "C" {
        fn rc_et_start(config_json: *const c_char) -> i32;
        fn rc_et_stop() -> i32;
        fn rc_et_ensure_forward(name: *const c_char) -> i32;
        fn rc_et_status_json() -> *mut c_char;
        fn rc_et_free_string(p: *mut c_char);
    }

    pub struct Api;
    static API: Api = Api;

    impl Api {
        pub fn load(_: &Path) -> Result<&'static Self> {
            Ok(&API)
        }

        pub fn start(&self, cfg: &str) -> Result<()> {
            let cfg = CString::new(cfg)?;
            let r = unsafe { rc_et_start(cfg.as_ptr()) };
            ensure!(r == 0, "EasyTier start failed ({r})");
            let val = self.status_value()?;
            ensure!(val["running"].as_bool() == Some(true), "EasyTier is not running");
            Ok(())
        }

        pub fn ensure_forward(&self, target: &str) -> Result<u16> {
            let hostname = CString::new(target)?;
            let port = unsafe { rc_et_ensure_forward(hostname.as_ptr()) };
            ensure!((1..=65535).contains(&port), "EasyTier forward failed");
            Ok(port as u16)
        }

        pub fn status_peers(&self, me: EndpointId) -> Result<RoomPeers> {
            let val = self.status_value()?;
            parse_status_peers(&val, me)
        }

        fn status_value(&self) -> Result<serde_json::Value> {
            let status = unsafe { rc_et_status_json() };
            ensure!(!status.is_null(), "EasyTier status unavailable");
            let parsed = unsafe {
                let json = serde_json::from_slice::<serde_json::Value>(CStr::from_ptr(status).to_bytes());
                rc_et_free_string(status);
                json
            };
            Ok(parsed?)
        }

        pub fn stop(&self) -> Result<()> {
            let r = unsafe { rc_et_stop() };
            ensure!(r == 0, "EasyTier stop failed ({r})");
            Ok(())
        }
    }
}

#[cfg(any(target_os = "android", target_env = "ohos", target_os = "ios"))]
pub use native::Api;

#[cfg(not(any(target_os = "android", target_env = "ohos", target_os = "ios")))]
pub struct Api;
#[cfg(not(any(target_os = "android", target_env = "ohos", target_os = "ios")))]
impl Api {
    pub fn load(_: &Path) -> Result<&'static Self> { anyhow::bail!("EasyTier unavailable") }
    pub fn start(&self, _: &str) -> Result<()> { anyhow::bail!("EasyTier unavailable") }
    pub fn ensure_forward(&self, _: &str) -> Result<u16> { anyhow::bail!("EasyTier unavailable") }
    pub fn status_peers(&self, _: EndpointId) -> Result<RoomPeers> { anyhow::bail!("EasyTier unavailable") }
    pub fn stop(&self) -> Result<()> { Ok(()) }
}

#[cfg(test)]
mod tests {
    use super::*;
    use iroh::SecretKey;

    #[test]
    fn canonical_room_code_only() {
        let code = "rcet1:eyJuIjoiYSIsInMiOiJiIiwicCI6WyJ0Y3A6Ly94OjEiXX0";
        assert_eq!(decode_room(code).unwrap().peer_urls(), ["tcp://x:1"]);
        for bad in [format!("{code}="), format!("{code}A"), "rc1:x".into(), format!("rcet1:{}", "x".repeat(507))] {
            assert!(decode_room(&bad).is_err());
        }
    }

    #[test]
    fn peer_url_validation_supports_six_schemes_and_ws_paths() {
        for ok in [
            "tcp://x:11010",
            "udp://x:11010",
            "ws://x:11011",
            "ws://x:80/ws",
            "wss://x:443/easytier/ws",
            "wg://x:11011",
            "quic://x:11012",
            "tcp://[::1]:11010",
            "wss://[2001:db8::1]:443/ws",
        ] {
            assert!(is_valid_peer_url(ok), "expected valid: {ok}");
        }
        for bad in [
            "",
            "x:11010",
            "http://x:80",
            "TCP://x:11010",
            "tcp://x:0",
            "tcp://x:65536",
            "tcp://x:+11010",
            "tcp://:11010",
            "tcp://x:11010/path",
            "udp://x:11010/path",
            "wg://x:11011/path",
            "quic://x:11012/path",
            "ws://x:11011/ws?a=1",
            "wss://x:443/ws#frag",
            "ws://user@x:11011/ws",
            "tcp://x:11010 bad",
            "tcp://[::1]",
        ] {
            assert!(!is_valid_peer_url(bad), "expected invalid: {bad}");
        }
    }

    #[test]
    fn status_controls_forward_creation_and_reports_underlay() {
        let me = SecretKey::from_bytes(&[1; 32]).public();
        let id = SecretKey::from_bytes(&[2; 32]).public();
        let status = |peer| parse_status_peers(&serde_json::json!({"running":true,"peers":[peer]}), me).unwrap();
        let mut peer = serde_json::json!({"hostname":format!("rc-{id}"),"direct":true});
        assert_eq!(status(peer.clone())[&id], None);
        let mut cached = RoomPorts::new();
        for (kind, transport) in [("self_hosted_relay", EasyTierTransport::SelfHostedRelay),
                                  ("direct_udp", EasyTierTransport::Udp), ("direct_tcp", EasyTierTransport::Tcp),
                                  ("self_hosted_relay", EasyTierTransport::SelfHostedRelay)] {
            peer["path_kind"] = kind.into();
            peer["direct"] = (transport != EasyTierTransport::SelfHostedRelay).into();
            assert_eq!(status(peer.clone())[&id], Some(transport));
            assert_eq!(room_forwards(status(peer.clone()), &RoomPorts::new(), |_| None)[&id], None);
            let next = room_forwards(status(peer.clone()), &cached, |target| {
                assert_eq!(target, id);
                assert!(cached.is_empty(), "same port must be reused");
                Some(88)
            });
            let forward = Forward { port: 88, transport };
            assert_eq!(next[&id], Some(forward));
            cached.insert(id, forward);
        }
        for kind in ["discovery_only", "unknown"] {
            peer["path_kind"] = kind.into();
            assert_eq!(room_forwards(status(peer.clone()), &cached, |_| panic!("discovery only"))[&id], None);
        }
    }

    #[test]
    fn parse_status_peers_filters_self_and_invalid() {
        let me = SecretKey::from_bytes(&[1; 32]).public();
        let other = SecretKey::from_bytes(&[2; 32]).public();
        let val = serde_json::json!({
            "running": true,
            "peers": [
                {"hostname": format!("rc-{me}")},
                {"hostname": format!("rc-{other}")},
                {"hostname": format!("rc-{other}")},
                {"hostname": "not-an-rc-peer"},
                {"hostname": "rc-bad"}
            ]
        });
        assert_eq!(parse_status_peers(&val, me).unwrap(), BTreeMap::from([(other, None)]));
        assert!(parse_status_peers(&serde_json::json!({"running": false, "peers": []}), me).is_err());
    }
}
