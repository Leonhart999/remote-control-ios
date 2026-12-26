package com.rc.android.video

import android.opengl.GLES20.*
import android.opengl.GLES30
import android.util.Log
import com.rc.android.ui.HubStageFit
import com.rc.android.ui.computeVideoRect
import java.nio.ByteBuffer
import kotlin.math.abs
import kotlin.math.roundToInt

internal data class VideoRect(val x: Float, val y: Float, val w: Float, val h: Float,
                              val radius: Float = 0f, val tray: Float = 0f) {
    fun mix(to: VideoRect, t: Float): VideoRect {
        fun lerp(a: Float, b: Float) = a + (b - a) * t
        return VideoRect(lerp(x, to.x), lerp(y, to.y), lerp(w, to.w), lerp(h, to.h),
            lerp(radius, to.radius), lerp(tray, to.tray))
    }
}

internal data class VideoParams(val w: Int = 1920, val h: Int = 1080, val zoom: Float = 1f,
                                val px: Float = 0f, val py: Float = 0f, val density: Float = 1f,
                                val outerRadius: Float = 14f, val dark: Boolean = true,
                                val token: Int = 0, val sample: Boolean = false) {
    fun fit(hub: Boolean, vw: Int, vh: Int, sw: Int, sh: Int): VideoRect {
        if (hub) {
            val fit = HubStageFit.compute(vw / density, vh / density, sw.toFloat(), sh.toFloat(), outerRadius)
            return VideoRect(fit.x * density, fit.y * density, fit.w * density, fit.h * density,
                fit.radius * density, if (fit.tray) 1f else 0f)
        }
        // Window callbacks provide positive dimensions. Use the touch mapper's exact fit.
        val (baseW, baseH) = computeVideoRect(vw.toFloat(), vh.toFloat(), sw, sh)!!
        val z = zoom.coerceIn(1f, 6f)
        val w = baseW * z
        val h = baseH * z
        return VideoRect(vw * 0.5f + px - w * 0.5f, vh * 0.5f + py - h * 0.5f, w, h)
    }
}

// Both Hub-only passes sample the same external texture and full-screen quad.
private class OffscreenPass(private val fragment: String) {
    private val program by lazy {
        try { VideoProgram(QUAD_VERTEX, fragment) }
        catch (e: IllegalStateException) { Log.w("GlVideoRenderer", "Hub shader unavailable", e); null }
    }
    private var fbo = 0
    var texture = 0
        private set
    private var width = 0
    private var height = 0

    fun render(gl: VideoGl, w: Int, h: Int): Boolean {
        val shader = program ?: return false
        if (texture == 0) {
            texture = newVideoTexture(GL_TEXTURE_2D)
            val id = IntArray(1)
            glGenFramebuffers(1, id, 0)
            fbo = id[0]
        }
        glBindFramebuffer(GL_FRAMEBUFFER, fbo)
        if (width != w || height != h) {
            glBindTexture(GL_TEXTURE_2D, texture)
            glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, null)
            glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, texture, 0)
            if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) {
                glBindFramebuffer(GL_FRAMEBUFFER, 0)
                return false
            }
            width = w
            height = h
        }
        glViewport(0, 0, w, h)
        glUseProgram(shader.id)
        glUniformMatrix4fv(shader["uStMatrix"], 1, false, gl.matrix, 0)
        glUniform2f(shader["uTexelSize"], 1f / w, 1f / h)
        glDrawArrays(GL_TRIANGLE_STRIP, 0, 4)
        return true // caller reads, then restores the window framebuffer
    }

    fun release() {
        if (texture == 0) return
        glDeleteTextures(1, intArrayOf(texture), 0)
        glDeleteFramebuffers(1, intArrayOf(fbo), 0)
        texture = 0
        width = 0
        height = 0
    }
}

internal class HubVideoStage(private val gl: VideoGl, initialToken: Int) {
    private val snapshot = OffscreenPass(COPY_FRAME)
    private var token = initialToken
    private var oldW = 0
    private var oldH = 0
    private var oldGen = 0
    private var from = VideoRect(0f, 0f, 1f, 1f)
    private var drawn: VideoRect? = null
    private var lastVw = 0
    private var lastVh = 0
    private var armUntil = 0L
    private var start = 0L
    private var mix = 1f
    val armed get() = armUntil != 0L
    val animating get() = start != 0L

    fun beforeLatch(p: VideoParams, vw: Int, vh: Int, sw: Int, sh: Int, gen: Int, now: Long) {
        if (abs(vw - lastVw) > 2 || abs(vh - lastVh) > 2) {
            start = 0; armUntil = 0; drawn = null; snapshot.release()
        }
        lastVw = vw
        lastVh = vh
        if (p.token == token) return
        token = p.token
        val rect = drawn ?: return
        if (animating && now - start < 250L) return
        val scale = minOf(1f, 960f / maxOf(sw, sh), vw.toFloat() / sw, vh.toFloat() / sh)
        if (!snapshot.render(gl, (sw * scale).roundToInt().coerceAtLeast(1),
                (sh * scale).roundToInt().coerceAtLeast(1))) return
        glBindFramebuffer(GL_FRAMEBUFFER, 0)
        oldW = sw; oldH = sh; oldGen = gen
        from = rect; mix = 0f; start = 0; armUntil = now + 900L
    }

    fun rect(target: VideoRect, sw: Int, sh: Int, gen: Int, resized: Boolean, now: Long): VideoRect {
        if (armed) {
            if (now >= armUntil) { armUntil = 0; snapshot.release() }
            else if (oldW != sw || oldH != sh || (oldGen > 0 && gen > 0 && oldGen != gen)) {
                armUntil = 0; start = now
            } else return from
        } else if (resized) {
            drawn?.let {
                if (abs(it.w - target.w) > 0.5f || abs(it.h - target.h) > 0.5f ||
                    abs(it.radius - target.radius) > 0.5f || it.tray != target.tray) {
                    from = it; start = now; snapshot.release()
                }
            }
        }
        val t = if (animating) ((now - start) / 190f).coerceIn(0f, 1f) else 1f
        val k = 1f - (1f - t) * (1f - t) * (1f - t)
        if (t >= 1f) { start = 0; snapshot.release() }
        mix = if (snapshot.texture != 0) k else 1f
        return (if (t < 1f) from.mix(target, k) else target).also { drawn = it }
    }

    fun bindPrevious(video: VideoProgram) {
        glUniform1f(video["uMix"], mix)
        if (snapshot.texture == 0) return
        glUniform2f(video["uPrevTexSize"], oldW.toFloat(), oldH.toFloat())
        glActiveTexture(GL_TEXTURE1)
        glBindTexture(GL_TEXTURE_2D, snapshot.texture)
        glActiveTexture(GL_TEXTURE0)
    }

    fun armDeadline() = armUntil
}

internal class HubColorSampler(private val gl: VideoGl) {
    private val pass = OffscreenPass(SAMPLE_COLOR)
    private val pixels = ByteBuffer.allocateDirect(64)
    private var pbo = 0
    private var fence = 0L
    private var token = 0
    private var dirty = true
    private var settleAt = 0L
    private var last = 0L

    fun invalidate(now: Long) { dirty = true; settleAt = now + 120L }

    // Returns the next required idle wakeup. Steady video drives its own 3.5s sampling.
    fun step(now: Long, currentToken: Int, color: (Int, Float, Float, Float) -> Unit): Long {
        if (fence != 0L) {
            val result = GLES30.glClientWaitSync(fence, 0, 0L)
            if (result == GLES30.GL_TIMEOUT_EXPIRED) return now + 16L
            GLES30.glDeleteSync(fence)
            fence = 0
            if (result != GLES30.GL_WAIT_FAILED && !dirty && token == currentToken) {
                GLES30.glBindBuffer(GLES30.GL_PIXEL_PACK_BUFFER, pbo)
                val mapped = GLES30.glMapBufferRange(GLES30.GL_PIXEL_PACK_BUFFER, 0, 64, GLES30.GL_MAP_READ_BIT) as? ByteBuffer
                if (mapped != null) {
                    pixels.clear()
                    pixels.put(mapped)
                    if (GLES30.glUnmapBuffer(GLES30.GL_PIXEL_PACK_BUFFER)) emit(color)
                }
                GLES30.glBindBuffer(GLES30.GL_PIXEL_PACK_BUFFER, 0)
            }
        }
        if (dirty && now < settleAt) return settleAt
        if (!dirty && now - last < 3500L) return 0
        dirty = false; last = now; token = currentToken
        if (!pass.render(gl, 4, 4)) return 0
        if (gl.es3) {
            if (pbo == 0) {
                val id = IntArray(1)
                GLES30.glGenBuffers(1, id, 0)
                pbo = id[0]
                GLES30.glBindBuffer(GLES30.GL_PIXEL_PACK_BUFFER, pbo)
                GLES30.glBufferData(GLES30.GL_PIXEL_PACK_BUFFER, 64, null, GLES30.GL_STREAM_READ)
            } else GLES30.glBindBuffer(GLES30.GL_PIXEL_PACK_BUFFER, pbo)
            GLES30.glReadPixels(0, 0, 4, 4, GL_RGBA, GL_UNSIGNED_BYTE, 0)
            fence = GLES30.glFenceSync(GLES30.GL_SYNC_GPU_COMMANDS_COMPLETE, 0)
            GLES30.glBindBuffer(GLES30.GL_PIXEL_PACK_BUFFER, 0)
            glFlush()
        } else {
            pixels.clear()
            glReadPixels(0, 0, 4, 4, GL_RGBA, GL_UNSIGNED_BYTE, pixels)
            emit(color)
        }
        glBindFramebuffer(GL_FRAMEBUFFER, 0)
        return if (fence != 0L) now + 16L else 0L
    }

    private fun emit(color: (Int, Float, Float, Float) -> Unit) {
        fun channel(offset: Int): Float = (0 until 16).sumOf {
            pixels[it * 4 + offset].toInt() and 255
        } / (16f * 255f)
        color(token, channel(0), channel(1), channel(2))
    }
}
