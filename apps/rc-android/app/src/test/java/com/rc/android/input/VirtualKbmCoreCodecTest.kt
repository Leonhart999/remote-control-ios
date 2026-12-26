package com.rc.android.input

import com.rc.android.model.FeedbackPrefs
import com.rc.android.model.HapticLevel
import com.rc.android.model.TouchMode
import org.junit.Assert.*
import org.junit.Test

class VirtualKbmCoreCodecTest {
    private val codec = VirtualKbmCoreCodec
    private fun obj(text: String) = KbmJson(text).parse() as Map<*, *>
    private fun fromWire(control: KbmControl) = codec.decodeControl(obj(json(codec.controlFields(control))))
    private val key = KbmControl("k", KbmControlType.KEY, 21.25f, 79.5f, 1.125f,
        binding = KbmBinding(listOf("Ctrl", "Win", "Left"), label = "选 \"A\""),
        triggerMode = KbmTriggerMode.TURBO, turboRateHz = 11, haptic = KbmControlHaptic.OFF)
    private val emptySnapshot = """{"pressed_ids":[],"toggled_ids":[],"stick":null,"wheel":null,
        "effective_cursor_unlocked":false,"auto_unlocked":false,"is_aiming_or_firing":false}"""

    @Test fun allKindsTriggersHapticsAndCatalogScansRoundTrip() {
        for (kind in KbmControlType.entries) for (trigger in KbmTriggerMode.entries) for (haptic in KbmControlHaptic.entries) {
            val c = key.copy(type = kind, triggerMode = trigger, haptic = haptic,
                stickMode = if (kind == KbmControlType.STICK) KbmStickMode.FREE else KbmStickMode.FIXED,
                sectors = if (kind == KbmControlType.WHEEL) key.normalizedSectors() else emptyList())
            assertEquals(c, fromWire(c))
        }
        for (spec in KbmKeyCatalog.allKeys) {
            val c = key.copy(binding = KbmBinding(listOf(spec.id), label = spec.shortLabel))
            val b = codec.controlFields(c)["binding"] as Map<*, *>
            assertEquals(listOf(spec.scan), b["keys"])
            assertEquals(c, fromWire(c))
        }
        val fields = obj(json(codec.controlFields(key)))
        assertEquals(obj("""{"id":"k","kind":"key","position":[21.25,79.5],"scale":1.125,
            "binding":{"keys":[29,57435,57419],"mouse":null,"label":"选 \"A\""},"trigger":"turbo",
            "rate_hz":11,"free_stick":false,"haptic":"off","sectors":[null,null,null,null,null,null]}"""), fields)
        assertNull(fromWire(key.copy(binding = null)).binding)
    }

    @Test fun sixSectorsByIndexAndRustExternallyTaggedMouse() {
        val actions = listOf(KbmMouseAction.LMB, KbmMouseAction.RMB, KbmMouseAction.MMB, KbmMouseAction.WHEEL_UP, KbmMouseAction.WHEEL_DOWN)
        val bindings = actions.mapIndexed { i, action -> KbmBinding(listOf("Alt"), action, "格$i") }
        val c = key.copy(type = KbmControlType.WHEEL, sectors = listOf(5, 1, 4, 0, 3).zip(bindings).map {
            (i, b) -> KbmWheelSector(i, b)
        })
        val wire = codec.controlFields(c)["sectors"] as List<*>
        assertEquals(6, wire.size)
        assertNull(wire[2])
        assertEquals(listOf("wheel_up", mapOf("button" to "right"), null, "wheel_down",
            mapOf("button" to "middle"), mapOf("button" to "left")), wire.map { (it as Map<*, *>?)?.get("mouse") })
        assertEquals(c.copy(sectors = c.normalizedSectors()), fromWire(c))
    }

    @Test fun profileIsTheCoreProjectionNotTheShareFormat() {
        for ((mode, wire) in listOf(KbmCameraMode.FPS_LOOK to "fps", KbmCameraMode.MMO_BLANK_RMB to "mmo",
            KbmCameraMode.PASSTHROUGH to "passthrough")) for (blank in KbmBlankTapMode.entries) {
            val portrait = key.copy(id = "upright", x = 18f)
            val profile = KbmProfile("one", "本机名", false, mode, sensitivity = 1.25f,
                blankTapMode = blank, layouts = KbmLayouts(listOf(key), listOf(portrait)))
            val f = obj(json(codec.profileFields(profile)))
            assertEquals(setOf("id", "camera", "sensitivity", "blank_left", "landscape", "portrait"), f.keys)
            assertEquals("one", f["id"]); assertEquals(wire, f["camera"])
            assertEquals(1.25f, (f["sensitivity"] as Number).toFloat())
            assertEquals(blank == KbmBlankTapMode.LEFT, f["blank_left"])
            for ((layout, control) in listOf("landscape" to key, "portrait" to portrait))
                assertEquals(control, codec.decodeControl((f[layout] as List<*>).single() as Map<*, *>))
        }
    }

    @Test fun surfaceSnapshotKeepsGestureDpSeparateFromOverlayPx() {
        val snap = codec.parseSurfaceSnapshot(obj("""{"hold":{"x":-3,"y":4.5},"direct_drag":{"x":17.5,"y":2},
            "pressed_ids":["a","b"],"toggled_ids":["b"],"stick":{"center":[21,63],"knob":[-2,3]},
            "wheel":{"id":"w","center":[85,73],"sector":0,"locked":true},
            "effective_cursor_unlocked":true,"auto_unlocked":true,"is_aiming_or_firing":true}"""))
        assertEquals(KbmOverlaySnapshot(setOf("a","b"),setOf("b"),true,21f to 63f,-2f to 3f,
            "w",85f to 73f,0,true,true,true,true,-3f to 4.5f,17.5f to 2f), snap)
        assertEquals(KbmOverlaySnapshot(), codec.parseSurfaceSnapshot(obj(emptySnapshot)))
        val w = codec.parseSurfaceSnapshot(obj(emptySnapshot.replace("\"wheel\":null",
            """"wheel":{"id":"w","center":[1,2],"sector":null,"locked":false}""")))
        assertNull(w.wheelHighlightSector)
        assertEquals("w", w.expandedWheelControlId)
    }

    @Test fun editorStateSnapPreviewCloseErrorAndTimelineAreDistinct() {
        val controls = listOf(codec.controlFields(key))
        val reply = codec.parseEditorReply(obj("""{"ok":true,"controls":${json(controls)},"selection":"k",
            "can_undo":true,"can_redo":false,"guides":{"x":null,"y":12.25}}"""))
        assertTrue(reply.ok); assertEquals(listOf(key), reply.controls); assertEquals("k", reply.selection)
        assertEquals(true, reply.canUndo); assertEquals(false, reply.canRedo); assertEquals(null to 12.25f, reply.guides)
        val snap = codec.parseEditorReply(obj("""{"ok":true,"position":[15.5,23],"guides":{"x":7,"y":null},
            "can_undo":false,"can_redo":true}"""))
        assertNull(snap.controls); assertEquals(15.5f to 23f, snap.position); assertEquals(7f to null, snap.guides)
        val timeline = """{"index":0,"history":[{"controls":[],"selection":null},{"controls":${json(controls)},"selection":"k"}]}"""
        val export = codec.parseEditorReply(obj("""{"ok":true,"timeline":$timeline}"""))
        assertEquals(obj(timeline), obj(export.timelineJson!!)); assertNull(export.canUndo)
        val close = codec.parseEditorReply(obj("""{"ok":true,"can_undo":false,"can_redo":false,"guides":null}"""))
        assertTrue(close.ok); assertNull(close.controls); assertNull(close.guides)
        val error = codec.parseEditorReply(obj("""{"ok":false,"error":"stale token"}"""))
        assertFalse(error.ok); assertEquals("stale token", error.error); assertNull(error.canRedo)
    }

    @Test fun previewAckSnapshotAndTickHaveDifferentPayloads() {
        val ack = codec.parsePreviewReply(obj("""{"ok":true}"""))
        assertTrue(ack.ok); assertNull(ack.snapshot); assertNull(ack.hapticsCue); assertNull(ack.nextDeadlineMs)
        val snap = codec.parsePreviewReply(obj("""{"ok":true,"snapshot":$emptySnapshot}"""))
        assertEquals(KbmOverlaySnapshot(), snap.snapshot); assertNull(snap.hapticsCue)
        val tick = codec.parsePreviewReply(obj("""{"ok":true,"snapshot":$emptySnapshot,"haptics_cue":4,"next_deadline_ms":4294967305}"""))
        assertEquals(KbmOverlaySnapshot(), tick.snapshot); assertEquals(4, tick.hapticsCue); assertEquals(4294967305L, tick.nextDeadlineMs)
        val error = codec.parsePreviewReply(obj("""{"ok":false,"error":"preview not open"}"""))
        assertFalse(error.ok); assertEquals("preview not open", error.error)
    }

    @Test fun cueRoutesToCurrentPreferenceAndNeverUsesRippleAsHapticGate() {
        for (direct in HapticLevel.entries) for (trackpad in HapticLevel.entries) for (blank in HapticLevel.entries) {
            val prefs = FeedbackPrefs(directRipple = false, trackpadRipple = false, directHaptic = direct,
                trackpadHaptic = trackpad, keyboardWheelHaptic = blank)
            for (mode in TouchMode.entries) assertEquals(
                listOf(HapticLevel.OFF, HapticLevel.LIGHT, HapticLevel.MEDIUM, HapticLevel.STRONG,
                    blank, if (mode == TouchMode.Direct) direct else trackpad),
                (0..5).map { coreHapticLevel(it, prefs, mode) })
        }
    }
}
