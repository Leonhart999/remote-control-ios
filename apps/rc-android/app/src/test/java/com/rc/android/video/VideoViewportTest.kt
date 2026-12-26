package com.rc.android.video

import com.rc.android.ui.mapStreamToScreen
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class VideoViewportTest {
    @Test fun fullscreenVideoAndTouchUseTheSamePixelsAcrossRotations() {
        for ((vw, vh) in listOf(1080 to 2412, 2412 to 1080, 1024 to 576))
            for ((sw, sh) in listOf(2560 to 1440, 1080 to 1920, 5120 to 720))
                for (zoom in listOf(1f, 2.8f, 6f)) {
                    val p = VideoParams(sw, sh, zoom, 110.5f, -73.25f)
                    val r = p.fit(false, vw, vh, sw, sh)
                    for (n in listOf(0f, 0.35f, 1f)) {
                        val hit = mapStreamToScreen(n, 1f-n, vw.toFloat(), vh.toFloat(), sw, sh, zoom, p.px, p.py)!!
                        assertEquals(hit.x, r.x + n * r.w, 0.001f)
                        assertEquals(hit.y, r.y + (1f-n) * r.h, 0.001f)
                    }
                }
    }

    @Test fun hubTrayUsesDecodedAspectAndDeviceDensityNotSessionZoom() {
        val p = VideoParams(1920, 1080, zoom = 6f, px = 500f, density = 2f, outerRadius = 15f)
        assertEquals(VideoRect(0f, 0f, 960f, 540f, 30f, 0f), p.fit(true, 960, 540, 1280, 720))
        val portrait = p.fit(true, 960, 540, 1080, 1920)
        assertEquals(1f, portrait.tray)
        assertTrue(portrait.radius > 0f)
        assertEquals(1080f/1920f, portrait.w/portrait.h, 0.001f)
        assertEquals(480f, portrait.x + portrait.w/2, 0.001f)
        assertEquals(270f, portrait.y + portrait.h/2, 0.001f)
    }
}
