pub mod discovery;
pub mod frame;
pub mod net;
pub mod select;

pub use frame::read_msg;

/// Validates a peer endpoint in an EasyTier room.
pub fn is_valid_peer_url(peer: &str) -> bool {
    if peer.chars().any(char::is_whitespace) {
        return false;
    }
    let Some((scheme, rest)) = peer.split_once("://") else {
        return false;
    };
    let allow_path = match scheme {
        "tcp" | "udp" | "wg" | "quic" => false,
        "ws" | "wss" => true,
        _ => return false,
    };
    if rest.contains(['?', '#', '@']) {
        return false;
    }
    let authority = if allow_path {
        rest.split_once('/').map_or(rest, |(auth, _)| auth)
    } else {
        if rest.contains('/') {
            return false;
        }
        rest
    };
    let Some((host, port)) = authority.rsplit_once(':') else {
        return false;
    };
    if host.is_empty()
        || !port.bytes().all(|b| b.is_ascii_digit())
        || !port.parse::<u16>().is_ok_and(|p| p != 0)
    {
        return false;
    }
    if host.starts_with('[') {
        let Some(inner) = host.strip_prefix('[').and_then(|s| s.strip_suffix(']')) else {
            return false;
        };
        inner.parse::<std::net::Ipv6Addr>().is_ok()
    } else {
        !host.contains([':', '[', ']'])
    }
}

#[cfg(all(test, has_local_stress_matrix))]
#[path = "../../../tools/stress/stress_matrix.rs"]
mod stress_matrix;
