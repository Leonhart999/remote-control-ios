# HarmonyOS NEXT · Remote Control

当前鸿蒙开发版为 **0.5.0（versionCode 4）**，面向手机、平板和可折叠设备。基于 `bbe7b98` 的 0.2.0 客户端开发，尚非正式发布。ArkUI 负责交互和系统集成，XComponent / AVCodec 显示远端桌面，OHAudio 处理播放和用户主动开启的采集。配对、会话、文件收发与音频编解码复用 Rust 引擎；`rc-ios` 在这里是 C ABI 静态库，不链接 Apple SDK。

**升级前请注意**：自动弹出系统输入法和麦克风上行需要配套的新 Windows 主机。旧主机仍可使用普通点击、手动键盘和已有下行音频。鸿蒙端升级会迁移设备身份和已保存的凭据，不要在迁移后直接降级到只认识明文文件的客户端，也不要通过清除数据解决启动错误。

## 调试构建

在 DevEco Studio 中打开本目录。也可使用 Windows Command Line Tools 6.1.0.830、HarmonyOS 6.1.0 SDK（API 23）、JDK 17、Python 3.12 和 Rust 1.100.1。最低兼容级别为 API 12，设备 ABI 为 `arm64-v8a`。以下是 PowerShell 调试流程，先把 `CLT` 设为解压后的 `command-line-tools` 目录，确保 Cargo 和 JDK 可用。

```powershell
$env:DEVECO_SDK_HOME = "$env:CLT/sdk"
$env:OHOS_NDK_HOME = "$env:DEVECO_SDK_HOME/default/openharmony/native"
$env:Path = "$env:CLT/bin;$env:CLT/tool/node;$env:Path"
rustup target add aarch64-unknown-linux-ohos
python -I scripts/build-core.py
ohpm.bat install
hvigorw.bat --mode module -p module=entry@default -p product=default -p buildMode=debug assembleHap --no-daemon
python -I scripts/check-hap.py entry/build/default/outputs/default/entry-default-unsigned.hap
```

Windows x86_64 模拟器使用独立的 `emulator` 产品。首次构建同样需要先运行上面的环境配置和 `ohpm.bat install`，然后执行：

```powershell
rustup target add x86_64-unknown-linux-ohos
python -I scripts/build-core.py --abi x86_64
hvigorw.bat --mode module -p module=entry@default -p product=emulator -p buildMode=debug assembleHap --no-daemon
python -I scripts/check-hap.py --abi x86_64 entry/build/emulator/outputs/default/entry-default-unsigned.hap
```

模拟器需要单独在 DevEco Studio 的 Device Manager 中创建，使用与目标 ABI 匹配的镜像。首次启动、用户协议和账号登录需在本机完成。模拟器不替代真机扫码、硬件解码和物理键鼠测试。

构建 `release` HAP 前，先运行 `python -I scripts/build-core.py --profile ios-dist`（该 profile 保留静态库符号供链接器使用），再将 `-p buildMode=release` 传给 `hvigorw.bat`。

Rust 代码、锁文件或 NDK 变更后需重新运行 `build-core.py`，否则可能链接旧库。不要把构建输出、个人证书、签名配置和设备身份文件提交到仓库。未签名 HAP 不等于可直接安装的正式包；真机调试需在本机完成签名并授权 HDC。

## 功能与限制

- **设备**：引擎自动发现局域网设备，Refresh 手动刷新。支持记住请求、同意、拒绝、取消、重试与移除。局域网发现不代表已获远控授权。
- **配对**：粘贴单个 `rc1…` 或 `rcr1…`，也可用 Scan QR 从相机或相册识别。扫描后需要手动确认，最终有效性由 Rust 校验。自建中转支持首选、恢复自动和移除。Relay only 只影响下一次连接。
- **会话**：点击连接后按主机策略等待授权。支持窗口概览、多显示器、虚拟显示、分辨率与帧率设置。视频优先使用可用的 HEVC 硬解，否则协商 H.264。可在控制中心调整主机和本地音量。无损播放按首选输出设备的公共采样率上限协商（44.1 / 48 / 88.2 / 96 kHz），无法查询时使用 48 kHz，Opus 仍为 48 kHz。
- **键盘和触控**：支持触控板、直接触摸及主机协商的原生多点触控。全屏点「键盘 → 全键盘」使用 PC / Mac 布局；`123` 切数字区，点一次修饰键粘滞，快速双击锁定。Windows 主机可在触摸单击后用 UI Automation 判断可编辑焦点，不读取字段内容；密码框、只读、隐私屏、过期响应和手动关闭的相同字段不会自动弹出输入法。
- **外设**：API 15+ 优先使用鼠标原始增量、手柄轴和手写笔悬停；API 22+ 获焦窗口可点锁定按钮再左击画面，按 Esc 或点解除退出。缺少权限或原始增量时仅做窗口内相对移动。实体手柄最多四个槽位，轴能力取决于系统投递，API 23+ 可使用 RX/RY；不保证实体手柄振动回传。支持压力、倾角和橡皮擦，API 19+ 按 Pen Kit 能力启用笔身双击和轻捏，旧设备使用屏幕按钮。
- **虚拟键鼠**：控制中心打开「虚拟键鼠 → 编辑」，拖动控件，点按改绑定、大小或删除。支持组合键、轮盘、连发、横竖屏布局和陀螺仪瞄准。导入 Android v2 JSON（最多 32 KiB）先预览，保存才替换自定义布局，预设不变。导出可复制 JSON，系统拒绝自动读剪贴板时可在输入框手动粘贴。
- **预览和折叠**：支持时，控制中心可将当前视频表面放入系统画中画，不建立第二条会话。预览不接收远程输入、不自动解锁、不同步剪贴板、不采音。半折全屏且有可识别的单根横折痕时，桌面显示在上半屏，下半屏可在触控板、手写板和键盘间切换；其他窗口保留普通布局。设置中的「实时玻璃效果」可关闭，改用不透明面板。
- **文件和分享**：通过文件/相册选择器或系统分享接收单批最多 20 个文件，或最多 64 KiB 的 UTF-8 文本、链接。系统分享须预览、选择在线电脑并点发送，外部调用不能指定目标。文件先暂存到应用缓存，失败、取消或任务结束后清理本批暂存文件。接收文件需逐项另存；接收文本可复制或关闭。会话剪贴板同步可在控制中心关闭；本机读取受系统权限限制，支持收到远端文本和 PNG。
- **后台**：仅当已连接或有排队、传输中的任务时向系统申请 `dataTransfer`，系统可能显示持续任务通知。普通后台暂停音视频和输入，最多保留 180 秒；会话断开且传输结束时提前释放。系统拒绝或提前终止时请保持应用在前台。画中画预览按仍可见处理。

### 身份与解锁凭据

设备身份种子和解锁保险库分别使用 HUKS 管理的非导出 AES-256-GCM 密钥（CE / ECE），不共用别名。升级时检查旧的 `device.key`、`device.key.tmp` 和 `rc_unlock_vault.entries_v1`。加密文件写入、同步、回读验证并发布成功后才移除相应旧明文。解封失败、密钥缺失、记录冲突或已有联系人却缺少身份时不会自动生成替代身份。请先解锁本机后重试，不要删除文件或卸载重装。

HUKS 保护的是落盘内容，启动时引擎仍需在内存中使用身份种子。手动解锁的「加密保存凭据」默认关闭；仅在用户选择保存且主机明确报告本次解锁成功后写入。设置中可为自动解锁启用本机指纹、人脸或锁屏密码确认。这是发送前的应用层验证，不是把 HUKS 密钥绑定到认证令牌。

### 双向音频（配套 Windows 主机）

本机主机默认不接收麦克风。使用本次源码构建的调试主机，在 Windows PowerShell 中列出播放端点，然后选择 **一种** 启动方式。先退出原有主机或大厅，避免重复运行。不要把示例里的占位符直接作为设备 ID。

```powershell
.\remote-control.exe microphone-outputs
.\remote-control.exe host --microphone-output "<ENDPOINT_ID>"
# 或使用运行本地节点的大厅
.\remote-control.exe lobby --microphone-output "<ENDPOINT_ID>"
```

仅授权的非只读主会话支持，后台服务、预览、分离子窗和未选择输出的主机不支持。手机全屏打开「控制中心 → 音频 → 将麦克风声音发送到电脑」，主动授予本次所需的系统权限，等待主机确认；只有显示「麦克风传输中」才开始采集。可随时点红色按钮停止。退后台、进入画中画、回概览、远端锁屏、断线或采集被中断时停止，不自动重开。

上行采用 48 kHz 单声道、20 ms 一帧的 Opus，复用授权会话的加密 QUIC 数据报，支持直连和自建中继，不经公共会合中继发送音频。不另开端口，不运行单独的 RC-Mic。Windows 仅向指定 WASAPI **播放端点**输出，不回退到默认设备。若要供会议软件作为输入，需要已有的虚拟音频驱动：主机选择驱动的播放端，会议软件选择对应的录音端。建议使用耳机避免回声。

## 测试

用 Node.js 24 运行 `node --test tests/*.test.mjs`。设置 `RC_LOOPBACK=1` 可增加一次对本机 Windows 主机 `127.0.0.1:47821` 的匿名发现协议测试，本机需开启局域网可见。该测试只验证主机协议，应用实际使用 Rust 发现逻辑，不使用测试目录的参考解码器。

若需要 EasyTier，构建前将可信的匹配架构插件放在 `entry/libs/<abi>/librc_easytier.so`。该目录不随 Git 分发。`check-hap.py` 会检查包中是否混有其他架构的动态库；传入 `--require-easytier` 可同时要求插件存在并核验导出符号。调试包可追加 `--check-debug-features`，静态核对分享入口、后台模式、仅使用时可用的麦克风权限和 ArkTS / 原生 API 标记。该检查不用于混淆后的发布包，也不能替代运行时验证。

设置 `OHOS_NDK_HOME`，使宿主 `clang++`（含 ASan）可用，运行 `python -I scripts/test-native.py`。三个宿主替身测试覆盖媒体压力（1000 次会话、10000 次并发提交、100 次前后台切换）、渲染采样率错配、采集门控、设备中断与不规则回调分帧；不操作真实录音设备。

在仓库根目录执行以下调试验证。`rc-viewer` 使用本机直连，`rc-mobile/relay-tests` 额外启动仅绑定 `127.0.0.1` 的临时 `rc-relay`，使用合成身份、禁用直连，验证输入消息、上行 Opus 解码、同会话下行 PCM 回调和退后台停采。两项测试都不打开音频设备；正常移动端构建不启用中继服务。最后两条在 Windows 上运行，可另用 `--help` 核对 CLI，无须启动主机或打开端点。

```sh
cargo test --locked -p rc-proto -p rc-audio -p rc-mobile -p rc-viewer --lib --features rc-mobile/relay-tests
cargo test --locked -p remote-control --bin remote-control -- ime_target microphone relative_mouse
cargo build --locked -p remote-control --bin remote-control
```

[HarmonyOS checks](../../.github/workflows/harmonyos.yml) 的普通任务在 GitHub 托管环境检查 Node、共享 Rust 逻辑、麦克风分帧和 Windows 主机。两架构 HAP 构建仅在受保护分支或标签上手动选择 `sdk_build`，需为 `harmonyos-sdk` 环境配置审批，准备带 `harmonyos-sdk-23` 标签的可信 Linux runner，预装已授权的 SDK、CLT、Rust 及两个 OHOS target、Python、Clang/ASan 和 JDK。工作流不签名、不发布。

### 模拟器压力测试

- `crates/rc-viewer/examples/ohos_loss_loopback.rs` 用两个仅绑定本机地址的 iroh 节点，运行 3 组各 600 帧的合成数据。可在仓库根目录用 `cargo run -p rc-viewer --example ohos_loss_loopback` 检查基线。鸿蒙专用补包策略仅在 OHOS 目标生效；在模拟器应从带 INTERNET 和 GET_NETWORK_INFO 权限的独立测试 HAP 工作线程调用 `run_loopback()`，不要用没有网络权限的 shell 进程。日志标签为 `RCBench`。`omitted` 是主动省略的原始分片，`delivered` 是完成重排的帧数，不能混用。
- `tests/emulator-video.cpp` 是独立视频测试 HAP 的 N-API 入口，替换测试工程中的 `bridge.cpp`，链接原始 `media.cpp`、`libnative_image.so`、`libhilog_ndk.z.so` 及原媒体依赖，不链接产品 Rust 桥。测试工程使用独立包名。在 ASM 源中以 `.global clip_start, clip_end` 导出两个标签，在其间用 `.incbin` 嵌入下面命令生成的 H.264 裸流。从测试页调用一次 `entry.run()`，按 `RCBench` 标签查看 1、4、8、10 帧突发时的 Surface 输出和间隔。`result=1` 表示未收齐或媒体错误，`2/3/4` 分别表示输入格式、Surface 创建、无有效输出间隔。测试只统计关键帧请求，不即时生成新 IDR。

```sh
ffmpeg -f lavfi -i testsrc2=size=1920x1080:rate=60 -frames:v 120 -c:v libx264 -preset veryfast -tune zerolatency -threads 4 -b:v 12M -maxrate 15M -bufsize 6M -x264-params aud=1:keyint=60:min-keyint=60:scenecut=0:repeat-headers=1 -f h264 1080.h264
```

两项测试相互独立，不是从真实主机到屏幕的端到端测试。测试入口、合成素材和测试 HAP 不应加入客户端包。

真机验收清单（需另行执行）：

1. 手机、平板分别检查浅色、深色、大字体、横竖屏、分屏；测试扫码取消、相册、错误码、过期码、正常配对、重启后联系人和手动忘记。
2. 验证主机拒绝、同意、离线、LAN 直连、中转、切换 Wi-Fi。确认首帧、H.264 / HEVC、动态调整分辨率、主副屏切换，连续连接和断开至少 20 次。
3. 验证边缘点击、拖动、外接鼠标滚轮、组合键、中文和表情；按住修饰键切后台、切显示器或断线后不能卡键。确认本地剪贴板不会被静默覆盖。
4. 持续播放音视频至少 30 分钟，检查画面延迟、声道、静音、来电及前后台恢复。分别测试短时返回、超过 3 分钟返回、锁屏和远端主动断开。记录实际机型和系统版本，不记录配对码或剪贴板内容。
5. 用独立测试身份从旧版升级，重启后检查设备 ID 与配对关系不变。用合成凭据验证手动保存、UserAuth 取消、锁屏后读取失败和忘记设备。不用正式账号反复尝试解锁，不在日志中写入 PIN、密钥或完整 ID。
6. 在新旧 Windows 主机上分别单击文本框、密码框和无焦点区域，测试手动收起后抑制重开。检查 PC / Mac 全键盘、数字区、锁定修饰键、实体手柄热拔插、指针锁定和 Esc、笔悬停和笔身手势。检查虚拟键鼠的横竖屏拖动、保存、JSON 往返、非法输入拒绝、陀螺仪旋转及失焦停止。
7. 从相册、文件管理器、浏览器分别冷启动和热启动分享，核对预览、取消、断线、重试、多文件另存、文本回执和后台通知消失。测试画中画返回、关闭、断线和远端锁屏；在横向折叠、竖折、分屏之间切换，检查折痕避让、输入释放和实时玻璃开关。
8. 先用不支持上行及未指定输出的主机验证不能采音；再用明确授权的测试主机，分别经直连和自建中继验证拒绝授权、拒绝接收、主动开启、停止、设备拔出、锁屏、换网、后台和重连。确认会话退出后系统录音指示消失。检查 Windows 指定播放端的实际声音；如已有虚拟音频驱动，另测会议软件的录音端。
