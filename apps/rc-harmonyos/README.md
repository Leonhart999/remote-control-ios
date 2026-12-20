# HarmonyOS NEXT · Remote Control

面向手机和平板的 ARM64 主控端。上游基线为 v1.3.6 之后的 `bf7213f`。使用 ArkUI、Scan Kit、XComponent、AVCodec 和 OHAudio。配对、设备身份、传输、远程输入和 Opus 解码均经过 `rc-mobile`。`rc-ios` 在这里仅作为 Rust C ABI 静态库使用，不链接 Apple SDK；鸿蒙专用的 HEVC 能力接口只在 `target_env = "ohos"` 下编译。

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
- **会话**：点击 Connect 后按照主机策略等待授权。视频使用 AVCodec 解码至 XComponent，按比例适配窗口；不支持 HEVC 时协商 H.264。显示器按钮按主机返回的索引切换。点击 Disconnect 或系统返回键结束会话。
- **输入**：单指点击和拖动对应鼠标左键，支持外接鼠标、常用 PC 键位及滚轮；工具栏提供右键、滚动和常用按键。Text 输入框可用系统中文输入法，Type 发送已确认文本。尚不支持原生多点触控或游戏相对鼠标。
- **音频和剪贴板**：播放主机音频，支持静音切换。Copy to PC 将输入框文本发送到远端剪贴板。收到远端文本后需点击 Copy remote text 才写入本机。不会主动读取本机剪贴板。暂不处理图片剪贴板。

## 测试

用 Node.js 24 运行 `node --test tests/*.test.mjs`。设置 `RC_LOOPBACK=1` 可增加一次对本机 Windows 主机 `127.0.0.1:47821` 的匿名发现协议测试，本机需开启局域网可见。该测试只验证主机协议，应用实际使用 Rust 发现逻辑，不使用测试目录的参考解码器。

宿主机媒体管线压力测试见 `tests/media-stress.cpp`，可使用宿主机 C++ 编译器配合 `$OHOS_NDK_HOME/sysroot/usr/include`、`-Ientry/src/main/cpp` 和 `-I../../crates/rc-ios/include` 链接 `entry/src/main/cpp/media.cpp` 编译运行，验证 1000 次会话循环、10000 次并发音视频提交、100 次前后台暂停恢复、旧 Surface 忽略与 OHAudio 中断/错误恢复。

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
