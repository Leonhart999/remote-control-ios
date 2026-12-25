//! Virtual display modes accepted by the Windows host.

const LONG: (i32, i32) = (1280, 3840);
const SHORT: (i32, i32) = (720, 2160);
const HZ: (i32, i32) = (60, 240);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct DisplaySpec {
    pub width: u16,
    pub height: u16,
    pub hz: u16,
}

impl DisplaySpec {
    /// Follow the controller in landscape. A missing or implausibly small screen uses 1080p.
    pub fn following_controller(width: i32, height: i32, hz: i32) -> Self {
        let (long, short) = (width.max(height), width.min(height));
        let (w, h) = if long >= 640 && short >= 480 {
            (long.clamp(LONG.0, LONG.1), short.clamp(SHORT.0, SHORT.1))
        } else {
            (1920, 1080)
        };
        Self::even(w, h, hz.clamp(HZ.0, HZ.1))
    }

    /// Validate before rounding; unlike follow mode a custom portrait mode stays portrait.
    pub fn custom(width: i32, height: i32, hz: i32) -> Option<Self> {
        ((LONG.0..=LONG.1).contains(&width.max(height))
            && (SHORT.0..=SHORT.1).contains(&width.min(height))
            && (HZ.0..=HZ.1).contains(&hz))
        .then(|| Self::even(width, height, hz))
    }

    fn even(width: i32, height: i32, hz: i32) -> Self {
        Self {
            width: (width & !1) as u16,
            height: (height & !1) as u16,
            hz: hz as u16,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn spec(width: u16, height: u16, hz: u16) -> DisplaySpec {
        DisplaySpec { width, height, hz }
    }

    #[test]
    fn follow_uses_controller_bounds_and_landscape() {
        for (input, expected) in [
            ((1081, 2401, 119), spec(2400, 1080, 119)),
            ((640, 480, 20), spec(1280, 720, 60)),
            ((4000, 2300, 241), spec(3840, 2160, 240)),
            ((639, 480, 90), spec(1920, 1080, 90)),
            ((3840, 479, 144), spec(1920, 1080, 144)),
        ] {
            assert_eq!(
                DisplaySpec::following_controller(input.0, input.1, input.2),
                expected
            );
        }
    }

    #[test]
    fn custom_keeps_axes_and_validates_before_even_rounding() {
        for (input, expected) in [
            ((1280, 720, 60), spec(1280, 720, 60)),
            ((2160, 3840, 240), spec(2160, 3840, 240)),
            ((1081, 1921, 119), spec(1080, 1920, 119)),
        ] {
            assert_eq!(
                DisplaySpec::custom(input.0, input.1, input.2),
                Some(expected)
            );
        }
        for (w, h, hz) in [
            (1279, 720, 60),
            (3841, 2160, 60),
            (1280, 719, 60),
            (2161, 3840, 60),
            (1280, 720, 59),
            (720, 1280, 241),
            (-1, 1920, 60),
        ] {
            assert_eq!(DisplaySpec::custom(w, h, hz), None, "{w}x{h}@{hz}");
        }
    }
}
