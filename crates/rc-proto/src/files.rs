//! Minimal V2 file-transfer wire protocol (`rc/files/2`).
//! Control messages are length-prefixed postcard; file bytes stream raw over QUIC.

use anyhow::{Result, ensure};
use serde::{Deserialize, Serialize};

pub const FILES_ALPN: &[u8] = b"rc/files/2";
pub const MAX_MSG: usize = 4 * 1024 * 1024;
pub const MAX_TEXT: usize = 64 * 1024;
pub const MAX_PATH: usize = 4096;
pub const MAX_ENTRIES: usize = 65_536;
pub const CHUNK_SIZE: usize = 256 * 1024;
/// Sentinel offset in `ResumeReply` meaning this entry was already published.
pub const DONE_OFFSET: u64 = u64::MAX;

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct Entry {
    pub relative: String,
    pub size: u64,
    pub is_dir: bool,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub enum WireMsg {
    BatchHeader {
        batch_id: [u8; 16],
        entries: Vec<Entry>,
    },
    ResumeReply {
        offsets: Vec<u64>,
    },
    ProgressAck {
        bytes_done: u64,
        files_done: u32,
    },
    BatchDone,
    BatchCancel,
    TextPush {
        text: String,
    },
    Error {
        message: String,
    },
}

pub fn encode_msg(msg: &WireMsg) -> Result<Vec<u8>> {
    let body = postcard::to_stdvec(msg)?;
    ensure!(body.len() <= MAX_MSG, "file control message too large");
    let mut out = Vec::with_capacity(4 + body.len());
    out.extend_from_slice(&(body.len() as u32).to_be_bytes());
    out.extend_from_slice(&body);
    Ok(out)
}

pub fn decode_msg(body: &[u8]) -> Result<WireMsg> {
    ensure!(body.len() <= MAX_MSG, "file control message too large");
    Ok(postcard::from_bytes(body)?)
}

pub fn validate_text(text: &str) -> Result<()> {
    ensure!(!text.is_empty() && !text.contains('\0'), "invalid text");
    ensure!(text.len() <= MAX_TEXT, "text exceeds 64 KiB");
    Ok(())
}

/// Validates a `/`-separated relative path and returns its components.
/// Rejects traversal, empty/trailing segments, control chars, and Windows reserved names.
pub fn validate_relative_path(path: &str) -> Result<Vec<&str>> {
    ensure!(!path.is_empty() && path.len() <= MAX_PATH, "invalid file path length");
    let mut parts = Vec::new();
    for part in path.split('/') {
        ensure!(
            !part.is_empty()
                && part != "."
                && part != ".."
                && !part.ends_with(['.', ' '])
                && !part.chars().any(|c| c < ' ' || matches!(c, '\\' | ':' | '\0' | '<' | '>' | '"' | '|' | '?' | '*')),
            "invalid file path component"
        );
        ensure!(!is_windows_reserved(part), "reserved filename");
        parts.push(part);
    }
    Ok(parts)
}

fn is_windows_reserved(name: &str) -> bool {
    let stem = name.split('.').next().unwrap_or(name);
    let upper = stem.to_ascii_uppercase();
    matches!(
        upper.as_str(),
        "CON"
            | "PRN"
            | "AUX"
            | "NUL"
            | "COM1"
            | "COM2"
            | "COM3"
            | "COM4"
            | "COM5"
            | "COM6"
            | "COM7"
            | "COM8"
            | "COM9"
            | "LPT1"
            | "LPT2"
            | "LPT3"
            | "LPT4"
            | "LPT5"
            | "LPT6"
            | "LPT7"
            | "LPT8"
            | "LPT9"
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn roundtrip_wire_messages() {
        let msg = WireMsg::BatchHeader {
            batch_id: [7u8; 16],
            entries: vec![
                Entry { relative: "dir/empty".into(), size: 0, is_dir: true },
                Entry { relative: "dir/file.bin".into(), size: 12345, is_dir: false },
            ],
        };
        let encoded = encode_msg(&msg).unwrap();
        let len = u32::from_be_bytes(encoded[..4].try_into().unwrap()) as usize;
        assert_eq!(len, encoded.len() - 4);
        assert_eq!(decode_msg(&encoded[4..]).unwrap(), msg);
    }

    #[test]
    fn path_validation_blocks_traversal_and_reserved() {
        assert_eq!(validate_relative_path("a/b/c.txt").unwrap(), vec!["a", "b", "c.txt"]);
        for bad in ["", "/a", "a/", "a//b", "../a", "a/..", "a\\b", "C:a", "CON.txt", "nul", "a/b "] {
            assert!(validate_relative_path(bad).is_err(), "expected err for {bad:?}");
        }
    }
}
