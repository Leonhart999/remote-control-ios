package com.rc.android.input

import android.content.Context
import com.rc.android.model.FeedbackPrefs
import com.rc.android.model.HapticLevel
import com.rc.android.model.TouchMode

fun KbmControlHaptic.toHapticLevel(): HapticLevel = when (this) {
    KbmControlHaptic.OFF -> HapticLevel.OFF
    KbmControlHaptic.LIGHT -> HapticLevel.LIGHT
    KbmControlHaptic.MEDIUM -> HapticLevel.MEDIUM
    KbmControlHaptic.STRONG -> HapticLevel.STRONG
}

internal fun coreHapticLevel(cue: Int, prefs: FeedbackPrefs, mode: TouchMode): HapticLevel = when (cue) {
    0 -> HapticLevel.OFF
    1 -> HapticLevel.LIGHT
    2 -> HapticLevel.MEDIUM
    3 -> HapticLevel.STRONG
    4 -> prefs.keyboardWheelHaptic
    5 -> when (mode) {
        TouchMode.Direct -> prefs.directHaptic
        TouchMode.Trackpad -> prefs.trackpadHaptic
    }
    else -> error("Unknown core haptics cue: $cue")
}

class VirtualKbmHapticsPlayer(
    context: Context,
) {
    private val appContext = context.applicationContext

    fun playCoreCue(cue: Int, prefs: FeedbackPrefs, mode: TouchMode, holdArm: Boolean = false) {
        val level = coreHapticLevel(if (holdArm && cue == 2) 5 else cue, prefs, mode)
        if (level != HapticLevel.OFF) play(level)
    }

    fun play(level: HapticLevel) {
        VirtualGamepadHaptics.play(appContext, level, preview = false)
    }

    fun playPreview(level: KbmControlHaptic) {
        VirtualGamepadHaptics.play(appContext, level.toHapticLevel(), preview = true)
    }
}
