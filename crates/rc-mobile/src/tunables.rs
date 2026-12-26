//! Timings and thresholds owned by the mobile controller. Transport policy stays in rc-net.

use std::time::Duration;

pub(crate) const LAN_SCAN_INTERVAL: Duration = Duration::from_millis(2500);
pub(crate) const LAN_SCAN_ACTIVE_INTERVAL: Duration = Duration::from_secs(20);
pub(crate) const LAN_SCAN_WAIT: Duration = Duration::from_millis(700);
pub(crate) const LAN_FORGET: Duration = Duration::from_secs(12);
/// LAN TTL while an active desktop session throttles LAN scans to 20 s.
pub(crate) const LAN_FORGET_ACTIVE: Duration = Duration::from_secs(50);
pub(crate) const MEET_TIMEOUT: Duration = Duration::from_secs(6);
pub(crate) const CODE_NET_TIMEOUT: Duration = Duration::from_secs(12);
/// How often `keep_loop` looks at the computers.
pub(crate) const KEEP_EVERY: Duration = Duration::from_secs(5);
pub(crate) const OTHER_PEER_INTERVAL: Duration = Duration::from_secs(45);
pub(crate) const KEEP_CONNECT_WAIT: Duration = Duration::from_secs(10);
/// After this long in the background a control session ends (as if the user
/// left it); until then the host only pauses the picture.
pub(crate) const BACKGROUND_LIMIT: Duration = Duration::from_secs(180);
/// Stuck on a public relay without a direct path for this long: `Unreachable`
/// (matching Windows `node::UNREACHABLE_AFTER`).
pub(crate) const UNREACHABLE_AFTER: Duration = Duration::from_secs(10);
/// Cooldown before closing a public-only lobby connection to redial over a
/// newly available self-hosted relay.
pub(crate) const RELAY_UPGRADE_COOLDOWN: Duration = Duration::from_secs(20);
/// Own relays down for this long before temporarily adding public relays.
pub(crate) const FALLBACK_AFTER: Duration = Duration::from_secs(10);
pub(crate) const FALLBACK_EVERY: Duration = Duration::from_secs(5);
pub(crate) const GUESTS_RETRY: Duration = Duration::from_secs(30);

#[cfg(any(target_os = "android", target_env = "ohos", target_os = "ios"))]
pub(crate) const ET_POLL_EVERY: Duration = Duration::from_secs(2);
#[cfg(any(test, target_os = "android", target_env = "ohos", target_os = "ios"))]
pub(crate) const ET_FORGET: Duration = Duration::from_secs(10);

pub(crate) const HOST_VOL_ECHO: Duration = Duration::from_millis(400);
pub(crate) const HOST_VOL_THROTTLE: Duration = Duration::from_millis(35);
pub(crate) const ENDPOINT_CLOSE_TIMEOUT: Duration = Duration::from_millis(1500);
pub(crate) const RELAY_PROBE_TIMEOUT: Duration = Duration::from_secs(3);
pub(crate) const INCOMING_HI_TIMEOUT: Duration = Duration::from_secs(5);
pub(crate) const INCOMING_LAN_ADDR_WAIT: Duration = Duration::from_millis(1500);
pub(crate) const MISSING_ENDPOINT_RETRY: Duration = Duration::from_secs(1);
pub(crate) const NO_CANDIDATES_RETRY: Duration = Duration::from_secs(5);
pub(crate) const PEER_WARMUP_TICK: Duration = Duration::from_millis(500);
pub(crate) const PEER_STEADY_TICK: Duration = Duration::from_secs(2);
pub(crate) const RTT_SETTLE_COOLDOWN: Duration = Duration::from_secs(15);
pub(crate) const FORGOTTEN_PEER_RETRY: Duration = Duration::from_secs(2);
pub(crate) const REFUSED_PEER_MIN_RETRY: Duration = Duration::from_secs(8);
pub(crate) const INITIAL_RTT_SETTLE_MS: f64 = 240.0;
pub(crate) const RTT_SETTLE_MS: f64 = 280.0;
pub(crate) const PEER_WARMUP_ROUNDS: u32 = 8;

pub(crate) const DOCTOR_HIGH_QAD_MS: u64 = 400;
pub(crate) const DOCTOR_SLOW_UDP_MS: u64 = 200;
pub(crate) const DOCTOR_UDP_HTTPS_RATIO: u64 = 3;
pub(crate) const DOCTOR_SLOW_PUBLIC_HTTPS_MS: u64 = 500;
