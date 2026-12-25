# Mobile Three-Platform Unification Plan (Android / iOS / HarmonyOS)

> Single source of truth for goals, hard constraints, wave status, and verification baselines. Re-read after any context compaction.

## Hard Constraints (Non-Negotiable)
1. **Native UI shells only**: Keep Jetpack Compose (Android), SwiftUI (iOS), and ArkUI v2 (HarmonyOS). Explicitly reject Flutter / WebView / KMP.
2. **Preserve tuned UX**: Do NOT break already-tuned Android or HarmonyOS v2 visual/interaction behavior. Small platform-native touches are allowed (e.g., HarmonyOS `22/30/15` radii, fixed `65dp / 37.7dp` macOS 26 Tahoe Dock).
3. **Surgical changes & subtractive review**: Minimal diff for the goal; zero defensive bloat, zero unreachable edge-case fallbacks, zero speculative compat layers, zero over-engineered toolchains. Fail-fast on internal contract violations.
4. **Cross-model review**: After each wave lands, run independent subtractive review (Astra 6.2 Ultra / read-only reviewer) and reject any defensive bloat suggestions.
5. **No git commit/push** unless the user explicitly asks.
6. **Ignore Grok** completely.
7. **Windows host toolchain**:
   - Gradle 9.8.1: `/c/Users/Peter/.gradle/wrapper/dists/gradle-9.8.1-bin/a2l6ltp3k1vth6lwipzm5p2jp/gradle-9.8.1/bin/gradle`
   - ADB: `/d/Desktop/Tools/Linux Tools/platform-tools/adb` (filter out duplicate ` (2).` mDNS serials)
   - Rust tests: `cargo test --locked --config 'profile.test.package.rc-mobile.debug=1' -p rc-mobile --lib` (and workspace crate checks)
   - Spec check: `node tools/gen-mobile-spec.mjs --check`
   - HarmonyOS Node tests: `(cd apps/rc-harmonyos && node tests/wave-gate.mjs tests/ui/HubLayout.test.ts)`
   - iOS: No Xcode on Windows; verify statically + `project.yml` + parity tests.

## Architecture (3 Layers)
1. **Rust shared core (`crates/rc-mobile` + thin `rc-cabi`)**: Business rules, pure layout/policy/state logic, and unified JSON RPC control plane; keep hot-path video/audio/input FFI zero-copy direct.
2. **Spec + zero-dep Node codegen (`spec/mobile/{tokens,strings}.json` -> `tools/gen-mobile-spec.mjs`)**: Generates `MobileUiSpec.kt`, `MobileUiSpec.swift`, `MobileUiSpec.ts` with `--check` drift gate.
3. **Thin native UI shells**: Compose / SwiftUI / ArkUI consume generated tokens/strings and Rust core.

## Wave Checklist

### Wave 1 — Foundation & Pilot (DONE)
- [x] Phase 0: Delete 22 unreachable HarmonyOS v1 files; inline `EntryAbility.ets` language sync; update `PARITY_MAP.md`.
- [x] Phase 1A: Create `spec/mobile/{tokens,strings}.json` + `tools/gen-mobile-spec.mjs` (`--check`).
- [x] Phase 1B: Wire Android, iOS, HarmonyOS v2 to generated `MobileUiSpec.{kt,swift,ts}` (Dock `65/37.7`, theme colors, gesture thresholds, 26 pilot strings).
- [x] Phase 1C: Add `crates/rc-mobile/src/{display_spec,clipboard_policy,rpc}.rs` (75/75 tests pass).
- [x] Cross-model subtractive review + fixes + real-device Android build & install (`PFEM10`).

### Wave 2 — Core Logic Consolidation & Full Shared Strings (DONE)
- [x] Expand `spec/mobile/tokens.json` (+33 fields: `hubLayout`, `displaySpec`, `gesture`) and `spec/mobile/strings.json` (26 → 236 active cross-platform keys; trimmed unused `devices.action.connect`).
- [x] Regenerate `MobileUiSpec.{kt,swift,ts}` (`node tools/gen-mobile-spec.mjs --check` passes) and wire Android (`AppStrings.kt`, `HubLayout.kt`, `TouchGestureLogic.kt`, `Models.kt`), HarmonyOS v2 (`AppStrings.ts`, `HubLayout.ts`, `TouchGestureLogic.ts`, `Models.ts`), and iOS (`HubLayout.swift`, `TouchGestureLogic.swift`, `VirtualDisplaySpec.swift`, `DevicesView.swift`, `SettingsSheet.swift`, `CreateVirtualDisplaySheet.swift`, `SessionControlCenter.swift`).
- [x] Cross-model subtractive review via Astra 6.2 Ultra (4 dimensions) + fixed verified defects & deleted dead code (`HubLayout.ts` unused Dock scaling, `AppStrings.kt` dead `incomingAskTitleFmt`, `SessionControlCenter.swift` English privacy/Native labels).

### Wave 3 — Thin FFI (`ffi_common`) & Unified Control-Plane RPC (DONE)
- [x] Extract shared `crates/rc-mobile/src/ffi_common.rs` (`ffi_guard`, C-string/clamp helpers, `pcm_le_bytes_to_i16`, `unpack_touch_words`, `retitle_doctor_report`) and deduplicate `rc-android`, `rc-ios`, and `rc-ohos` while keeping video/audio/input hot paths zero-copy direct.
- [x] Expose unified JSON RPC dispatch (`dispatchJson` / `rc_dispatch_json` / `rc_ohos_dispatch_json`) across Rust crates, C headers (`rc_core.h`, `rc_ohos.h`), and native bridges (`RcNative.kt`, `RcBridge.swift`, `bridge.cpp`/`Index.d.ts`). Note: business call sites retain existing direct methods and can migrate onto `dispatchJson` incrementally; native `.so`/`.a` archives rebuild during platform native packaging.
- [x] Fixed Astra 6.2 Ultra R01 real Rust defects: `rc-ohos` empty touch-cancel frame handling (`len == 0` -> `&[]`) and `rc-android` `jstr` Java MUTF-8/CESU-8 emoji decoding (`String::from`).
- [x] Final verification: Rust tests across all 4 mobile crates, `gen-mobile-spec --check`, HarmonyOS `HubLayout.test.ts` (13/13), Android Gradle `:app:assembleDebug :app:testDebugUnitTest`, and real-device ADB install on `PFEM10` & `PLG110`.

### Wave 4 — Cross-Platform RPC Migration & Real-Device Verification (DONE)
- [x] **Android (`W4-T1`)**: Migrated 6 equivalent `RcNative.kt` wrappers to `dispatchJson` (`rename_device`, `set_remember_monitor_dpi`, `set_auto_privacy`, `forget_device`, `respond_remember` x2); wired `RemoteKeyboard.kt` `380L` to `MobileUiTokens.Gesture.modifierLockWindowMs`. Rebuilt `librc_android.so` via `cargo ndk`, passed `:app:testDebugUnitTest` (350/350), installed Debug APK on `PFEM10` & `PLG110`.
- [x] **HarmonyOS (`W4-T2`)**: Migrated 7 `RcAppStore.ets` call sites across 6 ops to `dispatchControl` -> `RcNative.dispatchJson`; wired `RemoteKeyboardLogic.ts` `380` to `MobileUiTokens.gesture.modifierLockWindowMs`. Rebuilt `rc-ohos` (`aarch64-unknown-linux-ohos`, `ohos-fast` -> `librc_core.a` with `rc_ohos_dispatch_json`), built signed Debug HAP (`hvigorw assembleHap`, `build-profile.json5` restored clean), installed & launched on Mini Pad (`192.168.1.146:12345`).
- [x] **iOS (`W4-T3`)**: Migrated 8 low-frequency ops in `RcBridge.swift` + `AppModel.swift` to `dispatchJson`; wired `ModifierLatch.swift` `380` to `MobileUiTokens.Gesture.modifierLockWindowMs`. Verified `check-bridge.py` (36 callbacks, 77 exports).
- [x] **Rust RPC Expansion (`W4-T4`)**: Expanded `crates/rc-mobile/src/rpc.rs` from 8 → 15 commands (added `remember_device`, `cancel_remember`, `retry_device`, `set_device_name`, `set_language`, `set_primary_relay`, `set_lock_on_disconnect`); `cargo test -p rc-mobile --lib` 81/81 PASS.

### Wave 5 — Remaining RPC Migration & Legacy FFI Cleanup (DONE)
- [x] **Android (`W5-T1`)**: Migrated 6 equivalent ops (`nativeSetDeviceName`, `nativeSetPrimaryRelay`, `nativeSetLockOnDisconnect`, `nativeRememberDevice`, `nativeCancelRemember`, `nativeRetryDevice`) to `dispatchJson` in `RcNative.kt`; preserved `nativeSetLanguage` (pre-init). Deleted 12 superseded JNI exports in `crates/rc-android/src/lib.rs` (58 remaining `external fun` / JNI symbols verified 1:1). Rebuilt `librc_android.so` via `cargo ndk`, passed `:app:testDebugUnitTest` (350/350), installed & launched `remote-control-debug.apk` on `PFEM10` & `PLG110`.
- [x] **HarmonyOS (`W5-T2`)**: Migrated 7 equivalent ops in `RcAppStore.ets` to `dispatchControl` -> `RcNative.dispatchJson`; preserved `setLanguage` (pre-init), `focusWindowForPreview` (u64 HWND string bridge), `triggerScan`, `sendLockOnDisconnect`. Deleted 13 superseded C-ABI / N-API exports across `crates/rc-ohos/src/lib.rs`, `bridge.cpp`, `rc_ohos.h`, and `Index.d.ts`. Rebuilt `librc_core.a` (`ohos-fast`, `llvm-nm` confirms only `rc_ohos_dispatch_json` exported), passed `wave-gate.mjs` (45/45) + `CompileArkTS`, built signed Debug HAP (`build-profile.json5` restored clean), installed & launched on Mini Pad (`192.168.1.146:12345`).
- [x] **iOS (`W5-T3`)**: Migrated 6 equivalent ops (`setDeviceName`, `setPrimaryRelay`, `setLockOnDisconnect`, `remember`, `cancelRemember`, `retry`) to `dispatchJson` in `RcBridge.swift` / `Models.swift`; preserved `rc_set_language` (pre-init) and `rc_focus_window_for_preview`. Deleted 13 superseded `rc_*` C-ABI exports across `crates/rc-ios/src/lib.rs` and `rc_core.h`. Verified `cargo test -p rc-ios` (6/6) and `check-bridge.py` (36 callback fields, 64 exported symbols, 63/63 Swift calls resolved).

### Wave 6 — Control Center Parity, Capsule Fixes & Cross-Platform Cleanup (DONE)
- [x] **Spec (`tokens.json` + `strings.json` + `gen-mobile-spec.mjs`)**: Added 35-field `controlCenter` layout/spacing token section (Android baseline) and 5 shared string keys (`session.ccNativeTouch`, `session.ccFiles`, `session.ccClipboard`, `devices.action.requestRemember`, `devices.action.cancelRemember`), regenerated `MobileUiSpec.{kt,swift,ts}` (`--check` PASS).
- [x] **Android (`W6-T1`)**: Wired `FullscreenControlCenter.kt` to `MobileUiTokens.ControlCenter.*` (35/35 exact dp parity) and new shared strings; fixed free-float capsule auto-hide bug in `FullscreenToolbar.kt`; fixed low-bitrate `0.0 Mbps` display (`1..999` -> integer `kbps`); deleted dead `QualityFpsPresets`/`QualityResPresets` in `DesignSystem.kt` and duplicate virtual-display range check in `VirtualDisplayUi.kt`. Verified `:app:testDebugUnitTest` (353/353) and installed Debug APK on `PFEM10` & `PLG110`.
- [x] **HarmonyOS (`W6-T2`)**: Aligned `FullscreenControlCenter.ets` root dual-column height (`368/408`), outer padding, `controlCenter` tokens (35/35), removed left-column `Blank()` (audio card fills remaining height with `SpaceBetween`), removed extra nav card `padding(4)` and aligned inset dividers (`50/44`), aligned audio barHeight (`34/36`) and file card height (`52/54/56/58`), replaced 5 mismatched icons with SDK-verified `sys.symbol.*` (`slider_horizontal_2`, `questionmark_circle`, `close_sidebar`, `text_clipboard`, `arrow_up`+`arrow_down`), added 3.9% outer scrim and aligned root panel frosted tint; fixed privacy mode highlight (host-reported when ON), duplicate `lock_on_disconnect` send, low-bitrate `kbps` display, and deleted dead quality preset tables. Verified `CompileArkTS`, `wave-gate.mjs` (45/45), signed Debug HAP (`build-profile.json5` restored clean), installed & launched on Mini Pad (`192.168.1.146:12345`).
- [x] **iOS (`W6-T3`)**: Wired `SessionControlCenter.swift` to `MobileUiTokens.ControlCenter.*` and shared strings; fixed P1 `capsuleEdgeAutoHide` key mismatch, P2 free-float auto-hide heuristic, P2 2-tap keyboard IME focus, P2 first-launch portrait-bottom/landscape-left default orientation, and P2 English localization gaps across `SessionToolbar.swift`, `DeviceMenuItems.swift`, `AddDeviceSheet.swift`, `PairingScannerSheet.swift`, `NoDisplayHintContent.swift`, and `SettingsSheet.swift`. Verified Swift 6.4 `-parse` (9/9), WASI assertions (15/15), and `check-bridge.py` (36/64).

### Wave 6B — Control Center Natural Height & Capsule Touch Toggle Cleanup (DONE)
- [x] **Spec (`tokens.json` + `gen-mobile-spec.mjs`)**: Added 5 `controlCenter` tokens (`dualMaxHeight: 408`, `singleMaxHeight: 680`, `audioCardGap: 10`, `sliderHeight: 34`, `sliderHeightTablet: 36`) and regenerated `MobileUiSpec.{kt,swift,ts}` (`--check` PASS).
- [x] **Root Natural Content Height (`W6B-T1/T2/T3`)**: Removed forced `368/408` + `weight(1)`/`layoutWeight(1)` + `SpaceBetween` stretching on Control Center dual-column Root across Android (`FullscreenControlCenter.kt`), HarmonyOS (`FullscreenControlCenter.ets`), and iOS (`SessionControlCenter.swift`, `ViewThatFits`), bounding Root by `dualMaxHeight` with vertical scroll on short viewports while keeping all 11 subpages bounded.
- [x] **Capsule Touch/Mouse Toggle**: Removed blue active highlight when switching to Direct touch mode across HarmonyOS (`FullscreenToolbar.ets`), Android (`FullscreenToolbar.kt`), and iOS (`SessionToolbar.swift`) so the button only switches icons cleanly.
- [x] **Real-Device Verification**: Built & installed signed Debug HAP on HarmonyOS Mini Pad (`192.168.1.146:12345`, `build-profile.json5` restored clean) and Debug APK (`:app:assembleDebug`) on OPPO `PFEM10` & `PLG110`.
