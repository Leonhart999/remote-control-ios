//! Linux: no virtual display driver (SudoVDA is Windows only).

use std::time::Duration;

pub use crate::vdisplay_spec::*;

pub const TEMP_GRACE_DURATION: Duration = Duration::from_secs(120);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DisplayKind {
    Persistent,
    Temporary,
    Auto,
}

impl DisplayKind {
    pub fn as_str(self) -> &'static str {
        match self {
            DisplayKind::Persistent => "persistent",
            DisplayKind::Temporary => "temporary",
            DisplayKind::Auto => "auto",
        }
    }

    pub fn to_wire(self) -> u8 {
        match self {
            DisplayKind::Persistent => crate::proto::VDISP_KIND_PERSISTENT,
            DisplayKind::Temporary => crate::proto::VDISP_KIND_TEMP,
            DisplayKind::Auto => crate::proto::VDISP_KIND_AUTO,
        }
    }

    pub fn from_str(s: &str) -> Option<Self> {
        match s.trim() {
            "persistent" => Some(DisplayKind::Persistent),
            "temporary" => Some(DisplayKind::Temporary),
            "auto" => Some(DisplayKind::Auto),
            _ => None,
        }
    }
}
