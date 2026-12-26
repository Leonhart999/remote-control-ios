package com.rc.android.nativebridge

import android.util.Log
import org.json.JSONObject

interface NativeCallback {
    fun onDevicesUpdated(devicesJson: String)
    fun onClipboard(sessionToken: Long, format: Int, data: ByteArray) {}
    fun onFilePending(json: String) {}
    fun onFileTransfersUpdated(json: String) {}
    fun onSessionState(sessionToken: Long, state: String, message: String)
    fun onStreamInfo(sessionToken: Long, width: Int, height: Int, encoder: String, fps: Int, maxKbps: Int)
    fun onMonitors(sessionToken: Long, monitorsJson: String, currentIndex: Int)
    fun onWindows(sessionToken: Long, windowsJson: String)
    fun onAppIcon(sessionToken: Long, appKey: String, pngBytes: ByteArray)
    fun onWindowThumb(sessionToken: Long, hwnd: Long, pngBytes: ByteArray)
    fun onStats(sessionToken: Long, fps: Int, kbps: Int, rttMs: Int, pathKind: String)
    fun onHint(sessionToken: Long, code: Int, message: String)
    fun onNotice(sessionToken: Long, message: String)
    fun onCursorShape(
        sessionToken: Long,
        id: Int,
        width: Int,
        height: Int,
        dispWidth: Int,
        dispHeight: Int,
        hotX: Int,
        hotY: Int,
        rgba: ByteArray,
    )
    fun onCursorUse(sessionToken: Long, id: Int)
    fun onCursorHidden(sessionToken: Long)
    fun onCursorMeta(sessionToken: Long, kind: Int)
    fun onCursorPos(sessionToken: Long, visible: Boolean, x: Int, y: Int)
    fun onImeTarget(sessionToken: Long, seq: Long, field: Long)
    fun onRelativeMouse(sessionToken: Long, active: Boolean)
    fun onTouchCapability(sessionToken: Long, supported: Boolean)
    /** The host is a Mac: the session shows the Mac keyboard, shortcuts and controls. */
    fun onHostMac(sessionToken: Long, mac: Boolean)
    /** The host is Linux: e.g. physical screen off is unavailable. */
    fun onHostLinux(sessionToken: Long, linux: Boolean) {}
    fun onVdriverStatus(sessionToken: Long, status: Int, error: String)
    fun onVdisplayError(sessionToken: Long, message: String)
    fun onGamepadRumble(sessionToken: Long, slot: Int, largeMotor: Int, smallMotor: Int)
    fun onGamepadDriverStatus(sessionToken: Long, status: Int, error: String)
    fun onPrivacyScreenState(sessionToken: Long, on: Boolean, error: String, allowed: Boolean, physical: Boolean)
    fun onLockState(sessionToken: Long, locked: Boolean, canUnlock: Boolean) {}
    fun onUnlockResult(sessionToken: Long, ok: Boolean, reason: Int) {}
    fun onVdisplayPref(sessionToken: Long, prefJson: String)
    fun onRouteChanged(sessionToken: Long, relayOnly: Boolean)
    /** Borrowed native memory: read only, never retain after returning. */
    fun onVideoFrame(sessionToken: Long, codec: Int, key: Boolean, width: Int, height: Int, hostUs: Long, epoch: Int, frame: Int, data: java.nio.ByteBuffer)
    fun onAudioState(sessionToken: Long, audioJson: String)
    /** Borrowed native memory: read only, never retain after returning. */
    fun onAudioPcm(sessionToken: Long, sampleRate: Int, channels: Int, pcm16: java.nio.ByteBuffer)
}

object RcNative {
    init {
        System.loadLibrary("rc_android")
    }

    /** [appContext]: the application context; iroh reads the system DNS servers through it. */
    external fun nativeInit(appContext: android.content.Context, filesDir: String, deviceName: String, callback: NativeCallback): String
    external fun nativeSetBroadcasts(csv: String)
    /** [csv]: the current network's IPv4 addresses as "a.b.c.d/prefix" (which LAN addresses are reachable). */
    external fun nativeSetLocalSubnets(csv: String)
    fun nativeSetDeviceName(name: String) = command("set_device_name") { put("name", name) }
    external fun nativeSetLanguage(lang: String)
    external fun nativeSendFiles(json: String): Boolean
    external fun nativeSendFileText(json: String): Boolean
    external fun nativeCancelFileTransfer(json: String): Boolean
    external fun nativeRetryFileTransfer(json: String): Boolean
    external fun nativeOpenFileTransferDir()
    /** Hardware form factor: 3 = phone, 4 = tablet. */
    external fun nativeSetSelfForm(form: Int)
    /** Sets or clears a local display alias for peer [idHex]. Blank restores the peer's own name. */
    fun nativeRenameDevice(idHex: String, alias: String) =
        deviceCommand("rename_device", idHex) { put("alias", alias) }
    external fun nativeTriggerScan()
    external fun nativeNetworkChanged()
    /** Sets the primary relay by URL; "" clears it (each connection picks the best relay). */
    external fun nativeDecodeRoom(code: String): String
    external fun nativeSetEasyTier(code: String): Boolean
    fun nativeSetPrimaryRelay(url: String) = command("set_primary_relay") { put("url", url) }
    /** Removes a self-hosted relay by URL and rebuilds the lobby endpoint. */
    fun nativeRemoveOwnRelay(url: String) = command("remove_own_relay") { put("url", url) }
    external fun nativeOnForeground()
    external fun nativeOnBackground()
    external fun nativePasteCode(text: String): String
    external fun nativeSetHevcSupported(supported: Boolean)
    external fun nativeFallbackToH264(sessionToken: Long): Boolean
    external fun nativeConnect(
        idHex: String,
        fitW: Int,
        fitH: Int,
        fps: Int,
        relayOnly: Boolean,
        screenW: Int,
        screenH: Int,
        screenHz: Int,
        sessionToken: Long,
    ): String
    external fun nativeSetRelayOnly(relayOnly: Boolean)
    external fun nativeDisconnect()
    external fun nativeSelectMonitor(index: Int)
    external fun nativeSetMonitorDpi(monitorId: String, dpiPercent: Int)
    fun nativeSetRememberMonitorDpi(idHex: String, sessionToken: Long, enabled: Boolean) =
        deviceCommand("set_remember_monitor_dpi", idHex) {
            put("token", sessionToken.toRpcU64())
            put("enabled", enabled)
        }
    external fun nativeFocusWindow(hwnd: Long)
    external fun nativeMoveWindowToMonitor(hwnd: Long, monitor: Int)
    external fun nativeCreateVirtualDisplay(
        idHex: String,
        followController: Boolean,
        width: Int,
        height: Int,
        hz: Int,
        markHasAuto: Boolean,
        isAutoKind: Boolean,
    )
    external fun nativeCloseVirtualDisplay(id: String)
    external fun nativeInstallVirtualDisplayDriver()
    external fun nativeInstallGamepadDriver()
    external fun nativeSetPrivacyScreen(on: Boolean)
    fun nativeSetAutoPrivacy(idHex: String, sessionToken: Long, on: Boolean) =
        deviceCommand("set_auto_privacy", idHex) {
            put("token", sessionToken.toRpcU64())
            put("on", on)
        }
    external fun nativeSetPrivacyOverlay(idHex: String, sessionToken: Long, overlay: Boolean)
    fun nativeSetLockOnDisconnect(idHex: String, sessionToken: Long, on: Boolean) =
        deviceCommand("set_lock_on_disconnect", idHex) {
            put("token", sessionToken.toRpcU64())
            put("on", on)
        }
    external fun nativeSendLockOnDisconnect(idHex: String, sessionToken: Long, on: Boolean)
    const val WIN_WATCH_OFF = 0
    const val WIN_WATCH_LIST = 1
    const val WIN_WATCH_FULL = 2

    external fun nativeRequestKeyframe()
    external fun nativeSetWatchWindows(mode: Int)
    external fun nativeSetQuality(
        fitW: Int,
        fitH: Int,
        shortSide: Int,
        fps: Int,
        kbps: Int,
        yuv444: Boolean,
        autoFps: Boolean,
    )
    external fun nativeSendMouseMove(x: Int, y: Int)
    external fun nativeSendMouseDelta(dx: Int, dy: Int)
    external fun nativeImeTapUp(token: Long, seq: Long)
    external fun nativeImeProbe(sessionId: Long, seq: Int, x: Float, y: Float)
    external fun nativeSendMouseButton(button: Int, down: Boolean)
    external fun nativeSendTouchFrame(words: IntArray)
    external fun nativeSendPen(
        phase: Int,
        x: Int,
        y: Int,
        pressure: Int,
        tiltX: Int,
        tiltY: Int,
        flags: Int,
    )
    external fun nativeSendGamepadState(
        slot: Int,
        activeMask: Int,
        buttons: Int,
        lt: Int,
        rt: Int,
        lx: Int,
        ly: Int,
        rx: Int,
        ry: Int,
    )
    external fun nativeSendWheel(delta: Int, horizontal: Boolean)
    external fun nativeSendKey(scan: Int, down: Boolean)
    external fun nativeSendUnlock(secret: String, isPin: Boolean, auto: Boolean)
    external fun nativeSendClipboard(format: Int, data: ByteArray)
    external fun nativeSendText(text: String)
    external fun nativeReleaseAll()
    fun nativeRememberDevice(idHex: String) = deviceCommand("remember_device", idHex)
    fun nativeForgetDevice(idHex: String) = deviceCommand("forget_device", idHex)
    fun nativeAgreeRemember(idHex: String) = deviceCommand("respond_remember", idHex) { put("accept", true) }
    fun nativeRefuseRemember(idHex: String) = deviceCommand("respond_remember", idHex) { put("accept", false) }
    fun nativeCancelRemember(idHex: String) = deviceCommand("cancel_remember", idHex)
    fun nativeRetryDevice(idHex: String) = deviceCommand("retry_device", idHex)
    external fun nativeDiagnoseNetwork(netInfoJson: String): String
    external fun nativeSetAudioDeviceRate(rateHz: Int)
    external fun nativeToggleAudioEnabled()
    external fun nativeSetAudioVolume(volume: Int, commit: Boolean)
    external fun nativeSetAudioOptions(lossless: Boolean, channels: Int)
    external fun nativeSetHostAudioVolume(volume: Int, commit: Boolean)
    external fun nativeToggleHostAudioMute()
    external fun dispatchJson(reqJson: String): String

    // Preserve the old JNI jlong -> u64 bit pattern as an unquoted JSON integer.
    private fun Long.toRpcU64() = toULong().toString().toBigInteger()

    private fun deviceCommand(op: String, id: String, fields: JSONObject.() -> Unit = {}) =
        command(op) {
            put("id", id)
            fields()
        }

    private fun command(op: String, fields: JSONObject.() -> Unit) {
        val request = JSONObject().put("op", op).apply(fields)
        val reply = JSONObject(dispatchJson(request.toString()))
        if (!reply.getBoolean("ok")) Log.w("RcNative", "$op: ${reply.getString("error")}")
    }
}
