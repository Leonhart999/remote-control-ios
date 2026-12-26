package com.rc.android.ui

import androidx.compose.runtime.saveable.SaverScope
import com.rc.android.input.*
import org.junit.AfterClass
import org.junit.Assert.*
import org.junit.BeforeClass
import org.junit.Test
import kotlin.math.hypot

class VirtualKbmEditorLogicTest {
    companion object {
        private lateinit var host: RustInputHost
        @JvmStatic @BeforeClass fun startRust() { host = RustInputHost() }
        @JvmStatic @AfterClass fun stopRust() { host.close() }
        private fun dispatch(request: String) = host.dispatch(request)
    }

    private val key = KbmControl("key1", KbmControlType.KEY, 92f, 75f)
    private fun draft(vararg controls: KbmControl, portrait: Boolean = false) =
        KbmDraft(77, portrait, ::dispatch).apply { open(controls.toList()); assertTrue(ready) }

    @Test fun cloneUsesSmartOffsetAndAddRespectsCapacityAndUniqueIds() {
        for ((original, expected) in listOf(key to key.copy(id = "key2", x = 84f),
            key.copy(id = "left1", x = 50f) to key.copy(x = 58f),
            key.copy(id = "edge1", x = 85f) to key.copy(x = 93f))) {
            val d = draft(original)
            d.select(original.id); d.cloneSelected()
            assertEquals(expected, d.selected)
            d.deleteSelected()
            assertNull(d.selected)
            assertEquals(listOf(original), d.controls)
        }
        val d = draft(key)
        repeat(KBM_MAX_CONTROLS - 1) { d.addControl(KbmControlType.FIRE_AIM) }
        val full = d.controls
        assertEquals(KBM_MAX_CONTROLS, full.map { it.id }.distinct().size)
        d.addControl(KbmControlType.KEY); assertEquals(full, d.controls)
        d.cloneSelected(); assertEquals(full, d.controls)
    }

    @Test fun addControlUsesSpiralEmptySlotPlacement() {
        val d = draft()
        d.addControl(KbmControlType.KEY)
        assertEquals(50f, d.selected!!.x, .001f); assertEquals(50f, d.selected!!.y, .001f)
        repeat(6) {
            val old = d.controls
            d.addControl(KbmControlType.KEY)
            val c = d.selected!!
            assertTrue(c.x in KBM_MIN_X..KBM_MAX_X && c.y in KBM_MIN_Y..KBM_MAX_Y)
            assertTrue(old.all { hypot(c.x - it.x, c.y - it.y) >= 10.9f })
        }
    }

    @Test fun undoKeepsTenCommittedChangesNotSelectionsOrNoOps() {
        val d = draft(key)
        d.select(key.id)
        for (i in 1..11) d.moveControl(key.id, i + 10f, 50f, 1000f, 1000f)
        d.moveControl(key.id, 21f, 50f, 1000f, 1000f); d.select(null)
        repeat(10) { d.undo() }
        assertEquals(key.copy(x = 11f, y = 50f), d.selected)
        assertFalse(d.canUndo)
        val first = d.controls; d.undo(); assertEquals(first, d.controls)
    }

    @Test fun snapRespectsSixDpPerAxisClosestCenterAndExcludesSelf() {
        val d = draft(key, key.copy(id = "b", x = 51f, y = 15f))
        assertEquals(KbmSnap(51f, 50f, 51f, 50f), d.snap(key.id, 52f, 52f, 600f, 300f))
        assertEquals(KbmSnap(53f, 53f, null, null), d.snap(key.id, 53f, 53f, 600f, 300f))
        assertEquals(KbmSnap(92f, 75f, null, null), d.snap(key.id, 92f, 75f, 600f, 300f))
        assertEquals(KbmSnap(4f, 94f, null, null), d.snap(key.id, -1f, 110f, 600f, 600f))
        assertEquals(92f, d.snap(key.id, -1f, 110f, 600f, 300f)!!.y, 0f)
        assertFalse(d.canUndo)
    }

    @Test fun radiusAwareClampingKeepsLargeControlsInsideSafeViewport() {
        val stick = key.copy(type = KbmControlType.STICK, scale = 1.5f)
        val d = draft(stick)
        val a = d.snap(stick.id, 0f, 0f, 800f, 360f)!!
        val b = d.snap(stick.id, 100f, 100f, 800f, 360f)!!
        assertEquals(11.0625f, a.x, .01f); assertEquals(24.5833f, a.y, .01f)
        assertNull(a.guideX); assertNull(a.guideY)
        assertEquals(88.9375f, b.x, .01f); assertEquals(75.4167f, b.y, .01f)
        assertEquals(50f to 50f, clampControlPercent(0f, 100f, 200f, 300f, 300f))
    }

    @Test fun scaleCommitsRadiusClampedCoordinatesInOneUndoStep() {
        val stick = key.copy(type = KbmControlType.STICK, x = 8f, y = 83f)
        val d = draft(stick)
        d.select(stick.id); d.setScale(stick.id, 3f, 800f, 360f)
        val actual = d.selected!!
        assertEquals(1.5f, actual.scale, 0f)
        assertEquals(88.5f / 800f * 100f, actual.x, .001f)
        assertEquals(100 - 88.5f / 360f * 100f, actual.y, .001f)
        d.undo(); assertEquals(stick, d.selected); assertFalse(d.canUndo)
        val reset = draft(stick.copy(scale = .65f, x = 6f, y = 10f))
        reset.setScale(stick.id, 1f, 360f, 800f)
        assertEquals(59f / 360f * 100f, reset.controls.single().x, .001f)
        assertEquals(10f, reset.controls.single().y, .001f)
    }

    @Test fun snapSuppressesOnlyGuidesPushedOutByRadius() {
        val stick = key.copy(type = KbmControlType.STICK, scale = 60f / 59f)
        val d = draft(stick, key.copy(id = "edge", x = 4f, y = 75f))
        val a = d.snap(stick.id, 4.5f, 74f, 800f, 360f)!!
        assertEquals(7.5f, a.x, .001f); assertNull(a.guideX); assertEquals(75f, a.guideY!!, .001f)
        val b = d.snap(stick.id, 4.5f, 74f, 800f, 200f)!!
        assertEquals(70f, b.y, .001f); assertNull(b.guideX); assertNull(b.guideY)
    }

    @Test fun triggerStickAndScaleEditsDoNotMutateOriginal() {
        val stick = key.copy(id = "s", type = KbmControlType.STICK)
        val d = draft(key, stick)
        d.cycleMode(key.id); d.cycleMode(stick.id)
        assertEquals(KbmTriggerMode.TOGGLE, d.controls.first().triggerMode)
        assertEquals(KbmStickMode.FREE, d.controls.last().stickMode)
        d.setScale(key.id, 5f, 1000f, 1000f); d.moveControl(key.id, -4f, 110f, 1000f, 1000f)
        assertEquals(1.5f, d.controls.first().scale, 0f)
        assertEquals(4f, d.controls.first().x, 0f); assertEquals(94f, d.controls.first().y, 0f)
        assertEquals(KbmTriggerMode.HOLD, key.triggerMode); assertEquals(KbmStickMode.FIXED, stick.stickMode)
    }

    @Test fun wheelEditNormalizesSparseSlotsWithoutChangingAdjacentBindings() {
        val jump = KbmBinding(listOf("Space")); val fire = KbmBinding(mouseAction = KbmMouseAction.LMB)
        val wheel = key.copy(id = "w", type = KbmControlType.WHEEL, sectors = listOf(KbmWheelSector(4, jump)))
        val d = draft(key, wheel)
        d.update(key.copy(binding = jump))
        val initial = d.controls.last()
        assertEquals(wheel.normalizedSectors(), initial.sectors)
        val sectors = initial.sectors.map { if (it.index == 5) it.copy(binding = fire) else it }
        d.update(initial.copy(sectors = sectors))
        assertEquals(jump, d.controls.first().binding)
        assertEquals((0..5).toList(), d.controls.last().sectors.map { it.index })
        assertEquals(jump, d.controls.last().sectors[4].binding); assertEquals(fire, d.controls.last().sectors[5].binding)
        d.update(initial); assertNull(d.controls.last().sectors[5].binding)
        d.undo(); assertEquals(sectors, d.controls.last().sectors)
        d.undo(); assertEquals(initial, d.controls.last())
    }

    @Test fun allSixWheelSectorsAreOneUndoableAndRedoableEdit() {
        val old = KbmBinding(listOf("Q"))
        val wheel = key.copy(id = "w", type = KbmControlType.WHEEL, sectors = listOf(KbmWheelSector(2, old)))
        val d = draft(key, wheel)
        d.select(wheel.id)
        val original = d.selected!!
        val bindings = listOf(KbmBinding(listOf("1")), null, null, old, null, KbmBinding(mouseAction = KbmMouseAction.LMB))
        d.update(original.copy(sectors = bindings.mapIndexed { i, b -> KbmWheelSector(i, b) }))
        val edited = d.selected!!
        assertEquals(bindings, edited.sectors.map { it.binding }); assertEquals(key, d.controls.first())
        d.undo(); assertEquals(original, d.selected); assertFalse(d.canUndo)
        d.redo(); assertEquals(edited, d.selected); assertFalse(d.canRedo)
        d.undo(); d.deleteSelected(); assertFalse(d.canRedo)
    }

    @Test fun savedDraftKeepsSelectionUndoAndRedoWithoutCrossingProfiles() {
        val profile = VirtualKbmTemplates.defaultProfile()
        val d = draft(*profile.layouts.landscape.toTypedArray())
        val original = d.controls
        d.select("wheel")
        d.update(d.selected!!.copy(sectors = List(6) { KbmWheelSector(it, KbmBinding(listOf("F"))) }))
        val selected = d.selected
        d.moveControl("wheel", 50f, 50f, 800f, 360f)
        val end = d.controls
        d.undo()
        val saver = KbmDraft.saver(77, false, profile.id, "desktop", ::dispatch)
        val scope = object : SaverScope { override fun canBeSaved(value: Any) =
            value is Long || value is Boolean || value is String || value is ByteArray }
        val saved = with(saver) { scope.save(d) }!!
        d.close()
        val restored = saver.restore(saved)!!
        restored.open(emptyList())
        assertEquals(selected, restored.selected); restored.undo(); assertEquals(original, restored.controls)
        restored.redo(); restored.redo(); assertEquals(end, restored.controls)
        assertNull(KbmDraft.saver(77, false, KBM_BUILTIN_MMO_ID, "desktop", ::dispatch).restore(saved))
        assertNull(KbmDraft.saver(77, true, profile.id, "desktop", ::dispatch).restore(saved))
        assertNull(KbmDraft.saver(0, false, profile.id, "desktop", ::dispatch).restore(saved))
        assertNull(KbmDraft.saver(77, false, profile.id, "other", ::dispatch).restore(saved))
    }

    @Test fun offlineAndSessionOwnersKeepSeparateOrientationSlotsAndRejectStaleOwners() {
        val offline = KbmDraft(0, false, ::dispatch)
        val session = draft(key)
        val portrait = draft(key.copy(x = 12f), portrait = true)
        offline.open(emptyList())
        offline.addControl(KbmControlType.FIRE_AIM)
        session.select(key.id); session.cycleMode(key.id)
        portrait.select(key.id); portrait.moveControl(key.id, 15f, 70f, 600f, 800f)
        assertEquals(KbmControlType.FIRE_AIM, offline.controls.single().type)
        assertEquals(KbmTriggerMode.TOGGLE, session.selected!!.triggerMode)
        assertEquals(15f, portrait.selected!!.x, 0f)
        assertFalse(KbmDraft(78, false, ::dispatch).apply { open(emptyList()) }.ready)
        portrait.close(); session.undo()
        assertEquals(listOf(key), session.controls)
        assertEquals(KbmControlType.FIRE_AIM, offline.controls.single().type)
    }

    @Test fun testKeyPortConsumesNativeCuesAndDeadlinesWithoutAnyRemoteTransport() {
        val control = key.copy(x = 50f, y = 50f, binding = KbmBinding(listOf("Space")), triggerMode = KbmTriggerMode.TURBO)
        val profile = KbmProfile("test", "Test", false, KbmCameraMode.PASSTHROUGH, layouts = KbmLayouts(listOf(control)))
        val viewport = mapOf("width_px" to 800, "height_px" to 600, "density" to 1, "portrait" to false)
        for (token in listOf(0L, 77L)) {
            val port = KbmTestKeyPort(token, ::dispatch)
            assertTrue(port.call("open", "profile" to VirtualKbmCoreCodec.profileFields(profile), "viewport" to viewport).ok)
            fun touch(phase: String, t: Int) = port.call("touch", "now_ms" to t, "contacts" to listOf(mapOf(
                "id" to 17, "phase" to phase, "x_px" to 400, "y_px" to 300)))
            assertTrue(touch("down", 1).ok)
            val tick = port.call("tick", "now_ms" to 1)
            assertEquals(setOf(key.id), tick.snapshot!!.pressedControlIds)
            assertEquals(2, tick.hapticsCue); assertTrue(tick.nextDeadlineMs!! > 1)
            assertEquals(0, port.call("tick", "now_ms" to 1).hapticsCue)
            assertTrue(touch("cancel", 2).ok)
            val cancelled = port.call("tick", "now_ms" to 5000)
            assertTrue(cancelled.snapshot!!.pressedControlIds.isEmpty()); assertEquals(0L, cancelled.nextDeadlineMs)
            assertTrue(port.call("cursor_toggle", "now_ms" to 5000).ok)
            assertTrue(port.call("snapshot").snapshot!!.effectiveCursorUnlocked)
            assertTrue(port.call("close").ok); assertFalse(port.call("tick", "now_ms" to 5000).ok)
        }
        assertFalse(KbmTestKeyPort(78, ::dispatch).call("open",
            "profile" to VirtualKbmCoreCodec.profileFields(profile), "viewport" to viewport).ok)
    }

    @Test fun wheelBindingsSkipToggleOnLoadRebindAndCycling() {
        for (action in listOf(KbmMouseAction.WHEEL_UP, KbmMouseAction.WHEEL_DOWN)) {
            val binding = KbmBinding(mouseAction = action)
            val toggle = key.copy(triggerMode = KbmTriggerMode.TOGGLE)
            assertEquals(KbmTriggerMode.TAP, draft(toggle.copy(binding = binding)).controls.single().triggerMode)
            val d = draft(toggle)
            d.select(key.id); d.update(toggle.copy(binding = binding))
            assertEquals(KbmTriggerMode.TAP, d.selected!!.triggerMode)
            for (expected in listOf(KbmTriggerMode.HOLD, KbmTriggerMode.TURBO, KbmTriggerMode.TAP)) {
                d.cycleMode(key.id); assertEquals(expected, d.selected!!.triggerMode)
            }
            d.update(d.selected!!.copy(binding = null)); assertNull(d.selected!!.binding)
        }
    }

    @Test fun passthroughUsesLookSensitivityForEitherLayoutAndShareErrorsAreLocalized() {
        val mmo = VirtualKbmTemplates.builtinProfiles().single { it.id == KBM_BUILTIN_MMO_ID }
        assertEquals(KbmCameraMode.PASSTHROUGH, mmo.cameraMode)
        assertTrue(mmo.copy(layouts = mmo.layouts.copy(landscape = emptyList())).canAdjustLookSensitivity())
        assertTrue(mmo.copy(layouts = mmo.layouts.copy(portrait = emptyList())).canAdjustLookSensitivity())
        assertFalse(mmo.copy(layouts = KbmLayouts()).canAdjustLookSensitivity())
        for (code in KbmImportErrorCode.entries) {
            val zh = shareError(true, code)
            val en = shareError(false, code)
            assertFalse(zh.contains(code.name))
            assertFalse(en.contains(code.name))
            assertNotEquals(zh, en)
        }
    }

    @Test fun initialArmedModifiersPrePopulatesOnlyForComboBindings() {
        assertEquals(emptySet<String>(), initialArmedModifiers(null))
        assertEquals(emptySet<String>(), initialArmedModifiers(KbmBinding(listOf("Space"))))
        assertEquals(emptySet<String>(), initialArmedModifiers(KbmBinding(listOf("Shift"))))
        assertEquals(emptySet<String>(), initialArmedModifiers(KbmBinding(mouseAction = KbmMouseAction.LMB)))
        assertEquals(setOf("Ctrl"), initialArmedModifiers(KbmBinding(listOf("Ctrl", "C"))))
        assertEquals(setOf("Ctrl", "Shift"), initialArmedModifiers(KbmBinding(listOf("Ctrl", "Shift", "X"))))
        assertEquals(setOf("Ctrl"), initialArmedModifiers(KbmBinding(listOf("Ctrl"), mouseAction = KbmMouseAction.LMB)))
    }

    @Test fun toggleArmedModifierEnforcesValidModifiersAndComboCap() {
        var armed = emptySet<String>()
        armed = toggleArmedModifier(armed, "Space")
        assertEquals(emptySet<String>(), armed)

        armed = toggleArmedModifier(armed, "Ctrl")
        armed = toggleArmedModifier(armed, "Shift")
        armed = toggleArmedModifier(armed, "Alt")
        assertEquals(setOf("Ctrl", "Shift", "Alt"), armed)

        // Cap at KBM_MAX_COMBO_KEYS - 1 (3) modifiers so room remains for primary key/mouse action.
        armed = toggleArmedModifier(armed, "Win")
        assertEquals(setOf("Ctrl", "Shift", "Alt"), armed)

        // Toggling an existing modifier removes it.
        armed = toggleArmedModifier(armed, "Shift")
        assertEquals(setOf("Ctrl", "Alt"), armed)
    }

    @Test fun fourthModifierPreservesPrimaryKeyOrMouseAndLabel() {
        val mods = listOf("Ctrl", "Shift", "Alt")
        for (binding in listOf(
            KbmBinding(mods + "C", label = "Copy"),
            KbmBinding(mods, KbmMouseAction.RMB, "Aim"),
        )) {
            val armed = initialArmedModifiers(binding)
            val (preserved, selected) = toggleBindingModifier(binding, armed, "Win")
            assertSame(binding, preserved)
            assertEquals(mods.toSet(), selected)
        }
    }

    @Test fun comboBindingBuildersNormalizeDeduplicateAndPreserveLabel() {
        val base = KbmBinding(keyIds = listOf("Space"), mouseAction = KbmMouseAction.RMB, label = "Act")
        val keyCombo = buildKeyComboBinding(base, setOf("Alt", "Ctrl"), "C")
        assertEquals(listOf("Ctrl", "Alt", "C"), keyCombo.keyIds)
        assertNull(keyCombo.mouseAction)
        assertEquals("Act", keyCombo.label)

        val mouseCombo = buildMouseComboBinding(base, setOf("Win", "Ctrl"), KbmMouseAction.LMB)
        assertEquals(listOf("Ctrl", "Win"), mouseCombo.keyIds)
        assertEquals(KbmMouseAction.LMB, mouseCombo.mouseAction)
        assertEquals("Act", mouseCombo.label)
    }

    @Test fun compactDisplayTextAndButtonFontSizeFitCombosCleanly() {
        assertEquals("Ctrl+C", KbmBinding(listOf("Ctrl", "C")).compactDisplayText())
        assertEquals("Alt+Tab", KbmBinding(listOf("Alt", "Tab")).compactDisplayText())
        assertEquals("Ctrl+LMB", KbmBinding(listOf("Ctrl"), KbmMouseAction.LMB).compactDisplayText())
        assertEquals("C+S+X", KbmBinding(listOf("Ctrl", "Shift", "X")).compactDisplayText())
        assertEquals("C+S+LMB", KbmBinding(listOf("Ctrl", "Shift"), KbmMouseAction.LMB).compactDisplayText())
        assertEquals("Custom", KbmBinding(listOf("Ctrl", "Shift", "X"), label = "Custom").compactDisplayText())

        val f1 = kbmButtonLabelFontSizeSp("W", 1f)
        val f3 = kbmButtonLabelFontSizeSp("Esc", 1f)
        val f5 = kbmButtonLabelFontSizeSp("Space", 1f)
        val f6 = kbmButtonLabelFontSizeSp("Ctrl+C", 1f)
        val f8 = kbmButtonLabelFontSizeSp("Ctrl+LMB", 1f)
        assertTrue(f1 > f3 && f3 > f5 && f5 > f6 && f6 > f8)
        assertEquals(f6 * 1.25f, kbmButtonLabelFontSizeSp("Ctrl+C", 1.25f), 1e-4f)
    }

    @Test fun turboTriggerModeCyclesClampsRateSupportsUndoAndClones() {
        val d = draft(key); d.select(key.id)
        d.update(key.copy(turboRateHz = KBM_DEFAULT_TURBO_RATE_HZ)); assertFalse(d.canUndo)
        d.cycleMode(key.id); assertEquals(KbmTriggerMode.TOGGLE, d.selected!!.triggerMode)
        d.cycleMode(key.id); assertEquals(KbmTriggerMode.TURBO, d.selected!!.triggerMode)
        assertEquals(KBM_DEFAULT_TURBO_RATE_HZ, d.selected!!.turboRateHz)
        d.update(d.selected!!.copy(turboRateHz = KBM_DEFAULT_TURBO_RATE_HZ))
        for ((input, expected) in listOf(1 to KBM_MIN_TURBO_RATE_HZ, 99 to KBM_MAX_TURBO_RATE_HZ, 10 to 10)) {
            d.update(d.selected!!.copy(turboRateHz = input)); assertEquals(expected, d.selected!!.turboRateHz)
        }
        d.cloneSelected(); assertEquals(KbmTriggerMode.TURBO, d.selected!!.triggerMode); assertEquals(10, d.selected!!.turboRateHz)
        d.undo(); d.undo(); assertEquals(KBM_MAX_TURBO_RATE_HZ, d.selected!!.turboRateHz)
        d.cycleMode(key.id); assertEquals(KbmTriggerMode.TAP, d.selected!!.triggerMode)
        d.cycleMode(key.id); assertEquals(KbmTriggerMode.HOLD, d.selected!!.triggerMode)
    }

    @Test fun setHapticUpdatesPerControlLevelSupportsUndoAndClones() {
        val d = draft(key); d.select(key.id)
        assertEquals(KbmControlHaptic.MEDIUM, d.selected!!.haptic)
        d.update(key.copy(haptic = KbmControlHaptic.MEDIUM)); assertFalse(d.canUndo)
        d.update(key.copy(haptic = KbmControlHaptic.STRONG)); assertEquals(KbmControlHaptic.STRONG, d.selected!!.haptic)
        d.cloneSelected(); assertEquals(KbmControlHaptic.STRONG, d.selected!!.haptic)
        d.undo(); d.update(key.copy(haptic = KbmControlHaptic.OFF)); assertEquals(KbmControlHaptic.OFF, d.selected!!.haptic)
        d.undo(); assertEquals(KbmControlHaptic.STRONG, d.selected!!.haptic)
        d.undo(); assertEquals(KbmControlHaptic.MEDIUM, d.selected!!.haptic)
    }

    @Test fun addControlAssignsSensibleDefaultHapticsPerType() {
        val d = draft()
        for ((type, level) in listOf(KbmControlType.FIRE_AIM to KbmControlHaptic.STRONG,
            KbmControlType.STICK to KbmControlHaptic.LIGHT, KbmControlType.LOOK_ORB to KbmControlHaptic.LIGHT,
            KbmControlType.KEY to KbmControlHaptic.MEDIUM, KbmControlType.WHEEL to KbmControlHaptic.MEDIUM)) {
            d.addControl(type); assertEquals(level, d.selected!!.haptic)
        }
    }

    @Test fun fireAimSupportsAllFourTriggerModesAndTurboRate() {
        val fire = key.copy(type = KbmControlType.FIRE_AIM, binding = KbmBinding(mouseAction = KbmMouseAction.LMB))
        val d = draft(fire); d.select(fire.id); assertEquals(KbmTriggerMode.HOLD, d.selected!!.triggerMode)
        for (next in listOf(KbmTriggerMode.TOGGLE, KbmTriggerMode.TURBO, KbmTriggerMode.TAP, KbmTriggerMode.HOLD)) {
            d.cycleMode(fire.id); assertEquals(next, d.selected!!.triggerMode)
            if (next == KbmTriggerMode.TURBO) {
                d.update(d.selected!!.copy(turboRateHz = 11)); assertEquals(11, d.selected!!.turboRateHz)
            }
        }
    }
}
