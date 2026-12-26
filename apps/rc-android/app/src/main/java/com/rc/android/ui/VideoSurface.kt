package com.rc.android.ui

import android.view.Surface
import android.view.SurfaceView
import androidx.compose.runtime.Composable
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.viewinterop.AndroidView
import com.rc.android.video.GlVideoSurfaceView
import com.rc.android.video.VideoParams
import com.rc.android.video.GlVideoTextureView
import kotlin.math.roundToInt

internal class ViewportTransformState {
    val zoom = mutableFloatStateOf(1f)
    val panX = mutableFloatStateOf(0f)
    val panY = mutableFloatStateOf(0f)
    val isZoomed by derivedStateOf { zoom.floatValue > 1.05f }
    // The capsule shows one decimal and its reset button appears above 1.02x.
    val badgeZoom = derivedStateOf {
        val scale = zoom.floatValue
        if (scale <= 1.02f) 1f else maxOf(1.03f, (scale * 10f).roundToInt() / 10f)
    }
}

/** Zero-copy fullscreen canvas. Viewport reads invalidate only AndroidView, not the screen. */
@Composable
internal fun ViewportVideoSurface(
    streamWidth: Int,
    streamHeight: Int,
    onSurfaceReady: (Surface) -> Unit,
    onSurfaceDestroyed: (Surface) -> Unit,
    modifier: Modifier = Modifier,
    onVideoViewChanged: ((GlVideoSurfaceView?) -> Unit)? = null,
    onSurfaceViewReady: ((SurfaceView?) -> Unit)? = null,
    onFirstRealFrameRendered: (() -> Unit)? = null,
    readViewport: () -> AutoFocusViewport,
) {
    val focused = LocalWindowInfo.current.isWindowFocused
    AndroidView(
        modifier = modifier,
        factory = { ctx -> GlVideoSurfaceView(ctx, onSurfaceReady, onSurfaceDestroyed).also {
            onVideoViewChanged?.invoke(it)
            onSurfaceViewReady?.invoke(it)
        } },
        onRelease = {
            it.renderer.firstFrame = null
            onVideoViewChanged?.invoke(null)
            onSurfaceViewReady?.invoke(null)
            it.renderer.stop()
        },
        update = { view ->
            view.renderer.firstFrame = onFirstRealFrameRendered
            view.focus(focused)
            val (zoom, px, py) = readViewport()
            view.renderer.configure(VideoParams(streamWidth.coerceAtLeast(1), streamHeight.coerceAtLeast(1), zoom, px, py))
        },
    )
}

/** A fixed-size transparent output above the native frosted Hub stage. */
@Composable
fun HubStageVideoSurface(
    streamWidth: Int,
    streamHeight: Int,
    outerCornerRadius: Dp,
    darkTheme: Boolean,
    switchToken: Int,
    onSurfaceReady: (Surface) -> Unit,
    onSurfaceDestroyed: (Surface) -> Unit,
    modifier: Modifier = Modifier,
    sampleColor: Boolean = false,
    onDominantColor: ((Float, Float, Float) -> Unit)? = null,
    onTextureViewChanged: ((GlVideoTextureView?) -> Unit)? = null,
    onFirstRealFrameRendered: (() -> Unit)? = null,
) {
    val focused = LocalWindowInfo.current.isWindowFocused
    val density = LocalDensity.current.density
    AndroidView(
        modifier = modifier,
        factory = { ctx -> GlVideoTextureView(ctx, onSurfaceReady, onSurfaceDestroyed).also {
            onTextureViewChanged?.invoke(it)
        } },
        onRelease = {
            it.renderer.firstFrame = null
            onTextureViewChanged?.invoke(null)
            it.renderer.stop()
        },
        update = { view ->
            view.renderer.firstFrame = onFirstRealFrameRendered
            view.focus(focused)
            view.renderer.configure(VideoParams(streamWidth.coerceAtLeast(1), streamHeight.coerceAtLeast(1),
                density = density, outerRadius = outerCornerRadius.value, dark = darkTheme,
                token = switchToken, sample = sampleColor), onDominantColor)
        },
    )
}
