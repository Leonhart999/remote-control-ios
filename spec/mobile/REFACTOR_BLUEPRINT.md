# 移动端彻底统一重构蓝图（唯一真相源）

分支：`refactor/mobile-unified-core`（基于 `main` `552e636e`，2026-12-26 定稿，由 18 路 Claude Workflow + 36 路 Astra 6.2 Ultra 全量拆解交叉共识产出）

---

## 一、硬约束与不可破坏的 UX 不变量

1. **纯原生 UI 壳**：Android Jetpack Compose / iOS SwiftUI / HarmonyOS ArkUI v2，**禁用 Flutter / WebView / KMP**，不发明跨端 UI DSL。
2. **零屎山、零过度防御、零旧版兼容**：不写假想兼容、不可达边际兜底或内部吞错 `try/catch`；所有电脑/手机/中转一律跑最新版；每次回收代码先做减法审查。
3. **5 条已调优 UX 不变量（绝不回退）**：
   - 悬浮 Dock 固定物理尺寸：`trayHeight = 65dp`、`tileSize = 37.7dp`、`activeDotSize = 3.9dp`（横竖屏比例一致）。
   - HarmonyOS 视觉：`22/30/15` 圆角、`blurCalibration = 0.30`、`HitTestMode.None` 保护（绝不破坏点击穿透）。
   - 全屏胶囊：**旋转画面按钮必须独立放**，绝不收进 `...`。
   - 触控/鼠标切换：**禁用蓝色高亮态**，三端统一非蓝中性高亮（`#F2FFFFFF` / `#FF141519`）。
   - 原生 120fps 局部跟手动画与原生毛玻璃渲染留在各端原生层。
4. **执行纪律**：
   - 主对话框保持空闲，耗时派单/编译/验证全部走后台子代理或 `Monitor`。
   - Astra 默认 `Astra 6.2 Ultra`（不发 6.3）；多批并发时每批 `dispatch-batch` 间隔 **20 秒**；写任务按完整模块划互斥 `write_scope`，不切过碎子目录导致反复 `PLAN_DEVIATION`。
   - 未经用户明确要求不 `git commit` / `git push`；署名只署用户本人，无 AI 署名。

---

## 二、目标三层架构（通用全聚合，不通用切 6 个薄接口）

```text
Layer 3: 纯原生 UI 薄壳（Compose / SwiftUI / ArkUI v2）
  ├─ 订阅低频不可变 UiSnapshot(JSON) + 高频标量/二进制回调
  ├─ 直连 spec/mobile/{tokens,strings}.json 生成的扁平强类型常量（删除 AppStrings / MobileUiSpec 转发壳）
  └─ 保留原生视图树、120fps 局部手势动效、原生毛玻璃渲染
                    ▲  6 个最小平台接口（零业务逻辑 / 零状态机 / 零数学）
Layer 2: 平台适配器（~1.5k–2.5k LOC/端）
  [1] VideoDecoderSurface  [2] AudioOutput      [3] InputImeClock
  [4] HapticsMotor         [5] SystemIoVault    [6] NetLifecycleShell
                    ▲  单一边界：crates/rc-mobile-ffi（14 入口 + 5 回调槽 + 110 行 rc_mobile.h；否决 UniFFI）
Layer 1: Shared Rust Headless Core（crates/rc-mobile，纯 rlib，零 unsafe）
  ├─ engine: lobby/ session/ files.rs easytier.rs doctor.rs updater.rs store.rs
  ├─ media:  media_gate.rs annex_b.rs audio_budget.rs dock_icon.rs
  ├─ input:  gesture/ keyboard/ virtual_kbm/ gamepad/
  ├─ state:  app_state.rs hub_state.rs shell_state.rs control_center.rs
  │          security_policy.rs unlock_policy.rs device_vm.rs file_view.rs onboarding.rs
  └─ policy: tunables.rs clipboard_policy.rs display_spec.rs qr_pairing.rs rpc.rs
```

### 单一参数真源（调参只改两处）
1. **运行时物理/网络/媒体/策略参数 -> `crates/rc-mobile/src/tunables.rs`**：所有超时、重连、关键帧重试（500ms）、在途帧上限（4）、音频水位（80ms）、Vento 曲线、惯性衰减、边缘滚屏、剪贴板限额、防抖间隔。
2. **视觉 Token / 平台覆写 / 文案 / 控制中心菜单序 -> `spec/mobile/{tokens.json, strings.json}` + `tools/gen-mobile-spec.mjs`**：直出扁平强类型常量，CI 门禁 `node tools/gen-mobile-spec.mjs --check`。

### 单一 FFI 契约（`crates/rc-mobile-ffi`，14 入口 + 5 回调槽）
- **控制面 3 入口**：`rc_init(config_json, callbacks_5)`、`rc_dispatch_json(req_json)`（收编全部 ~48 个低频命令，强制 `session_token` 与 `deny_unknown_fields`）、`rc_string_free(ptr)`。
- **零 JSON 热路径 11 入口**：`rc_feed_touch` / `rc_feed_stylus` / `rc_feed_mouse` / `rc_feed_key` / `rc_feed_text` / `rc_feed_gamepad` / `rc_feed_gyro` / `rc_tick_frame`（`#[repr(C)]` 标量输出）/ `rc_ime_event` / `rc_send_clipboard` / `rc_report_media`。
- **5 回调槽**：`on_state_patch` / `on_binary` / `on_cursor_pos` / `on_video_frame` / `on_audio_pcm`。

---

## 三、分波执行清单与实时进度

- **[已完成] Wave 0 & 0B（纯减法止血 + 高优现网真 Bug 根治）**
  - 全部 4 个核心模块收官：`W0-01/04/08/10` + `W0B-01`（iOS 窄屏 KeyBar 退出与在途 Auto-IME 修复、删 5 个死文件，16 文件净删 671 行，XCTest 4/4 + `check-bridge.py` 绿）、`W0B-02`（HarmonyOS 设置页空回调与音量拖动提交修复、清理 `RcUiState` 镜像，12 文件净删 419 行，ArkTS 编译绿）、`W0B-03`（Rust `tunables.rs` 56 行 + `engine.rs` 拆为 `lobby.rs`/`session_audio.rs` 瘦身 2,827 行 + `MobilePlatform` 移除 `retitle_doctor_report`，82/82 测试绿）、`W0B-04`（Android 删队列死锁/getter + 修复 Hub 过期置顶与 Direct 抬手误点，360/360 JVM 绿）。
- **[已完成] Wave 1（Spec 单源化 + 视觉对齐）**
  - 补全 `spec/mobile/{tokens.json, strings.json}`（删死圆角 `16/24/12`，加 `platformOverrides`、控制中心断点/菜单序、210+ 文案），升级 `tools/gen-mobile-spec.mjs` 直出扁平强类型；
  - 彻底删除 `AppStrings.ts` / `RcStrings` / `KbmStrings` 转发壳，三端直连生成常量；
  - 三端全屏胶囊与锁定态统一非蓝中性高亮。
- **[已完成] Wave 2（单一 FFI `crates/rc-mobile-ffi` + 接通孤儿模块）**
  - 接通 `clipboard_policy.rs`（顺治 Android/iOS `A→B→A` 指纹误抑制）与 `display_spec.rs`、统一 `qr_pairing.rs`；
  - 建立 `crates/rc-mobile-ffi`（14 入口 + 5 回调槽 + `rc_mobile.h`），三端桥接全量迁移完毕（`rc-android` 1478->576 行、`rc-ios` / `rc-ohos` 瘦身为薄导出、删 `NativeEventMap.ts` 与 `bridge.cpp` 手写 JSON），全仓净删 7,468 行；
  - 离线全绿：Rust 133/133、Android 362/362、HarmonyOS 357/357（31 文件全通）、iOS `check-bridge.py` PASS。
- **[进行中] Wave 3（输入与媒体物理核下沉）**
  - `media/{media_gate,annex_b,dock_icon}`、`input/gesture/*`（统一 260ms 滚轮/多指仲裁/Vento/惯性）、`input/keyboard/*`（显式 `MorphImeMode` + 统一修饰键 reducer + 修鸿蒙预编辑误发拼音）、`input/virtual_kbm/*`（修鸿蒙空白轻点累积与灵敏度误禁用）、`input/gamepad/*`（修槽 0 清零）全部迁入 Rust；
  - Android `GlVideoSurfaceView.kt` 瘦身（1,878 -> ~180 极简 OES）；补齐 OHOS `onFirstFrame` 并删 `getMediaStats` 轮询；删三端 ~10k 重复单测。
- **[待执行] Wave 4（应用与 UI 状态机收口 + 控制中心减半）**
  - `app_state` / `hub_state` / `shell_state` / `control_center` / `security_policy` / `unlock_policy`（顺治 iOS 自动解锁列错设备）/ `device_vm` / `file_view`（顺治 iOS 文件首页漏最新一条 & 同批照片仅首张入相册）/ `store.rs` 偏好持久化迁入 Rust；
  - 三端 Store 瘦身至 ~350–500 行纯响应式薄壳，控制中心 11.6k -> ~5.7k，删 `OnboardingGuide` 1,550 行手写 Canvas 循环。