//! Shared C-ABI and FFI helpers used by `rc-android`, `rc-ios`, and `rc-ohos`.

use std::ffi::{CStr, CString, c_char};

use rc_proto::proto::{MAX_TOUCH_CONTACTS, TouchContact, TouchFrame};

use crate::doctor::DoctorReport;

/// Runs an exported FFI call inside an unwind boundary so Rust panics never cross the C ABI.
#[track_caller]
pub fn ffi_guard<T>(fallback: impl FnOnce() -> T, call: impl FnOnce() -> T) -> T {
    match std::panic::catch_unwind(std::panic::AssertUnwindSafe(call)) {
        Ok(value) => value,
        Err(_) => {
            use std::io::Write;
            let _ = writeln!(
                std::io::stderr(),
                "rc-mobile: panic at FFI entry {}",
                std::panic::Location::caller()
            );
            fallback()
        }
    }
}

/// Converts a Rust string to a C string for callback arguments; interior NULs become empty.
pub fn cs(s: &str) -> CString {
    CString::new(s).unwrap_or_default()
}

/// Borrowed C string to an owned Rust string; null becomes empty.
///
/// # Safety
/// `p` must be null or a valid NUL-terminated string.
pub unsafe fn rstr(p: *const c_char) -> String {
    if p.is_null() {
        return String::new();
    }
    unsafe { CStr::from_ptr(p) }.to_string_lossy().into_owned()
}

/// Owned C string returned to the caller; must be freed with [`free_c_string`].
pub fn out(s: &str) -> *mut c_char {
    cs(s).into_raw()
}

/// Frees a C string previously returned by [`out`]. Null is a no-op.
///
/// # Safety
/// `s` must be null or a pointer returned by [`out`] that has not been freed yet.
pub unsafe fn free_c_string(s: *mut c_char) {
    if !s.is_null() {
        drop(unsafe { CString::from_raw(s) });
    }
}

pub fn u16c(v: i32) -> u16 {
    v.clamp(0, u16::MAX as i32) as u16
}

pub fn i16c(v: i32) -> i16 {
    v.clamp(i16::MIN as i32, i16::MAX as i32) as i16
}

/// Converts packed little-endian PCM16 bytes into aligned native `i16` samples.
pub fn pcm_le_bytes_to_i16(bytes: &[u8]) -> Vec<i16> {
    bytes
        .chunks_exact(2)
        .map(|b| i16::from_le_bytes([b[0], b[1]]))
        .collect()
}

/// Unpacks 4-`i32` touch contact tuples (`id, phase, x, y`) into a validated [`TouchFrame`].
pub fn unpack_touch_words(words: &[i32]) -> Option<TouchFrame> {
    if words.len() > MAX_TOUCH_CONTACTS * 4 || !words.len().is_multiple_of(4) {
        return None;
    }
    let mut contacts = Vec::with_capacity(words.len() / 4);
    for v in words.chunks_exact(4) {
        let (Ok(id), Ok(raw_phase), Ok(x), Ok(y)) = (
            u8::try_from(v[0]),
            u8::try_from(v[1]),
            u16::try_from(v[2]),
            u16::try_from(v[3]),
        ) else {
            return None;
        };
        let phase = raw_phase.try_into().ok()?;
        contacts.push(TouchContact { id, phase, x, y });
    }
    TouchFrame::new(contacts).ok()
}

/// Replaces Android-default platform labels in the doctor report header lines with `platform`.
pub fn retitle_doctor_report(mut report: DoctorReport, platform: &str) -> DoctorReport {
    let mut text = String::with_capacity(report.plain_text.len());
    for (index, line) in report.plain_text.split_inclusive('\n').enumerate() {
        if index == 0 {
            if let Some(title) = line.strip_prefix("Remote Control Android ") {
                text.push_str(&format!("Remote Control {platform} {title}"));
                continue;
            }
        }
        if index == 1 && (line.starts_with("设备: ") || line.starts_with("Device: ")) {
            if let Some((device, version)) = line.rsplit_once(" · Android ") {
                text.push_str(&format!("{device} · {platform} {version}"));
                continue;
            }
        }
        if let Some(rest) = line.strip_prefix("app=Remote Control Android ") {
            text.push_str(&format!("app=Remote Control {platform} {rest}"));
            continue;
        }
        text.push_str(line);
    }
    report.plain_text = text;
    report
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::doctor::Level;

    #[test]
    fn ffi_guard_returns_value_or_fallback_on_panic() {
        assert_eq!(ffi_guard(|| -1, || 42), 42);
        assert_eq!(ffi_guard(|| "error", || panic!("test unwind")), "error");
    }

    #[test]
    fn c_string_helpers_round_trip_and_handle_null_and_nul() {
        assert_eq!(unsafe { rstr(std::ptr::null()) }, "");
        assert_eq!(cs("a\0b").to_bytes(), b"");

        let p = out("hello");
        assert_eq!(unsafe { rstr(p) }, "hello");
        unsafe { free_c_string(p) };
        unsafe { free_c_string(std::ptr::null_mut()) };
    }

    #[test]
    fn integer_clamps_bound_to_range() {
        assert_eq!(u16c(-1), 0);
        assert_eq!(u16c(1234), 1234);
        assert_eq!(u16c(100_000), u16::MAX);

        assert_eq!(i16c(-100_000), i16::MIN);
        assert_eq!(i16c(-42), -42);
        assert_eq!(i16c(100_000), i16::MAX);
    }

    #[test]
    fn pcm_le_bytes_to_i16_decodes_little_endian_pairs() {
        let bytes = [0x01, 0x00, 0xFF, 0xFF, 0x00, 0x80, 0xAA];
        assert_eq!(pcm_le_bytes_to_i16(&bytes), vec![1, -1, i16::MIN]);
    }

    #[test]
    fn unpack_touch_words_validates_and_converts() {
        let frame = unpack_touch_words(&[0, 1, 100, 200, 1, 3, 65535, 0]).unwrap();
        assert_eq!(frame.contacts().len(), 2);
        assert_eq!(frame.contacts()[0].x, 100);
        assert_eq!(frame.contacts()[1].phase, rc_proto::proto::TouchPhase::Up);
        assert!(unpack_touch_words(&[]).unwrap().contacts().is_empty());
        assert!(unpack_touch_words(&[0, 1, 2]).is_none());
        assert!(unpack_touch_words(&[0, 99, 0, 0]).is_none());
    }

    #[test]
    fn retitle_doctor_report_updates_header_only() {
        let report = DoctorReport {
            ok: true,
            level: Level::Ok,
            summary: String::new(),
            elapsed_ms: 1,
            checks: Vec::new(),
            plain_text: "Remote Control Android 网络检测报告 (v0.3.0)\n设备: iPad13,4 · Android 26.1\napp=Remote Control Android 0.3.0\n正文提到 Android 不改\n".into(),
        };
        assert_eq!(
            retitle_doctor_report(report, "iPadOS").plain_text,
            "Remote Control iPadOS 网络检测报告 (v0.3.0)\n设备: iPad13,4 · iPadOS 26.1\napp=Remote Control iPadOS 0.3.0\n正文提到 Android 不改\n"
        );
    }
}
