package com.rc.android.ui

import androidx.compose.runtime.staticCompositionLocalOf
import com.rc.android.input.KBM_MAX_CONTROLS
import com.rc.android.input.KBM_MAX_SHARE_BYTES
import com.rc.android.input.KbmImportErrorCode
import com.rc.android.model.AppLanguage
import com.rc.android.model.MonitorInfo
import java.util.Locale

val LocalUiChinese = staticCompositionLocalOf { true }

fun AppLanguage.usesChinese(): Boolean = when (this) {
    AppLanguage.Zh -> true
    AppLanguage.En -> false
    AppLanguage.System -> MobileUiStrings.prefersChinese(Locale.getDefault().language)
}

internal fun fileTransferError(zh: Boolean, reason: String?): String {
    val message = MobileUiStrings.filesFileFailed(zh)
    return if (reason.isNullOrBlank()) message else MobileUiStrings.filesTransferError(zh, message, reason)
}

internal fun fileTargetUnavailable(zh: Boolean, status: String) =
    if (status == "offline") MobileUiStrings.filesFileTargetOffline(zh) else MobileUiStrings.filesFileTargetNotConnected(zh)

internal fun localizeNativeMessage(zh: Boolean, raw: String): String {
    if (zh) return raw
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

internal fun monitorTitle(zh: Boolean, monitors: List<MonitorInfo>, position: Int): String {
    val cur = monitors[position]
    val number = (0..position).count { monitors[it].isVirtual == cur.isVirtual }
    val label = when {
        cur.isVirtual -> MobileUiStrings.displayMonVirtual(zh)
        cur.primary -> MobileUiStrings.displayMonPrimary(zh)
        else -> MobileUiStrings.displayMonScreen(zh)
    }
    return "$label $number"
}

internal fun monitorKind(zh: Boolean, kind: Int): String = when (kind) {
    1 -> MobileUiStrings.displayMonKindPersistent(zh)
    2 -> MobileUiStrings.displayMonKindTemp(zh)
    3 -> MobileUiStrings.displayMonKindAuto(zh)
    else -> ""
}

internal fun shareError(zh: Boolean, code: KbmImportErrorCode?): String = when (code) {
    KbmImportErrorCode.TOO_LARGE -> MobileUiStrings.kbmShareErrorTooLarge(zh, (KBM_MAX_SHARE_BYTES / 1024).toString())
    KbmImportErrorCode.INVALID_JSON -> MobileUiStrings.kbmShareErrorInvalidJson(zh)
    KbmImportErrorCode.UNSUPPORTED_VERSION -> MobileUiStrings.kbmShareErrorUnsupportedVersion(zh)
    KbmImportErrorCode.INVALID_SCHEMA -> MobileUiStrings.kbmShareErrorInvalidSchema(zh)
    KbmImportErrorCode.TOO_MANY_CONTROLS -> MobileUiStrings.kbmShareErrorTooManyControls(zh, KBM_MAX_CONTROLS.toString())
    KbmImportErrorCode.INVALID_KEY_BINDING -> MobileUiStrings.kbmShareErrorInvalidKeyBinding(zh)
    KbmImportErrorCode.INVALID_NUMBER -> MobileUiStrings.kbmShareErrorInvalidNumber(zh)
    null -> MobileUiStrings.kbmShareErrorCopyFailed(zh)
}
