package com.rc.android.ui

import android.os.Handler
import android.os.SystemClock
import android.view.MotionEvent
import android.view.View
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.unit.IntSize
import com.rc.android.input.KbmOverlaySnapshot
import com.rc.android.input.KbmProfile
import com.rc.android.input.VirtualKbmCoreCodec
import com.rc.android.model.TouchMode
import com.rc.android.nativebridge.RcNative
import org.json.JSONObject
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.math.atan
import kotlin.math.tan

/** Placement is in canvas pixels; Rust uses dp for video gestures and normalized stream coordinates for pen. */
internal data class SurfaceViewData(
    val size: IntSize, val video: Pair<Float, Float>, val scale: Float, val pan: Offset,
    val lift: Float, val cursor: Offset, val precision: Boolean, val safe: Rect, val probeBlocked: Boolean,
) {
    fun write(o: JSONObject, density: Float) {
        fun point(x: Float, y: Float) = JSONObject().put("x", x.toDouble()).put("y", y.toDouble())
        o.put("probe_blocked", probeBlocked)
        o.put("view", JSONObject().put("size", point(size.width / density, size.height / density))
            .put("video", point(video.first / density, video.second / density)).put("zoom", scale.toDouble())
            .put("pan", point(pan.x / density, pan.y / density)).put("ime_lift_y", (lift / density).toDouble())
            .put("cursor", point(cursor.x, cursor.y)).put("precision_hover", precision))
        o.put("vkbm_rect", JSONObject().put("x", (safe.left / density).toDouble())
            .put("y", (safe.top / density).toDouble()).put("width", (safe.width / density).toDouble())
            .put("height", (safe.height / density).toDouble()))
    }
}

/** Android IDs can be sparse. Only Down acquires a native slot; interruptions carry a tagged contact. */
internal class SurfaceContacts {
    private val slots = IntArray(10) { -1 }
    private val words = IntArray(40)
    private var used = 0
    fun clear() { used = 0; slots.fill(-1) }
    fun cancel(): IntArray { clear(); return intArrayOf(0, 0x84, 0, 0) }
    fun add(id: Int, phase: Int, x: Float, y: Float) {
        var slot = slots.indexOf(id)
        if (phase == 1 && slot < 0) {
            slot = slots.indexOf(-1)
            if (slot >= 0) slots[slot] = id
        }
        if (slot < 0) return
        words[used++] = slot
        words[used++] = 0x80 or phase
        words[used++] = norm(x); words[used++] = norm(y)
        if (phase >= 3) slots[slot] = -1
    }
    fun finish(): IntArray = words.copyOf(used).also { used = 0 }
}

private fun norm(x: Float) = (x.coerceIn(0f, 1f) * 65535f).roundToInt()

/** Main-thread lifetime. Bind once, project the reducer, and wake only for its next animation or deadline. */
internal class LiveInputSurface(
    val token: Long, private val view: View, private val density: Float,
    private val allowed: () -> Boolean, private val geometry: () -> SurfaceViewData?,
    private val frame: (FloatArray, JSONObject, KbmOverlaySnapshot, Int) -> Unit,
    private val onPatch: (JSONObject) -> Unit,
) {
    private val handler = Handler(view.context.mainLooper)
    private val floats = FloatArray(3)
    private val longs = LongArray(3)
    private val contacts = SurfaceContacts()
    private var clock = 0L
    private fun time(t: Long = SystemClock.uptimeMillis()) = maxOf(t, clock).also { clock = it }
    private var lastView: SurfaceViewData? = null
    private var bound = false
    val canFeed get() = bound && allowed()
    private val wake = Runnable { if (syncView()) drain() }
    private fun removeWakes() { view.removeCallbacks(wake); handler.removeCallbacks(wake) }
    private fun rpc(op: String, fields: JSONObject.() -> Unit = {}) =
        RcNative.dispatch(op) { put("token", token); fields() }

    fun bind(mode: TouchMode, slop: Float, profile: KbmProfile?): Boolean {
        val v = geometry() ?: return false
        if (!allowed()) return false
        val c = JSONObject().put("mode", if (mode == TouchMode.Direct) "direct" else "trackpad")
            .put("density", density.toDouble()).put("slop", (slop / density).toDouble()).put("pinch_slop", 0)
        v.write(c, density)
        profile?.let { c.put("profile", VirtualKbmCoreCodec.encodeProfile(it)) }
        bound = rpc("input_surface") { put("config", c) }.getBoolean("ok")
        lastView = v
        return bound
    }

    fun close() {
        removeWakes()
        if (!bound) return
        bound = false
        rpc("input_surface") // unbind the old token; Rust releases only what this surface owns
        contacts.clear()
    }

    fun patch(token: Long, p: JSONObject): Boolean {
        if (token != this.token || !bound) return false
        if (!allowed()) { close(); return false } // don't fall through from rejected preedit to mouse-down
        onPatch(p)
        return true
    }

    fun syncView(): Boolean {
        if (!bound) return false
        val v = geometry()
        if (!allowed() || v == null) { close(); return false }
        if (v != lastView) {
            if (!rpc("input_surface_view") { v.write(this, density) }.getBoolean("ok")) { close(); return false }
            lastView = v
        }
        return true
    }

    fun cursor(action: Any) {
        if (syncView() && rpc("input_surface_cursor") {
                put("now_ms", time()); put("action", action)
            }.getBoolean("ok")) drain()
    }

    private fun drain(nowMs: Long = time()) {
        removeWakes()
        if (!bound) return
        if (!allowed()) { close(); return }
        if (RcNative.nativeTickFrame(token, nowMs, floats, longs) != 0 || !bound) return
        val r = rpc("input_surface_snapshot")
        if (!r.getBoolean("ok")) { close(); return }
        val raw = r.getJSONObject("snapshot")
        frame(floats, raw, VirtualKbmCoreCodec.parseSurfaceSnapshot(raw), longs[0].toInt())
        if (longs[1] != 0L) view.postOnAnimation(wake)
        if (longs[2] != 0L) handler.postAtTime(wake, SystemClock.uptimeMillis() + (longs[2] - nowMs).coerceAtLeast(1L))
    }

    fun brake() {
        if (syncView() && rpc("input_surface_brake").getBoolean("ok")) drain()
    }

    fun cancel() {
        if (!syncView()) return
        RcNative.nativeFeedTouch(token, contacts.cancel(), time())
        drain()
    }

    fun motion(e: MotionEvent, mapPen: (Offset) -> Pair<Float, Float>?): Boolean {
        if (!syncView()) return false
        val action = e.actionMasked
        if (action == MotionEvent.ACTION_CANCEL) { cancel(); return true }
        val changed = e.actionIndex
        val phase = when (action) {
            MotionEvent.ACTION_DOWN, MotionEvent.ACTION_POINTER_DOWN -> 1
            MotionEvent.ACTION_MOVE -> 2
            MotionEvent.ACTION_UP, MotionEvent.ACTION_POINTER_UP ->
                if (android.os.Build.VERSION.SDK_INT >= 33 && e.flags and MotionEvent.FLAG_CANCELED != 0) 4 else 3
            else -> return false
        }
        if (e.getToolType(changed) == MotionEvent.TOOL_TYPE_MOUSE) return false
        val v = lastView!!
        var handled = false
        for (i in 0 until e.pointerCount) {
            val step = if (i == changed) phase else 2
            when (val tool = e.getToolType(i)) {
                MotionEvent.TOOL_TYPE_FINGER ->
                    contacts.add(e.getPointerId(i), step, e.getX(i) / v.size.width, e.getY(i) / v.size.height)
                MotionEvent.TOOL_TYPE_STYLUS, MotionEvent.TOOL_TYPE_ERASER -> {
                    fun pen(h: Int, kind: Int) {
                        fun axis(a: Int) = if (h < 0) e.getAxisValue(a, i) else e.getHistoricalAxisValue(a, i, h)
                        val (x, y) = mapPen(Offset(axis(MotionEvent.AXIS_X), axis(MotionEvent.AXIS_Y))) ?: return
                        val tilt = tan(axis(MotionEvent.AXIS_TILT).toDouble())
                        val direction = axis(MotionEvent.AXIS_ORIENTATION).toDouble()
                        fun degrees(v: Double) = Math.toDegrees(atan(v)).roundToInt()
                        val flags = (if (tool == MotionEvent.TOOL_TYPE_ERASER) 2 else 0) or
                            (if (e.buttonState and MotionEvent.BUTTON_STYLUS_PRIMARY != 0) 1 else 0)
                        RcNative.nativeFeedStylus(token, 0x80 or kind, norm(x), norm(y),
                            (axis(MotionEvent.AXIS_PRESSURE) * 1024f).roundToInt(), degrees(tilt * sin(direction)),
                            degrees(-tilt * cos(direction)), flags, time(if (h < 0) e.eventTime else e.getHistoricalEventTime(h)))
                    }
                    if (step == 2) for (h in 0 until e.historySize) pen(h, 2)
                    pen(-1, step)
                    handled = true
                }
            }
        }
        val words = contacts.finish()
        if (phase == 4) contacts.clear()
        val eventTime = if (words.isNotEmpty()) time(e.eventTime) else null
        if (eventTime != null) {
            RcNative.nativeFeedTouch(token, words, eventTime)
            handled = true
        }
        if (handled) drain(eventTime ?: time(e.eventTime))
        return handled
    }
}
