package com.rc.android.ui

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.PlatformTextStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.LineHeightStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.rc.android.model.FeedbackPrefs
import com.rc.android.model.HapticLevel
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt

private val COL_RIPPLE_W = 46.dp
private val COL_HOLD_W = 54.dp
private val COL_HAPTIC_W = 48.dp

// ───────── Shared Dark Liquid Glass L2 Subpage Primitives (SLIM-G6-A) ─────────

internal val L2WideBreakpoint = 520.dp
internal val L2CardShape = RoundedCornerShape(20.dp)
internal val L2CardRimWidth = 0.9.dp
internal val L2CardBgBrush = Brush.linearGradient(
    colors = listOf(Color(0x1AFFFFFF), Color(0x11FFFFFF)),
    start = Offset.Zero,
    end = Offset.Infinite,
)
internal val L2SpecularRimBrush = Brush.linearGradient(
    colorStops = arrayOf(
        0.0f to Color(0x85FFFFFF),
        0.38f to Color(0x1FFFFFFF),
        0.62f to Color(0x0AFFFFFF),
        1.0f to Color(0x47FFFFFF),
    ),
    start = Offset.Zero,
    end = Offset.Infinite,
)
internal val L2InkDark = Color(0xFF141519)
internal val L2Text1 = Color(0xFAFFFFFF)
internal val L2Text2 = Color(0xC2FFFFFF)
internal val L2Text3 = Color(0x8FFFFFFF)
internal val L2Hairline = Color(0x17FFFFFF)
internal val L2DangerBg = Color(0x29FF453A)
internal val L2DangerText = Color(0xFFFF6961)
internal val L2TightTextStyle = TextStyle(
    platformStyle = PlatformTextStyle(includeFontPadding = false),
    lineHeightStyle = LineHeightStyle(
        alignment = LineHeightStyle.Alignment.Center,
        trim = LineHeightStyle.Trim.Both,
    ),
)
internal val L2TnumTextStyle = L2TightTextStyle.copy(fontFeatureSettings = "tnum")

@Composable
internal fun L2GlassCard(
    modifier: Modifier = Modifier,
    contentSpacing: Dp = 9.dp,
    content: @Composable ColumnScope.() -> Unit,
) {
    Column(
        modifier = modifier
            .clip(L2CardShape)
            .background(L2CardBgBrush)
            .border(L2CardRimWidth, L2SpecularRimBrush, L2CardShape)
            .padding(horizontal = 13.dp, vertical = 11.dp),
        verticalArrangement = Arrangement.spacedBy(contentSpacing),
        content = content,
    )
}

@Composable
internal fun L2SubHeader(
    title: String,
    backLabel: String,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
    trailing: (@Composable () -> Unit)? = null,
) {
    Row(
        modifier = modifier
            .fillMaxWidth()
            .height(30.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(
            modifier = Modifier
                .height(28.dp)
                .clip(CircleShape)
                .background(Color(0x1DFFFFFF))
                .border(L2CardRimWidth, L2SpecularRimBrush, CircleShape)
                .liquidPress(pressedScale = 0.95f, onClick = onBack)
                .padding(start = 7.dp, end = 11.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Icon(
                imageVector = Icons.AutoMirrored.Rounded.KeyboardArrowLeft,
                contentDescription = null,
                tint = Color(0xF2FFFFFF),
                modifier = Modifier.size(14.dp),
            )
            Text(
                text = backLabel,
                color = Color(0xF2FFFFFF),
                fontSize = 11.5.sp,
                fontWeight = FontWeight.Medium,
                maxLines = 1,
                style = L2TightTextStyle,
            )
        }
        Box(
            modifier = Modifier
                .width(1.dp)
                .height(11.dp)
                .background(Color(0x3DFFFFFF)),
        )
        Text(
            text = title,
            color = Color.White,
            fontSize = 13.5.sp,
            fontWeight = FontWeight.SemiBold,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            style = L2TightTextStyle,
            modifier = Modifier.weight(1f),
        )
        trailing?.invoke()
    }
}

@Composable
internal fun L2HeaderPill(
    label: String,
    white: Boolean = false,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
) {
    Box(
        modifier = modifier
            .height(26.dp)
            .clip(CircleShape)
            .background(if (white) Color.White else Color(0x1FFFFFFF))
            .then(
                if (white) Modifier else Modifier.border(L2CardRimWidth, L2SpecularRimBrush, CircleShape),
            )
            .liquidPress(pressedScale = 0.95f, onClick = onClick)
            .padding(horizontal = 11.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = label,
            color = if (white) L2InkDark else Color(0xF0FFFFFF),
            fontSize = 11.sp,
            fontWeight = if (white) FontWeight.SemiBold else FontWeight.Medium,
            maxLines = 1,
            style = L2TightTextStyle,
        )
    }
}

@Composable
internal fun L2GlassSwitch(
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
    enabled: Boolean = true,
    modifier: Modifier = Modifier,
) {
    val context = LocalContext.current
    val feedbackPrefs by rememberUpdatedState(LocalFeedbackPrefs.current)
    val trackColor by animateColorAsState(
        targetValue = if (checked) Color.White else Color(0x57000000),
        animationSpec = tween(180),
        label = "l2SwitchTrack",
    )
    val knobColor by animateColorAsState(
        targetValue = if (checked) L2InkDark else Color(0xE0FFFFFF),
        animationSpec = tween(180),
        label = "l2SwitchKnob",
    )
    val knobOffset by animateDpAsState(
        targetValue = if (checked) 16.dp else 0.dp,
        animationSpec = spring(dampingRatio = 0.72f, stiffness = Spring.StiffnessMedium),
        label = "l2SwitchOffset",
    )

    Box(
        modifier = modifier
            .alpha(if (enabled) 1f else 0.45f)
            .size(width = 38.dp, height = 22.dp)
            .clip(CircleShape)
            .background(trackColor)
            .then(
                if (checked) Modifier else Modifier.border(0.5.dp, Color(0x29FFFFFF), CircleShape),
            )
            .clickable(
                enabled = enabled,
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
            ) {
                playTouchHaptic(context, feedbackPrefs.uiHaptic)
                onCheckedChange(!checked)
            }
            .padding(2.dp),
        contentAlignment = Alignment.CenterStart,
    ) {
        Box(
            modifier = Modifier
                .offset(x = knobOffset)
                .size(18.dp)
                .clip(CircleShape)
                .background(knobColor),
        )
    }
}

@Composable
internal fun L2SlimSlider(
    label: String,
    valueText: String,
    fraction: Float,
    onFractionChange: (Float) -> Unit,
    onValueChangeFinished: () -> Unit = {},
    onDragStateChange: (Boolean) -> Unit = {},
    enabled: Boolean = true,
    modifier: Modifier = Modifier,
) {
    val clamped = fraction.coerceIn(0f, 1f)
    val latestOnChange by rememberUpdatedState(onFractionChange)
    val latestOnFinish by rememberUpdatedState(onValueChangeFinished)
    val latestOnDragStateChange by rememberUpdatedState(onDragStateChange)
    val latestEnabled by rememberUpdatedState(enabled)
    var trackWidthPx by remember { mutableIntStateOf(1) }

    Column(
        modifier = modifier
            .fillMaxWidth()
            .alpha(if (enabled) 1f else 0.42f),
        verticalArrangement = Arrangement.spacedBy(5.dp),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 2.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = label,
                color = L2Text1,
                fontSize = 11.5.sp,
                fontWeight = FontWeight.Medium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                style = L2TightTextStyle,
                modifier = Modifier.weight(1f),
            )
            Text(
                text = valueText,
                color = L2Text2,
                fontSize = 11.sp,
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
                style = L2TnumTextStyle,
            )
        }
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(20.dp)
                .clip(CircleShape)
                .background(Color(0x61000000))
                .border(0.5.dp, Color(0x1FFFFFFF), CircleShape)
                .onSizeChanged { trackWidthPx = it.width.coerceAtLeast(1) }
                .drawBehind {
                    val fillW = (size.width * clamped).coerceIn(0f, size.width)
                    if (fillW > 0.5f) {
                        val r = size.height / 2f
                        drawRoundRect(
                            color = Color.White,
                            topLeft = Offset.Zero,
                            size = Size(fillW.coerceAtLeast(size.height.coerceAtMost(fillW)), size.height),
                            cornerRadius = CornerRadius(r, r),
                        )
                    }
                }
                .pointerInput(Unit) {
                    awaitEachGesture {
                        val down = awaitFirstDown(requireUnconsumed = false)
                        if (!latestEnabled) return@awaitEachGesture
                        down.consume()
                        latestOnDragStateChange(true)
                        try {
                            latestOnChange((down.position.x / trackWidthPx.toFloat()).coerceIn(0f, 1f))
                            while (true) {
                                val event = awaitPointerEvent()
                                val change = event.changes.firstOrNull { it.id == down.id } ?: break
                                if (!change.pressed) {
                                    latestOnFinish()
                                    break
                                }
                                change.consume()
                                latestOnChange((change.position.x / trackWidthPx.toFloat()).coerceIn(0f, 1f))
                            }
                        } finally {
                            latestOnDragStateChange(false)
                        }
                    }
                },
        )
    }
}

@Composable
internal fun L2SegBar(
    options: List<Pair<Int, String>>,
    selectedValue: Int,
    onSelect: (Int) -> Unit,
    modifier: Modifier = Modifier,
) {
    val context = LocalContext.current
    val feedbackPrefs by rememberUpdatedState(LocalFeedbackPrefs.current)
    Row(
        modifier = modifier
            .fillMaxWidth()
            .clip(CircleShape)
            .background(Color(0x47000000))
            .border(0.5.dp, Color(0x1AFFFFFF), CircleShape)
            .padding(3.dp),
        horizontalArrangement = Arrangement.spacedBy(3.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        options.forEach { (value, label) ->
            val selected = value == selectedValue
            Box(
                modifier = Modifier
                    .weight(1f)
                    .height(24.dp)
                    .clip(CircleShape)
                    .background(if (selected) Color.White else Color.Transparent)
                    .clickable(
                        interactionSource = remember { MutableInteractionSource() },
                        indication = null,
                    ) {
                        if (!selected) {
                            playTouchHaptic(context, feedbackPrefs.uiHaptic)
                            onSelect(value)
                        }
                    }
                    .padding(horizontal = 6.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = label,
                    color = if (selected) L2InkDark else Color(0xC7FFFFFF),
                    fontSize = 10.5.sp,
                    fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    style = L2TightTextStyle,
                )
            }
        }
    }
}

@Composable
internal fun L2GlassChip(
    label: String,
    selected: Boolean = false,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    trailing: (@Composable () -> Unit)? = null,
) {
    Row(
        modifier = modifier
            .height(25.dp)
            .clip(CircleShape)
            .background(if (selected) Color.White else Color(0x18FFFFFF))
            .then(
                if (selected) Modifier else Modifier.border(0.5.dp, Color(0x26FFFFFF), CircleShape),
            )
            .liquidPress(pressedScale = 0.95f, onClick = onClick)
            .padding(start = 10.dp, end = if (trailing != null) 6.dp else 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(5.dp),
    ) {
        Text(
            text = label,
            color = if (selected) L2InkDark else Color(0xE0FFFFFF),
            fontSize = 10.5.sp,
            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
            maxLines = 1,
            style = L2TightTextStyle,
        )
        trailing?.invoke()
    }
}

@Composable
internal fun L2ActionRow(
    title: String,
    subtitle: String? = null,
    trailingText: String? = null,
    showChevron: Boolean = true,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
) {
    Row(
        modifier = modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(13.dp))
            .background(Color(0x11FFFFFF))
            .liquidPress(pressedScale = 0.985f, onClick = onClick)
            .padding(horizontal = 10.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(1.5.dp),
        ) {
            Text(
                text = title,
                color = L2Text1,
                fontSize = 12.sp,
                fontWeight = FontWeight.Medium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                style = L2TightTextStyle,
            )
            if (!subtitle.isNullOrBlank()) {
                Text(
                    text = subtitle,
                    color = L2Text3,
                    fontSize = 10.sp,
                    lineHeight = 13.sp,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(3.dp),
        ) {
            if (!trailingText.isNullOrBlank()) {
                Text(
                    text = trailingText,
                    color = L2Text3,
                    fontSize = 10.5.sp,
                    maxLines = 1,
                    style = L2TightTextStyle,
                )
            }
            if (showChevron) {
                Icon(
                    imageVector = Icons.AutoMirrored.Rounded.KeyboardArrowRight,
                    contentDescription = null,
                    tint = Color(0x8AFFFFFF),
                    modifier = Modifier.size(14.dp),
                )
            }
        }
    }
}

// ───────── Touch Feedback Matrix (SLIM-G6-A r-58-42) ─────────

private const val MULTIPLIER_MIN_PCT = 50
private const val MULTIPLIER_MAX_PCT = 500
private const val MULTIPLIER_STEP_PCT = 10

private fun formatMultiplierPct(pct: Int): String =
    if (pct % 10 == 0) String.format(Locale.US, "%.1fx", pct / 100f)
    else String.format(Locale.US, "%.2fx", pct / 100f)

private fun fractionToMultiplierPct(fraction: Float): Int {
    val raw = MULTIPLIER_MIN_PCT + fraction.coerceIn(0f, 1f) * (MULTIPLIER_MAX_PCT - MULTIPLIER_MIN_PCT)
    val snapped = ((raw / MULTIPLIER_STEP_PCT).roundToInt() * MULTIPLIER_STEP_PCT)
    return snapped.coerceIn(MULTIPLIER_MIN_PCT, MULTIPLIER_MAX_PCT)
}

private fun multiplierPctToFraction(pct: Int): Float =
    ((pct - MULTIPLIER_MIN_PCT).toFloat() / (MULTIPLIER_MAX_PCT - MULTIPLIER_MIN_PCT).toFloat()).coerceIn(0f, 1f)

@Composable
private fun FeedbackMultiplierBar(
    title: String,
    pct: Int,
    onSelect: (Int) -> Unit,
) {
    val context = LocalContext.current
    val currentFeedbackPrefs by rememberUpdatedState(LocalFeedbackPrefs.current)
    val currentOnSelect by rememberUpdatedState(onSelect)

    var dragging by remember { mutableStateOf(false) }
    var dragFraction by remember { mutableFloatStateOf(multiplierPctToFraction(pct)) }

    val shownPct = if (dragging) fractionToMultiplierPct(dragFraction) else pct.coerceIn(MULTIPLIER_MIN_PCT, MULTIPLIER_MAX_PCT)
    val targetFraction = multiplierPctToFraction(pct)
    val animatedFraction by animateFloatAsState(
        targetValue = targetFraction,
        animationSpec = spring(dampingRatio = 0.85f, stiffness = 500f),
        label = "multiplierBarFrac",
    )
    val effectiveFraction = if (dragging) dragFraction.coerceIn(0f, 1f) else animatedFraction.coerceIn(0f, 1f)
    val dragScaleX by animateFloatAsState(
        targetValue = if (dragging) 1.01f else 1f,
        animationSpec = spring(dampingRatio = 0.8f, stiffness = 500f),
        label = "multiplierBarScaleX",
    )
    val dragScaleY by animateFloatAsState(
        targetValue = if (dragging) 1.07f else 1f,
        animationSpec = spring(dampingRatio = 0.8f, stiffness = 500f),
        label = "multiplierBarScaleY",
    )
    val valueText = formatMultiplierPct(shownPct)

    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = 4.dp)
            .height(34.dp)
            .graphicsLayer {
                scaleX = dragScaleX
                scaleY = dragScaleY
            }
            .clip(CircleShape)
            .background(Color(0x5C000000))
            .border(0.5.dp, Color(0x21FFFFFF), CircleShape)
            .pointerInput(Unit) {
                fun xToFraction(xPx: Float): Float {
                    val w = size.width.toFloat().coerceAtLeast(1f)
                    return (xPx / w).coerceIn(0f, 1f)
                }

                val touchSlop = viewConfiguration.touchSlop
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = true)
                    var claimed = false
                    var lastFrac = xToFraction(down.position.x)
                    var lastPct = fractionToMultiplierPct(lastFrac)

                    while (true) {
                        val event = awaitPointerEvent()
                        val change = event.changes.firstOrNull { it.id == down.id } ?: break
                        if (change.isConsumed) return@awaitEachGesture
                        if (!change.pressed) {
                            change.consume()
                            lastFrac = xToFraction(change.position.x)
                            val tappedPct = fractionToMultiplierPct(lastFrac)
                            playTouchHaptic(context, currentFeedbackPrefs.uiHaptic)
                            currentOnSelect(tappedPct)
                            return@awaitEachGesture
                        }
                        val delta = change.position - down.position
                        val absX = abs(delta.x)
                        val absY = abs(delta.y)
                        if (absX >= touchSlop || absY >= touchSlop) {
                            if (absX > absY * 1.15f) {
                                claimed = true
                                change.consume()
                                dragging = true
                                lastFrac = xToFraction(change.position.x)
                                dragFraction = lastFrac
                                lastPct = fractionToMultiplierPct(lastFrac)
                                playTouchHaptic(context, currentFeedbackPrefs.uiHaptic)
                                break
                            } else {
                                return@awaitEachGesture
                            }
                        }
                    }

                    if (!claimed) return@awaitEachGesture
                    try {
                        while (true) {
                            val event = awaitPointerEvent()
                            val change = event.changes.firstOrNull { it.id == down.id }
                                ?: event.changes.firstOrNull()
                                ?: break
                            if (!change.pressed) {
                                change.consume()
                                break
                            }
                            if (change.positionChange() != Offset.Zero) {
                                change.consume()
                                lastFrac = xToFraction(change.position.x)
                                dragFraction = lastFrac
                                val nextPct = fractionToMultiplierPct(lastFrac)
                                if (nextPct != lastPct) {
                                    lastPct = nextPct
                                    playTouchHaptic(context, currentFeedbackPrefs.uiHaptic)
                                }
                            }
                        }
                    } finally {
                        dragging = false
                        currentOnSelect(lastPct)
                    }
                }
            },
        contentAlignment = Alignment.CenterStart,
    ) {
        val contentRow: @Composable (Color, Color) -> Unit = { labelInk, valInk ->
            Row(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(horizontal = 13.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Text(
                    text = title,
                    color = labelInk,
                    fontSize = 11.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    letterSpacing = (-0.1).sp,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
                Text(
                    text = valueText,
                    color = valInk,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.SemiBold,
                    style = L2TnumTextStyle,
                    maxLines = 1,
                )
            }
        }

        contentRow(Color(0xE6FFFFFF), Color(0xE6FFFFFF))

        if (effectiveFraction > 0.001f) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .drawWithContent {
                        val fillW = (size.width * effectiveFraction).coerceIn(0f, size.width)
                        if (fillW > 0.5f) {
                            val r = (size.height / 2f).coerceAtMost(fillW / 2f)
                            val pillPath = Path().apply {
                                addRoundRect(
                                    RoundRect(
                                        left = 0f,
                                        top = 0f,
                                        right = fillW,
                                        bottom = size.height,
                                        cornerRadius = CornerRadius(r, r),
                                    ),
                                )
                            }
                            clipPath(pillPath) {
                                this@drawWithContent.drawContent()
                            }
                        }
                    }
                    .background(Color.White),
            ) {
                contentRow(L2InkDark, L2InkDark)
            }
        }
    }
}

@Composable
internal fun FeedbackMatrix(
    prefs: FeedbackPrefs,
    scrollSpeedPct: Int = 100,
    trackpadSensitivityPct: Int = 100,
    onSetScrollSpeedPct: (Int) -> Unit = {},
    onSetTrackpadSensitivityPct: (Int) -> Unit = {},
    onUpdate: ((FeedbackPrefs) -> FeedbackPrefs) -> Unit,
    onReset: () -> Unit,
    darkOverlay: Boolean = false,
    rightSecondaryCard: (@Composable () -> Unit)? = null,
    modifier: Modifier = Modifier,
) {
    val zh = LocalUiChinese.current
    if (!darkOverlay) {
        val c = RcThemeColors.current
        Column(modifier = modifier.fillMaxWidth()) {
            FeedbackMatrixTable(prefs = prefs, onUpdate = onUpdate, darkOverlay = false)
            MatrixDivider(c.separator, 14.dp)
            FeedbackWheelToggles(prefs = prefs, onUpdate = onUpdate, darkOverlay = false)
            Spacer(Modifier.height(8.dp))
            FeedbackMatrixFooter(prefs = prefs, onReset = onReset, darkOverlay = false)
        }
        return
    }

    BoxWithConstraints(modifier = modifier.fillMaxWidth()) {
        val wide = maxWidth >= L2WideBreakpoint
        val leftCard: @Composable (Modifier) -> Unit = { cardMod ->
            L2GlassCard(modifier = cardMod, contentSpacing = 8.dp) {
                FeedbackMatrixTable(
                    prefs = prefs,
                    onUpdate = onUpdate,
                    darkOverlay = true,
                )
                AnimatedVisibility(
                    visible = prefs.hasHoldCueWarning(),
                    enter = fadeIn(tween(150)) + expandVertically(tween(160)),
                    exit = fadeOut(tween(120)) + shrinkVertically(tween(140)),
                ) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(12.dp))
                            .background(Color(0x24FFD166))
                            .border(0.5.dp, Color(0x57FFD166), RoundedCornerShape(12.dp))
                            .padding(horizontal = 10.dp, vertical = 7.dp),
                    ) {
                        Text(
                            text = MobileUiStrings.feedbackFbHoldCueWarning(zh),
                            color = Color(0xFFFFE08A),
                            fontSize = 10.5.sp,
                            lineHeight = 14.sp,
                            fontWeight = FontWeight.Medium,
                        )
                    }
                }
            }
        }
        val rightCard: @Composable (Modifier) -> Unit = { cardMod ->
            Column(
                modifier = cardMod,
                verticalArrangement = Arrangement.spacedBy(if (wide) 12.dp else 10.dp),
            ) {
                L2GlassCard(modifier = Modifier.fillMaxWidth(), contentSpacing = 4.dp) {
                    Text(
                        text = if (!zh) "Helpers & Auto Keyboard" else "辅助控件与自动键盘",
                        color = L2Text2,
                        fontSize = 11.sp,
                        fontWeight = FontWeight.SemiBold,
                        style = L2TightTextStyle,
                        modifier = Modifier.padding(bottom = 2.dp),
                    )
                    FeedbackMultiplierBar(
                        MobileUiStrings.feedbackFbScrollSpeedTitle(zh),
                        scrollSpeedPct,
                        onSetScrollSpeedPct,
                    )
                    FeedbackMultiplierBar(
                        MobileUiStrings.feedbackFbTrackpadSensitivityTitle(zh),
                        trackpadSensitivityPct,
                        onSetTrackpadSensitivityPct,
                    )
                    MatrixDivider(Color(0x17FFFFFF), 0.dp)
                    FeedbackWheelToggles(
                        prefs = prefs,
                        onUpdate = onUpdate,
                        darkOverlay = true,
                    )
                }
                rightSecondaryCard?.invoke()
            }
        }

        if (wide) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                verticalAlignment = Alignment.Top,
            ) {
                leftCard(Modifier.weight(0.58f))
                rightCard(Modifier.weight(0.42f))
            }
        } else {
            Column(
                modifier = Modifier.fillMaxWidth(),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                leftCard(Modifier.fillMaxWidth())
                rightCard(Modifier.fillMaxWidth())
            }
        }
    }
}

@Composable
internal fun FeedbackWheelToggles(
    prefs: FeedbackPrefs,
    onUpdate: ((FeedbackPrefs) -> FeedbackPrefs) -> Unit,
    darkOverlay: Boolean = false,
    modifier: Modifier = Modifier,
) {
    val zh = LocalUiChinese.current
    val c = RcThemeColors.current
    val sepColor = if (darkOverlay) Color(0x17FFFFFF) else c.separator
    val hPad = if (darkOverlay) 0.dp else 14.dp

    Column(modifier = modifier.fillMaxWidth()) {
        FeedbackWheelToggleRow(
            title = MobileUiStrings.feedbackFbScrollWheelTitle(zh),
            subtitle = MobileUiStrings.feedbackFbScrollWheelSubtitle(zh),
            enabled = prefs.showScrollWheel,
            onToggle = { onUpdate { it.copy(showScrollWheel = !it.showScrollWheel) } },
            darkOverlay = darkOverlay,
            horizontalPadding = hPad,
        )
        MatrixDivider(sepColor, hPad)
        FeedbackWheelToggleRow(
            title = MobileUiStrings.feedbackFbPanWheelTitle(zh),
            subtitle = MobileUiStrings.feedbackFbPanWheelSubtitle(zh),
            enabled = prefs.showPanWheel,
            onToggle = { onUpdate { it.copy(showPanWheel = !it.showPanWheel) } },
            darkOverlay = darkOverlay,
            horizontalPadding = hPad,
        )
        MatrixDivider(sepColor, hPad)
        FeedbackWheelToggleRow(
            title = MobileUiStrings.feedbackFbThreeFingerAutoImeTitle(zh),
            subtitle = MobileUiStrings.feedbackFbThreeFingerAutoImeSubtitle(zh),
            enabled = prefs.threeFingerAutoIme,
            onToggle = { onUpdate { it.copy(threeFingerAutoIme = !it.threeFingerAutoIme) } },
            darkOverlay = darkOverlay,
            horizontalPadding = hPad,
        )
        MatrixDivider(sepColor, hPad)
        FeedbackWheelToggleRow(
            title = MobileUiStrings.feedbackFbTapTextAutoImeTitle(zh),
            subtitle = MobileUiStrings.feedbackFbTapTextAutoImeSubtitle(zh),
            enabled = prefs.tapTextAutoIme,
            onToggle = { onUpdate { it.copy(tapTextAutoIme = !it.tapTextAutoIme) } },
            darkOverlay = darkOverlay,
            horizontalPadding = hPad,
        )
    }
}

@Composable
private fun FeedbackWheelToggleRow(
    title: String,
    subtitle: String,
    enabled: Boolean,
    onToggle: () -> Unit,
    darkOverlay: Boolean,
    horizontalPadding: Dp,
) {
    val c = RcThemeColors.current
    val titleColor = if (darkOverlay) L2Text1 else c.label
    val subtitleColor = if (darkOverlay) L2Text3 else c.label3

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = if (darkOverlay) 40.dp else 48.dp)
            .padding(horizontal = horizontalPadding, vertical = if (darkOverlay) 6.dp else 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(1.5.dp),
        ) {
            Text(
                text = title,
                color = titleColor,
                fontSize = if (darkOverlay) 12.sp else 13.5.sp,
                fontWeight = FontWeight.Medium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            if (!darkOverlay) {
                Text(
                    text = subtitle,
                    color = subtitleColor,
                    fontSize = 11.5.sp,
                    lineHeight = 15.sp,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
        if (darkOverlay) {
            L2GlassSwitch(
                checked = enabled,
                onCheckedChange = { onToggle() },
            )
        } else {
            Box(modifier = Modifier.width(COL_HAPTIC_W), contentAlignment = Alignment.Center) {
                VisualTogglePill(
                    enabled = enabled,
                    darkOverlay = false,
                    onClick = onToggle,
                )
            }
        }
    }
}

@Composable
internal fun FeedbackMatrixTable(
    prefs: FeedbackPrefs,
    onUpdate: ((FeedbackPrefs) -> FeedbackPrefs) -> Unit,
    darkOverlay: Boolean = false,
    modifier: Modifier = Modifier,
) {
    val zh = LocalUiChinese.current
    val c = RcThemeColors.current
    val headerColor = if (darkOverlay) L2Text3 else c.label3
    val headSepColor = if (darkOverlay) Color(0x1FFFFFFF) else c.separator
    val rowSepColor = if (darkOverlay) Color(0x12FFFFFF) else c.separator
    val hPad = if (darkOverlay) 2.dp else 14.dp

    Column(modifier = modifier.fillMaxWidth()) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = hPad, vertical = if (darkOverlay) 5.dp else 9.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            Text(
                text = MobileUiStrings.feedbackFbColMode(zh),
                color = headerColor,
                fontSize = if (darkOverlay) 10.sp else 11.5.sp,
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f),
            )
            HeaderCell(MobileUiStrings.feedbackFbColRipple(zh), headerColor, darkOverlay, Modifier.width(COL_RIPPLE_W))
            HeaderCell(MobileUiStrings.feedbackFbColHoldRing(zh), headerColor, darkOverlay, Modifier.width(COL_HOLD_W))
            HeaderCell(MobileUiStrings.feedbackFbColHaptic(zh), headerColor, darkOverlay, Modifier.width(COL_HAPTIC_W))
        }

        MatrixDivider(headSepColor, hPad)
        FeedbackMatrixRow(
            label = MobileUiStrings.sessionFsTrackpad(zh),
            ripple = prefs.trackpadRipple,
            onToggleRipple = { onUpdate { it.copy(trackpadRipple = !it.trackpadRipple) } },
            holdRing = prefs.trackpadHoldRing,
            onToggleHoldRing = { onUpdate { it.copy(trackpadHoldRing = !it.trackpadHoldRing) } },
            haptic = prefs.trackpadHaptic,
            onChangeHaptic = { next -> onUpdate { it.copy(trackpadHaptic = next(it.trackpadHaptic)) } },
            darkOverlay = darkOverlay,
            horizontalPadding = hPad,
        )

        MatrixDivider(rowSepColor, hPad)
        FeedbackMatrixRow(
            label = MobileUiStrings.feedbackFbRowDirect(zh),
            ripple = prefs.directRipple,
            onToggleRipple = { onUpdate { it.copy(directRipple = !it.directRipple) } },
            holdRing = prefs.directHoldRing,
            onToggleHoldRing = { onUpdate { it.copy(directHoldRing = !it.directHoldRing) } },
            haptic = prefs.directHaptic,
            onChangeHaptic = { next -> onUpdate { it.copy(directHaptic = next(it.directHaptic)) } },
            darkOverlay = darkOverlay,
            horizontalPadding = hPad,
        )

        MatrixDivider(rowSepColor, hPad)
        FeedbackMatrixRow(
            label = MobileUiStrings.feedbackFbRowNative(zh),
            ripple = null,
            onToggleRipple = null,
            holdRing = null,
            onToggleHoldRing = null,
            haptic = prefs.nativeTouchHaptic,
            onChangeHaptic = { next -> onUpdate { it.copy(nativeTouchHaptic = next(it.nativeTouchHaptic)) } },
            darkOverlay = darkOverlay,
            horizontalPadding = hPad,
        )

        MatrixDivider(rowSepColor, hPad)
        FeedbackMatrixRow(
            label = MobileUiStrings.feedbackFbRowKeysWheel(zh),
            ripple = null,
            onToggleRipple = null,
            holdRing = null,
            onToggleHoldRing = null,
            haptic = prefs.keyboardWheelHaptic,
            onChangeHaptic = { next -> onUpdate { it.copy(keyboardWheelHaptic = next(it.keyboardWheelHaptic)) } },
            darkOverlay = darkOverlay,
            horizontalPadding = hPad,
        )

        MatrixDivider(rowSepColor, hPad)
        FeedbackMatrixRow(
            label = MobileUiStrings.feedbackFbRowUi(zh),
            ripple = null,
            onToggleRipple = null,
            holdRing = null,
            onToggleHoldRing = null,
            haptic = prefs.uiHaptic,
            onChangeHaptic = { next -> onUpdate { it.copy(uiHaptic = next(it.uiHaptic)) } },
            darkOverlay = darkOverlay,
            horizontalPadding = hPad,
        )
    }
}

@Composable
internal fun FeedbackMatrixFooter(
    prefs: FeedbackPrefs,
    onReset: () -> Unit,
    darkOverlay: Boolean = false,
    modifier: Modifier = Modifier,
) {
    val zh = LocalUiChinese.current
    val c = RcThemeColors.current
    val noteColor = if (darkOverlay) L2Text3 else c.label3
    val warnBg = if (darkOverlay) Color(0x24FFD166) else c.warn.copy(alpha = 0.14f)
    val warnBorder = if (darkOverlay) Color(0x57FFD166) else c.warn.copy(alpha = 0.35f)
    val warnText = if (darkOverlay) Color(0xFFFFE08A) else c.warnText
    val resetBg = if (darkOverlay) Color(0x1EFFFFFF) else c.bgField
    val resetBorder = if (darkOverlay) Color(0x2EFFFFFF) else c.separator
    val resetText = if (darkOverlay) Color(0xE6F5F5F7) else c.label

    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        AnimatedVisibility(
            visible = prefs.hasHoldCueWarning(),
            enter = fadeIn(tween(150)) + expandVertically(tween(160)),
            exit = fadeOut(tween(120)) + shrinkVertically(tween(140)),
        ) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(12.dp))
                    .background(warnBg)
                    .border(0.5.dp, warnBorder, RoundedCornerShape(12.dp))
                    .padding(horizontal = 10.dp, vertical = 7.dp),
            ) {
                Text(
                    text = MobileUiStrings.feedbackFbHoldCueWarning(zh),
                    color = warnText,
                    fontSize = 10.5.sp,
                    lineHeight = 14.sp,
                    fontWeight = FontWeight.Medium,
                )
            }
        }

        if (!darkOverlay) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Text(
                    text = MobileUiStrings.feedbackFbNativeNote(zh),
                    color = noteColor,
                    fontSize = 11.5.sp,
                    lineHeight = 16.sp,
                    modifier = Modifier.weight(1f),
                )
                if (prefs != FeedbackPrefs()) {
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(999.dp))
                            .background(resetBg)
                            .border(0.75.dp, resetBorder, RoundedCornerShape(999.dp))
                            .liquidPress(pressedScale = 0.93f, onClick = onReset)
                            .padding(horizontal = 10.dp, vertical = 5.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            text = MobileUiStrings.feedbackFbResetDefault(zh),
                            color = resetText,
                            fontSize = 11.5.sp,
                            fontWeight = FontWeight.Medium,
                            maxLines = 1,
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun HeaderCell(
    text: String,
    color: Color,
    darkOverlay: Boolean,
    modifier: Modifier,
) {
    Text(
        text = text,
        color = color,
        fontSize = if (darkOverlay) 10.sp else 11.5.sp,
        fontWeight = FontWeight.SemiBold,
        textAlign = TextAlign.Center,
        maxLines = 1,
        overflow = TextOverflow.Ellipsis,
        modifier = modifier,
    )
}

@Composable
private fun MatrixDivider(color: Color, horizontalPadding: Dp) {
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = horizontalPadding)
            .height(0.5.dp)
            .background(color),
    )
}

@Composable
private fun FeedbackMatrixRow(
    label: String,
    ripple: Boolean?,
    onToggleRipple: (() -> Unit)?,
    holdRing: Boolean?,
    onToggleHoldRing: (() -> Unit)?,
    haptic: HapticLevel,
    onChangeHaptic: ((HapticLevel) -> HapticLevel) -> Unit,
    darkOverlay: Boolean,
    horizontalPadding: Dp,
) {
    val c = RcThemeColors.current
    val labelColor = if (darkOverlay) L2Text1 else c.label
    val dashColor = if (darkOverlay) Color(0x40FFFFFF) else c.label3

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = if (darkOverlay) 34.dp else 42.dp)
            .padding(horizontal = horizontalPadding, vertical = if (darkOverlay) 5.dp else 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Text(
            text = label,
            color = labelColor,
            fontSize = if (darkOverlay) 11.sp else 13.5.sp,
            fontWeight = FontWeight.Medium,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        Box(modifier = Modifier.width(COL_RIPPLE_W), contentAlignment = Alignment.Center) {
            if (ripple != null && onToggleRipple != null) {
                VisualTogglePill(
                    enabled = ripple,
                    darkOverlay = darkOverlay,
                    onClick = onToggleRipple,
                )
            } else {
                Text(text = "—", color = dashColor, fontSize = 11.sp)
            }
        }
        Box(modifier = Modifier.width(COL_HOLD_W), contentAlignment = Alignment.Center) {
            if (holdRing != null && onToggleHoldRing != null) {
                VisualTogglePill(
                    enabled = holdRing,
                    darkOverlay = darkOverlay,
                    onClick = onToggleHoldRing,
                )
            } else {
                Text(text = "—", color = dashColor, fontSize = 11.sp)
            }
        }
        Box(modifier = Modifier.width(COL_HAPTIC_W), contentAlignment = Alignment.Center) {
            HapticLevelPill(
                level = haptic,
                darkOverlay = darkOverlay,
                onChange = onChangeHaptic,
            )
        }
    }
}

@Composable
private fun VisualTogglePill(
    enabled: Boolean,
    darkOverlay: Boolean,
    onClick: () -> Unit,
) {
    val zh = LocalUiChinese.current
    val c = RcThemeColors.current
    val targetBg = when {
        enabled && darkOverlay -> Color.White
        enabled -> c.accent
        darkOverlay -> Color(0x17FFFFFF)
        else -> c.bgField
    }
    val targetText = when {
        enabled && darkOverlay -> L2InkDark
        enabled -> c.onPrimary
        darkOverlay -> Color(0xB8FFFFFF)
        else -> c.label3
    }
    val targetBorder = when {
        darkOverlay -> Color.Transparent
        enabled -> Color.Transparent
        else -> c.separator
    }
    val bg by animateColorAsState(targetBg, tween(140), label = "fbToggleBg")
    val fg by animateColorAsState(targetText, tween(140), label = "fbToggleFg")
    val border by animateColorAsState(targetBorder, tween(140), label = "fbToggleBorder")

    Box(
        modifier = Modifier
            .widthIn(min = 42.dp)
            .height(if (darkOverlay) 22.dp else 26.dp)
            .clip(CircleShape)
            .background(bg)
            .then(
                if (darkOverlay) Modifier else Modifier.border(0.75.dp, border, CircleShape),
            )
            .liquidPress(pressedScale = 0.92f, onClick = onClick)
            .padding(horizontal = 8.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = if (enabled) MobileUiStrings.feedbackFbToggleOn(zh) else MobileUiStrings.feedbackFbToggleOff(zh),
            color = fg,
            fontSize = if (darkOverlay) 10.sp else 11.5.sp,
            fontWeight = FontWeight.SemiBold,
            maxLines = 1,
            style = L2TightTextStyle,
        )
    }
}

@Composable
private fun HapticLevelPill(
    level: HapticLevel,
    darkOverlay: Boolean,
    onChange: ((HapticLevel) -> HapticLevel) -> Unit,
) {
    val zh = LocalUiChinese.current
    val c = RcThemeColors.current
    val context = LocalContext.current
    val label = when (level) {
        HapticLevel.OFF -> MobileUiStrings.feedbackFbHapticOff(zh)
        HapticLevel.LIGHT -> MobileUiStrings.feedbackFbHapticLight(zh)
        HapticLevel.MEDIUM -> MobileUiStrings.feedbackFbHapticMedium(zh)
        HapticLevel.STRONG -> MobileUiStrings.feedbackFbHapticStrong(zh)
    }
    val isOn = level != HapticLevel.OFF
    val targetBg = if (darkOverlay) {
        if (isOn) Color.White else Color(0x17FFFFFF)
    } else {
        when (level) {
            HapticLevel.OFF -> c.bgField
            HapticLevel.LIGHT -> c.accent.copy(alpha = 0.14f)
            HapticLevel.MEDIUM -> c.accent.copy(alpha = 0.28f)
            HapticLevel.STRONG -> c.accent
        }
    }
    val targetText = if (darkOverlay) {
        if (isOn) L2InkDark else Color(0xB8FFFFFF)
    } else {
        when (level) {
            HapticLevel.OFF -> c.label3
            HapticLevel.LIGHT -> c.label
            HapticLevel.MEDIUM -> c.label
            HapticLevel.STRONG -> c.onPrimary
        }
    }
    val targetBorder = if (darkOverlay) {
        Color.Transparent
    } else {
        when (level) {
            HapticLevel.OFF -> c.separator
            HapticLevel.LIGHT -> c.accent.copy(alpha = 0.24f)
            HapticLevel.MEDIUM -> c.accent.copy(alpha = 0.42f)
            HapticLevel.STRONG -> Color.Transparent
        }
    }
    val bg by animateColorAsState(targetBg, tween(140), label = "fbHapticBg")
    val fg by animateColorAsState(targetText, tween(140), label = "fbHapticFg")
    val border by animateColorAsState(targetBorder, tween(140), label = "fbHapticBorder")

    Box(
        modifier = Modifier
            .widthIn(min = 42.dp)
            .height(if (darkOverlay) 22.dp else 26.dp)
            .clip(CircleShape)
            .background(bg)
            .then(
                if (darkOverlay) Modifier else Modifier.border(0.75.dp, border, CircleShape),
            )
            .liquidPress(pressedScale = 0.92f, haptic = false) {
                var next = HapticLevel.OFF
                onChange { current ->
                    next = current.next()
                    next
                }
                if (next != HapticLevel.OFF) {
                    previewTouchHaptic(context, next)
                }
            }
            .padding(horizontal = 8.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = label,
            color = fg,
            fontSize = if (darkOverlay) 10.sp else 11.5.sp,
            fontWeight = FontWeight.SemiBold,
            maxLines = 1,
            style = L2TightTextStyle,
        )
    }
}
