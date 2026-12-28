package com.rc.android.ui

import com.rc.android.model.MonitorInfo
import com.rc.android.model.RcUiState
import com.rc.android.model.SessionPhase
import com.rc.android.state.withDecodedFrame
import com.rc.android.state.withStreamInfo
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertSame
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

    @Test fun qualityShowsActualStreamInsteadOfMonitorOrLayoutDefault() {
        val empty = RcUiState()
        val monitor = MonitorInfo(index = 0, name = "4K", x = 0, y = 0, width = 3840, height = 2160,
            primary = true, rotation = 0)
        val waiting = empty.copy(monitors = listOf(monitor))
        assertEquals("—", controlCenterStreamSizeText(empty, false))
        assertEquals("3840×2160", controlCenterStreamSizeText(waiting, false))
        assertEquals("3840×2160", controlCenterStreamSizeText(waiting.withStreamInfo(JSONObject().put("width", 1280)), false))

        val info = JSONObject().put("width", 1280).put("height", 720).put("software_encoder", true)
        val reported = waiting.withStreamInfo(info)
        assertEquals("1280×720 · Software", controlCenterStreamSizeText(reported, false))
        assertEquals("1280×720 · 软编", controlCenterStreamSizeText(reported, true))
        val decoded = reported.withDecodedFrame(1, 1, 720, 1280)
        info.remove("software_encoder")
        assertEquals("720×1280", controlCenterStreamSizeText(decoded.withStreamInfo(info), false))
        assertEquals("—", controlCenterStreamSizeText(decoded.withoutSession(), false))
    }

    @Test fun queuedStreamCallbacksCannotRepopulateAnEndedSession() {
        for (phase in listOf(SessionPhase.Disconnected, SessionPhase.Error)) {
            val ended = RcUiState(sessionPhase = phase)
            assertSame(ended, ended.withDecodedFrame(2, 2, 720, 1280))
            assertSame(ended, ended.withStreamInfo(JSONObject().put("software_encoder", true)))
        }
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
