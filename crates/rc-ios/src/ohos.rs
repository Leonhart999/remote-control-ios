use super::{ffi, get_engine};

#[unsafe(no_mangle)]
pub extern "C" fn ohos_set_hevc_supported(supported: bool) {
    ffi(|| (), || {
        if let Some(engine) = get_engine() {
            engine.set_hevc_supported(supported);
        }
    });
}

#[unsafe(no_mangle)]
pub extern "C" fn ohos_fallback_to_h264(token: u64) -> bool {
    ffi(|| false, || get_engine().is_some_and(|engine| engine.fallback_to_h264(token)))
}
