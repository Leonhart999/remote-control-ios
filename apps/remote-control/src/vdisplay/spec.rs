//! Virtual display modes shared by desktop hosts and creation forms.

use anyhow::{Result, bail};

pub const MAX_VIRTUAL_DISPLAYS: usize = 4;
pub const MIN_LONG_SIDE: u16 = 1280;
pub const MAX_LONG_SIDE: u16 = 3840;
pub const MIN_SHORT_SIDE: u16 = 720;
pub const MAX_SHORT_SIDE: u16 = 2160;
pub const MIN_HZ: u16 = 60;
pub const MAX_HZ: u16 = 240;
pub const DEFAULT_WIDTH: u16 = 1920;
pub const DEFAULT_HEIGHT: u16 = 1080;
pub const DEFAULT_HZ: u16 = 60;

pub(crate) fn valid_resolution(width: u16, height: u16) -> bool {
    (MIN_LONG_SIDE..=MAX_LONG_SIDE).contains(&width.max(height))
        && (MIN_SHORT_SIDE..=MAX_SHORT_SIDE).contains(&width.min(height))
}

/// Validate the requested axes before rounding down to even encoder dimensions.
pub fn validate_spec(width: u16, height: u16, hz: u16) -> Result<(u16, u16, u16)> {
    if !valid_resolution(width, height) {
        bail!(
            "{width}×{height} 不支持：长边要 {MIN_LONG_SIDE}–{MAX_LONG_SIDE}，短边要 {MIN_SHORT_SIDE}–{MAX_SHORT_SIDE}（横竖都行）"
        );
    }
    if !(MIN_HZ..=MAX_HZ).contains(&hz) {
        bail!("刷新率范围：{MIN_HZ} 到 {MAX_HZ} Hz");
    }
    Ok((width & !1, height & !1, hz))
}

#[cfg(test)]
mod tests {
    use super::validate_spec;

    #[test]
    fn validate_spec_checks_bounds_and_rounds_odd_dimensions() {
        assert_eq!(validate_spec(1280, 720, 60).unwrap(), (1280, 720, 60));
        assert_eq!(validate_spec(2160, 3840, 240).unwrap(), (2160, 3840, 240));
        assert_eq!(validate_spec(1921, 1081, 120).unwrap(), (1920, 1080, 120));
        assert_eq!(validate_spec(1081, 1921, 119).unwrap(), (1080, 1920, 119));
        for (w, h, hz) in [
            (1279, 720, 60), (3841, 2160, 60), (1280, 719, 60),
            (2161, 3840, 60), (1920, 1080, 59), (1920, 1080, 241),
        ] {
            assert!(validate_spec(w, h, hz).is_err(), "{w}x{h}@{hz}");
        }
    }
}
