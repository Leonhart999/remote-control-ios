package com.rc.android.input

import org.json.JSONArray
import org.json.JSONObject

internal data class KbmEditorReply(
    val ok: Boolean,
    val error: String?,
    // Absent for snap_preview, export, close and errors; never replace the draft with an empty list.
    val controls: List<KbmControl>?,
    val selection: String?,
    val canUndo: Boolean?,
    val canRedo: Boolean?,
    val guides: Pair<Float?, Float?>?,
    val position: Pair<Float, Float>?,
    val timelineJson: String?,
)

internal data class KbmPreviewReply(
    val ok: Boolean,
    val error: String?,
    val snapshot: KbmOverlaySnapshot?,
    val hapticsCue: Int?,
    val nextDeadlineMs: Long?,
)

// The same wire tree is used by Android JSONObject callers and the JVM-safe VKBM JSON reader.
private fun JSONObject.fields(): Map<String, Any?> = keys().asSequence().associateWith { unwrap(get(it)) }

private fun unwrap(v: Any): Any? = when (v) {
    JSONObject.NULL -> null
    is JSONObject -> v.fields()
    is JSONArray -> List(v.length()) { unwrap(v.get(it)) }
    else -> v
}

private typealias CoreFields = Map<*, *>

private fun Any?.number() = (this as Number).toFloat()
private fun Any?.point(): Pair<Float, Float> = (this as List<*>).let { it[0].number() to it[1].number() }
private fun CoreFields.gesturePoint() = get("x").number() to get("y").number()

internal object VirtualKbmCoreCodec {
    fun encodeProfile(profile: KbmProfile) = JSONObject(profileFields(profile))
    fun encodeControl(control: KbmControl) = JSONObject(controlFields(control))
    fun decodeControl(obj: JSONObject) = decodeControl(obj.fields())
    /** Pass the inner snapshot, not the live command's {ok,snapshot} envelope. */
    fun parseSurfaceSnapshot(obj: JSONObject) = parseSurfaceSnapshot(obj.fields())
    fun parseEditorReply(obj: JSONObject) = parseEditorReply(obj.fields())
    fun parsePreviewReply(obj: JSONObject) = parsePreviewReply(obj.fields())

    internal fun profileFields(p: KbmProfile) = mapOf(
        "id" to p.id,
        "camera" to when (p.cameraMode) {
            KbmCameraMode.FPS_LOOK -> "fps"
            KbmCameraMode.MMO_BLANK_RMB -> "mmo"
            KbmCameraMode.PASSTHROUGH -> "passthrough"
        },
        "sensitivity" to p.sensitivity,
        "blank_left" to (p.blankTapMode == KbmBlankTapMode.LEFT),
        "landscape" to p.layouts.landscape.map(::controlFields),
        "portrait" to p.layouts.portrait.map(::controlFields),
    )

    internal fun controlFields(c: KbmControl) = mapOf(
        "id" to c.id, "kind" to c.type.wire, "position" to listOf(c.x, c.y), "scale" to c.scale,
        "binding" to c.binding?.let(::bindingFields), "trigger" to c.triggerMode.wire,
        "free_stick" to (c.stickMode == KbmStickMode.FREE), "rate_hz" to c.turboRateHz,
        "sectors" to c.normalizedSectors().map { it.binding?.let(::bindingFields) },
        "haptic" to c.haptic.wire,
    )

    private fun bindingFields(b: KbmBinding) = mapOf(
        "keys" to b.keyIds.map { requireNotNull(KbmKeyCatalog.idToScan(it)) { "Unknown VKBM key: $it" } },
        "mouse" to when (b.mouseAction) {
            KbmMouseAction.LMB -> mapOf("button" to "left")
            KbmMouseAction.RMB -> mapOf("button" to "right")
            KbmMouseAction.MMB -> mapOf("button" to "middle")
            KbmMouseAction.WHEEL_UP -> "wheel_up"
            KbmMouseAction.WHEEL_DOWN -> "wheel_down"
            null -> null
        },
        "label" to b.label,
    )

    private fun decodeBinding(b: CoreFields) = KbmBinding(
        keyIds = (b["keys"] as List<*>).map {
            requireNotNull(KbmKeyCatalog.scanToId((it as Number).toInt())) { "Unknown VKBM scan: $it" }
        },
        mouseAction = when (val m = b["mouse"]) {
            null -> null
            "wheel_up" -> KbmMouseAction.WHEEL_UP
            "wheel_down" -> KbmMouseAction.WHEEL_DOWN
            is Map<*, *> -> when (m["button"]) {
                "left" -> KbmMouseAction.LMB
                "right" -> KbmMouseAction.RMB
                "middle" -> KbmMouseAction.MMB
                else -> error("Unknown VKBM mouse button: $m")
            }
            else -> error("Unknown VKBM mouse action: $m")
        },
        label = b["label"] as String,
    )

    internal fun decodeControl(f: CoreFields): KbmControl {
        val kind = requireNotNull(KbmControlType.fromWire(f["kind"] as String))
        val (x, y) = f["position"].point()
        val sectors = f["sectors"] as List<*>
        require(sectors.size == 6)
        return KbmControl(
            id = f["id"] as String, type = kind, x = x, y = y, scale = f["scale"].number(),
            binding = (f["binding"] as CoreFields?)?.let(::decodeBinding),
            triggerMode = requireNotNull(KbmTriggerMode.fromWire(f["trigger"] as String)),
            stickMode = if (f["free_stick"] as Boolean) KbmStickMode.FREE else KbmStickMode.FIXED,
            turboRateHz = (f["rate_hz"] as Number).toInt(),
            sectors = if (kind == KbmControlType.WHEEL) sectors.mapIndexed { index, binding ->
                KbmWheelSector(index, (binding as CoreFields?)?.let(::decodeBinding))
            } else emptyList(),
            haptic = KbmControlHaptic.entries.single { it.wire == f["haptic"] },
        )
    }

    internal fun parseSurfaceSnapshot(f: CoreFields): KbmOverlaySnapshot {
        val stick = f["stick"] as CoreFields?
        val wheel = f["wheel"] as CoreFields?
        fun ids(key: String) = (f[key] as List<*>).mapTo(mutableSetOf()) { it as String }
        return KbmOverlaySnapshot(
            pressedControlIds = ids("pressed_ids"), activeToggleIds = ids("toggled_ids"),
            stickActive = stick != null, stickCenterPx = stick?.get("center")?.point(),
            stickKnobOffsetPx = stick?.get("knob")?.point() ?: (0f to 0f),
            expandedWheelControlId = wheel?.get("id") as String?, wheelCenterPx = wheel?.get("center")?.point(),
            wheelHighlightSector = (wheel?.get("sector") as Number?)?.toInt(), wheelTapLocked = wheel?.get("locked") == true,
            effectiveCursorUnlocked = f["effective_cursor_unlocked"] as Boolean, autoUnlocked = f["auto_unlocked"] as Boolean,
            isAimingOrFiring = f["is_aiming_or_firing"] as Boolean,
            holdDp = (f["hold"] as CoreFields?)?.gesturePoint(), directDragDp = (f["direct_drag"] as CoreFields?)?.gesturePoint(),
        )
    }

    internal fun parseEditorReply(f: CoreFields) = KbmEditorReply(
        ok = f["ok"] as Boolean, error = f["error"] as String?,
        controls = (f["controls"] as List<*>?)?.map { decodeControl(it as CoreFields) }, selection = f["selection"] as String?,
        canUndo = f["can_undo"] as Boolean?, canRedo = f["can_redo"] as Boolean?,
        guides = (f["guides"] as CoreFields?)?.let { it["x"]?.number() to it["y"]?.number() },
        position = f["position"]?.point(), timelineJson = f["timeline"]?.let(::json),
    )

    internal fun parsePreviewReply(f: CoreFields) = KbmPreviewReply(
        ok = f["ok"] as Boolean, error = f["error"] as String?,
        snapshot = (f["snapshot"] as CoreFields?)?.let(::parseSurfaceSnapshot),
        hapticsCue = (f["haptics_cue"] as Number?)?.toInt(),
        nextDeadlineMs = (f["next_deadline_ms"] as Number?)?.toLong(),
    )
}
