//! C ABI for the iOS / iPadOS controller app (`apps/rc-ios`).
//!
//! Thin staticlib shell re-exporting the unified 14-entry / 5-callback C ABI
//! from `rc-mobile-ffi`. Matching header: `apps/rc-ios/RcCore/include/rc_core.h`
//! (synced with `crates/rc-mobile-ffi/include/rc_mobile.h`).

pub use rc_mobile_ffi::*;

#[cfg(test)]
mod tests {
    use std::mem::offset_of;

    use super::*;

    #[test]
    fn callbacks_v2_follow_c_header_order() {
        let offsets = [
            offset_of!(RcCallbacksV2, ctx),
            offset_of!(RcCallbacksV2, on_state_patch),
            offset_of!(RcCallbacksV2, on_binary),
            offset_of!(RcCallbacksV2, on_cursor_pos),
            offset_of!(RcCallbacksV2, on_video_frame),
            offset_of!(RcCallbacksV2, on_audio_pcm),
        ];
        for (index, offset) in offsets.into_iter().enumerate() {
            assert_eq!(offset, index * size_of::<usize>());
        }
        assert_eq!(size_of::<RcTouchContact>(), 6);
    }
}
