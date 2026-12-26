//! Pure rules for clipboard bytes the platform has already obtained with permission.
//! No clipboard access, transport, or decision to apply a remote item happens here.

use rc_viewer::clipboard::{FORMAT_PNG, FORMAT_TEXT, MAX_TEXT, MAX_TRANSFER};

const PNG_SIGNATURE: &[u8] = b"\x89PNG\r\n\x1a\n";
const IHDR: &[u8] = b"\x00\x00\x00\x0dIHDR";

#[derive(Clone, Copy, Debug)]
pub struct ClipboardLimits {
    pub max_text_bytes: usize,
    pub max_png_bytes: usize,
    /// Some: require the Android/Harmony IHDR and pixel bound. None: iOS wire signature check.
    /// iOS's 40 MP limit applies when encoding an image, not when receiving PNG bytes.
    pub max_inbound_png_pixels: Option<u64>,
}

impl ClipboardLimits {
    pub const ANDROID_HARMONY: Self = Self {
        max_text_bytes: 256 << 10,
        max_png_bytes: 16 << 20,
        max_inbound_png_pixels: Some(9_000_000),
    };
    pub const IOS: Self = Self {
        max_text_bytes: MAX_TEXT,
        max_png_bytes: MAX_TRANSFER,
        max_inbound_png_pixels: None,
    };

    /// Returns a session-local FNV-1a fingerprint over format + bytes, never a wire or auth token.
    pub fn fingerprint(&self, format: u8, data: &[u8]) -> Option<u64> {
        let valid = match format {
            FORMAT_TEXT => {
                !data.is_empty()
                    && data.len() <= self.max_text_bytes
                    && std::str::from_utf8(data).is_ok()
            }
            FORMAT_PNG => {
                data.len() <= self.max_png_bytes
                    && data.starts_with(PNG_SIGNATURE)
                    && self
                        .max_inbound_png_pixels
                        .is_none_or(|limit| png_fits(data, limit))
            }
            _ => false,
        };
        valid.then(|| {
            std::iter::once(format)
                .chain(data.iter().copied())
                .fold(0xcbf29ce484222325, |h, b| {
                    (h ^ u64::from(b)).wrapping_mul(0x100000001b3)
                })
        })
    }
}

fn png_fits(data: &[u8], limit: u64) -> bool {
    // Signature, IHDR length/type, 13-byte body and CRC (33 bytes total).
    if data.len() < 33 || &data[8..16] != IHDR {
        return false;
    }
    let width = i32::from_be_bytes(data[16..20].try_into().unwrap());
    let height = i32::from_be_bytes(data[20..24].try_into().unwrap());
    width > 0 && height > 0 && width as u64 * height as u64 <= limit
}

/// Endpoints own session resets and update these after a send or a successful local apply.
/// A pending remote offer is not an applied item. This history does not grant permission.
#[derive(Default, Debug)]
pub struct ClipboardHistory {
    pub last_sent: Option<u64>,
    pub last_applied: Option<u64>,
}

impl ClipboardHistory {
    /// An explicit manual resend may repeat content; permission checks remain with the caller.
    pub fn should_offer(&self, fingerprint: u64, sync_enabled: bool, manual: bool) -> bool {
        manual
            || (sync_enabled
                && self.last_sent != Some(fingerprint)
                && self.last_applied != Some(fingerprint))
    }

    pub fn should_stage_remote(&self, fingerprint: u64, sync_enabled: bool) -> bool {
        sync_enabled && self.last_applied != Some(fingerprint)
    }

    /// Commits a locally accepted offer and clears stale remote history so A→B→A is not suppressed.
    pub fn record_sent(&mut self, fingerprint: u64) {
        self.last_sent = Some(fingerprint);
        self.last_applied = None;
    }

    /// Commits a platform-applied remote item and clears stale local history so A→B→A is not suppressed.
    pub fn record_applied(&mut self, fingerprint: u64) {
        self.last_applied = Some(fingerprint);
        self.last_sent = None;
    }

    pub fn reset(&mut self) {
        self.last_sent = None;
        self.last_applied = None;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn header(width: i32, height: i32) -> [u8; 33] {
        let mut bytes = [0; 33];
        bytes[..8].copy_from_slice(PNG_SIGNATURE);
        bytes[8..16].copy_from_slice(IHDR);
        bytes[16..20].copy_from_slice(&width.to_be_bytes());
        bytes[20..24].copy_from_slice(&height.to_be_bytes());
        bytes
    }

    #[test]
    fn validates_format_and_utf8_at_byte_limit() {
        let limits = ClipboardLimits {
            max_text_bytes: 3,
            ..ClipboardLimits::ANDROID_HARMONY
        };
        assert!(limits.fingerprint(FORMAT_TEXT, "字".as_bytes()).is_some());
        for bytes in [&b""[..], b"abcd", &[0xff]] {
            assert_eq!(limits.fingerprint(FORMAT_TEXT, bytes), None);
        }
        assert_eq!(limits.fingerprint(3, b"abc"), None);
    }

    #[test]
    fn png_bounds_match_inbound_policy() {
        let strict = ClipboardLimits {
            max_png_bytes: 33,
            ..ClipboardLimits::ANDROID_HARMONY
        };
        let exact = header(3000, 3000);
        assert!(strict.fingerprint(FORMAT_PNG, &exact).is_some());
        assert_eq!(strict.fingerprint(FORMAT_PNG, &exact[..32]), None);
        assert_eq!(
            strict.fingerprint(FORMAT_PNG, &[&exact[..], &[0]].concat()),
            None
        );
        for (w, h) in [(3001, 3000), (0, 1), (1, -1), (i32::MAX, i32::MAX)] {
            assert_eq!(strict.fingerprint(FORMAT_PNG, &header(w, h)), None);
        }
        let mut wrong_header = exact;
        wrong_header[12] = b'X';
        assert_eq!(strict.fingerprint(FORMAT_PNG, &wrong_header), None);
        assert_eq!(strict.fingerprint(FORMAT_PNG, PNG_SIGNATURE), None);
        assert!(
            ClipboardLimits::IOS
                .fingerprint(FORMAT_PNG, PNG_SIGNATURE)
                .is_some()
        );
        assert_eq!(
            ClipboardLimits::IOS.fingerprint(FORMAT_PNG, b"not a PNG"),
            None
        );
    }

    #[test]
    fn local_digest_and_echo_decisions_do_not_change_history() {
        let limits = ClipboardLimits::IOS;
        let a = limits.fingerprint(FORMAT_TEXT, b"a").unwrap();
        let b = limits.fingerprint(FORMAT_TEXT, b"b").unwrap();
        assert_eq!(a, 0x082f4307b4e8c4d7); // FNV-1a over [1, b'a'].
        let mut history = ClipboardHistory::default();
        assert!(history.should_stage_remote(a, true));
        assert!(history.should_offer(a, true, false)); // Receiving is not applying.
        history.last_applied = Some(a);
        assert!(!history.should_stage_remote(a, true));
        assert!(!history.should_offer(a, true, false));
        assert!(history.should_offer(a, true, true));
        assert!(history.should_offer(b, true, false));
        history.last_sent = Some(b);
        assert!(!history.should_offer(b, true, false));
        assert!(history.should_stage_remote(b, true));
        assert!(!history.should_stage_remote(b, false));
        assert!(!ClipboardHistory::default().should_offer(a, false, false));
        assert!(history.should_offer(b, false, true));
    }

    #[test]
    fn round_trip_a_b_a_and_rejected_send_do_not_suppress_valid_updates() {
        let limits = ClipboardLimits::ANDROID_HARMONY;
        let a = limits.fingerprint(FORMAT_TEXT, b"alpha").unwrap();
        let b = limits.fingerprint(FORMAT_TEXT, b"beta").unwrap();

        // Local A -> Remote B -> Local A must not be suppressed.
        let mut h = ClipboardHistory::default();
        assert!(h.should_offer(a, true, false));
        h.record_sent(a);
        assert!(!h.should_offer(a, true, false));
        assert!(h.should_stage_remote(b, true));
        h.record_applied(b);
        assert!(h.should_offer(a, true, false));
        h.record_sent(a);

        // Remote A -> Local B -> Remote A must not be suppressed.
        h.reset();
        h.record_applied(a);
        assert!(!h.should_stage_remote(a, true));
        assert!(h.should_offer(b, true, false));
        h.record_sent(b);
        assert!(h.should_stage_remote(a, true));

        // Locally rejected send does not call record_sent, so retry auto-offer still passes.
        h.reset();
        assert!(h.should_offer(a, true, false));
        // Simulate queue rejection: no record_sent(a).
        assert!(h.should_offer(a, true, false));
    }
}
