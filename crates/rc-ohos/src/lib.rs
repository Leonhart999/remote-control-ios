//! Thin HarmonyOS NEXT staticlib wrapper over the unified `rc-mobile-ffi` C ABI.
//!
//! All 14 `rc_*` entry points and 5 `RcCallbacksV2` callbacks are defined in `rc-mobile-ffi`
//! and matched 1:1 by `apps/rc-harmonyos/entry/src/main/cpp/rc_ohos.h` (`rc_mobile.h`).

pub use rc_mobile_ffi::*;

#[repr(transparent)]
struct SyncPtr(*const ());

// Safety: holds immutable code pointers solely to retain exported C ABI symbols in `librc_ohos.a`.
unsafe impl Sync for SyncPtr {}

// Retain every exported C ABI symbol in the `staticlib` archive (`librc_ohos.a`).
#[used]
static KEEP_RC_MOBILE_FFI_SYMBOLS: [SyncPtr; 14] = [
    SyncPtr(rc_mobile_ffi::rc_init as *const ()),
    SyncPtr(rc_mobile_ffi::rc_dispatch_json as *const ()),
    SyncPtr(rc_mobile_ffi::rc_string_free as *const ()),
    SyncPtr(rc_mobile_ffi::rc_feed_touch as *const ()),
    SyncPtr(rc_mobile_ffi::rc_feed_stylus as *const ()),
    SyncPtr(rc_mobile_ffi::rc_feed_mouse as *const ()),
    SyncPtr(rc_mobile_ffi::rc_feed_key as *const ()),
    SyncPtr(rc_mobile_ffi::rc_feed_text as *const ()),
    SyncPtr(rc_mobile_ffi::rc_feed_gamepad as *const ()),
    SyncPtr(rc_mobile_ffi::rc_feed_gyro as *const ()),
    SyncPtr(rc_mobile_ffi::rc_tick_frame as *const ()),
    SyncPtr(rc_mobile_ffi::rc_ime_event as *const ()),
    SyncPtr(rc_mobile_ffi::rc_send_clipboard as *const ()),
    SyncPtr(rc_mobile_ffi::rc_report_media as *const ()),
];

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn callbacks_v2_layout_matches_c_header() {
        use std::mem::{offset_of, size_of};
        assert_eq!(size_of::<RcCallbacksV2>(), 6 * size_of::<usize>());
        assert_eq!(offset_of!(RcCallbacksV2, ctx), 0);
        assert_eq!(offset_of!(RcCallbacksV2, on_state_patch), size_of::<usize>());
        assert_eq!(offset_of!(RcCallbacksV2, on_binary), 2 * size_of::<usize>());
        assert_eq!(offset_of!(RcCallbacksV2, on_cursor_pos), 3 * size_of::<usize>());
        assert_eq!(offset_of!(RcCallbacksV2, on_video_frame), 4 * size_of::<usize>());
        assert_eq!(offset_of!(RcCallbacksV2, on_audio_pcm), 5 * size_of::<usize>());
        assert_eq!(size_of::<RcTouchContact>(), 6);
    }
}
