package com.rc.android.input

import android.content.ContentResolver
import android.content.Context
import android.content.ContextWrapper
import com.rc.android.model.FeedbackPrefs
import com.rc.android.model.HapticLevel
import com.rc.android.model.TouchMode
import org.junit.Assert.assertEquals
import org.junit.Test

class VirtualKbmLiveHapticsTest {
    @Test fun kbmControlHapticMapsDirectlyToUnifiedHapticLevel() {
        assertEquals(HapticLevel.OFF, KbmControlHaptic.OFF.toHapticLevel())
        assertEquals(HapticLevel.LIGHT, KbmControlHaptic.LIGHT.toHapticLevel())
        assertEquals(HapticLevel.MEDIUM, KbmControlHaptic.MEDIUM.toHapticLevel())
        assertEquals(HapticLevel.STRONG, KbmControlHaptic.STRONG.toHapticLevel())
    }

    @Test fun hapticsPlayerIgnoresOffDoesNotThrottleRapidCallsAndPreviewDoesNotBlockNextPlay() {
        VirtualGamepadHaptics.resetArbitrationForTest()
        try {
            // Count dispatches entering VirtualGamepadHaptics.play past the OFF guard.
            var dispatches = 0
            val innerContext = object : ContextWrapper(null) {
                override fun getApplicationContext(): Context = this
                override fun getContentResolver(): ContentResolver? = null
                override fun getSystemService(name: String): Any? = null
            }
            val appContext = object : ContextWrapper(null) {
                override fun getApplicationContext(): Context {
                    dispatches++
                    return innerContext
                }
            }
            val context = object : ContextWrapper(null) {
                override fun getApplicationContext(): Context = appContext
            }
            val player = VirtualKbmHapticsPlayer(context)
            val prefs = FeedbackPrefs(directHaptic = HapticLevel.OFF, keyboardWheelHaptic = HapticLevel.OFF)
            assertEquals(0, dispatches)

            // OFF does nothing across all overloads.
            player.playCoreCue(0, prefs, TouchMode.Direct)
            player.play(HapticLevel.OFF)
            player.playCoreCue(2, prefs, TouchMode.Direct, holdArm = true)
            player.playCoreCue(5, prefs, TouchMode.Direct)
            player.playCoreCue(4, prefs, TouchMode.Direct)
            player.playPreview(KbmControlHaptic.OFF)
            assertEquals(0, dispatches)

            // Rapid consecutive calls within 17ms are NOT dropped.
            player.playCoreCue(1, prefs, TouchMode.Direct)
            assertEquals(1, dispatches)
            player.playCoreCue(3, prefs, TouchMode.Direct)
            assertEquals(2, dispatches)
            player.play(HapticLevel.MEDIUM)
            assertEquals(3, dispatches)

            // Preview fires immediately and does NOT block the next play.
            player.playPreview(KbmControlHaptic.STRONG)
            assertEquals(4, dispatches)
            player.playCoreCue(2, prefs, TouchMode.Direct)
            assertEquals(5, dispatches)
        } finally {
            VirtualGamepadHaptics.resetArbitrationForTest()
        }
    }
}
