package com.rc.android.ui

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import com.rc.android.input.KBM_MAX_CONTROLS
import com.rc.android.input.KBM_MAX_SHARE_BYTES
import com.rc.android.input.KbmImportErrorCode
import com.rc.android.input.KbmStrings
import com.rc.android.model.AppLanguage
import com.rc.android.model.MonitorInfo
import java.util.Locale

@Immutable
data class RcStrings(
    val isEn: Boolean,

    // Common
    val back: String,
    val close: String,
    val cancel: String,
    val confirm: String,
    val retry: String,
    val settings: String,
    val rotateScreen: String,
    val savedTick: String,

    // Settings
    val secAppearance: String,
    val themeTitle: String,
    val themeSystem: String,
    val themeLight: String,
    val themeDark: String,
    val glassTranslucencyTitle: String,
    val glassBlurTitle: String,
    val langTitle: String,
    val langSystem: String,
    val langZh: String,
    val langEn: String,
    val secThisDevice: String,
    val deviceNameLabel: String,
    val deviceIdLabel: String,
    val copyBtn: String,
    val copiedTick: String,
    val deviceNameFootnote: String,
    val secPrimaryRelay: String,
    val relayAuto: String,
    val relayPrimaryFootnote: String,
    val relayAutoFootnote: String,
    val secNetwork: String,
    val netCheckTitle: String,
    val netCheckIdle: String,
    val netCheckRunning: String,
    val netCheckFailedPrefix: String,
    val netCheckStart: String,
    val netCheckBusy: String,
    val netCheckExpand: String,
    val netCheckCollapse: String,
    val netCheckRetest: String,
    val netCheckCopyReport: String,
    val netCheckFootnote: String,
    val secAbout: String,
    val updIdle: String,
    val updChecking: String,
    val updUpToDate: String,
    val updFoundPrefix: String,
    val updDownloadingPrefix: String,
    val updReadySuffix: String,
    val updFailedPrefix: String,
    val updCheckBtn: String,
    val updCheckingBtn: String,
    val updRecheckBtn: String,
    val updNowBtn: String,
    val updUpdatingBtn: String,
    val updInstallBtn: String,

    // Devices Home
    val addComputerDesc: String,
    val pullToRefresh: String,
    val releaseToRefresh: String,
    val scanningLan: String,
    val availableComputers: String,
    val offlineComputers: String,
    val scanningLanEmpty: String,
    val unitDevices: String,
    val homeFootnote: String,
    val initFailedPrefix: String,
    val statusAsking: String,
    val statusSentRemember: String,
    val statusChecking: String,
    val statusUnreachable: String,
    val statusRefused: String,
    val statusOffline: String,
    val statusTryingDirect: String,
    val statusDirect: String,
    val statusLanDirect: String,
    val statusRelay: String,
    val statusLan: String,
    val btnRefuse: String,
    val btnAgree: String,
    val btnRemember: String,
    val menuRename: String,
    val menuForget: String,
    val menuRemove: String,
    val menuRecheck: String,
    val addSheetTitle: String,
    val scanHeroTitle: String,
    val scanHeroSubtitle: String,
    val addSheetOr: String,
    val pastePlaceholder: String,
    val pasteFromClipboard: String,
    val btnAdd: String,

    // QR Scanner
    val scannerTitle: String,
    val scannerTorch: String,
    val scannerAlignHint: String,
    val scannerInvalidCode: String,
    val scannerRecognized: String,
    val scannerPhotoPicker: String,
    val scannerSwitchPaste: String,
    val scannerPermTitle: String,
    val scannerPermSubtitle: String,
    val scannerPermGrant: String,
    val scannerNoQrInPhoto: String,

    // Hub
    val hubAllApps: String,
    val hubEnterFullscreen: String,
    val hubTapFullscreen: String,
    val hubMinimized: String,
    val hubWaitingWindows: String,
    val hubConnecting: String,
    val hubWaitingConsent: String,
    val hubLoadingFrame: String,
    val hubDisconnected: String,
    val hubReconnect: String,
    val hubWaitingDirect: String,
    val hubConnected: String,
    val hubConnFailed: String,
    val monPrimary: String,
    val monScreen: String,
    val monVirtual: String,
    val monKindPersistent: String,
    val monKindTemp: String,
    val monKindAuto: String,
    val closeVirtualDisplay: String,
    val privacyScreen: String,
    val privacyActive: String,
    val privacyStarting: String,
    val privacyStopping: String,
    val privacyTimeout: String,
    val privacyOnDesc: String,
    val privacyOffDesc: String,
    val privacyActiveBtn: String,
    val privacyTurnOnBtn: String,
    val privacyNoPerm: String,
    val privacyAutoEnable: String,
    val lockOnDisconnect: String,
    val lockOnDisconnectForcedDesc: String,
    val createVirtualDisplay: String,

    // Fullscreen
    val fsTrackpad: String,
    val fsDirectTouch: String,
    val fsKeyboard: String,
    val fsGamepad: String,
    val fsMenu: String,
    val gamepadDriverMissing: String,
    val gamepadDriverInstalling: String,
    val gamepadDriverInstalled: String,
    val gamepadDriverFailed: String,
    val btnInstallGamepadDriver: String,
    val fsDisconnect: String,
    val fsDisplay: String,
    val fsQuality: String,
    val fsResolution: String,
    val fsFps: String,
    val fsBitrate: String,
    val fsAuto: String,
    val fsNative: String,
    val fsAudio: String,
    val fsPhoneSpeaker: String,
    val fsPcVolume: String,
    val fsLossless: String,
    val fsStereo: String,
    val fsMono: String,
    val fsRelayOnly: String,
    val fsStatsHud: String,
    val fsVpnDegradeHint: String,
    val fsReturnHub: String,
    // Fullscreen Control Center (P2 1+4)
    val fsCurrentDisplay: String,
    val fsManage: String,
    val fsHostSpeaker: String,
    val fsStreamToPhone: String,
    val fsClipboardAuto: String,
    val fsClipboardSend: String,
    val fsClipboardUnavailable: String,
    val fsNavDisplayTitle: String,
    val fsNavDisplaySub: String,
    /** [fsNavDisplaySub] for a Mac host (no virtual displays). */
    val fsNavDisplaySubMac: String,
    /** [fsNavDisplayTitle] for a Mac host. */
    val fsNavDisplayTitleMac: String,
    val fsNavQualityTitle: String,
    val fsNavQualitySub: String,
    val fsNavGamepadTitle: String,
    val fsNavGamepadSub: String,
    val fsNavSecurityTitle: String,
    val fsNavSecuritySub: String,
    val fsStateOn: String,
    val fsStateOff: String,
    val fsPrivacyOnShort: String,
    val fsSystemControlShort: String,
    val fsAllDisplays: String,
    val fsCurrentBadge: String,
    val fsInUse: String,
    val fsSwitch: String,
    val fsRemove: String,
    val fsBitrateLimit: String,
    val fsChromaTitle: String,
    val fsChromaSave: String,
    val fsChromaSharp: String,
    val fsRelayOnlyTitle: String,
    val fsRelayOnlySub: String,
    val fsShowStatsHudTitle: String,
    val fsAudioSubTitle: String,
    val fsAudioCodec: String,
    val fsAudioChannel: String,
    val fsAudioStd: String,
    val fsAudioLosslessShort: String,
    val fsShowGamepad: String,
    val fsShowGamepadSub: String,
    val fsEditGamepadLayout: String,
    val fsEditGamepadLayoutHint: String,
    val fsGpOpacity: String,
    val fsGpButtonHaptic: String,
    val fsGpGameRumble: String,
    val fsGpHapticStyle: String,
    val fsGpStickEdge: String,
    val fsGpStickEdgeSub: String,
    val fsGpDriverTitle: String,
    val fsGpDriverReadySub: String,
    val fsGpDriverReadyBadge: String,
    val fsGpDriverMissingSub: String,
    val fsGpDriverInstallingSub: String,
    val fsGpDriverFailedSub: String,
    val fsGpDriverUnknownSub: String,
    val fsGpDriverOldBadge: String,
    val fsPrivacyLockedBadge: String,
    val fsPrivacyForcedLockSub: String,
    val fsLockOnDiscNormalSub: String,
    /** [fsLockOnDiscNormalSub] for a Mac host. */
    val fsLockOnDiscMacSub: String,
    val fsSendCtrlAltDel: String,
    val fsSecurityScreenHint: String,
    val fsSentCtrlAltDel: String,
    /** Mac host: the security page's Force Quit (⌥⌘Esc) instead of Ctrl+Alt+Del. */
    val fsForceQuitMac: String,
    val fsSentForceQuitMac: String,
    val fsDisconnectRemote: String,

    // Virtual Display & MainActivity
    val vdModalTitle: String,
    val vdModeAuto: String,
    val vdModeCustom: String,
    val vdCreateBtn: String,
    val vdNoDisplayTitle: String,
    /** Under [vdNoDisplayTitle] for a Mac host, which has no virtual displays. */
    val vdNoDisplayMacHint: String,
    val vdNoDriverTitle: String,
    val vdInstallingDriver: String,
    val vdInstallDriverBtn: String,
    val vdDriverFailed: String,
    val toastBackAgain: String,
    val toastRechecking: String,
    val incomingAskSubtitle: String,
) {
    val hevcRetryConnection get() = if (isEn) "HEVC decoding is unavailable. Try reconnecting." else "HEVC 解码不可用，请重试连接"

    // Privacy Mode
    val privacyModeLabel get() = if (isEn) "Privacy Mode" else "隐私方式"
    val privacyModeSwitchHint get() = if (isEn) "Turn off to switch" else "关闭隐私屏后可切换"
    val privacyModeOverlay get() = if (isEn) "Black Overlay" else "黑屏遮罩"
    val privacyModePhysical get() = if (isEn) "Physical Off" else "物理熄屏"
    val privacyModeOverlayDesc get() = if (isEn) "Covers screen in black & hides cursor; keeps display layout, best compatibility" else "叠加黑幕并隐藏光标，不改显示器布局，兼容性最好"
    val privacyModePhysicalDesc get() = if (isEn) "Switches to virtual display & disconnects physical monitors; falls back to overlay if unavailable" else "切到虚拟屏并断开本地物理屏，不可用时自动回退遮罩"

    // Touch & Feedback Matrix
    val secTouchFeedback get() = if (isEn) "Touch & Feedback" else "触控与反馈"
    val fbAppearanceCardTitle get() = if (isEn) "Appearance" else "界面外观"
    val fbColMode get() = if (isEn) "Mode" else "操作方式"
    val fbColRipple get() = if (isEn) "Ripple" else "波纹"
    val fbColHoldRing get() = if (isEn) "Hold Ring" else "长按圈"
    val fbColHaptic get() = if (isEn) "Haptic" else "震动"
    val fbRowTrackpad get() = if (isEn) "Trackpad" else "触控板"
    val fbRowDirect get() = if (isEn) "Direct Touch" else "模拟直触"
    val fbRowNative get() = if (isEn) "Native Touch" else "原生多点"
    val fbRowKeysWheel get() = if (isEn) "Keys & Wheel" else "键盘与滚轮"
    val fbRowUi get() = if (isEn) "UI Controls" else "界面按钮"
    val fbToggleOn get() = if (isEn) "On" else "开"
    val fbToggleOff get() = if (isEn) "Off" else "关"
    val fbHapticOff get() = if (isEn) "Off" else "无"
    val fbHapticLight get() = if (isEn) "Light" else "轻"
    val fbHapticMedium get() = if (isEn) "Med" else "中"
    val fbHapticStrong get() = if (isEn) "Strong" else "强"
    val fbNativeNote get() = if (isEn) "Native multi-touch circles are drawn by Windows and are not controlled here." else "原生多点触控的画面圆圈由 Windows 系统绘制，不受此处控制"
    val fbHoldCueWarning get() = if (isEn) "Long-press right-click currently has no visual or haptic cue." else "长按右键当前无视觉和震动提示"
    val fbResetDefault get() = if (isEn) "Reset" else "恢复默认"
    val fbNavSubtitle get() = if (isEn) "Ripple · hold ring · haptic strength" else "波纹 · 长按圈 · 震动强度"
    val fbScrollWheelTitle get() = if (isEn) "Floating Scroll Wheel" else "悬浮滚轮"
    val fbScrollWheelSubtitle get() = if (isEn) "Bottom-right one-handed scroll wheel" else "右下角单手滚动轮盘"
    val fbPanWheelTitle get() = if (isEn) "Zoom Pan Wheel" else "缩放平移轮盘"
    val fbPanWheelSubtitle get() = if (isEn) "Bottom-left pan joystick when zoomed in Trackpad mode" else "触控板放大时显示左下角平移摇杆"
    val fbThreeFingerAutoImeTitle get() = if (isEn) "3/4-Finger Tap System Keyboard" else "三指 / 四指轻点弹出系统键盘"
    val fbThreeFingerAutoImeSubtitle get() = if (isEn) "Also open system keyboard in Direct & Trackpad modes (4-finger avoids system screenshot; off: toolbar only)" else "直触与触控板模式下同步弹出系统键盘，支持四指避开系统截屏（关闭仅展开工具栏）"
    val fbTapTextAutoImeTitle get() = if (isEn) "Auto-Open Keyboard on Text Tap" else "点击输入框自动弹出系统键盘"
    val fbTapTextAutoImeSubtitle get() = if (isEn) "Open the system keyboard automatically when tapping a remote text field (off by default)" else "点击远程文本输入区域时自动弹出系统键盘（默认关闭）"
    val fbCapsuleSizeTitle get() = if (isEn) "Floating Capsule Size" else "悬浮胶囊大小"
    val fbCapsuleSizeShort get() = if (isEn) "Capsule Size" else "胶囊大小"
    val fbCapsuleSizeSmall get() = if (isEn) "Small" else "小"
    val fbCapsuleSizeMedium get() = if (isEn) "Medium" else "中"
    val fbCapsuleSizeLarge get() = if (isEn) "Large" else "大"

    // File transfer
    fun fileSendTo(count: Int) = if (isEn) "Send to a computer ($count)" else "发送 $count 项到电脑"
    val fileOffline get() = if (isEn) "No online computers found yet" else "暂未发现在线电脑"
    val fileRefresh get() = if (isEn) "Refresh" else "刷新"
    val fileSend get() = if (isEn) "Files" else "文件"
    val textTile get() = if (isEn) "Text" else "文字"
    val textSend get() = if (isEn) "Send" else "发送"
    fun textSendTo(name: String) = if (isEn) "Send text to $name" else "发文字给 $name"
    val textChooseTarget get() = if (isEn) "Send text to a computer" else "发送文字到电脑"
    val textInvalid get() = if (isEn) "Enter valid text up to 64 KiB" else "请输入有效文字，最多 64 KiB"
    val textOpenLink get() = if (isEn) "Open link" else "打开链接"
    val textReceived get() = if (isEn) "Incoming text" else "收到文字"
    fun textFrom(name: String) = if (isEn) "Text from $name" else "$name 发来文字"
    val textInputPlaceholder get() = if (isEn) "Enter text or link to send" else "输入要发送的文字或链接"
    val textTapToPreview get() = if (isEn) "Tap to preview" else "点按查看全文"
    val textPreviewTitle get() = if (isEn) "Received text" else "收到的文字"
    val textActionFailed get() = if (isEn) "Action failed. Try again." else "操作失败，请重试"
    val fileIncomingSection get() = if (isEn) "Transfers" else "收发记录"
    val fileChooseDeviceHint get() = if (isEn) "Choose an online computer" else "选择一台在线电脑"
    val filePreparing get() = if (isEn) "Preparing" else "准备中"
    val fileRunning get() = if (isEn) "Transferring" else "传输中"
    val fileReconnecting get() = if (isEn) "Reconnecting" else "正在重连"
    val fileComplete get() = if (isEn) "Completed" else "已完成"
    val fileCancelled get() = if (isEn) "Cancelled" else "已取消"
    val fileRetry get() = if (isEn) "Retry" else "重试"
    val fileEmpty get() = if (isEn) "No transfers yet" else "暂无传输记录"
    val fileNavSubtitle get() = if (isEn) "Send files or text · view progress" else "发送文件或文字 · 查看进度"
    val fileCompletedNotification get() = if (isEn) "Transfer completed" else "传输已完成"
    fun fileOpenFailed(reason: String?) = if (isEn) "Cannot open: $reason" else "无法打开：$reason"
    val fileNoViewer get() = if (isEn) "No app can open this item. Find it in Files." else "没有应用可打开此项，请在系统文件管理器中查看"
    val fileOpen get() = if (isEn) "Open" else "打开"
    val fileOpenDir get() = if (isEn) "Folder" else "打开目录"
    val fileOpenDirFailed get() = if (isEn) "No file manager found. Check Download/RemoteControl." else "未找到可打开目录的文件管理器，请查看 Download/RemoteControl"
    val fileNoItems get() = if (isEn) "Nothing to send" else "没有可发送的内容"
    val fileUnreadable get() = if (isEn) "Cannot read selected files" else "无法读取所选文件"
    fun fileSkipped(count: Int) = if (isEn) "Skipped: $count unreadable" else "跳过 $count 个无法读取的文件"
    val fileCacheError get() = if (isEn) "Cannot create a temporary folder" else "无法创建缓存目录"
    val fileStartError get() = if (isEn) "Could not start the transfer" else "未能启动文件传输"
    val fileFailed get() = if (isEn) "Transfer failed" else "传输失败"
    fun fileTransferError(reason: String?) =
        if (reason.isNullOrBlank()) fileFailed else if (isEn) "$fileFailed: $reason" else "$fileFailed：$reason"
    fun fileSaveError(reason: String?) = if (isEn) "Save failed: $reason" else "保存失败：$reason"
    val fileSending get() = if (isEn) "Transferring" else "正在传输"
    val fileNotification get() = if (isEn) "Transfer in progress" else "传输中"
    val fileTargetOffline get() = if (isEn) "This computer is offline. Turn it on before sending." else "目标电脑未在线，请开机后再发"
    val fileTargetNotConnected get() = if (isEn) "Not connected to this computer yet. Try again." else "当前未连上目标电脑，请稍后重试"
    fun fileTargetUnavailable(status: String) = if (status == "offline") fileTargetOffline else fileTargetNotConnected
    val pasteEmptyError get() = if (isEn) "Please paste a connection code or relay code first" else "请先粘贴连接码或自建中转码"
    val pasteParseError get() = if (isEn) "Failed to parse code" else "解析失败"
    fun localizeNativeMessage(raw: String): String {
        if (!isEn) return raw
        return when {
            raw == "连接码已识别，正在与对方握手…" -> "Connection code recognized, handshaking..."
            raw == "连接码已识别。中转未响应，正在尝试直连电脑…" -> "Relay unreachable; trying direct connection..."
            raw == "连接码已识别，但中转未响应，也没有可用的直连地址。请让两台设备连同一 Wi-Fi，或检查中转网络后重试。" ->
                "Relay unreachable and no direct address available. Connect both devices to the same Wi-Fi or check the relay network."
            raw.startsWith("中转未接受该连接码") || raw.startsWith("中转未找到有效邀请") ->
                "Relay rejected the connection code (used, expired, or device removed from relay). Confirm the PC is still on this relay and generate a new code."
            raw.startsWith("连接码已识别，但中转握手失败：") ->
                "Connection code recognized, but relay handshake failed: ${raw.removePrefix("连接码已识别，但中转握手失败：")}"
            raw == "对方已把这台设备从设备列表中删除" -> "The computer removed this device from its list"
            raw == "连接码已过期（超过 1 小时），请在对方重新复制" -> "Connection code expired (> 1 hour). Copy a new one on the PC."
            raw == "连接码已被其他设备使用，请在对方重新复制" -> "Connection code was already used. Copy a new one on the PC."
            raw == "连接码无效或对方软件已重启，请重新复制" -> "Connection code is invalid or the computer restarted. Copy a new one."
            else -> raw
        }
    }
    val fileInstall get() = if (isEn) "Install" else "安装"
    fun fileReceived(name: String) = if (isEn) "Received: $name" else "已接收：$name"

    fun countDevices(n: Int): String = if (isEn) "$n" else "$n $unitDevices"
    fun incomingAskTitle(name: String): String =
        MobileUiStrings.devicesIncomingAskTitle(!isEn, name)
    fun monitorTitle(monitors: List<MonitorInfo>, position: Int): String {
        val cur = monitors[position]
        return if (cur.isVirtual) {
            val n = (0..position).count { monitors[it].isVirtual }
            "$monVirtual $n"
        } else {
            val n = (0..position).count { !monitors[it].isVirtual }
            if (cur.primary) "$monPrimary $n" else "$monScreen $n"
        }
    }
    fun monitorKind(kind: Int): String = when (kind) {
        1 -> monKindPersistent
        2 -> monKindTemp
        3 -> monKindAuto
        else -> ""
    }

    val kbmStrings: KbmStrings
        get() = if (isEn) EnKbmStrings else ZhKbmStrings
}

internal val KbmStrings.redo get() = if (isEn) "Redo" else "重做"
internal val KbmStrings.discardOtherLayout get() =
    if (isEn) "Discard unsaved changes to the other orientation? Rotate back to keep editing it."
    else "放弃另一屏幕方向的布局改动？旋转回去可继续编辑。"

internal fun KbmStrings.shareError(code: KbmImportErrorCode?): String = when (code) {
    KbmImportErrorCode.TOO_LARGE ->
        if (isEn) "Share code exceeds ${KBM_MAX_SHARE_BYTES / 1024} KiB" else "分享码超过 ${KBM_MAX_SHARE_BYTES / 1024} KiB"
    KbmImportErrorCode.INVALID_JSON -> if (isEn) "Invalid or incomplete JSON" else "分享码不完整或 JSON 格式有误"
    KbmImportErrorCode.UNSUPPORTED_VERSION -> if (isEn) "Unsupported share code version" else "不支持此版本的分享码"
    KbmImportErrorCode.INVALID_SCHEMA -> if (isEn) "Invalid profile format" else "方案格式有误"
    KbmImportErrorCode.TOO_MANY_CONTROLS ->
        if (isEn) "Limit: $KBM_MAX_CONTROLS controls per layout" else "每个布局最多允许 $KBM_MAX_CONTROLS 个控件"
    KbmImportErrorCode.INVALID_KEY_BINDING -> if (isEn) "Invalid key binding" else "按键绑定无效"
    KbmImportErrorCode.INVALID_NUMBER -> if (isEn) "Invalid numeric value" else "方案中包含无效数值"
    null -> if (isEn) "Could not copy the share code. Try again." else "无法复制分享码，请重试"
}

val ZhKbmStrings = KbmStrings(
    isEn = false,
    title = "虚拟键鼠",
    subtitle = "WASD · 镜头 · 轮盘 · 自定义方案",
    back = "返回",
    showToggleTitle = "显示虚拟键鼠",
    showToggleSub = "支持横竖屏独立布局，与虚拟手柄互斥",
    stateOn = "已开启",
    stateOff = "已关闭",
    currentProfile = "当前方案",
    manageProfiles = "管理方案",
    cameraModeLabel = "空白区视角模式",
    cameraFps = "FPS 镜头",
    cameraMmoRmb = "MMO 右键拖",
    cameraPassthrough = "透传触控",
    sensitivityLabel = "镜头灵敏度",
    opacityLabel = "按键不透明度",
    editLayoutTitle = "编辑按键布局",
    editLayoutHint = "拖动 · 改键 · 缩放 · 测试",
    profilesTitle = "方案管理",
    newProfile = "新建方案",
    customSection = "自定义方案",
    templatesSection = "内置模板",
    emptyCustomHint = "暂无自定义方案，点击右上角新建或直接编辑内置模板",
    rename = "重命名",
    duplicate = "复制",
    delete = "删除",
    undo = "撤销",
    deletedToast = "已删除",
    copyShareCode = "复制当前方案分享码",
    importShareCode = "导入方案分享码",
    importDialogTitle = "导入虚拟键鼠方案",
    importDialogPlaceholder = "粘贴 JSON 分享码",
    confirm = "确定",
    cancel = "取消",
    shareCopied = "已复制方案分享码",
    importSuccess = "已导入为新方案",
    importFailed = "导入失败",
    unlockCursor = "解锁指针",
    restoreKbm = "恢复键鼠",
    addControl = "添加控件",
    testMode = "测试",
    backToEdit = "返回编辑",
    done = "完成",
    typeKey = "按键 / 鼠标键",
    typeFireAim = "开火瞄准",
    typeLookOrb = "右键视角球",
    typeStick = "WASD 摇杆",
    typeWheel = "6 格快捷轮盘",
    propBind = "改键",
    propSectors = "轮盘改键",
    propMode = "模式",
    propSize = "大小",
    propClone = "复制",
    propFixed = "固定",
    triggerTap = "点按",
    triggerHold = "按住",
    triggerToggle = "切换",
    stickFixed = "固定摇杆",
    stickFree = "自由摇杆",
    pickerTabCommon = "常用",
    pickerTabFull = "全键盘",
    pickerMouseSection = "鼠标操作",
    pickerGameKeysSection = "常用游戏键",
    pickerCombosSection = "常用组合键",
    pickerLabelPlaceholder = "自定义简称",
    pickerClear = "清空",
    pickerNoKey = "未绑定",
    templateFpsName = "FPS 射击",
    templateMmoName = "MMO / ARPG",
    customSuffix = "自定义",
    blankTapTitle = "空白区点击左键",
    blankTapSubtitle = "轻点发左键 · 长按持续按住左键",
    editorTestingBadge = "试玩中 · 返回编辑",
    editorSizeLabel = "大小",
    editorResetLabel = "重置",
    editorDiscardTitle = "放弃未保存的布局改动？",
    editorKeepEditing = "继续编辑",
    editorDiscardAction = "放弃修改",
    capsuleKbmDesc = "虚拟键鼠设置",
    gyroModeLabel = "陀螺仪辅助瞄准",
    gyroOff = "关闭",
    gyroAlways = "始终开启",
    gyroAimOrFire = "开镜 / 开火时",
    gyroSensitivityLabel = "陀螺仪灵敏度",
    gyroUnavailableHint = "当前设备无陀螺仪传感器",
    pickerModifiersHint = "组合修饰键",
    triggerTurbo = "连发",
    turboRateLabel = "频率",
    turboRateUnit = "Hz",
    turboAntiCheatHint = "连发为模拟输入，请勿在强反作弊联机游戏中使用，以免触发封号风险",
    riskNoticeTitle = "虚拟键鼠使用风险提示",
    riskNoticeBody = "虚拟键鼠通过模拟键盘和鼠标输入工作，适合单机、PVE 与日常桌面操作。\n\n请勿在启用强反作弊系统（如 ACE、Vanguard、EAC、BattlEye 等）的联机竞技游戏中使用。模拟输入、组合键或连发功能可能触发反作弊检测，导致账号被封禁。",
    riskNoticeConfirm = "我知道了，继续使用",
    riskNoticeCancel = "取消",
    hapticOff = "关",
    hapticLight = "轻",
    hapticMedium = "中",
    hapticStrong = "强",
    editorHapticLabel = "震动",
)

val EnKbmStrings = KbmStrings(
    isEn = true,
    title = "Virtual KBM",
    subtitle = "WASD · Look · Wheel · Custom Profiles",
    back = "Back",
    showToggleTitle = "Show Virtual KBM",
    showToggleSub = "Per-orientation layouts; mutually exclusive with Gamepad",
    stateOn = "On",
    stateOff = "Off",
    currentProfile = "Active Profile",
    manageProfiles = "Manage",
    cameraModeLabel = "Blank-Area Camera",
    cameraFps = "FPS Look",
    cameraMmoRmb = "MMO RMB Drag",
    cameraPassthrough = "Passthrough",
    sensitivityLabel = "Look Sensitivity",
    opacityLabel = "Control Opacity",
    editLayoutTitle = "Edit Layout",
    editLayoutHint = "Drag · Rebind · Scale · Test",
    profilesTitle = "Manage Profiles",
    newProfile = "New Profile",
    customSection = "Custom Profiles",
    templatesSection = "Built-in Templates",
    emptyCustomHint = "No custom profiles yet. Create one or edit any template.",
    rename = "Rename",
    duplicate = "Duplicate",
    delete = "Delete",
    undo = "Undo",
    deletedToast = "Deleted",
    copyShareCode = "Copy Share Code",
    importShareCode = "Import Share Code",
    importDialogTitle = "Import Virtual KBM Profile",
    importDialogPlaceholder = "Paste JSON share code",
    confirm = "Confirm",
    cancel = "Cancel",
    shareCopied = "Share code copied",
    importSuccess = "Imported as new profile",
    importFailed = "Import failed",
    unlockCursor = "Unlock Cursor",
    restoreKbm = "Restore KBM",
    addControl = "Add",
    testMode = "Test",
    backToEdit = "Back to Edit",
    done = "Done",
    typeKey = "Key / Mouse",
    typeFireAim = "Fire + Aim",
    typeLookOrb = "RMB Look Orb",
    typeStick = "WASD Stick",
    typeWheel = "6-Sector Wheel",
    propBind = "Bind",
    propSectors = "Sectors",
    propMode = "Mode",
    propSize = "Size",
    propClone = "Clone",
    propFixed = "Fixed",
    triggerTap = "Tap",
    triggerHold = "Hold",
    triggerToggle = "Toggle",
    stickFixed = "Fixed Stick",
    stickFree = "Free Stick",
    pickerTabCommon = "Common",
    pickerTabFull = "Full Keys",
    pickerMouseSection = "Mouse Actions",
    pickerGameKeysSection = "Common Game Keys",
    pickerCombosSection = "Common Combos",
    pickerLabelPlaceholder = "Custom Label",
    pickerClear = "Clear",
    pickerNoKey = "Unbound",
    templateFpsName = "FPS Shooter",
    templateMmoName = "MMO / ARPG",
    customSuffix = "Custom",
    blankTapTitle = "Blank-area left click",
    blankTapSubtitle = "Tap left click · Hold for continuous left click",
    editorTestingBadge = "Testing · Back to Edit",
    editorSizeLabel = "Size",
    editorResetLabel = "Reset",
    editorDiscardTitle = "Discard unsaved layout changes?",
    editorKeepEditing = "Keep editing",
    editorDiscardAction = "Discard",
    capsuleKbmDesc = "Virtual KBM settings",
    gyroModeLabel = "Gyro Aiming",
    gyroOff = "Off",
    gyroAlways = "Always",
    gyroAimOrFire = "Aim / Fire",
    gyroSensitivityLabel = "Gyro Sensitivity",
    gyroUnavailableHint = "Gyroscope not available on this device",
    pickerModifiersHint = "Modifiers",
    triggerTurbo = "Turbo",
    turboRateLabel = "Rate",
    turboRateUnit = "Hz",
    turboAntiCheatHint = "Turbo uses simulated input. Do not use in competitive games with strict anti-cheat to avoid bans.",
    riskNoticeTitle = "Virtual KBM Anti-Cheat Notice",
    riskNoticeBody = "Virtual KBM works via simulated keyboard and mouse input and is intended for single-player, PVE, and desktop use.\n\nDo not use it in online competitive games with strict anti-cheat (such as ACE, Vanguard, EAC, or BattlEye). Simulated input, key combos, or Turbo may trigger anti-cheat and result in account bans.",
    riskNoticeConfirm = "I Understand, Continue",
    riskNoticeCancel = "Cancel",
    hapticOff = "Off",
    hapticLight = "Light",
    hapticMedium = "Med",
    hapticStrong = "Strong",
    editorHapticLabel = "Haptic",
)

val ZhRcStrings = RcStrings(
    isEn = false,
    back = MobileUiStrings.commonBack(true),
    close = MobileUiStrings.commonClose(true),
    cancel = MobileUiStrings.commonCancel(true),
    confirm = MobileUiStrings.commonConfirm(true),
    retry = MobileUiStrings.commonRetry(true),
    settings = MobileUiStrings.commonSettings(true),
    rotateScreen = MobileUiStrings.commonRotateScreen(true),
    savedTick = MobileUiStrings.commonSavedTick(true),

    secAppearance = MobileUiStrings.settingsSecAppearance(true),
    themeTitle = MobileUiStrings.settingsThemeTitle(true),
    themeSystem = MobileUiStrings.settingsThemeSystem(true),
    themeLight = MobileUiStrings.settingsThemeLight(true),
    themeDark = MobileUiStrings.settingsThemeDark(true),
    glassTranslucencyTitle = "背景通透度",
    glassBlurTitle = "背景磨砂",
    langTitle = MobileUiStrings.settingsLangTitle(true),
    langSystem = MobileUiStrings.settingsLangSystem(true),
    langZh = MobileUiStrings.settingsLangZh(true),
    langEn = MobileUiStrings.settingsLangEn(true),
    secThisDevice = MobileUiStrings.settingsSecThisDevice(true),
    deviceNameLabel = MobileUiStrings.settingsDeviceNameLabel(true),
    deviceIdLabel = MobileUiStrings.settingsDeviceIdLabel(true),
    copyBtn = MobileUiStrings.settingsCopyBtn(true),
    copiedTick = MobileUiStrings.settingsCopiedTick(true),
    deviceNameFootnote = MobileUiStrings.settingsDeviceNameFootnote(true),
    secPrimaryRelay = MobileUiStrings.settingsSecPrimaryRelay(true),
    relayAuto = MobileUiStrings.settingsRelayAuto(true),
    relayPrimaryFootnote = MobileUiStrings.settingsRelayPrimaryFootnote(true),
    relayAutoFootnote = MobileUiStrings.settingsRelayAutoFootnote(true),
    secNetwork = MobileUiStrings.settingsSecNetwork(true),
    netCheckTitle = MobileUiStrings.settingsNetCheckTitle(true),
    netCheckIdle = MobileUiStrings.settingsNetCheckIdle(true),
    netCheckRunning = MobileUiStrings.settingsNetCheckRunning(true),
    netCheckFailedPrefix = MobileUiStrings.settingsNetCheckFailedPrefix(true),
    netCheckStart = MobileUiStrings.settingsNetCheckStart(true),
    netCheckBusy = MobileUiStrings.settingsNetCheckBusy(true),
    netCheckExpand = MobileUiStrings.settingsNetCheckExpand(true),
    netCheckCollapse = MobileUiStrings.settingsNetCheckCollapse(true),
    netCheckRetest = MobileUiStrings.settingsNetCheckRetest(true),
    netCheckCopyReport = MobileUiStrings.settingsNetCheckCopyReport(true),
    netCheckFootnote = MobileUiStrings.settingsNetCheckFootnote(true),
    secAbout = MobileUiStrings.settingsSecAbout(true),
    updIdle = MobileUiStrings.settingsUpdIdle(true),
    updChecking = MobileUiStrings.settingsUpdChecking(true),
    updUpToDate = MobileUiStrings.settingsUpdUpToDate(true),
    updFoundPrefix = MobileUiStrings.settingsUpdFoundPrefix(true),
    updDownloadingPrefix = MobileUiStrings.settingsUpdDownloadingPrefix(true),
    updReadySuffix = MobileUiStrings.settingsUpdReadySuffix(true),
    updFailedPrefix = MobileUiStrings.settingsUpdFailedPrefix(true),
    updCheckBtn = MobileUiStrings.settingsUpdCheckBtn(true),
    updCheckingBtn = MobileUiStrings.settingsUpdCheckingBtn(true),
    updRecheckBtn = MobileUiStrings.settingsUpdRecheckBtn(true),
    updNowBtn = MobileUiStrings.settingsUpdNowBtn(true),
    updUpdatingBtn = MobileUiStrings.settingsUpdUpdatingBtn(true),
    updInstallBtn = MobileUiStrings.settingsUpdInstallBtn(true),

    addComputerDesc = MobileUiStrings.devicesAddComputerDesc(true),
    pullToRefresh = MobileUiStrings.devicesPullToRefresh(true),
    releaseToRefresh = MobileUiStrings.devicesReleaseToRefresh(true),
    scanningLan = MobileUiStrings.devicesScanningLan(true),
    availableComputers = MobileUiStrings.devicesDiscoveredSection(true),
    offlineComputers = MobileUiStrings.devicesOfflineSection(true),
    scanningLanEmpty = MobileUiStrings.devicesScanningLanEmpty(true),
    unitDevices = "台",
    homeFootnote = MobileUiStrings.devicesHomeFootnote(true),
    initFailedPrefix = MobileUiStrings.devicesInitFailedPrefix(true),
    statusAsking = MobileUiStrings.devicesRememberAsking(true),
    statusSentRemember = MobileUiStrings.devicesRememberSent(true),
    statusChecking = MobileUiStrings.devicesStatusChecking(true),
    statusUnreachable = MobileUiStrings.devicesStatusUnreachable(true),
    statusRefused = MobileUiStrings.devicesStatusRefused(true),
    statusOffline = MobileUiStrings.devicesStatusOffline(true),
    statusTryingDirect = MobileUiStrings.devicesStatusTryingDirect(true),
    statusDirect = MobileUiStrings.devicesStatusDirect(true),
    statusLanDirect = MobileUiStrings.devicesStatusLanDirect(true),
    statusRelay = MobileUiStrings.devicesStatusRelay(true),
    statusLan = MobileUiStrings.devicesStatusLan(true),
    btnRefuse = MobileUiStrings.devicesRememberDecline(true),
    btnAgree = MobileUiStrings.devicesRememberAccept(true),
    btnRemember = MobileUiStrings.devicesRememberTrust(true),
    menuRename = MobileUiStrings.devicesActionRename(true),
    menuForget = MobileUiStrings.devicesActionForget(true),
    menuRemove = MobileUiStrings.devicesActionRemove(true),
    menuRecheck = MobileUiStrings.devicesActionRecheck(true),
    addSheetTitle = MobileUiStrings.devicesAddSheetTitle(true),
    scanHeroTitle = MobileUiStrings.devicesScanHeroTitle(true),
    scanHeroSubtitle = MobileUiStrings.devicesScanHeroSubtitle(true),
    addSheetOr = MobileUiStrings.devicesAddSheetOr(true),
    pastePlaceholder = MobileUiStrings.devicesPastePlaceholder(true),
    pasteFromClipboard = MobileUiStrings.devicesPasteFromClipboard(true),
    btnAdd = MobileUiStrings.devicesBtnAdd(true),

    scannerTitle = MobileUiStrings.scannerScannerTitle(true),
    scannerTorch = MobileUiStrings.scannerScannerTorch(true),
    scannerAlignHint = MobileUiStrings.scannerScannerAlignHint(true),
    scannerInvalidCode = MobileUiStrings.scannerScannerInvalidCode(true),
    scannerRecognized = MobileUiStrings.scannerScannerRecognized(true),
    scannerPhotoPicker = MobileUiStrings.scannerScannerPhotoPicker(true),
    scannerSwitchPaste = MobileUiStrings.scannerScannerSwitchPaste(true),
    scannerPermTitle = MobileUiStrings.scannerScannerPermTitle(true),
    scannerPermSubtitle = MobileUiStrings.scannerScannerPermSubtitle(true),
    scannerPermGrant = MobileUiStrings.scannerScannerPermGrant(true),
    scannerNoQrInPhoto = MobileUiStrings.scannerScannerNoQrInPhoto(true),

    hubAllApps = MobileUiStrings.hubHubAllApps(true),
    hubEnterFullscreen = MobileUiStrings.hubHubEnterFullscreen(true),
    hubTapFullscreen = MobileUiStrings.hubHubTapFullscreen(true),
    hubMinimized = MobileUiStrings.hubHubMinimized(true),
    hubWaitingWindows = MobileUiStrings.hubHubWaitingWindows(true),
    hubConnecting = MobileUiStrings.hubHubConnecting(true),
    hubWaitingConsent = MobileUiStrings.hubHubWaitingConsent(true),
    hubLoadingFrame = MobileUiStrings.hubHubLoadingFrame(true),
    hubDisconnected = MobileUiStrings.hubHubDisconnected(true),
    hubReconnect = MobileUiStrings.hubHubReconnect(true),
    hubWaitingDirect = MobileUiStrings.hubHubWaitingDirect(true),
    hubConnected = MobileUiStrings.hubHubConnected(true),
    hubConnFailed = MobileUiStrings.hubHubConnFailed(true),
    monPrimary = MobileUiStrings.displayMonPrimary(true),
    monScreen = MobileUiStrings.displayMonScreen(true),
    monVirtual = MobileUiStrings.displayMonVirtual(true),
    monKindPersistent = MobileUiStrings.displayMonKindPersistent(true),
    monKindTemp = MobileUiStrings.displayMonKindTemp(true),
    monKindAuto = MobileUiStrings.displayMonKindAuto(true),
    closeVirtualDisplay = MobileUiStrings.displayCloseVirtualDisplay(true),
    privacyScreen = MobileUiStrings.securityPrivacyScreen(true),
    privacyActive = MobileUiStrings.securityPrivacyActive(true),
    privacyStarting = MobileUiStrings.securityPrivacyStarting(true),
    privacyStopping = MobileUiStrings.securityPrivacyStopping(true),
    privacyTimeout = MobileUiStrings.securityPrivacyTimeout(true),
    privacyOnDesc = MobileUiStrings.securityPrivacyOnDesc(true),
    privacyOffDesc = MobileUiStrings.securityPrivacyOffDesc(true),
    privacyActiveBtn = "关闭",
    privacyTurnOnBtn = MobileUiStrings.securityPrivacyTurnOnBtn(true),
    privacyNoPerm = MobileUiStrings.securityPrivacyNoPerm(true),
    privacyAutoEnable = MobileUiStrings.securityPrivacyAutoEnable(true),
    lockOnDisconnect = MobileUiStrings.securityLockOnDisconnect(true),
    lockOnDisconnectForcedDesc = MobileUiStrings.securityLockOnDisconnectForcedDesc(true),
    createVirtualDisplay = MobileUiStrings.displayCreateVirtualDisplay(true),

    fsTrackpad = MobileUiStrings.sessionFsTrackpad(true),
    fsDirectTouch = MobileUiStrings.sessionFsDirectTouch(true),
    fsKeyboard = MobileUiStrings.sessionFsKeyboard(true),
    fsGamepad = MobileUiStrings.gamepadFsGamepad(true),
    fsMenu = MobileUiStrings.sessionFsMenu(true),
    gamepadDriverMissing = MobileUiStrings.gamepadGamepadDriverMissing(true),
    gamepadDriverInstalling = MobileUiStrings.gamepadGamepadDriverInstalling(true),
    gamepadDriverInstalled = MobileUiStrings.gamepadGamepadDriverInstalled(true),
    gamepadDriverFailed = MobileUiStrings.gamepadGamepadDriverFailed(true),
    btnInstallGamepadDriver = MobileUiStrings.gamepadBtnInstallGamepadDriver(true),
    fsDisconnect = MobileUiStrings.devicesActionDisconnect(true),
    fsDisplay = MobileUiStrings.displayFsDisplay(true),
    fsQuality = MobileUiStrings.sessionFsQuality(true),
    fsResolution = MobileUiStrings.sessionFsResolution(true),
    fsFps = MobileUiStrings.sessionFsFps(true),
    fsBitrate = MobileUiStrings.sessionFsBitrate(true),
    fsAuto = MobileUiStrings.sessionFsAuto(true),
    fsNative = MobileUiStrings.sessionFsNative(true),
    fsAudio = MobileUiStrings.audioFsAudio(true),
    fsPhoneSpeaker = MobileUiStrings.audioFsPhoneSpeaker(true),
    fsPcVolume = MobileUiStrings.audioFsPcVolume(true),
    fsLossless = MobileUiStrings.audioFsLossless(true),
    fsStereo = MobileUiStrings.audioFsStereo(true),
    fsMono = MobileUiStrings.audioFsMono(true),
    fsRelayOnly = MobileUiStrings.sessionFsRelayOnly(true),
    fsStatsHud = MobileUiStrings.sessionFsStatsHud(true),
    fsVpnDegradeHint = MobileUiStrings.sessionFsVpnDegradeHint(true),
    fsReturnHub = MobileUiStrings.sessionFsReturnHub(true),
    fsCurrentDisplay = MobileUiStrings.displayFsCurrentDisplay(true),
    fsManage = MobileUiStrings.sessionFsManage(true),
    fsHostSpeaker = MobileUiStrings.audioFsHostSpeaker(true),
    fsStreamToPhone = MobileUiStrings.audioFsStreamToPhone(true),
    fsClipboardAuto = MobileUiStrings.clipboardFsClipboardAuto(true),
    fsClipboardSend = MobileUiStrings.clipboardFsClipboardSend(true),
    fsClipboardUnavailable = MobileUiStrings.clipboardFsClipboardUnavailable(true),
    fsNavDisplayTitle = MobileUiStrings.displayFsNavDisplayTitle(true),
    fsNavDisplaySub = MobileUiStrings.displayFsNavDisplaySub(true),
    fsNavDisplaySubMac = MobileUiStrings.displayFsNavDisplaySubMac(true),
    fsNavDisplayTitleMac = MobileUiStrings.displayFsNavDisplayTitleMac(true),
    fsNavQualityTitle = MobileUiStrings.sessionFsNavQualityTitle(true),
    fsNavQualitySub = "分辨率 · 帧率 · 码率 · 文字清晰",
    fsNavGamepadTitle = MobileUiStrings.gamepadFsNavGamepadTitle(true),
    fsNavGamepadSub = MobileUiStrings.gamepadFsNavGamepadSub(true),
    fsNavSecurityTitle = MobileUiStrings.securityFsNavSecurityTitle(true),
    fsNavSecuritySub = MobileUiStrings.securityFsNavSecuritySub(true),
    fsStateOn = MobileUiStrings.sessionFsStateOn(true),
    fsStateOff = MobileUiStrings.sessionFsStateOff(true),
    fsPrivacyOnShort = MobileUiStrings.securityFsPrivacyOnShort(true),
    fsSystemControlShort = MobileUiStrings.securityFsSystemControlShort(true),
    fsAllDisplays = MobileUiStrings.displayFsAllDisplays(true),
    fsCurrentBadge = MobileUiStrings.displayFsCurrentBadge(true),
    fsInUse = MobileUiStrings.displayFsInUse(true),
    fsSwitch = MobileUiStrings.displayFsSwitch(true),
    fsRemove = MobileUiStrings.displayFsRemove(true),
    fsBitrateLimit = MobileUiStrings.sessionFsBitrateLimit(true),
    fsChromaTitle = "色彩与流量",
    fsChromaSave = "省流模式",
    fsChromaSharp = "文字清晰 (4:4:4)",
    fsRelayOnlyTitle = MobileUiStrings.sessionFsRelayOnlyTitle(true),
    fsRelayOnlySub = MobileUiStrings.sessionFsRelayOnlySub(true),
    fsShowStatsHudTitle = MobileUiStrings.sessionFsShowStatsHudTitle(true),
    fsAudioSubTitle = MobileUiStrings.audioFsAudioSubTitle(true),
    fsAudioCodec = MobileUiStrings.audioFsAudioCodec(true),
    fsAudioChannel = MobileUiStrings.audioFsAudioChannel(true),
    fsAudioStd = MobileUiStrings.audioFsAudioStd(true),
    fsAudioLosslessShort = MobileUiStrings.audioFsAudioLosslessShort(true),
    fsShowGamepad = MobileUiStrings.gamepadFsShowGamepad(true),
    fsShowGamepadSub = MobileUiStrings.gamepadFsShowGamepadSub(true),
    fsEditGamepadLayout = MobileUiStrings.gamepadFsEditGamepadLayout(true),
    fsEditGamepadLayoutHint = MobileUiStrings.gamepadFsEditGamepadLayoutHint(true),
    fsGpOpacity = MobileUiStrings.gamepadFsGpOpacity(true),
    fsGpButtonHaptic = MobileUiStrings.gamepadFsGpButtonHaptic(true),
    fsGpGameRumble = MobileUiStrings.gamepadFsGpGameRumble(true),
    fsGpHapticStyle = MobileUiStrings.gamepadFsGpHapticStyle(true),
    fsGpStickEdge = MobileUiStrings.gamepadFsGpStickEdge(true),
    fsGpStickEdgeSub = MobileUiStrings.gamepadFsGpStickEdgeSub(true),
    fsGpDriverTitle = MobileUiStrings.gamepadFsGpDriverTitle(true),
    fsGpDriverReadySub = MobileUiStrings.gamepadFsGpDriverReadySub(true),
    fsGpDriverReadyBadge = MobileUiStrings.gamepadFsGpDriverReadyBadge(true),
    fsGpDriverMissingSub = MobileUiStrings.gamepadFsGpDriverMissingSub(true),
    fsGpDriverInstallingSub = MobileUiStrings.gamepadFsGpDriverInstallingSub(true),
    fsGpDriverFailedSub = MobileUiStrings.gamepadFsGpDriverFailedSub(true),
    fsGpDriverUnknownSub = MobileUiStrings.gamepadFsGpDriverUnknownSub(true),
    fsGpDriverOldBadge = MobileUiStrings.gamepadFsGpDriverOldBadge(true),
    fsPrivacyLockedBadge = MobileUiStrings.securityFsPrivacyLockedBadge(true),
    fsPrivacyForcedLockSub = MobileUiStrings.securityFsPrivacyForcedLockSub(true),
    fsLockOnDiscNormalSub = MobileUiStrings.securityFsLockOnDiscNormalSub(true),
    fsLockOnDiscMacSub = MobileUiStrings.securityFsLockOnDiscMacSub(true),
    fsSendCtrlAltDel = MobileUiStrings.securityFsSendCtrlAltDel(true),
    fsSecurityScreenHint = MobileUiStrings.securityFsSecurityScreenHint(true),
    fsSentCtrlAltDel = MobileUiStrings.securityFsSentCtrlAltDel(true),
    fsForceQuitMac = MobileUiStrings.securityFsForceQuitMac(true),
    fsSentForceQuitMac = MobileUiStrings.securityFsSentForceQuitMac(true),
    fsDisconnectRemote = MobileUiStrings.sessionFsDisconnectRemote(true),

    vdModalTitle = MobileUiStrings.displayVdModalTitle(true),
    vdModeAuto = MobileUiStrings.displayVdModeAuto(true),
    vdModeCustom = MobileUiStrings.displayVdModeCustom(true),
    vdCreateBtn = MobileUiStrings.displayVdCreateBtn(true),
    vdNoDisplayTitle = MobileUiStrings.displayVdNoDisplayTitle(true),
    vdNoDisplayMacHint = MobileUiStrings.displayVdNoDisplayMacHint(true),
    vdNoDriverTitle = MobileUiStrings.displayVdNoDriverTitle(true),
    vdInstallingDriver = MobileUiStrings.displayVdInstallingDriver(true),
    vdInstallDriverBtn = MobileUiStrings.displayVdInstallDriverBtn(true),
    vdDriverFailed = MobileUiStrings.displayVdDriverFailed(true),
    toastBackAgain = MobileUiStrings.toastToastBackAgain(true),
    toastRechecking = MobileUiStrings.toastToastRechecking(true),
    incomingAskSubtitle = MobileUiStrings.devicesIncomingAskSubtitle(true),
)

val EnRcStrings = RcStrings(
    isEn = true,
    back = MobileUiStrings.commonBack(false),
    close = MobileUiStrings.commonClose(false),
    cancel = MobileUiStrings.commonCancel(false),
    confirm = MobileUiStrings.commonConfirm(false),
    retry = MobileUiStrings.commonRetry(false),
    settings = MobileUiStrings.commonSettings(false),
    rotateScreen = MobileUiStrings.commonRotateScreen(false),
    savedTick = MobileUiStrings.commonSavedTick(false),

    secAppearance = MobileUiStrings.settingsSecAppearance(false),
    themeTitle = MobileUiStrings.settingsThemeTitle(false),
    themeSystem = MobileUiStrings.settingsThemeSystem(false),
    themeLight = MobileUiStrings.settingsThemeLight(false),
    themeDark = MobileUiStrings.settingsThemeDark(false),
    glassTranslucencyTitle = "Background Translucency",
    glassBlurTitle = "Glass Blur",
    langTitle = MobileUiStrings.settingsLangTitle(false),
    langSystem = MobileUiStrings.settingsLangSystem(false),
    langZh = MobileUiStrings.settingsLangZh(false),
    langEn = MobileUiStrings.settingsLangEn(false),
    secThisDevice = MobileUiStrings.settingsSecThisDevice(false),
    deviceNameLabel = MobileUiStrings.settingsDeviceNameLabel(false),
    deviceIdLabel = MobileUiStrings.settingsDeviceIdLabel(false),
    copyBtn = MobileUiStrings.settingsCopyBtn(false),
    copiedTick = MobileUiStrings.settingsCopiedTick(false),
    deviceNameFootnote = MobileUiStrings.settingsDeviceNameFootnote(false),
    secPrimaryRelay = MobileUiStrings.settingsSecPrimaryRelay(false),
    relayAuto = MobileUiStrings.settingsRelayAuto(false),
    relayPrimaryFootnote = MobileUiStrings.settingsRelayPrimaryFootnote(false),
    relayAutoFootnote = MobileUiStrings.settingsRelayAutoFootnote(false),
    secNetwork = MobileUiStrings.settingsSecNetwork(false),
    netCheckTitle = MobileUiStrings.settingsNetCheckTitle(false),
    netCheckIdle = MobileUiStrings.settingsNetCheckIdle(false),
    netCheckRunning = MobileUiStrings.settingsNetCheckRunning(false),
    netCheckFailedPrefix = MobileUiStrings.settingsNetCheckFailedPrefix(false),
    netCheckStart = MobileUiStrings.settingsNetCheckStart(false),
    netCheckBusy = MobileUiStrings.settingsNetCheckBusy(false),
    netCheckExpand = MobileUiStrings.settingsNetCheckExpand(false),
    netCheckCollapse = MobileUiStrings.settingsNetCheckCollapse(false),
    netCheckRetest = MobileUiStrings.settingsNetCheckRetest(false),
    netCheckCopyReport = MobileUiStrings.settingsNetCheckCopyReport(false),
    netCheckFootnote = MobileUiStrings.settingsNetCheckFootnote(false),
    secAbout = MobileUiStrings.settingsSecAbout(false),
    updIdle = MobileUiStrings.settingsUpdIdle(false),
    updChecking = MobileUiStrings.settingsUpdChecking(false),
    updUpToDate = MobileUiStrings.settingsUpdUpToDate(false),
    updFoundPrefix = MobileUiStrings.settingsUpdFoundPrefix(false),
    updDownloadingPrefix = MobileUiStrings.settingsUpdDownloadingPrefix(false),
    updReadySuffix = MobileUiStrings.settingsUpdReadySuffix(false),
    updFailedPrefix = MobileUiStrings.settingsUpdFailedPrefix(false),
    updCheckBtn = MobileUiStrings.settingsUpdCheckBtn(false),
    updCheckingBtn = MobileUiStrings.settingsUpdCheckingBtn(false),
    updRecheckBtn = MobileUiStrings.settingsUpdRecheckBtn(false),
    updNowBtn = MobileUiStrings.settingsUpdNowBtn(false),
    updUpdatingBtn = MobileUiStrings.settingsUpdUpdatingBtn(false),
    updInstallBtn = MobileUiStrings.settingsUpdInstallBtn(false),

    addComputerDesc = MobileUiStrings.devicesAddComputerDesc(false),
    pullToRefresh = MobileUiStrings.devicesPullToRefresh(false),
    releaseToRefresh = MobileUiStrings.devicesReleaseToRefresh(false),
    scanningLan = MobileUiStrings.devicesScanningLan(false),
    availableComputers = MobileUiStrings.devicesDiscoveredSection(false),
    offlineComputers = MobileUiStrings.devicesOfflineSection(false),
    scanningLanEmpty = MobileUiStrings.devicesScanningLanEmpty(false),
    unitDevices = "",
    homeFootnote = MobileUiStrings.devicesHomeFootnote(false),
    initFailedPrefix = MobileUiStrings.devicesInitFailedPrefix(false),
    statusAsking = MobileUiStrings.devicesRememberAsking(false),
    statusSentRemember = MobileUiStrings.devicesRememberSent(false),
    statusChecking = MobileUiStrings.devicesStatusChecking(false),
    statusUnreachable = MobileUiStrings.devicesStatusUnreachable(false),
    statusRefused = MobileUiStrings.devicesStatusRefused(false),
    statusOffline = MobileUiStrings.devicesStatusOffline(false),
    statusTryingDirect = MobileUiStrings.devicesStatusTryingDirect(false),
    statusDirect = MobileUiStrings.devicesStatusDirect(false),
    statusLanDirect = MobileUiStrings.devicesStatusLanDirect(false),
    statusRelay = MobileUiStrings.devicesStatusRelay(false),
    statusLan = MobileUiStrings.devicesStatusLan(false),
    btnRefuse = MobileUiStrings.devicesRememberDecline(false),
    btnAgree = MobileUiStrings.devicesRememberAccept(false),
    btnRemember = MobileUiStrings.devicesRememberTrust(false),
    menuRename = MobileUiStrings.devicesActionRename(false),
    menuForget = MobileUiStrings.devicesActionForget(false),
    menuRemove = MobileUiStrings.devicesActionRemove(false),
    menuRecheck = MobileUiStrings.devicesActionRecheck(false),
    addSheetTitle = MobileUiStrings.devicesAddSheetTitle(false),
    scanHeroTitle = MobileUiStrings.devicesScanHeroTitle(false),
    scanHeroSubtitle = MobileUiStrings.devicesScanHeroSubtitle(false),
    addSheetOr = MobileUiStrings.devicesAddSheetOr(false),
    pastePlaceholder = MobileUiStrings.devicesPastePlaceholder(false),
    pasteFromClipboard = MobileUiStrings.devicesPasteFromClipboard(false),
    btnAdd = MobileUiStrings.devicesBtnAdd(false),

    scannerTitle = MobileUiStrings.scannerScannerTitle(false),
    scannerTorch = MobileUiStrings.scannerScannerTorch(false),
    scannerAlignHint = MobileUiStrings.scannerScannerAlignHint(false),
    scannerInvalidCode = MobileUiStrings.scannerScannerInvalidCode(false),
    scannerRecognized = MobileUiStrings.scannerScannerRecognized(false),
    scannerPhotoPicker = MobileUiStrings.scannerScannerPhotoPicker(false),
    scannerSwitchPaste = MobileUiStrings.scannerScannerSwitchPaste(false),
    scannerPermTitle = MobileUiStrings.scannerScannerPermTitle(false),
    scannerPermSubtitle = MobileUiStrings.scannerScannerPermSubtitle(false),
    scannerPermGrant = MobileUiStrings.scannerScannerPermGrant(false),
    scannerNoQrInPhoto = MobileUiStrings.scannerScannerNoQrInPhoto(false),

    hubAllApps = MobileUiStrings.hubHubAllApps(false),
    hubEnterFullscreen = MobileUiStrings.hubHubEnterFullscreen(false),
    hubTapFullscreen = MobileUiStrings.hubHubTapFullscreen(false),
    hubMinimized = MobileUiStrings.hubHubMinimized(false),
    hubWaitingWindows = MobileUiStrings.hubHubWaitingWindows(false),
    hubConnecting = MobileUiStrings.hubHubConnecting(false),
    hubWaitingConsent = MobileUiStrings.hubHubWaitingConsent(false),
    hubLoadingFrame = MobileUiStrings.hubHubLoadingFrame(false),
    hubDisconnected = MobileUiStrings.hubHubDisconnected(false),
    hubReconnect = MobileUiStrings.hubHubReconnect(false),
    hubWaitingDirect = MobileUiStrings.hubHubWaitingDirect(false),
    hubConnected = MobileUiStrings.hubHubConnected(false),
    hubConnFailed = MobileUiStrings.hubHubConnFailed(false),
    monPrimary = MobileUiStrings.displayMonPrimary(false),
    monScreen = MobileUiStrings.displayMonScreen(false),
    monVirtual = MobileUiStrings.displayMonVirtual(false),
    monKindPersistent = MobileUiStrings.displayMonKindPersistent(false),
    monKindTemp = MobileUiStrings.displayMonKindTemp(false),
    monKindAuto = MobileUiStrings.displayMonKindAuto(false),
    closeVirtualDisplay = MobileUiStrings.displayCloseVirtualDisplay(false),
    privacyScreen = MobileUiStrings.securityPrivacyScreen(false),
    privacyActive = MobileUiStrings.securityPrivacyActive(false),
    privacyStarting = MobileUiStrings.securityPrivacyStarting(false),
    privacyStopping = MobileUiStrings.securityPrivacyStopping(false),
    privacyTimeout = MobileUiStrings.securityPrivacyTimeout(false),
    privacyOnDesc = MobileUiStrings.securityPrivacyOnDesc(false),
    privacyOffDesc = MobileUiStrings.securityPrivacyOffDesc(false),
    privacyActiveBtn = "Turn off",
    privacyTurnOnBtn = MobileUiStrings.securityPrivacyTurnOnBtn(false),
    privacyNoPerm = MobileUiStrings.securityPrivacyNoPerm(false),
    privacyAutoEnable = MobileUiStrings.securityPrivacyAutoEnable(false),
    lockOnDisconnect = MobileUiStrings.securityLockOnDisconnect(false),
    lockOnDisconnectForcedDesc = MobileUiStrings.securityLockOnDisconnectForcedDesc(false),
    createVirtualDisplay = MobileUiStrings.displayCreateVirtualDisplay(false),

    fsTrackpad = MobileUiStrings.sessionFsTrackpad(false),
    fsDirectTouch = MobileUiStrings.sessionFsDirectTouch(false),
    fsKeyboard = MobileUiStrings.sessionFsKeyboard(false),
    fsGamepad = MobileUiStrings.gamepadFsGamepad(false),
    fsMenu = MobileUiStrings.sessionFsMenu(false),
    gamepadDriverMissing = MobileUiStrings.gamepadGamepadDriverMissing(false),
    gamepadDriverInstalling = MobileUiStrings.gamepadGamepadDriverInstalling(false),
    gamepadDriverInstalled = MobileUiStrings.gamepadGamepadDriverInstalled(false),
    gamepadDriverFailed = MobileUiStrings.gamepadGamepadDriverFailed(false),
    btnInstallGamepadDriver = MobileUiStrings.gamepadBtnInstallGamepadDriver(false),
    fsDisconnect = MobileUiStrings.devicesActionDisconnect(false),
    fsDisplay = MobileUiStrings.displayFsDisplay(false),
    fsQuality = MobileUiStrings.sessionFsQuality(false),
    fsResolution = MobileUiStrings.sessionFsResolution(false),
    fsFps = MobileUiStrings.sessionFsFps(false),
    fsBitrate = MobileUiStrings.sessionFsBitrate(false),
    fsAuto = MobileUiStrings.sessionFsAuto(false),
    fsNative = MobileUiStrings.sessionFsNative(false),
    fsAudio = MobileUiStrings.audioFsAudio(false),
    fsPhoneSpeaker = MobileUiStrings.audioFsPhoneSpeaker(false),
    fsPcVolume = MobileUiStrings.audioFsPcVolume(false),
    fsLossless = MobileUiStrings.audioFsLossless(false),
    fsStereo = MobileUiStrings.audioFsStereo(false),
    fsMono = MobileUiStrings.audioFsMono(false),
    fsRelayOnly = MobileUiStrings.sessionFsRelayOnly(false),
    fsStatsHud = MobileUiStrings.sessionFsStatsHud(false),
    fsVpnDegradeHint = MobileUiStrings.sessionFsVpnDegradeHint(false),
    fsReturnHub = MobileUiStrings.sessionFsReturnHub(false),
    fsCurrentDisplay = MobileUiStrings.displayFsCurrentDisplay(false),
    fsManage = MobileUiStrings.sessionFsManage(false),
    fsHostSpeaker = MobileUiStrings.audioFsHostSpeaker(false),
    fsStreamToPhone = MobileUiStrings.audioFsStreamToPhone(false),
    fsClipboardAuto = MobileUiStrings.clipboardFsClipboardAuto(false),
    fsClipboardSend = MobileUiStrings.clipboardFsClipboardSend(false),
    fsClipboardUnavailable = MobileUiStrings.clipboardFsClipboardUnavailable(false),
    fsNavDisplayTitle = MobileUiStrings.displayFsNavDisplayTitle(false),
    fsNavDisplaySub = MobileUiStrings.displayFsNavDisplaySub(false),
    fsNavDisplaySubMac = MobileUiStrings.displayFsNavDisplaySubMac(false),
    fsNavDisplayTitleMac = MobileUiStrings.displayFsNavDisplayTitleMac(false),
    fsNavQualityTitle = MobileUiStrings.sessionFsNavQualityTitle(false),
    fsNavQualitySub = "Resolution · FPS · Bitrate · Sharp text",
    fsNavGamepadTitle = MobileUiStrings.gamepadFsNavGamepadTitle(false),
    fsNavGamepadSub = MobileUiStrings.gamepadFsNavGamepadSub(false),
    fsNavSecurityTitle = MobileUiStrings.securityFsNavSecurityTitle(false),
    fsNavSecuritySub = MobileUiStrings.securityFsNavSecuritySub(false),
    fsStateOn = MobileUiStrings.sessionFsStateOn(false),
    fsStateOff = MobileUiStrings.sessionFsStateOff(false),
    fsPrivacyOnShort = MobileUiStrings.securityFsPrivacyOnShort(false),
    fsSystemControlShort = MobileUiStrings.securityFsSystemControlShort(false),
    fsAllDisplays = MobileUiStrings.displayFsAllDisplays(false),
    fsCurrentBadge = MobileUiStrings.displayFsCurrentBadge(false),
    fsInUse = MobileUiStrings.displayFsInUse(false),
    fsSwitch = MobileUiStrings.displayFsSwitch(false),
    fsRemove = MobileUiStrings.displayFsRemove(false),
    fsBitrateLimit = MobileUiStrings.sessionFsBitrateLimit(false),
    fsChromaTitle = "Color & Data",
    fsChromaSave = "Data Saver",
    fsChromaSharp = "Sharp Text (4:4:4)",
    fsRelayOnlyTitle = MobileUiStrings.sessionFsRelayOnlyTitle(false),
    fsRelayOnlySub = MobileUiStrings.sessionFsRelayOnlySub(false),
    fsShowStatsHudTitle = MobileUiStrings.sessionFsShowStatsHudTitle(false),
    fsAudioSubTitle = MobileUiStrings.audioFsAudioSubTitle(false),
    fsAudioCodec = MobileUiStrings.audioFsAudioCodec(false),
    fsAudioChannel = MobileUiStrings.audioFsAudioChannel(false),
    fsAudioStd = MobileUiStrings.audioFsAudioStd(false),
    fsAudioLosslessShort = MobileUiStrings.audioFsAudioLosslessShort(false),
    fsShowGamepad = MobileUiStrings.gamepadFsShowGamepad(false),
    fsShowGamepadSub = MobileUiStrings.gamepadFsShowGamepadSub(false),
    fsEditGamepadLayout = MobileUiStrings.gamepadFsEditGamepadLayout(false),
    fsEditGamepadLayoutHint = MobileUiStrings.gamepadFsEditGamepadLayoutHint(false),
    fsGpOpacity = MobileUiStrings.gamepadFsGpOpacity(false),
    fsGpButtonHaptic = MobileUiStrings.gamepadFsGpButtonHaptic(false),
    fsGpGameRumble = MobileUiStrings.gamepadFsGpGameRumble(false),
    fsGpHapticStyle = MobileUiStrings.gamepadFsGpHapticStyle(false),
    fsGpStickEdge = MobileUiStrings.gamepadFsGpStickEdge(false),
    fsGpStickEdgeSub = MobileUiStrings.gamepadFsGpStickEdgeSub(false),
    fsGpDriverTitle = MobileUiStrings.gamepadFsGpDriverTitle(false),
    fsGpDriverReadySub = MobileUiStrings.gamepadFsGpDriverReadySub(false),
    fsGpDriverReadyBadge = MobileUiStrings.gamepadFsGpDriverReadyBadge(false),
    fsGpDriverMissingSub = MobileUiStrings.gamepadFsGpDriverMissingSub(false),
    fsGpDriverInstallingSub = MobileUiStrings.gamepadFsGpDriverInstallingSub(false),
    fsGpDriverFailedSub = MobileUiStrings.gamepadFsGpDriverFailedSub(false),
    fsGpDriverUnknownSub = MobileUiStrings.gamepadFsGpDriverUnknownSub(false),
    fsGpDriverOldBadge = MobileUiStrings.gamepadFsGpDriverOldBadge(false),
    fsPrivacyLockedBadge = MobileUiStrings.securityFsPrivacyLockedBadge(false),
    fsPrivacyForcedLockSub = MobileUiStrings.securityFsPrivacyForcedLockSub(false),
    fsLockOnDiscNormalSub = MobileUiStrings.securityFsLockOnDiscNormalSub(false),
    fsLockOnDiscMacSub = MobileUiStrings.securityFsLockOnDiscMacSub(false),
    fsSendCtrlAltDel = MobileUiStrings.securityFsSendCtrlAltDel(false),
    fsSecurityScreenHint = MobileUiStrings.securityFsSecurityScreenHint(false),
    fsSentCtrlAltDel = MobileUiStrings.securityFsSentCtrlAltDel(false),
    fsForceQuitMac = MobileUiStrings.securityFsForceQuitMac(false),
    fsSentForceQuitMac = MobileUiStrings.securityFsSentForceQuitMac(false),
    fsDisconnectRemote = MobileUiStrings.sessionFsDisconnectRemote(false),

    vdModalTitle = MobileUiStrings.displayVdModalTitle(false),
    vdModeAuto = MobileUiStrings.displayVdModeAuto(false),
    vdModeCustom = MobileUiStrings.displayVdModeCustom(false),
    vdCreateBtn = MobileUiStrings.displayVdCreateBtn(false),
    vdNoDisplayTitle = MobileUiStrings.displayVdNoDisplayTitle(false),
    vdNoDisplayMacHint = MobileUiStrings.displayVdNoDisplayMacHint(false),
    vdNoDriverTitle = MobileUiStrings.displayVdNoDriverTitle(false),
    vdInstallingDriver = MobileUiStrings.displayVdInstallingDriver(false),
    vdInstallDriverBtn = MobileUiStrings.displayVdInstallDriverBtn(false),
    vdDriverFailed = MobileUiStrings.displayVdDriverFailed(false),
    toastBackAgain = MobileUiStrings.toastToastBackAgain(false),
    toastRechecking = MobileUiStrings.toastToastRechecking(false),
    incomingAskSubtitle = MobileUiStrings.devicesIncomingAskSubtitle(false),
)

val LocalRcStrings = staticCompositionLocalOf { ZhRcStrings }

object RcL10n {
    val current: RcStrings
        @Composable get() = LocalRcStrings.current
}

fun resolveRcStrings(lang: AppLanguage): RcStrings = when (lang) {
    AppLanguage.Zh -> ZhRcStrings
    AppLanguage.En -> EnRcStrings
    AppLanguage.System -> if (MobileUiStrings.prefersChinese(Locale.getDefault().language)) {
        ZhRcStrings
    } else {
        EnRcStrings
    }
}
