# HarmonyOS Entrypoints & Platform Exceptions

## Entrypoints

- Ability & window lifecycle: `entry/src/main/ets/entryability/EntryAbility.ets`
- Page host: `entry/src/main/ets/pages/Index.ets`
- Active ArkTS application: `entry/src/main/ets/v2/` (`AppRoot.ets`, `ui/`, `state/`, `input/`, `model/`, `update/`, `nativebridge/`)
- Native C++/N-API bridge: `entry/src/main/cpp/*` (`libentry.so`)
- Unit tests: `tests/<pkg>/<Stem>.test.ts`

## Platform Capability Exceptions

| Category | Item | HarmonyOS Disposition |
| --- | --- | --- |
| Native layer | `AudioPlayer`, `VideoDecoder`, `GlVideoSurfaceView`, `RcNative` | Implemented in C++/N-API (`entry/src/main/cpp/*`) behind `libentry.so`. |
| `EntryAbility.ets` | System intents & app storage sync | External share intents (`sendData` / `sendMultipleData`) deferred; theme/language boot sync writes directly to `AppStorage` keys read by `v2/state/WindowEnvStore.ets`. |
| Platform-specific features | `EasyTierPluginInstaller`, `AppUpdater`, `HevcProbe` | Not used on HarmonyOS (`librc_easytier.so` is bundled in the signed HAP and loaded via `dlopen`; self-update and MediaCodec probe are Android-specific). |
| SDK API gates | `KeyboardAvoidMode.NONE` (API 14+), `onAxisEvent` (API 17+), `Scroll.fadingEdge` (API 14+) | Guard against target HarmonyOS SDK API level before enabling in `.ets` views. |

## Verification Commands

- Single / explicit test suites: `node tests/wave-gate.mjs tests/ui/HubLayout.test.ts` (pass explicit `tests/<pkg>/*.test.ts` paths inside `apps/rc-harmonyos`)
- Wave 0 baseline subset (6 files): `node tests/wave-gate.mjs --wave all` (run inside `apps/rc-harmonyos`)
- Build check: Hvigor build for `.ets` and API-gated changes
