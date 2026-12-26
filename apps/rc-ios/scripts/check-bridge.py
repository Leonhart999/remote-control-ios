"""Check the iOS unified 14-entry / 5-callback FFI parity across Rust, C, and Swift."""

import re
from pathlib import Path


app = Path(__file__).resolve().parents[1]
root = app.parents[1]
ffi_rust = (root / "crates/rc-mobile-ffi/src/lib.rs").read_text(encoding="utf-8")
ffi_header = (root / "crates/rc-mobile-ffi/include/rc_mobile.h").read_text(encoding="utf-8")
ios_rust = (root / "crates/rc-ios/src/lib.rs").read_text(encoding="utf-8")
ios_header = (app / "RcCore/include/rc_core.h").read_text(encoding="utf-8")
swift = (app / "RemoteControl/Core/RcBridge.swift").read_text(encoding="utf-8")


def require_equal(label, actual, expected):
    if actual != expected:
        raise SystemExit(f"{label} mismatch:\n  actual:   {actual}\n  expected: {expected}")


# 1. Header must stay byte-for-byte synced with crates/rc-mobile-ffi/include/rc_mobile.h.
require_equal("iOS header vs rc-mobile-ffi header", ios_header, ffi_header)

# 2. crates/rc-ios must re-export rc_mobile_ffi and define no duplicate extern "C" rc_* symbols.
if "pub use rc_mobile_ffi::*;" not in ios_rust:
    raise SystemExit("crates/rc-ios/src/lib.rs must re-export `pub use rc_mobile_ffi::*;`")
dup_ios_exports = re.findall(r'extern "C" fn (rc_\w+)\(', ios_rust)
require_equal("Duplicate C exports in crates/rc-ios", dup_ios_exports, [])

# 3. RcCallbacksV2 field order across Rust, C header, and Swift initialization.
rust_table = ffi_rust.split("pub struct RcCallbacksV2 {", 1)[1].split("\n}", 1)[0]
c_table = ios_header.split("typedef struct RcCallbacksV2 {", 1)[1].split("} RcCallbacksV2;", 1)[0]
rust_fields = re.findall(r"^\s*pub (ctx|on_\w+):", rust_table, re.M)
c_fields = re.findall(r"(?:void\s+\*(ctx);|\(\*(on_\w+)\))", c_table)
c_fields = [a or b for a, b in c_fields]
require_equal("Rust / C RcCallbacksV2 field order", rust_fields, c_fields)
require_equal("RcCallbacksV2 slot count (ctx + 5 callbacks)", len(c_fields), 6)

swift_fields = re.findall(r"\bcb\.(ctx|on_\w+)\s*=", swift)
require_equal("Swift RcCallbacksV2 callback initialization", sorted(swift_fields), sorted(c_fields))

# 4. Exported rc_* symbols across Rust (rc-mobile-ffi) and C header (exactly 14 entries).
rust_exports = re.findall(r'extern "C" fn (rc_\w+)\(', ffi_rust)
c_exports = re.findall(r"^\s*(?:int32_t|void|bool|char\s*\*)\s*(rc_\w+)\s*\(", ios_header, re.M)
require_equal("Rust / C exported symbols", sorted(rust_exports), sorted(c_exports))
require_equal("Exported symbol count", len(c_exports), 14)

# 5. Every rc_* C function invoked by RcBridge.swift must be in the unified 14-symbol set.
swift_calls = sorted(set(re.findall(r"\b(rc_[a-z0-9_]+)\s*\(", swift)))
unknown_calls = sorted(set(swift_calls) - set(c_exports))
require_equal("Unknown rc_* calls in RcBridge.swift", unknown_calls, [])

print(
    f"{len(c_fields)} callback slots (ctx + 5 callbacks), "
    f"{len(c_exports)} unified exports, and {len(swift_calls)} Swift FFI call sites agree"
)
