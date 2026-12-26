package com.rc.android.ui

import org.junit.Assert.assertEquals
import org.junit.Test

class ThreeFingerKeyboardTest {
    private fun effects(barOpen: Boolean, autoIme: Boolean) = buildList<String> {
        toggleThreeFingerKeyboard(barOpen, autoIme, close = { add("close") },
            open = { add(if (it) "bar + IME" else "bar only") })
    }

    @Test fun collapsedBarOpensWithDirectIme() =
        assertEquals(listOf("bar + IME"), effects(false, true))

    @Test fun openBarAlwaysClosesInOneStep() =
        assertEquals(listOf("close"), effects(true, true))

    @Test fun preferenceOffOpensToolbarOnlyAndStillClosesWhenOpen() {
        assertEquals(listOf("bar only"), effects(false, false))
        assertEquals(listOf("close"), effects(true, false))
    }
}
