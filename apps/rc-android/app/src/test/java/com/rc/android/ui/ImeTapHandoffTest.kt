package com.rc.android.ui

import org.junit.Assert.*
import org.junit.Test

class ImeTapHandoffTest {
    @Test fun queuedOldReceiptCannotReopenKeyboardAfterManualTakeover() {
        val route = ImeTapHandoff()
        val gesture = route.generation
        assertTrue(route.send(gesture) { 1 })
        route.invalidate()
        assertFalse(route.take(1))
        assertFalse(route.send(gesture) { error("sent an invalidated gesture") })
        assertTrue(route.send(route.generation) { 2 })
        assertFalse(route.take(1))
        assertTrue(route.take(2))
        assertFalse(route.take(2))
    }
}
