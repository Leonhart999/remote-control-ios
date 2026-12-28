//! EasyTier room storage, bootstrap endpoints and the compact rcet1: exchange format.
use std::{
    collections::HashMap,
    fmt,
    net::{Ipv4Addr, Ipv6Addr},
};

use base64::{
    Engine,
    engine::general_purpose::{STANDARD, URL_SAFE_NO_PAD},
};
use serde::{Deserialize, Serialize};
use thiserror::Error;

pub struct PublicPeer {
    pub id: &'static str,
    pub uri: &'static str,
    pub label_zh: &'static str,
    pub label_en: &'static str,
}

pub const PUBLIC_PEERS: &[PublicPeer] = &[
    PublicPeer {
        id: "zj-telecom",
        uri: "tcp://ros.scpsl.com.cn:11010",
        label_zh: "浙江电信",
        label_en: "ZJ Telecom",
    },
    PublicPeer {
        id: "zhangjiakou",
        uri: "tcp://boi.de5.net:11010",
        label_zh: "张家口",
        label_en: "Zhangjiakou",
    },
    PublicPeer {
        id: "xiamen",
        uri: "tcp://easytier.weiai.org.cn:11010",
        label_zh: "厦门唯爱",
        label_en: "Xiamen",
    },
    PublicPeer {
        id: "haibo",
        uri: "tcp://225284.xyz:11010",
        label_zh: "海波",
        label_en: "Haibo",
    },
];

/// The host names used by the built-in EasyTier bootstrap peers.
///
/// Keeping this derived from `PUBLIC_PEERS` prevents the UI and network
/// diagnostics from drifting when a public peer is added or replaced.
pub fn public_peer_domains() -> impl Iterator<Item = &'static str> {
    PUBLIC_PEERS.iter().filter_map(|peer| {
        let authority = peer.uri.split_once("://")?.1;
        let authority = authority.split(['/', '?']).next()?;
        Some(authority.rsplit_once(':').map_or(authority, |(host, _)| host))
    })
}

/// A filtered EasyTier room roster as seen by Remote Control.
///
/// All counts exclude self and non-`rc-*` nodes. Direct and relayed members
/// have a data path; other members are discovery-only.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct RoomRuntimeStatus {
    pub members: usize,
    pub direct: usize,
    #[serde(default)]
    pub relayed: usize,
}

impl RoomRuntimeStatus {
    pub fn from_counts(members: usize, direct: usize, relayed: usize) -> Self {
        Self { members, direct, relayed }
    }

    pub fn from_members<I>(members: I) -> Self
    where
        I: IntoIterator<Item = bool>,
    {
        let mut status = Self::default();
        for direct in members {
            status.members += 1;
            status.direct += usize::from(direct);
        }
        status
    }

    pub fn indirect(self) -> usize {
        self.members.saturating_sub(self.direct)
    }

    pub fn has_direct(self) -> bool {
        self.direct != 0
    }

    pub fn has_data_path(self) -> bool {
        self.direct != 0 || self.relayed != 0
    }

    pub fn summary_zh(self) -> String {
        let summary = format!("运行中 · {} 个节点，其中 {} 个直连", self.members, self.direct);
        if self.relayed == 0 { summary } else { format!("{summary}，{} 个经自建中转", self.relayed) }
    }

    pub fn summary_en(self) -> String {
        let summary = format!("Running · {} peers, {} direct", self.members, self.direct);
        if self.relayed == 0 { summary } else { format!("{summary}, {} via self-hosted relay", self.relayed) }
    }

    pub fn display_zh(self) -> String {
        let summary = self.summary_zh();
        if self.members != 0 && !self.has_data_path() {
            format!("{summary} · 仅发现，无法传输画面")
        } else {
            summary
        }
    }

    pub fn display_en(self) -> String {
        let summary = self.summary_en();
        if self.members != 0 && !self.has_data_path() {
            format!("{summary} · discovery only, video cannot be transmitted")
        } else {
            summary
        }
    }

    /// Parse the Chinese status emitted by the desktop plugin, including the
    /// discovery-only suffix used when no data path is available.
    pub fn parse_zh(status: &str) -> Option<Self> {
        let body = status.strip_prefix("运行中 · ")?;
        let (members, rest) = body.split_once(" 个节点，其中 ")?;
        let members = members.parse().ok()?;
        let (direct, tail) = rest.split_once(" 个直连")?;
        let relayed = match tail.strip_prefix('，') {
            Some(n) => n.strip_suffix(" 个经自建中转")?.parse().ok()?,
            None => 0,
        };
        Some(Self::from_counts(members, direct.parse().ok()?, relayed))
    }
}

#[derive(Debug, Error, PartialEq, Eq)]
pub enum RoomError {
    #[error("invalid EasyTier peer URI")]
    InvalidPeer,
    #[error("peer public key must be standard base64 encoding of 32 bytes")]
    InvalidPublicKey,
    #[error("same peer URI has conflicting public keys")]
    ConflictingPublicKey,
    #[error("pinned peer public keys require secure mode")]
    PinRequiresSecureMode,
    #[error("room requires a name, secret and at least one peer")]
    IncompleteRoom,
    #[error("built-in public peers cannot be used as media relay")]
    PublicPeerCannotRelay,
    #[error("invalid rcet1 room code")]
    InvalidCode,
    #[error("room code exceeds the 512-character QR limit")]
    CodeTooLong,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct BootstrapPeer {
    pub uri: String,
    pub public_key: Option<String>,
}

#[derive(Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct RoomSpec {
    pub name: String,
    pub secret: String,
    pub peers: Vec<BootstrapPeer>,
    pub secure_mode: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub relay_peer: Option<BootstrapPeer>,
}

fn canonical_uri(uri: &str) -> Result<String, RoomError> {
    let bad = RoomError::InvalidPeer;
    if uri.contains(|c: char| {
        c.is_control() || c.is_whitespace() || matches!(c, '?' | '#' | '@' | '\\')
    }) {
        return Err(bad);
    }
    let (scheme, rest) = uri.split_once("://").ok_or(RoomError::InvalidPeer)?;
    let scheme = scheme.to_ascii_lowercase();
    let default_port = match scheme.as_str() {
        "tcp" | "udp" | "wg" | "quic" => None,
        "ws" => Some(80),
        "wss" => Some(443),
        _ => return Err(bad),
    };
    let (authority, path) = rest.split_at(rest.find('/').unwrap_or(rest.len()));
    if default_port.is_none() && !path.is_empty() {
        return Err(bad);
    }
    let (host, port) = if let Some(v6) = authority.strip_prefix('[') {
        let (ip, tail) = v6.split_once(']').ok_or(RoomError::InvalidPeer)?;
        let ip: Ipv6Addr = ip.parse().map_err(|_| RoomError::InvalidPeer)?;
        let port = if tail.is_empty() {
            None
        } else {
            Some(tail.strip_prefix(':').ok_or(RoomError::InvalidPeer)?)
        };
        (format!("[{ip}]"), port)
    } else {
        let (host, port) = authority
            .split_once(':')
            .map_or((authority, None), |(h, p)| (h, Some(p)));
        let name = host.strip_suffix('.').unwrap_or(host);
        if name.len() > 253
            || !name.split('.').all(|l| {
                !l.is_empty()
                    && l.len() <= 63
                    && !l.starts_with('-')
                    && !l.ends_with('-')
                    && l.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-')
            })
        {
            return Err(bad);
        }
        // Do not pass a malformed or abbreviated IPv4 literal on as a DNS name.
        if name.bytes().all(|b| b.is_ascii_digit() || b == b'.')
            && name.parse::<Ipv4Addr>().is_err()
        {
            return Err(bad);
        }
        (host.to_ascii_lowercase(), port)
    };
    let port = match port {
        Some(raw) if raw.bytes().all(|b| b.is_ascii_digit()) => {
            raw.parse::<u16>().ok().filter(|p| *p != 0)
        }
        Some(_) => None,
        None => default_port,
    }
    .ok_or(RoomError::InvalidPeer)?;
    let path = if path == "/" { "" } else { path };
    Ok(format!("{scheme}://{host}:{port}{path}"))
}

impl BootstrapPeer {
    fn normalized(&self) -> Result<Self, RoomError> {
        Self::from_parts(&self.uri, self.public_key.as_deref())
    }

    fn from_parts(uri: &str, key: Option<&str>) -> Result<Self, RoomError> {
        let uri = canonical_uri(uri)?;
        if let Some(k) = key {
            let mut bytes = [0; 32];
            if STANDARD.decode_slice(k, &mut bytes) != Ok(32) {
                return Err(RoomError::InvalidPublicKey);
            }
        }
        Ok(Self {
            uri,
            public_key: key.map(str::to_owned),
        })
    }
}

impl fmt::Display for BootstrapPeer {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.uri)?;
        if let Some(key) = &self.public_key {
            write!(f, "#pubkey={key}")?;
        }
        Ok(())
    }
}

pub fn parse_peer(peer: &str) -> Result<BootstrapPeer, RoomError> {
    let (uri, key) = match peer.split_once('#') {
        None => (peer, None),
        Some((uri, fragment)) => (
            uri,
            Some(
                fragment
                    .strip_prefix("pubkey=")
                    .ok_or(RoomError::InvalidPeer)?,
            ),
        ),
    };
    BootstrapPeer::from_parts(uri, key)
}

/// Existing validators expect a lowercase scheme; editor input can use parse_peer to normalize it.
pub fn is_valid_peer_url(peer: &str) -> bool {
    !peer
        .bytes()
        .take_while(|&c| c != b':')
        .any(|c| c.is_ascii_uppercase())
        && parse_peer(peer).is_ok()
}

fn unique_peers(
    peers: impl Iterator<Item = Result<BootstrapPeer, RoomError>>,
) -> Result<Vec<BootstrapPeer>, RoomError> {
    use std::collections::hash_map::Entry;
    let mut seen = HashMap::new();
    let mut out = Vec::new();
    for peer in peers {
        let peer = peer?;
        match seen.entry(peer.uri.clone()) {
            Entry::Vacant(e) => {
                e.insert(peer.public_key.clone());
                out.push(peer);
            }
            Entry::Occupied(e) if e.get() == &peer.public_key => {}
            Entry::Occupied(_) => return Err(RoomError::ConflictingPublicKey),
        }
    }
    Ok(out)
}

pub fn parse_peers<'a>(
    peers: impl IntoIterator<Item = &'a str>,
) -> Result<Vec<BootstrapPeer>, RoomError> {
    unique_peers(peers.into_iter().map(parse_peer))
}

impl RoomSpec {
    fn checked(
        name: &str,
        secret: String,
        peers: Vec<BootstrapPeer>,
        secure_mode: bool,
        relay_peer: Option<BootstrapPeer>,
    ) -> Result<Self, RoomError> {
        let name = name.trim();
        if name.is_empty() || secret.is_empty() || (peers.is_empty() && relay_peer.is_none()) {
            return Err(RoomError::IncompleteRoom);
        }
        if let Some(relay) = &relay_peer {
            // A fully-qualified DNS name may include its final root dot.
            let uri = relay.uri.replace(".:", ":");
            if PUBLIC_PEERS.iter().any(|p| p.uri == uri) {
                return Err(RoomError::PublicPeerCannotRelay);
            }
            if peers.iter().any(|p| p.uri == relay.uri && p.public_key != relay.public_key) {
                return Err(RoomError::ConflictingPublicKey);
            }
        }
        if !secure_mode && peers.iter().chain(&relay_peer).any(|p| p.public_key.is_some()) {
            return Err(RoomError::PinRequiresSecureMode);
        }
        Ok(Self {
            name: name.into(),
            secret,
            peers,
            secure_mode,
            relay_peer,
        })
    }

    /// Validate and normalize a stored/edited room without the QR capacity limit.
    pub fn normalized(&self) -> Result<Self, RoomError> {
        let peers = unique_peers(self.peers.iter().map(BootstrapPeer::normalized))?;
        let relay_peer = self.relay_peer.as_ref().map(BootstrapPeer::normalized).transpose()?;
        Self::checked(&self.name, self.secret.clone(), peers, self.secure_mode, relay_peer)
    }

    /// Format a normalized room's endpoints for the plugin, preserving every pin.
    pub fn peer_urls(&self) -> Vec<String> {
        self.peers.iter().chain(self.relay_peer.iter().filter(|p| !self.peers.contains(p)))
            .map(ToString::to_string).collect()
    }

    pub fn relay_peer_url(&self) -> Option<String> {
        self.relay_peer.as_ref().map(ToString::to_string)
    }
}

// Keep the storage schema independent of the QR schema and its capacity.
#[derive(Serialize, Deserialize)]
struct Code {
    n: String,
    s: String,
    p: Vec<String>,
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    sm: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    rp: Option<String>,
}

pub fn encode_code(room: &RoomSpec) -> Result<String, RoomError> {
    let room = room.normalized()?;
    let wire = Code {
        p: room.peers.iter().map(ToString::to_string).collect(),
        rp: room.relay_peer_url(),
        n: room.name,
        s: room.secret,
        sm: room.secure_mode,
    };
    let bytes = serde_json::to_vec(&wire).map_err(|_| RoomError::InvalidCode)?;
    let code = format!("rcet1:{}", URL_SAFE_NO_PAD.encode(bytes));
    if code.len() > 512 {
        return Err(RoomError::CodeTooLong);
    }
    Ok(code)
}

pub fn decode_code(code: &str) -> Result<RoomSpec, RoomError> {
    let body = code.strip_prefix("rcet1:").ok_or(RoomError::InvalidCode)?;
    let bytes = URL_SAFE_NO_PAD
        .decode(body)
        .map_err(|_| RoomError::InvalidCode)?;
    let wire: Code = serde_json::from_slice(&bytes).map_err(|_| RoomError::InvalidCode)?;
    RoomSpec::checked(
        &wire.n,
        wire.s,
        parse_peers(wire.p.iter().map(String::as_str))?,
        wire.sm,
        wire.rp.as_deref().map(parse_peer).transpose()?,
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    const PEER: &str = "tcp://node.example:123";
    fn room() -> RoomSpec {
        RoomSpec {
            name: "  lobby  ".into(),
            secret: " sample ".into(),
            peers: parse_peers([PEER]).unwrap(),
            secure_mode: false,
            relay_peer: None,
        }
    }
    fn qr(json: serde_json::Value) -> String {
        format!(
            "rcet1:{}",
            URL_SAFE_NO_PAD.encode(serde_json::to_vec(&json).unwrap())
        )
    }

    #[test]
    fn preset_ids_and_uris_are_distinct_and_stable() {
        assert_eq!(
            PUBLIC_PEERS.iter().map(|p| p.id).collect::<Vec<_>>(),
            ["zj-telecom", "zhangjiakou", "xiamen", "haibo"]
        );
        let all = parse_peers(PUBLIC_PEERS.iter().map(|p| p.uri)).unwrap();
        assert_eq!(all.len(), 4);
        assert!(
            all.iter()
                .zip(PUBLIC_PEERS)
                .all(|(p, builtin)| p.uri == builtin.uri)
        );
    }

    #[test]
    fn public_peer_domains_and_runtime_status_are_derived_from_shared_data() {
        assert_eq!(
            public_peer_domains().collect::<Vec<_>>(),
            [
                "ros.scpsl.com.cn",
                "boi.de5.net",
                "easytier.weiai.org.cn",
                "225284.xyz",
            ]
        );
        let status = RoomRuntimeStatus::from_members([false, true, true]);
        assert_eq!(status, RoomRuntimeStatus::from_counts(3, 2, 0));
        assert_eq!(status.indirect(), 1);
        assert!(status.has_direct());
        assert_eq!(status.summary_zh(), "运行中 · 3 个节点，其中 2 个直连");
        assert_eq!(status.summary_en(), "Running · 3 peers, 2 direct");
        assert!(RoomRuntimeStatus::from_counts(1, 0, 0)
            .display_zh()
            .contains("仅发现"));
    }

    #[test]
    fn schemes_ports_hosts_and_ipv6_are_validated_before_normalization() {
        for scheme in ["tcp", "udp", "ws", "wss", "wg", "quic"] {
            let uri = format!("{scheme}://Example.COM:0123");
            assert_eq!(
                parse_peer(&uri).unwrap().uri,
                format!("{scheme}://example.com:123")
            );
        }
        for (input, canonical) in [
            ("WS://Host/", "ws://host:80"),
            ("wss://HOST/ws", "wss://host:443/ws"),
            ("quic://[2001:0db8::1]:2", "quic://[2001:db8::1]:2"),
            ("ws://[::1]/x", "ws://[::1]:80/x"),
            ("tcp://127.0.0.1:1", "tcp://127.0.0.1:1"),
        ] {
            assert_eq!(parse_peer(input).unwrap().uri, canonical);
        }
        for uri in [
            "tcp://host",
            "udp://host",
            "wg://host",
            "quic://host",
            "ws://host:0",
            "ws://host:",
            "tcp://[2001:db8:::1]:1",
            "ws://[::1]suffix",
            "tcp://2001:db8::1:2",
            "udp://host:10/",
            "tcp://host:+1",
            "ws://host:65536",
            "ws://foo..bar",
            "ws://.host",
            "ws://-host",
            "ws://host-.net",
            "tcp://underscore_host:1",
            "tcp://257.0.0.1:1",
            "ws://host/path?x",
            "ws://host\\evil",
            "ws://user@host",
            "ws://host/a b",
            "ws://host/#other=x",
            "ws://host#pubkey=",
            "http://example.com:80",
        ] {
            assert!(parse_peer(uri).is_err(), "{uri}");
        }
        assert!(parse_peer(&format!("ws://{}.net", "x".repeat(64))).is_err());
        assert!(!is_valid_peer_url("TCP://node:1"));
    }

    #[test]
    fn pin_uses_canonical_standard_base64_for_exactly_32_bytes() {
        let key = STANDARD.encode([0xff; 32]);
        let uri = format!("{PEER}#pubkey={key}");
        assert_eq!(parse_peer(&uri).unwrap().to_string(), uri);
        for k in [
            STANDARD.encode([7; 31]),
            STANDARD.encode([7; 33]),
            URL_SAFE_NO_PAD.encode([0xff; 32]),
            key.trim_end_matches('=').into(),
            format!("{key}="),
            key.replace("8=", "9="),
        ] {
            assert_eq!(
                parse_peer(&format!("{PEER}#pubkey={k}")),
                Err(RoomError::InvalidPublicKey)
            );
        }
    }

    #[test]
    fn dedup_preserves_order_and_refuses_to_discard_pins() {
        let k = STANDARD.encode([0xff; 32]);
        let peer = format!("wss://host#pubkey={k}");
        let equivalent = format!("wss://HOST:00443/#pubkey={k}");
        let other = format!("wss://HOST:443#pubkey={}", STANDARD.encode([1; 32]));
        let all = parse_peers([peer.as_str(), PEER, &equivalent]).unwrap();
        assert_eq!(all[0].to_string(), format!("wss://host:443#pubkey={k}"));
        assert_eq!(all[1].uri, PEER);
        assert_eq!(all.len(), 2);
        for pair in [
            [peer.as_str(), other.as_str()],
            [&peer, "wss://host"],
            ["wss://host", &peer],
        ] {
            assert_eq!(parse_peers(pair), Err(RoomError::ConflictingPublicKey));
            assert!(matches!(
                decode_code(&qr(json!({"n":"N", "s":"S", "p":pair}))),
                Err(RoomError::ConflictingPublicKey)
            ));
        }
    }

    #[test]
    fn compact_code_preserves_secret_and_pin_and_omits_only_false_sm() {
        for secure_mode in [false, true] {
            let mut spec = room();
            spec.secure_mode = secure_mode;
            if secure_mode {
                spec.peers[0].public_key = Some(STANDARD.encode([32; 32]));
            }
            let code = encode_code(&spec).unwrap();
            let raw: serde_json::Value =
                serde_json::from_slice(&URL_SAFE_NO_PAD.decode(&code[6..]).unwrap()).unwrap();
            let mut expected = json!({"n":"lobby", "s":" sample ", "p":spec.peer_urls()});
            if secure_mode {
                expected["sm"] = true.into();
            }
            assert_eq!(raw, expected);
            let read = decode_code(&code).unwrap();
            assert_eq!(read.name, "lobby");
            assert_eq!(read.secret, spec.secret);
            assert_eq!(read.peers, spec.peers);
            assert_eq!(read.secure_mode, secure_mode);
        }
        let mut pinned_insecure = room();
        pinned_insecure.peers[0].public_key = Some(STANDARD.encode([32; 32]));
        assert!(matches!(pinned_insecure.normalized(), Err(RoomError::PinRequiresSecureMode)));
        assert_eq!(encode_code(&pinned_insecure), Err(RoomError::PinRequiresSecureMode));
        assert!(matches!(
            decode_code(&qr(json!({"n":"lobby", "s":"x", "p":pinned_insecure.peer_urls()}))),
            Err(RoomError::PinRequiresSecureMode)
        ));
        let legacy_fixture = "rcet1:eyJuIjoiYSIsInMiOiJiIiwicCI6WyJ0Y3A6Ly94OjEiXX0";
        assert_eq!(
            encode_code(&decode_code(legacy_fixture).unwrap()).unwrap(),
            legacy_fixture
        );
        assert!(decode_code(&format!("{legacy_fixture}=")).is_err());
        assert!(decode_code("rc1:x").is_err());
        assert!(decode_code(&qr(json!({"n":"   ", "s":"x", "p":[PEER]}))).is_err());
        let read = decode_code(&qr(json!({"n":" x ", "s":" ", "p":[PEER]}))).unwrap();
        assert_eq!(read.name, "x");
        assert_eq!(read.secret, " ");
    }

    #[test]
    fn relay_authorization_is_optional_and_independent_of_discovery() {
        let mut spec = room();
        let stored = serde_json::to_value(&spec).unwrap();
        assert!(stored.get("relay_peer").is_none());
        assert!(serde_json::from_value::<RoomSpec>(stored).unwrap().relay_peer_url().is_none());
        for preset in PUBLIC_PEERS {
            let mut peer = parse_peer(preset.uri).unwrap();
            spec.peers = vec![peer.clone()];
            assert!(spec.normalized().unwrap().relay_peer_url().is_none());
            peer.uri = peer.uri.to_uppercase().replace(":11010", ".:011010");
            spec.relay_peer = Some(peer);
            assert!(matches!(spec.normalized(), Err(RoomError::PublicPeerCannotRelay)));
            assert!(matches!(decode_code(&qr(json!({"n":"N","s":"S","p":[],"rp":preset.uri}))),
                Err(RoomError::PublicPeerCannotRelay)));
            spec.relay_peer = None;
        }
    }

    #[test]
    fn relay_pin_is_checked_and_forwarded_only_once() {
        let key = STANDARD.encode([3; 32]);
        let mut spec = room();
        spec.relay_peer = Some(BootstrapPeer {
            uri: "WSS://Relay.Example/ws".into(), public_key: Some(key.clone()),
        });
        assert!(matches!(spec.normalized(), Err(RoomError::PinRequiresSecureMode)));
        spec.secure_mode = true;
        let url = format!("wss://relay.example:443/ws#pubkey={key}");
        let normalized = spec.normalized().unwrap();
        assert_eq!(normalized.relay_peer_url().as_deref(), Some(url.as_str()));
        assert_eq!(normalized.peer_urls(), [PEER, url.as_str()]);
        let code = encode_code(&spec).unwrap();
        let raw: serde_json::Value = serde_json::from_slice(&URL_SAFE_NO_PAD.decode(&code[6..]).unwrap()).unwrap();
        assert_eq!(raw["rp"], url.as_str());
        assert_eq!(raw["p"], json!([PEER]));
        assert!(decode_code(&code).unwrap() == normalized);
        spec.peers = vec![parse_peer(&url).unwrap()];
        assert_eq!(spec.normalized().unwrap().peer_urls(), [url.as_str()]);
        spec.peers[0].public_key = None;
        assert!(matches!(spec.normalized(), Err(RoomError::ConflictingPublicKey)));
        assert!(matches!(decode_code(&qr(json!({"n":"N","s":"S","p": ["wss://relay.example/ws"],"sm":true,"rp":url}))),
            Err(RoomError::ConflictingPublicKey)));
        spec.peers.clear();
        assert_eq!(decode_code(&encode_code(&spec).unwrap()).unwrap().peer_urls(), [url]);
        spec.relay_peer.as_mut().unwrap().uri = "not a URI".into();
        assert!(matches!(spec.normalized(), Err(RoomError::InvalidPeer)));
    }

    #[test]
    fn relay_code_obeys_the_exact_export_limit() {
        let mut spec = room();
        let relay = "udp://relay.example:123";
        spec.relay_peer = Some(parse_peer(relay).unwrap());
        let raw = json!({"n":"lobby", "s":"", "p":[PEER], "rp":relay});
        spec.secret = "x".repeat(379 - serde_json::to_vec(&raw).unwrap().len());
        assert_eq!(encode_code(&spec).unwrap().len(), 512);
        spec.secret.push('x');
        assert_eq!(encode_code(&spec), Err(RoomError::CodeTooLong));
    }

    #[test]
    fn relayed_roster_is_a_data_path_not_discovery_only() {
        let legacy: RoomRuntimeStatus = serde_json::from_value(json!({"members":2, "direct":0})).unwrap();
        assert_eq!(legacy, RoomRuntimeStatus::from_counts(2, 0, 0));
        assert!(!legacy.has_data_path());
        assert!(legacy.display_en().contains("discovery only"));
        assert_eq!(RoomRuntimeStatus::parse_zh(&legacy.display_zh()), Some(legacy));
        for direct in [0, 1] {
            let status = RoomRuntimeStatus::from_counts(3, direct, 2);
            assert!(status.has_data_path());
            assert_eq!(status.has_direct(), direct != 0);
            assert_eq!(status.display_zh(), format!("运行中 · 3 个节点，其中 {direct} 个直连，2 个经自建中转"));
            assert_eq!(status.display_en(), format!("Running · 3 peers, {direct} direct, 2 via self-hosted relay"));
            assert_eq!(RoomRuntimeStatus::parse_zh(&status.display_zh()), Some(status));
        }
    }

    #[test]
    fn storage_and_decode_are_not_limited_by_qr_capacity() {
        let blank: RoomSpec =
            serde_json::from_value(json!({"future_option":1, "peers":[{}]})).unwrap();
        assert!(!blank.secure_mode);
        assert_eq!(blank.peers[0], BootstrapPeer::default());
        let mut spec = room();
        spec.secure_mode = true;
        spec.peers[0].public_key = Some(STANDARD.encode([2; 32]));
        let mut raw = json!({"n":"lobby", "s":"", "p":spec.peer_urls(), "sm":true});
        // Prefix 6 + 379 bytes encoded to 506 chars = exactly 512.
        spec.secret = "x".repeat(379 - serde_json::to_vec(&raw).unwrap().len());
        assert_eq!(encode_code(&spec).unwrap().len(), 512);
        spec.secret.push('x');
        assert_eq!(encode_code(&spec), Err(RoomError::CodeTooLong));
        raw["s"] = spec.secret.clone().into();
        assert!(qr(raw.clone()).len() > 512);
        let imported = decode_code(&qr(raw)).unwrap();
        assert_eq!(imported.secret, spec.secret);
        assert_eq!(imported.peers, spec.peers);
        let stored = serde_json::to_value(&spec).unwrap();
        assert_eq!(
            stored["peers"][0]["public_key"],
            spec.peers[0].public_key.as_deref().unwrap()
        );
        let restored: RoomSpec = serde_json::from_value(stored).unwrap();
        let normalized = restored.normalized().unwrap();
        assert_eq!(normalized.name, "lobby");
        assert_eq!(normalized.secret, spec.secret);
        assert_eq!(normalized.peer_urls(), spec.peer_urls());
        assert!(restored == spec);
        spec.peers[0].uri.push_str("#pubkey=injected");
        assert!(matches!(spec.normalized(), Err(RoomError::InvalidPeer)));
    }

}
