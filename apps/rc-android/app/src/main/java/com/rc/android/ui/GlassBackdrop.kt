package com.rc.android.ui

import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.Shader
import android.os.Build
import android.os.SystemClock
import androidx.annotation.RequiresApi
import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.RenderEffect
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.asComposeRenderEffect
import androidx.compose.ui.graphics.drawscope.ContentDrawScope
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.layer.GraphicsLayer
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.rememberGraphicsLayer
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.findRootCoordinates
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.node.DrawModifierNode
import androidx.compose.ui.node.GlobalPositionAwareModifierNode
import androidx.compose.ui.node.ModifierNodeElement
import androidx.compose.ui.node.invalidateDraw
import androidx.compose.ui.node.requireGraphicsContext
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import com.rc.android.model.DEFAULT_GLASS_BLUR
import com.rc.android.model.DEFAULT_GLASS_TRANSLUCENCY
import com.rc.android.model.GLASS_SCALE_BASELINE
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.roundToInt

/** Global glass translucency (0 = richer/more opaque, 50 = default baseline, 100 = clearer). */
val LocalGlassTranslucency = staticCompositionLocalOf { DEFAULT_GLASS_TRANSLUCENCY }

/** Global glass blur intensity (0 = clear/no blur, 50 = default baseline, 100 = 2x blur radius). */
val LocalGlassBlur = staticCompositionLocalOf { DEFAULT_GLASS_BLUR }

/**
 * Scales a glass blur radius from user blur strength (0..100).
 * 0 = 0.dp (pure clear glass), 50 = [baseRadius] verbatim, 100 = [baseRadius] * 2f.
 */
fun scaleGlassBlurRadius(baseRadius: Dp, blur: Int): Dp {
    val b = blur.coerceIn(0, 100)
    if (b == GLASS_SCALE_BASELINE) return baseRadius
    if (b == 0) return 0.dp
    return baseRadius * (b / GLASS_SCALE_BASELINE.toFloat())
}

/** Live downscaled video frame captured from the fullscreen SurfaceView for real-time backdrop blur. */
val LocalVideoBackdrop = compositionLocalOf<ImageBitmap?> { null }

/**
 * Scales a glass overlay tint alpha from user translucency (0..100).
 * 50 preserves [baseAlpha] verbatim; lower values linearly interpolate up to [maxAlpha]
 * (0 hits [maxAlpha], defaulting to 1.0f fully opaque),
 * higher values reduce opacity down to [baseAlpha] * [minFactor] so text/icons stay legible.
 */
fun scaleGlassOverlayAlpha(
    baseAlpha: Float,
    translucency: Int,
    maxAlpha: Float = 1.0f,
    minFactor: Float = 0.28f,
    @Suppress("UNUSED_PARAMETER") maxFactor: Float = 1.35f,
): Float {
    val t = translucency.coerceIn(0, 100)
    if (t == GLASS_SCALE_BASELINE) return baseAlpha
    return if (t < GLASS_SCALE_BASELINE) {
        val k = (GLASS_SCALE_BASELINE - t) / GLASS_SCALE_BASELINE.toFloat()
        (baseAlpha + (maxAlpha - baseAlpha) * k).coerceIn(0f, maxAlpha)
    } else {
        val k = (t - GLASS_SCALE_BASELINE) / (100 - GLASS_SCALE_BASELINE).toFloat()
        (baseAlpha * (1f - (1f - minFactor) * k)).coerceIn(0f, maxAlpha)
    }
}

fun Color.withGlassTranslucency(
    translucency: Int,
    maxAlpha: Float = 1.0f,
    minFactor: Float = 0.28f,
    maxFactor: Float = 1.35f,
): Color {
    val scaled = scaleGlassOverlayAlpha(alpha, translucency, maxAlpha, minFactor, maxFactor)
    return if (scaled == alpha) this else copy(alpha = scaled)
}

/**
 * Real frosted glass. The page records what it draws into [layer]; glass surfaces placed
 * above it draw that recording again, blurred, behind their own content.
 */
@Stable
class GlassBackdrop internal constructor(internal val layer: GraphicsLayer) {
    internal var origin by mutableStateOf(Offset.Zero)
    internal var hasRecording by mutableStateOf(false)
    internal var recordingVersion by mutableLongStateOf(0L)
    internal var nextRecordingVersion = 0L
}

/** Backdrop blur needs RenderEffect (Android 12+); older systems keep the plain tinted glass. */
val supportsBackdropBlur: Boolean = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S

@Composable
fun rememberGlassBackdrop(): GlassBackdrop {
    val layer = rememberGraphicsLayer()
    return remember(layer) { GlassBackdrop(layer) }
}

/**
 * Marks the content that glass surfaces should see through. Must not contain those surfaces.
 * When [active] is false, skips offscreen GraphicsLayer recording entirely for zero-cost scrolling.
 */
fun Modifier.glassBackdropSource(
    backdrop: GlassBackdrop,
    active: Boolean = true,
): Modifier = this
    .onGloballyPositioned { backdrop.origin = it.positionInRoot() }
    .drawWithContent {
        if (!active || !supportsBackdropBlur) {
            backdrop.hasRecording = false
            drawContent()
            return@drawWithContent
        }
        backdrop.layer.record { this@drawWithContent.drawContent() }
        backdrop.nextRecordingVersion += 1L
        backdrop.recordingVersion = backdrop.nextRecordingVersion
        backdrop.hasRecording = true
        drawLayer(backdrop.layer)
    }

@RequiresApi(Build.VERSION_CODES.S)
private fun createGlassRenderEffect(radiusPx: Float, saturation: Float): RenderEffect? {
    if (radiusPx <= 0.5f) {
        return if (saturation != 1f) {
            val cm = ColorMatrix().apply { setSaturation(saturation) }
            android.graphics.RenderEffect.createColorFilterEffect(ColorMatrixColorFilter(cm))
                .asComposeRenderEffect()
        } else {
            null
        }
    }
    val blur = android.graphics.RenderEffect.createBlurEffect(
        radiusPx,
        radiusPx,
        Shader.TileMode.CLAMP,
    )
    val native = if (saturation != 1f) {
        val cm = ColorMatrix().apply { setSaturation(saturation) }
        android.graphics.RenderEffect.createChainEffect(
            android.graphics.RenderEffect.createColorFilterEffect(ColorMatrixColorFilter(cm)),
            blur,
        )
    } else {
        blur
    }
    return native.asComposeRenderEffect()
}

/**
 * Draws the blurred backdrop under this element. Put it after the element's clip.
 * [saturation] > 1 chains a single GPU color-matrix saturation boost after the Gaussian blur,
 * matching CSS `backdrop-filter: blur(...) saturate(...)` with zero extra offscreen pass.
 */
fun Modifier.glassBackdropBlur(
    backdrop: GlassBackdrop,
    pageColor: Color,
    radius: Dp = 14.dp,
    saturation: Float = 1.35f,
): Modifier = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
    this.then(GlassBlurElement(backdrop, pageColor, radius, saturation))
} else this

@RequiresApi(Build.VERSION_CODES.S)
private data class GlassBlurElement(
    val backdrop: GlassBackdrop,
    val pageColor: Color,
    val radius: Dp,
    val saturation: Float,
) : ModifierNodeElement<GlassBlurNode>() {
    override fun create() = GlassBlurNode(this)
    override fun update(node: GlassBlurNode) { node.config = this }
}

@RequiresApi(Build.VERSION_CODES.S)
private class GlassBlurNode(var config: GlassBlurElement) :
    Modifier.Node(), DrawModifierNode, GlobalPositionAwareModifierNode {
    private lateinit var blurLayer: GraphicsLayer
    private var origin = Offset.Zero
    private var recordedConfig: GlassBlurElement? = null
    private var recordedVersion = -1L
    private var recordedOffset = Offset.Zero
    private var lastRecordMs = 0L
    private var effectRadius = Float.NaN
    private var effectSaturation = Float.NaN

    override fun onAttach() {
        blurLayer = requireGraphicsContext().createGraphicsLayer()
        recordedVersion = -1L
        lastRecordMs = 0L
        effectRadius = Float.NaN
    }

    override fun onDetach() {
        requireGraphicsContext().releaseGraphicsLayer(blurLayer)
    }

    override fun onGloballyPositioned(coordinates: LayoutCoordinates) {
        val position = coordinates.positionInRoot()
        if (abs(origin.x - position.x) >= 1.5f || abs(origin.y - position.y) >= 1.5f) {
            origin = position
            invalidateDraw()
        }
    }

    override fun ContentDrawScope.draw() {
        val backdrop = config.backdrop
        if (backdrop.hasRecording && size.width > 0f && size.height > 0f) {
            val rawRadiusPx = config.radius.toPx()
            val radius = if (rawRadiusPx <= 0.5f) 0f else rawRadiusPx * 0.5f
            if (radius != effectRadius || config.saturation != effectSaturation) {
                blurLayer.renderEffect = createGlassRenderEffect(radius, config.saturation)
                effectRadius = radius
                effectSaturation = config.saturation
            }
            val halfSize = IntSize(ceil(size.width * 0.5f).toInt(), ceil(size.height * 0.5f).toInt())
            val offset = backdrop.origin - origin
            val mustRecord = recordedConfig != config || blurLayer.size != halfSize || recordedVersion == -1L
            val posMoved = abs(offset.x - recordedOffset.x) >= 1.5f || abs(offset.y - recordedOffset.y) >= 1.5f
            val dirty = recordedVersion != backdrop.recordingVersion || posMoved
            val now = SystemClock.uptimeMillis()
            if (mustRecord || (dirty && now - lastRecordMs >= 32L)) {
                blurLayer.record(size = halfSize) {
                    drawRect(config.pageColor)
                    scale(0.5f, pivot = Offset.Zero) {
                        translate(offset.x, offset.y) { drawLayer(backdrop.layer) }
                    }
                }
                recordedConfig = config
                recordedVersion = backdrop.recordingVersion
                recordedOffset = offset
                lastRecordMs = now
            }
            scale(2f, pivot = Offset.Zero) { drawLayer(blurLayer) }
        }
        drawContent()
    }
}

/**
 * Draws the live fullscreen video [backdrop] aligned to this element's root position behind its
 * content, applying GPU Gaussian blur + saturation boost on Android 12+ (and soft upscaling on
 * API 29-30). Place after `Modifier.clip(shape)`.
 */
fun Modifier.videoGlassBackdrop(
    backdrop: ImageBitmap?,
    blurRadiusDp: Dp = 16.dp,
    saturation: Float = 2.0f,
): Modifier = if (backdrop != null) {
    this.then(VideoGlassBackdropElement(backdrop, blurRadiusDp, saturation))
} else {
    this
}

/**
 * Dedicated background layer that renders the live blurred & color-boosted region of [backdrop]
 * directly behind this composable, clipped to [shape].
 */
@Composable
fun VideoGlassBackdropLayer(
    backdrop: ImageBitmap?,
    shape: Shape,
    modifier: Modifier = Modifier,
    blurRadiusDp: Dp = 16.dp,
    saturation: Float = 2.0f,
) {
    if (backdrop == null) return
    Box(
        modifier = modifier
            .clip(shape)
            .videoGlassBackdrop(
                backdrop = backdrop,
                blurRadiusDp = blurRadiusDp,
                saturation = saturation,
            ),
    )
}

private class VideoGlassBackdropElement(
    val backdrop: ImageBitmap,
    val blurRadiusDp: Dp,
    val saturation: Float,
) : ModifierNodeElement<VideoGlassBackdropNode>() {
    override fun create() = VideoGlassBackdropNode(this)
    override fun update(node: VideoGlassBackdropNode) {
        node.updateConfig(this)
    }

    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is VideoGlassBackdropElement) return false
        return backdrop === other.backdrop &&
            blurRadiusDp == other.blurRadiusDp &&
            saturation == other.saturation
    }

    override fun hashCode(): Int {
        var h = System.identityHashCode(backdrop)
        h = 31 * h + blurRadiusDp.hashCode()
        h = 31 * h + saturation.hashCode()
        return h
    }
}

private class VideoGlassBackdropNode(private var config: VideoGlassBackdropElement) :
    Modifier.Node(), DrawModifierNode, GlobalPositionAwareModifierNode {
    private var blurLayer: GraphicsLayer? = null
    private var origin = Offset.Zero
    private var rootSize = IntSize.Zero
    private var recordedBackdrop: ImageBitmap? = null
    private var recordedOrigin = Offset.Zero
    private var recordedRootSize = IntSize.Zero
    private var recordedBlurDp = Dp.Unspecified
    private var recordedSaturation = Float.NaN
    private var effectRadius = Float.NaN
    private var effectSaturation = Float.NaN

    fun updateConfig(next: VideoGlassBackdropElement) {
        if (config != next) {
            config = next
            invalidateDraw()
        }
    }

    override fun onAttach() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            blurLayer = requireGraphicsContext().createGraphicsLayer()
        }
        recordedBackdrop = null
        effectRadius = Float.NaN
    }

    override fun onDetach() {
        blurLayer?.let { requireGraphicsContext().releaseGraphicsLayer(it) }
        blurLayer = null
    }

    override fun onGloballyPositioned(coordinates: LayoutCoordinates) {
        val pos = coordinates.positionInRoot()
        val root = coordinates.findRootCoordinates().size
        if (origin != pos || rootSize != root) {
            origin = pos
            rootSize = root
            invalidateDraw()
        }
    }

    override fun ContentDrawScope.draw() {
        val bmp = config.backdrop
        if (size.width > 0f && size.height > 0f && rootSize.width > 0 && rootSize.height > 0) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val layer = blurLayer
                if (layer != null) {
                    val rawRadiusPx = config.blurRadiusDp.toPx()
                    val halfRadius = if (rawRadiusPx <= 0.5f) 0f else rawRadiusPx * 0.5f
                    if (halfRadius != effectRadius || config.saturation != effectSaturation) {
                        layer.renderEffect = createGlassRenderEffect(halfRadius, config.saturation)
                        effectRadius = halfRadius
                        effectSaturation = config.saturation
                    }
                    val halfSize = IntSize(
                        ceil(size.width * 0.5f).toInt().coerceAtLeast(1),
                        ceil(size.height * 0.5f).toInt().coerceAtLeast(1),
                    )
                    if (recordedBackdrop !== bmp ||
                        recordedOrigin != origin ||
                        recordedRootSize != rootSize ||
                        recordedBlurDp != config.blurRadiusDp ||
                        recordedSaturation != config.saturation ||
                        layer.size != halfSize
                    ) {
                        val halfRootW = (rootSize.width * 0.5f).roundToInt().coerceAtLeast(1)
                        val halfRootH = (rootSize.height * 0.5f).roundToInt().coerceAtLeast(1)
                        val dstOffset = IntOffset(
                            (-origin.x * 0.5f).roundToInt(),
                            (-origin.y * 0.5f).roundToInt(),
                        )
                        layer.record(size = halfSize) {
                            drawImage(
                                image = bmp,
                                dstOffset = dstOffset,
                                dstSize = IntSize(halfRootW, halfRootH),
                                filterQuality = FilterQuality.Medium,
                            )
                        }
                        recordedBackdrop = bmp
                        recordedOrigin = origin
                        recordedRootSize = rootSize
                        recordedBlurDp = config.blurRadiusDp
                        recordedSaturation = config.saturation
                    }
                    scale(2f, pivot = Offset.Zero) { drawLayer(layer) }
                }
            } else {
                drawImage(
                    image = bmp,
                    dstOffset = IntOffset((-origin.x).roundToInt(), (-origin.y).roundToInt()),
                    dstSize = rootSize,
                    filterQuality = FilterQuality.Medium,
                )
            }
        }
        drawContent()
    }
}
