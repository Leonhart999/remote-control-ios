//! Unified QR pairing payload parsing, host:port validation (including bracketed IPv6),
//! and device alias normalization (retaining the 64 Rust-char cap).

use std::net::Ipv6Addr;

use crate::easytier_plugin;

pub const ALIAS_MAX_CHARS: usize = 64;
const RC_MIN_BODY_LEN: usize = 16;
const ROOM_CODE_MAX_LEN: usize = 512;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum QrPayload {
    /// Bare `rc1...` or `rcr1...` Base58 invite/connect code.
    Invite(String),
    /// Validated `rcet1:...` EasyTier room code.
    EasyTierRoom(String),
}

fn is_base58_byte(b: u8) -> bool {
    matches!(
        b,
        b'1'..=b'9' | b'A'..=b'H' | b'J'..=b'N' | b'P'..=b'Z' | b'a'..=b'k' | b'm'..=b'z'
    )
}

fn is_valid_rc_code(token: &str) -> bool {
    let Some(body) = token
        .strip_prefix("rcr1")
        .or_else(|| token.strip_prefix("rc1"))
    else {
        return false;
    };
    body.len() >= RC_MIN_BODY_LEN && body.bytes().all(is_base58_byte)
}

/// Extracts a valid Remote Control pairing or EasyTier room code from raw QR / clipboard text.
/// Rejects URLs and arbitrary prose while allowing whitespace-delimited tokens containing a code.
pub fn extract_code(raw: &str) -> Option<QrPayload> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return None;
    }
    if trimmed.starts_with("rcet1:") {
        if trimmed.len() <= ROOM_CODE_MAX_LEN && easytier_plugin::decode_room(trimmed).is_ok() {
            return Some(QrPayload::EasyTierRoom(trimmed.to_string()));
        }
        return None;
    }
    if is_valid_rc_code(trimmed) {
        return Some(QrPayload::Invite(trimmed.to_string()));
    }
    for token in trimmed.split_whitespace() {
        if is_valid_rc_code(token) {
            return Some(QrPayload::Invite(token.to_string()));
        }
    }
    None
}

/// Parses `host:port` where `host` is an IPv4 address, bracketed IPv6 (`[addr]`), or domain name,
/// and `port` is a nonzero `u16` (`1..=65535`).
pub fn parse_host_port(input: &str) -> Option<(String, u16)> {
    let trimmed = input.trim();
    if trimmed.is_empty() || trimmed.chars().any(char::is_whitespace) {
        return None;
    }
    let (host, port_str) = trimmed.rsplit_once(':')?;
    if host.is_empty() || !port_str.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    let port = port_str.parse::<u16>().ok().filter(|&p| p != 0)?;

    if host.starts_with('[') {
        let inner = host.strip_prefix('[')?.strip_suffix(']')?;
        inner.parse::<Ipv6Addr>().ok()?;
        Some((inner.to_string(), port))
    } else {
        if host.contains([':', '[', ']', '/', '?', '#', '@']) {
            return None;
        }
        if !host
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'.' | b'-'))
        {
            return None;
        }
        if host.starts_with('.') || host.ends_with('.') || host.contains("..") {
            return None;
        }
        Some((host.to_string(), port))
    }
}

/// Normalizes a device display alias: collapses tabs/newlines to spaces, trims,
/// and truncates to at most 64 Unicode scalar values (Rust `char`s), never splitting UTF-8.
pub fn normalize_alias(alias: &str) -> String {
    let cleaned: String = alias
        .chars()
        .map(|ch| if matches!(ch, '\t' | '\r' | '\n') { ' ' } else { ch })
        .collect();
    cleaned.trim().chars().take(ALIAS_MAX_CHARS).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn encode_b64url(bytes: &[u8]) -> String {
        const TABLE: &[u8; 64] =
            b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
        let mut out = String::new();
        let mut i = 0;
        while i < bytes.len() {
            let b0 = bytes[i];
            let b1 = bytes.get(i + 1).copied().unwrap_or(0);
            let b2 = bytes.get(i + 2).copied().unwrap_or(0);
            out.push(TABLE[(b0 >> 2) as usize] as char);
            out.push(TABLE[(((b0 & 0x03) << 4) | (b1 >> 4)) as usize] as char);
            if i + 1 < bytes.len() {
                out.push(TABLE[(((b1 & 0x0f) << 2) | (b2 >> 6)) as usize] as char);
            }
            if i + 2 < bytes.len() {
                out.push(TABLE[(b2 & 0x3f) as usize] as char);
            }
            i += 3;
        }
        out
    }

    #[test]
    fn extracts_rc1_and_rcr1_codes_and_rejects_urls() {
        let rc1 = "rc123456789ABCDEFGHJKLMNPQ";
        let rcr1 = "rcr123456789ABCDEFGHJKLMNPQ";
        assert_eq!(extract_code(rc1), Some(QrPayload::Invite(rc1.into())));
        assert_eq!(
            extract_code(&format!("  pair:  {rcr1}\n")),
            Some(QrPayload::Invite(rcr1.into()))
        );
        assert_eq!(extract_code("https://example.com/rc123456789ABCDEFGHJKLMNPQ"), None);
        assert_eq!(extract_code("rc1short"), None);
        assert_eq!(extract_code("rc10OIl23456789ABCDEFGHJ"), None);
        assert_eq!(extract_code("   "), None);
    }

    #[test]
    fn extracts_and_validates_easytier_room_with_ipv6_peer() {
        let json = r#"{"n":"lab","s":"sec123","p":["tcp://[2001:db8::1]:11010"]}"#;
        let code = format!("rcet1:{}", encode_b64url(json.as_bytes()));
        assert_eq!(
            extract_code(&code),
            Some(QrPayload::EasyTierRoom(code.clone()))
        );
        let bad_json = r#"{"n":"lab","s":"sec123","p":["tcp://2001:db8::1:11010"]}"#;
        let bad_code = format!("rcet1:{}", encode_b64url(bad_json.as_bytes()));
        assert_eq!(extract_code(&bad_code), None);
        assert_eq!(extract_code("rcet1:!!!invalid"), None);
    }

    #[test]
    fn parses_ipv4_bracketed_ipv6_and_domains() {
        assert_eq!(
            parse_host_port("192.168.1.87:11010"),
            Some(("192.168.1.87".into(), 11010))
        );
        assert_eq!(
            parse_host_port("[2001:db8::1]:443"),
            Some(("2001:db8::1".into(), 443))
        );
        assert_eq!(
            parse_host_port("[::1]:65535"),
            Some(("::1".into(), 65535))
        );
        assert_eq!(
            parse_host_port("relay.example.com:8443"),
            Some(("relay.example.com".into(), 8443))
        );
        for bad in [
            "",
            "2001:db8::1:443",
            "[2001:db8::1]",
            "[not-ipv6]:443",
            "192.168.1.1:0",
            "192.168.1.1:70000",
            ":443",
            "host..name:443",
            "http://example.com:443",
        ] {
            assert_eq!(parse_host_port(bad), None, "expected None for {bad}");
        }
    }

    #[test]
    fn normalizes_alias_with_64_rust_char_cap_for_utf8_and_emoji() {
        assert_eq!(normalize_alias("  My\tPC\n01\r "), "My PC 01");
        assert_eq!(normalize_alias("   \t\n "), "");
        let emoji_70: String = std::iter::repeat_n('🖥', 70).collect();
        let norm = normalize_alias(&emoji_70);
        assert_eq!(norm.chars().count(), 64);
        assert_eq!(norm.len(), 64 * '🖥'.len_utf8());
        let cjk_65 = format!("{}尾", "汉".repeat(64));
        assert_eq!(normalize_alias(&cjk_65), "汉".repeat(64));
    }
}
