package com.rc.android.ui

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class FullscreenPresentationTest {
    @Test fun restoredFreeCapsuleNearBezelStaysExpanded() {
        assertNull(CapsuleLayoutState(nx = 0.5f, ny = 68f / 800f).dockedEdge)
        assertNull(CapsuleLayoutState(nx = 0.5f, ny = 0.94f).dockedEdge)
        assertNull(CapsuleLayoutState(nx = 0.02f, ny = 0.5f, shape = CapsuleShape.Vertical).dockedEdge)
    }

    @Test fun restoredSnapsKeepTheirExactEdges() {
        assertEquals(CapsuleSnapEdge.Top, CapsuleLayoutState(ny = 0f).dockedEdge)
        assertEquals(CapsuleSnapEdge.Bottom, CapsuleLayoutState(ny = 1f).dockedEdge)
        assertEquals(CapsuleSnapEdge.Left, CapsuleLayoutState(nx = 0f, shape = CapsuleShape.Vertical).dockedEdge)
        assertEquals(CapsuleSnapEdge.Right, CapsuleLayoutState(nx = 1f, shape = CapsuleShape.Vertical).dockedEdge)
    }

    @Test fun bitrateUsesKbpsBelowOneMbps() {
        assertEquals("—", controlCenterBitrateText(-1))
        assertEquals("—", controlCenterBitrateText(0))
        assertEquals("1 kbps", controlCenterBitrateText(1))
        assertEquals("24 kbps", controlCenterBitrateText(24))
        assertEquals("999 kbps", controlCenterBitrateText(999))
        assertEquals("1.0 Mbps", controlCenterBitrateText(1000))
        assertEquals("1.5 Mbps", controlCenterBitrateText(1500))
    }
}
