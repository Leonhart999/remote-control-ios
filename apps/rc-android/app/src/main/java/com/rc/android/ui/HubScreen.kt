package com.rc.android.ui

import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas as AndroidCanvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.SweepGradient
import android.view.Surface
import com.rc.android.video.GlVideoTextureView
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGesturesAfterLongPress
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.displayCutoutPadding
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.navigationBarsIgnoringVisibility
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsIgnoringVisibility
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.Send
import androidx.compose.material.icons.outlined.DesktopMac
import androidx.compose.material.icons.outlined.DesktopWindows
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Code
import androidx.compose.material.icons.rounded.Description
import androidx.compose.material.icons.rounded.EditNote
import androidx.compose.material.icons.rounded.Folder
import androidx.compose.material.icons.rounded.Forum
import androidx.compose.material.icons.rounded.HeadsetMic
import androidx.compose.material.icons.rounded.Language
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.MusicNote
import androidx.compose.material.icons.rounded.OpenInFull
import androidx.compose.material.icons.rounded.Public
import androidx.compose.material.icons.rounded.Refresh
import androidx.compose.material.icons.rounded.ScreenRotation
import androidx.compose.material.icons.rounded.Shield
import androidx.compose.material.icons.rounded.Slideshow
import androidx.compose.material.icons.rounded.SportsEsports
import androidx.compose.material.icons.rounded.TableChart
import androidx.compose.material.icons.rounded.Tag
import androidx.compose.material.icons.rounded.Terminal
import androidx.compose.material.icons.rounded.WebAsset
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.collectAsState
import androidx.lifecycle.viewmodel.compose.viewModel
import com.rc.android.state.RcViewModel
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.movableContentOf
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.BiasAlignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.runtime.derivedStateOf
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInParent
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.PlatformTextStyle
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.zIndex
import com.rc.android.model.HINT_ELEVATED
import com.rc.android.model.HINT_LOCKED
import com.rc.android.model.HINT_NO_DISPLAY
import com.rc.android.model.HubAssetsState
import com.rc.android.model.isBlockingHint
import com.rc.android.model.LiveStats
import com.rc.android.model.MAX_VIRTUAL_DISPLAYS
import com.rc.android.model.MonitorInfo
import com.rc.android.model.RcUiState
import com.rc.android.model.RunningWindowItem
import com.rc.android.model.SessionPhase
import com.rc.android.model.VDISP_KIND_PERSISTENT
import com.rc.android.model.VDRIVER_INSTALLED
import com.rc.android.model.keepCardOrder
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.roundToInt
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch

private data class DockAppGroup(
    val appKey: String,
    val appName: String,
)

private sealed interface HubFlingTarget {
    data class MonitorPill(val monitorIndex: Int) : HubFlingTarget
    data class TvPreview(val monitorIndex: Int) : HubFlingTarget

    val targetMonitorIndex: Int
        get() = when (this) {
            is MonitorPill -> monitorIndex
            is TvPreview -> monitorIndex
        }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun HubScreen(
    state: RcUiState,
    liveStats: State<LiveStats>,
    onBackToDevices: () -> Unit,
    onEnterFullscreen: () -> Unit,
    onFocusWindow: (RunningWindowItem) -> Unit,
    onMoveWindowToMonitor: (RunningWindowItem, Int) -> Unit = { _, _ -> },
    onSelectMonitor: (Int) -> Unit,
    onOpenCreateVirtualDisplay: () -> Unit,
    onCloseVirtualDisplay: (String) -> Unit,
    onInstallVirtualDisplayDriver: () -> Unit,
    onReconnect: () -> Unit,
    onToggleOrientation: () -> Unit,
    onSurfaceReady: (Surface) -> Unit,
    onSurfaceDestroyed: (Surface) -> Unit,
    routeSettled: Boolean = true,
    heroTransitionActive: Boolean = false,
    heroChromeProgress: () -> Float = { 0f },
    onVideoBoundsChanged: (Rect) -> Unit = {},
    onRegisterHeroEnterCapture: ((() -> Bitmap?)?) -> Unit = {},
    onFirstRealFrameRendered: (() -> Unit)? = null,
) {
    val c = RcThemeColors.current

    // Tapping a Dock app floats that app's windows smoothly to the top (zero extra header row / layout jump)
    var dockPinnedApp by remember { mutableStateOf<String?>(null) }
    var dockPulseToken by remember { mutableIntStateOf(0) }

    // The windows in the order their cards stand on this visit to the hub.
    val cardOrder = remember { ArrayList<Long>() }
    val windows = remember(state.windows) {
        keepCardOrder(cardOrder, state.windows).also { list ->
            cardOrder.clear()
            list.mapTo(cardOrder) { it.hwnd }
        }
    }

    val appGroups = remember(windows) {
        val order = LinkedHashMap<String, DockAppGroup>()
        for (w in windows) {
            if (w.appKey !in order) {
                order[w.appKey] = DockAppGroup(w.appKey, w.appName)
            }
        }
        order.values.toList()
    }

    val orderedWindows = remember(windows, dockPinnedApp) {
        val pinned = dockPinnedApp
        if (pinned == null) {
            windows
        } else {
            val (top, rest) = windows.partition { it.appKey == pinned }
            if (top.isEmpty()) windows else top + rest
        }
    }

    val showFloatingDock = appGroups.size >= 2

    // The layout follows the PC's main monitor only, so switching monitors never moves anything.
    val mainRatio = remember(state.monitors, state.streamMeta.width, state.streamMeta.height) {
        val m = state.monitors.firstOrNull { it.primary } ?: state.monitors.firstOrNull()
        if (m != null && m.width > 0 && m.height > 0) {
            m.width.toFloat() / m.height
        } else if (state.streamMeta.width > 0 && state.streamMeta.height > 0) {
            state.streamMeta.width.toFloat() / state.streamMeta.height
        } else {
            16f / 9f
        }
    }
    val glassBackdrop = rememberGlassBackdrop()
    val haloVisible = state.sessionPhase == SessionPhase.Connected && state.hasFirstFrame && !heroTransitionActive
    val hubAssetsFlow = viewModel<RcViewModel>().hubAssets
    val halo = rememberHalo(active = routeSettled && haloVisible)
    val haloAlphaState = animateFloatAsState(
        targetValue = if (haloVisible) 1f else 0f,
        animationSpec = tween(if (haloVisible) 300 else 160),
        label = "haloAlpha",
    )
    var tvBounds by remember { mutableStateOf(Rect.Zero) }
    var haloOrigin by remember { mutableStateOf(Offset.Zero) }

    // P2 Hub Mission Control Card Fling state (long-press-drag window card -> monitor pill or TV preview)
    val s = RcL10n.current
    val currentFeedbackPrefs by rememberUpdatedState(LocalFeedbackPrefs.current)
    val density = LocalDensity.current
    val flingEnabled = state.sessionPhase == SessionPhase.Connected && state.monitors.size >= 2
    var hubRootOrigin by remember { mutableStateOf(Offset.Zero) }
    val monitorPillBounds = remember { mutableStateMapOf<Int, Rect>() }
    var flingWindow by remember { mutableStateOf<RunningWindowItem?>(null) }
    var flingFingerRoot by remember { mutableStateOf(Offset.Zero) }
    var flingTarget by remember { mutableStateOf<HubFlingTarget?>(null) }
    var flingToastText by remember { mutableStateOf<String?>(null) }
    var flingToastToken by remember { mutableIntStateOf(0) }

    val latestState by rememberUpdatedState(state)
    val latestOnSelectMonitor by rememberUpdatedState(onSelectMonitor)
    val latestOnFocusWindow by rememberUpdatedState(onFocusWindow)
    val latestOnMoveWindowToMonitor by rememberUpdatedState(onMoveWindowToMonitor)

    val hubCtx = LocalContext.current
    var showHubFlingTutorial by remember { mutableStateOf(false) }

    LaunchedEffect(flingEnabled, state.windows.isNotEmpty()) {
        if (flingEnabled && state.windows.isNotEmpty() && !showHubFlingTutorial) {
            if (OnboardingStore.shouldShow(hubCtx, OnboardingModule.HubFling)) {
                delay(420L)
                if (OnboardingStore.shouldShow(hubCtx, OnboardingModule.HubFling)) {
                    showHubFlingTutorial = true
                }
            }
        }
    }

    LaunchedEffect(flingToastToken) {
        if (flingToastToken > 0 && flingToastText != null) {
            delay(2600L)
            flingToastText = null
        }
    }

    LaunchedEffect(flingEnabled) {
        if (!flingEnabled) {
            flingWindow = null
            flingTarget = null
        }
    }

    LaunchedEffect(state.monitors) {
        val validIndices = state.monitors.mapTo(HashSet()) { it.index }
        val stale = monitorPillBounds.keys.filter { it !in validIndices }
        stale.forEach { monitorPillBounds.remove(it) }
    }

    val latestStrings by rememberUpdatedState(s)
    val flingSlopPx = with(density) { 10.dp.toPx() }
    val resolveFlingTarget: (Offset) -> HubFlingTarget? = remember(flingSlopPx) {
        { posInRoot ->
            var found: HubFlingTarget? = null
            for ((monIdx, rect) in monitorPillBounds) {
                if (!rect.isEmpty && rect.inflate(flingSlopPx).contains(posInRoot)) {
                    found = HubFlingTarget.MonitorPill(monIdx)
                    break
                }
            }
            if (found == null && !tvBounds.isEmpty && tvBounds.contains(posInRoot)) {
                val cur = latestState.currentMonitorIndex
                if (latestState.monitors.any { it.index == cur }) {
                    found = HubFlingTarget.TvPreview(cur)
                }
            }
            found
        }
    }

    val handleFlingStart: (RunningWindowItem, Offset) -> Unit = remember(hubCtx, resolveFlingTarget) {
        { win, rootPos ->
            playTouchHaptic(hubCtx, currentFeedbackPrefs.uiHaptic)
            flingWindow = win
            flingFingerRoot = rootPos
            flingTarget = resolveFlingTarget(rootPos)
        }
    }

    val handleFlingMove: (Offset) -> Unit = remember(hubCtx, resolveFlingTarget) {
        { rootPos ->
            flingFingerRoot = rootPos
            val nextTarget = resolveFlingTarget(rootPos)
            if (nextTarget != flingTarget) {
                if (nextTarget != null) {
                    playTouchHaptic(hubCtx, currentFeedbackPrefs.uiHaptic)
                }
                flingTarget = nextTarget
            }
        }
    }

    val handleFlingCancel: () -> Unit = remember {
        {
            flingWindow = null
            flingTarget = null
        }
    }

    val handleFlingEnd: () -> Unit = remember(hubCtx) {
        {
            val droppedWin = flingWindow
            val droppedTarget = flingTarget
            flingWindow = null
            flingTarget = null
            if (droppedWin != null && droppedTarget != null) {
                val st = latestState
                val strings = latestStrings
                val targetMonIdx = droppedTarget.targetMonitorIndex
                val targetPos = st.monitors.indexOfFirst { it.index == targetMonIdx }
                if (targetPos >= 0) {
                    playTouchHaptic(hubCtx, currentFeedbackPrefs.uiHaptic)
                    val monTitle = strings.monitorTitle(st.monitors, targetPos)
                    val winLabel = droppedWin.title.ifBlank { droppedWin.appName }
                    if (droppedWin.monitor == targetMonIdx) {
                        if (st.currentMonitorIndex != targetMonIdx) {
                            latestOnSelectMonitor(targetMonIdx)
                        }
                        if (st.activeWindow?.hwnd != droppedWin.hwnd) {
                            latestOnFocusWindow(droppedWin)
                        }
                        flingToastText = if (strings.isEn) {
                            "Focused \"$winLabel\" on $monTitle (tap preview for fullscreen)"
                        } else {
                            "已在 $monTitle 置顶「$winLabel」（点击预览进入全屏）"
                        }
                    } else {
                        latestOnMoveWindowToMonitor(droppedWin, targetMonIdx)
                        flingToastText = if (strings.isEn) {
                            "Moved \"$winLabel\" to $monTitle (tap preview for fullscreen)"
                        } else {
                            "已将「$winLabel」移至 $monTitle（点击预览进入全屏）"
                        }
                    }
                    flingToastToken += 1
                }
            }
        }
    }

    val hotMonitorPillIndex = (flingTarget as? HubFlingTarget.MonitorPill)?.monitorIndex
    val isTvDropHot = flingTarget is HubFlingTarget.TvPreview

    Box(
        modifier = Modifier
            .fillMaxSize()
            .onGloballyPositioned { hubRootOrigin = it.positionInRoot() },
    ) {
        val isLandscape = LocalConfiguration.current.orientation == Configuration.ORIENTATION_LANDSCAPE
        val stableNavInsets = WindowInsets.navigationBarsIgnoringVisibility
        val stableStatusInsets = if (isLandscape) WindowInsets(0, 0, 0, 0) else WindowInsets.statusBarsIgnoringVisibility
        val navBottomDp = with(LocalDensity.current) {
            stableNavInsets.getBottom(this).toDp()
        }

        // Only apply horizontal navigation-bar inset on the outer frame so the scrolling window
        // card viewport bleeds all the way to the physical bottom edge (bottom clearance is
        // applied inside LazyVerticalGrid's contentPadding and on the floating Dock).
        // Use visibility-independent insets so restoring system bars after exiting Fullscreen
        // never animates layout bounds or resizes the live video TextureView frame-by-frame.
        BoxWithConstraints(
            modifier = Modifier
                .fillMaxSize()
                .windowInsetsPadding(stableStatusInsets)
                .windowInsetsPadding(stableNavInsets.only(WindowInsetsSides.Horizontal))
                .displayCutoutPadding(),
        ) {
            val compactDock = maxHeight < 520.dp
            val dockH = if (compactDock) 64f else 74f
            val dockRoom = (if (showFloatingDock) dockH + 14f else 0f) + navBottomDp.value
            val stackedBottomClearance = (if (showFloatingDock) dockH + 14f + 24f else 20f).dp + navBottomDp

            // First pass on the whole area decides the arrangement, which picks the top bar;
            // keep dockRoom fixed to the full dock height here so async window list updates
            // crossing 1 <-> 2 app groups never flip the whole Hub between stacked and side-by-side.
            val sideBySide = HubLayout.compute(
                w = maxWidth.value - HUB_PAD_H * 2,
                h = maxHeight.value - 58f,
                pcRatio = mainRatio,
                dockRoom = dockH + 14f + navBottomDp.value,
            ).sideBySide
            val compactBar = sideBySide && maxHeight < 520.dp
            val showSpacesPill = state.sessionPhase == SessionPhase.Connected || state.monitors.isNotEmpty()
            val canCreateVirtual = state.sessionPhase == SessionPhase.Connected &&
                state.monitors.count { it.isVirtual } < MAX_VIRTUAL_DISPLAYS

            val latestDropHot by rememberUpdatedState(isTvDropHot)
            val latestUseBackdrop by rememberUpdatedState(!sideBySide)
            val latestRouteSettled by rememberUpdatedState(routeSettled)
            val latestHeroTransitionActive by rememberUpdatedState(heroTransitionActive)
            val latestOnVideoBoundsChanged by rememberUpdatedState(onVideoBoundsChanged)
            val latestOnRegisterHeroEnterCapture by rememberUpdatedState(onRegisterHeroEnterCapture)
            val latestOnFirstRealFrameRendered by rememberUpdatedState(onFirstRealFrameRendered)
            val liveDesktopSlot = remember(
                halo,
                glassBackdrop,
                onEnterFullscreen,
                onOpenCreateVirtualDisplay,
                onInstallVirtualDisplayDriver,
                onReconnect,
                onSurfaceReady,
                onSurfaceDestroyed,
            ) {
                movableContentOf<Float, Float, Modifier> { tvW, tvH, slotMod ->
                    HubLiveDesktop(
                        state = latestState,
                        tvWidthDp = tvW,
                        tvHeightDp = tvH,
                        cornerRadius = HUB_TV_RADIUS,
                        halo = halo,
                        routeSettled = latestRouteSettled,
                        heroTransitionActive = latestHeroTransitionActive,
                        onVideoBoundsChanged = latestOnVideoBoundsChanged,
                        onRegisterHeroEnterCapture = latestOnRegisterHeroEnterCapture,
                        onFirstRealFrameRendered = latestOnFirstRealFrameRendered,
                        backdrop = if (latestUseBackdrop) glassBackdrop else null,
                        isDropHot = latestDropHot,
                        onEnterFullscreen = onEnterFullscreen,
                        onOpenCreateVirtualDisplay = onOpenCreateVirtualDisplay,
                        onInstallVirtualDisplayDriver = onInstallVirtualDisplayDriver,
                        onReconnect = onReconnect,
                        onSurfaceReady = onSurfaceReady,
                        onSurfaceDestroyed = onSurfaceDestroyed,
                        modifier = slotMod,
                    )
                }
            }

            var sideDockX by remember { mutableStateOf(0f) }
            var sideDockW by remember { mutableStateOf(0f) }
            val chromeModifier = Modifier.graphicsLayer {
                val t = heroChromeProgress().coerceIn(0f, 1f)
                alpha = 1f - t
                val s = 1f - 0.04f * t
                scaleX = s
                scaleY = s
            }

            if (sideBySide) {
                val availH = maxHeight
                val topBarH = if (compactBar) 44.dp else 48.dp
                val contentTopOffset = topBarH + 4.dp
                val layout = HubLayout.compute(
                    w = (maxWidth.value - HUB_PAD_H * 2).coerceAtLeast(1f),
                    h = (availH.value - contentTopOffset.value).coerceAtLeast(1f),
                    pcRatio = mainRatio,
                    dockRoom = dockH + 14f + navBottomDp.value,
                    forceSide = true,
                )
                sideDockX = HUB_PAD_H + layout.tv.x
                sideDockW = layout.tv.w

                // In landscape side-by-side mode, the Dock sits over AmbientWallpaperBackground
                // beneath the left TV (no cards scroll behind it), so glassBackdrop is never recorded.
                Box(modifier = Modifier.fillMaxSize()) {
                    // Right window card grid spans full screen height and scrolls smoothly under the
                    // floating top bar with a soft top-edge feather fade (no mid-air hard clip).
                    // Dock sits strictly under the left TV, so right cards only need 24dp bottom breathing room.
                    MissionControlWindowsSection(
                        windows = orderedWindows,
                        hubAssetsFlow = hubAssetsFlow,
                        selectedWindowHwnd = state.activeWindow?.hwnd,
                        pinnedAppKey = dockPinnedApp,
                        pulseToken = dockPulseToken,
                        columns = layout.columns,
                        topClearance = contentTopOffset,
                        bottomClearance = 24.dp + navBottomDp,
                        topFeather = true,
                        bottomFeather = true,
                        onTapWindow = onFocusWindow,
                        flingEnabled = flingEnabled,
                        draggingWindowHwnd = flingWindow?.hwnd,
                        onFlingStart = handleFlingStart,
                        onFlingMove = handleFlingMove,
                        onFlingEnd = handleFlingEnd,
                        onFlingCancel = handleFlingCancel,
                        modifier = Modifier
                            .offset(x = (HUB_PAD_H + layout.list.x).dp, y = 0.dp)
                            .size(width = layout.list.w.dp, height = availH)
                            .then(chromeModifier),
                    )
                    liveDesktopSlot(
                        layout.tv.w,
                        layout.tv.h,
                        Modifier
                            .offset(
                                x = (HUB_PAD_H + layout.tv.x).dp,
                                y = contentTopOffset + layout.tv.y.dp,
                            )
                            .size(layout.tv.w.dp, layout.tv.h.dp)
                            .onGloballyPositioned { tvBounds = it.boundsInRoot() },
                    )
                    WideHubTopBar(
                        state = state,
                        liveStats = liveStats,
                        compact = compactBar,
                        showSpacesPill = showSpacesPill,
                        canCreateVirtual = canCreateVirtual,
                        hotMonitorIndex = hotMonitorPillIndex,
                        onMonitorPillBounds = { idx, rect -> monitorPillBounds[idx] = rect },
                        onBackToDevices = onBackToDevices,
                        onSelectMonitor = onSelectMonitor,
                        onOpenCreateVirtualDisplay = onOpenCreateVirtualDisplay,
                        onCloseVirtualDisplay = onCloseVirtualDisplay,
                        onToggleOrientation = onToggleOrientation,
                        modifier = Modifier.align(Alignment.TopStart).then(chromeModifier),
                    )
                }
            } else {
                Column(modifier = Modifier.fillMaxSize()) {
                    PortraitHubTopBar(
                        state = state,
                        liveStats = liveStats,
                        onBackToDevices = onBackToDevices,
                        onToggleOrientation = onToggleOrientation,
                        modifier = chromeModifier,
                    )
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(44.dp)
                            .then(chromeModifier),
                        contentAlignment = Alignment.Center,
                    ) {
                        androidx.compose.animation.AnimatedVisibility(
                            visible = showSpacesPill,
                            enter = fadeIn(tween(140, easing = IosNavEasing)) + scaleIn(
                                tween(140, easing = IosNavEasing),
                                initialScale = 0.96f,
                            ),
                            exit = fadeOut(tween(100)),
                        ) {
                            MonitorSpacesPill(
                                monitors = state.monitors,
                                currentIndex = state.currentMonitorIndex,
                                canCreate = canCreateVirtual,
                                hotMonitorIndex = hotMonitorPillIndex,
                                onMonitorPillBounds = { idx, rect -> monitorPillBounds[idx] = rect },
                                onSelect = onSelectMonitor,
                                onOpenCreate = if (state.hostMac && state.vdriverStatus != VDRIVER_INSTALLED) null else onOpenCreateVirtualDisplay,
                                onCloseVirtual = onCloseVirtualDisplay,
                            )
                        }
                    }

                    BoxWithConstraints(
                        modifier = Modifier
                            .fillMaxWidth()
                            .weight(1f)
                            .padding(start = HUB_PAD_H.dp, end = HUB_PAD_H.dp, top = 4.dp),
                    ) {
                        val layout = HubLayout.compute(
                            w = maxWidth.value,
                            h = maxHeight.value,
                            pcRatio = mainRatio,
                            dockRoom = dockRoom,
                            forceSide = false,
                        )
                        val listBox = DpBox(0f, 0f, layout.list.w, layout.list.y + layout.list.h)
                        val stackedTrayActive = remember(
                            state.monitors,
                            state.currentMonitorIndex,
                            state.sessionPhase,
                            state.hintCode,
                            state.hasFirstFrame,
                            state.streamMeta.width,
                            state.streamMeta.height,
                            layout.tv.w,
                            layout.tv.h,
                        ) {
                            computeHubStage(state, layout.tv.w, layout.tv.h, HUB_TV_RADIUS.value).second
                        }
                        // Keep the frosted backdrop snapshot alive through the 200ms tray fade-out
                        // so switching from portrait/ultrawide back to full-bleed never pops blank.
                        var stackedTrayBackdropAlive by remember { mutableStateOf(stackedTrayActive) }
                        LaunchedEffect(stackedTrayActive) {
                            if (stackedTrayActive) {
                                stackedTrayBackdropAlive = true
                            } else {
                                delay(240L)
                                stackedTrayBackdropAlive = false
                            }
                        }
                        // Isolate glassBackdropSource strictly to the window grid that scrolls
                        // behind the floating TV tray and Dock — never wrap animated HubLiveDesktop inside it.
                        MissionControlWindowsSection(
                            windows = orderedWindows,
                            hubAssetsFlow = hubAssetsFlow,
                            selectedWindowHwnd = state.activeWindow?.hwnd,
                            pinnedAppKey = dockPinnedApp,
                            pulseToken = dockPulseToken,
                            columns = layout.columns,
                            topClearance = (layout.list.y + 6f).dp,
                            bottomClearance = stackedBottomClearance,
                            topFeather = true,
                            topFeatherSolid = (layout.tv.h - 14f).coerceAtLeast(0f).dp,
                            bottomFeather = true,
                            onTapWindow = onFocusWindow,
                            flingEnabled = flingEnabled,
                            draggingWindowHwnd = flingWindow?.hwnd,
                            onFlingStart = handleFlingStart,
                            onFlingMove = handleFlingMove,
                            onFlingEnd = handleFlingEnd,
                            onFlingCancel = handleFlingCancel,
                            modifier = Modifier
                                .offset(listBox.x.dp, listBox.y.dp)
                                .size(listBox.w.dp, listBox.h.dp)
                                .then(chromeModifier)
                                .glassBackdropSource(glassBackdrop, active = showFloatingDock || stackedTrayBackdropAlive),
                        )
                        liveDesktopSlot(
                            layout.tv.w,
                            layout.tv.h,
                            Modifier
                                .offset(layout.tv.x.dp, layout.tv.y.dp)
                                .size(layout.tv.w.dp, layout.tv.h.dp)
                                .onGloballyPositioned { tvBounds = it.boundsInRoot() },
                        )
                    }
                }
            }

            // Outer rotating halo + crisp 1.5dp luminous edge ring (drawn outside
            // glassBackdropSource so the halo's turning never re-blurs the Dock).
            Box(
                Modifier
                    .matchParentSize()
                    .onGloballyPositioned { haloOrigin = it.positionInRoot() }
                    .drawBehind {
                        val a = haloAlphaState.value
                        if (a > 0.005f) {
                            drawHalo(
                                halo = halo,
                                frame = tvBounds.translate(-haloOrigin),
                                cornerRadius = HUB_TV_RADIUS,
                                isDark = c.isDark,
                                alpha = a,
                            )
                        }
                    },
            )

            // Floating Liquid Glass Dock:
            // - Side-by-side: strictly centered directly beneath the left TV (never covers right cards!)
            // - Stacked: centered at the bottom with 14dp breathing margin
            val dockAvailWidthDp = if (sideBySide && sideDockW > 0f) {
                sideDockW
            } else {
                (maxWidth.value - 24f).coerceAtLeast(1f)
            }
            val dockContainerMod = if (sideBySide && sideDockW > 0f) {
                Modifier
                    .align(Alignment.BottomStart)
                    .offset(x = sideDockX.dp)
                    .width(sideDockW.dp)
                    .padding(bottom = 10.dp + navBottomDp)
            } else {
                Modifier
                    .align(Alignment.BottomCenter)
                    .padding(horizontal = 12.dp)
                    .padding(bottom = 14.dp + navBottomDp)
            }
            val dockSlidePx = with(density) { 12.dp.roundToPx() }
            Box(
                modifier = dockContainerMod.then(chromeModifier),
                contentAlignment = Alignment.BottomCenter,
            ) {
                AnimatedVisibility(
                    visible = showFloatingDock,
                    enter = fadeIn(tween(180, easing = IosNavEasing)) +
                        slideInVertically(
                            initialOffsetY = { dockSlidePx },
                            animationSpec = tween(180, easing = IosNavEasing),
                        ),
                    exit = fadeOut(tween(120, easing = IosNavEasing)) +
                        slideOutVertically(
                            targetOffsetY = { dockSlidePx },
                            animationSpec = tween(120, easing = IosNavEasing),
                        ),
                ) {
                    MacOsFloatingDock(
                        appGroups = appGroups,
                        hubAssetsFlow = hubAssetsFlow,
                        selectedAppKey = dockPinnedApp,
                        backdrop = if (sideBySide) null else glassBackdrop,
                        compact = compactDock,
                        availWidthDp = dockAvailWidthDp,
                        onSelectAll = { dockPinnedApp = null },
                        onTapApp = { key ->
                            if (dockPinnedApp == key) {
                                dockPinnedApp = null
                            } else {
                                dockPinnedApp = key
                                dockPulseToken += 1
                            }
                        },
                    )
                }
            }
        }

        // P2 Hub Mission Control Fling floating glass drag ghost pill
        val activeFlingWin = flingWindow
        if (activeFlingWin != null) {
            var ghostWidthPx by remember { mutableIntStateOf(0) }
            var ghostHeightPx by remember { mutableIntStateOf(0) }
            val liftPx = with(density) { 34.dp.toPx() }
            val ghostLabel = activeFlingWin.title.ifBlank { activeFlingWin.appName }
            Box(
                modifier = Modifier
                    .zIndex(50f)
                    .onGloballyPositioned {
                        ghostWidthPx = it.size.width
                        ghostHeightPx = it.size.height
                    }
                    .offset {
                        val localPos = flingFingerRoot - hubRootOrigin
                        IntOffset(
                            x = (localPos.x - ghostWidthPx * 0.5f).roundToInt(),
                            y = (localPos.y - ghostHeightPx * 0.5f - liftPx).roundToInt(),
                        )
                    }
                    .widthIn(max = 260.dp)
                    .shadow(
                        elevation = 16.dp,
                        shape = CircleShape,
                        ambientColor = Color(0x73000000),
                        spotColor = Color(0x73000000),
                    )
                    .clip(CircleShape)
                    .background(Color(0xE01C1E24))
                    .border(
                        width = 1.dp,
                        color = if (flingTarget != null) Color(0xEBFFFFFF) else Color(0x42FFFFFF),
                        shape = CircleShape,
                    )
                    .padding(horizontal = 14.dp, vertical = 8.dp),
            ) {
                Text(
                    text = if (s.isEn) "Fling to Display · $ghostLabel" else "甩至屏幕 · $ghostLabel",
                    color = Color.White,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }

        // P2 Hub Fling feedback toast pill
        AnimatedVisibility(
            visible = flingToastText != null,
            enter = fadeIn(tween(180)) + slideInVertically(tween(220)) { it / 2 },
            exit = fadeOut(tween(180)) + slideOutVertically(tween(180)) { it / 2 },
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .navigationBarsPadding()
                .padding(
                    start = 18.dp,
                    end = 18.dp,
                    bottom = if (showFloatingDock) 92.dp else 24.dp,
                )
                .zIndex(45f),
        ) {
            val msg = flingToastText.orEmpty()
            Box(
                modifier = Modifier
                    .shadow(
                        elevation = 12.dp,
                        shape = CircleShape,
                        ambientColor = Color(0x66000000),
                        spotColor = Color(0x66000000),
                    )
                    .clip(CircleShape)
                    .background(Color(0xE618191D))
                    .border(0.85.dp, Color(0x2EFFFFFF), CircleShape)
                    .padding(horizontal = 14.dp, vertical = 8.dp),
            ) {
                Text(
                    text = msg,
                    color = Color.White,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }

        // Module 1: Hub Card-Fling-to-Display animated tutorial (shown once per user)
        AnimatedVisibility(
            visible = showHubFlingTutorial,
            enter = fadeIn(tween(200)),
            exit = fadeOut(tween(150)),
            modifier = Modifier
                .fillMaxSize()
                .zIndex(60f),
        ) {
            HubFlingTutorialOverlay(
                isEn = s.isEn,
                onDismiss = {
                    showHubFlingTutorial = false
                    OnboardingStore.markSeen(hubCtx, OnboardingModule.HubFling)
                },
            )
        }
    }
}

private const val HUB_PAD_H = 14f
private val HUB_TV_RADIUS = 14.dp

@Composable
private fun HubConnectionStatusText(
    sessionPhase: SessionPhase,
    liveStats: State<LiveStats>,
    modifier: Modifier = Modifier,
) {
    val c = RcThemeColors.current
    val s = RcL10n.current
    val connStatus = formatConnectionStatus(sessionPhase, liveStats.value, s)
    Box(
        modifier = modifier.width(if (s.isEn) 112.dp else 96.dp),
        contentAlignment = Alignment.CenterStart,
    ) {
        if (connStatus.isNotEmpty()) {
            Text(
                text = connStatus,
                color = c.label2,
                style = TextStyle(
                    fontSize = 12.5.sp,
                    lineHeight = 15.sp,
                    fontWeight = FontWeight.Medium,
                    fontFeatureSettings = "tnum",
                    platformStyle = PlatformTextStyle(includeFontPadding = false),
                ),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

@Composable
private fun PortraitHubTopBar(
    state: RcUiState,
    liveStats: State<LiveStats>,
    onBackToDevices: () -> Unit,
    onToggleOrientation: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val c = RcThemeColors.current
    val s = RcL10n.current
    val devName = state.activeDevice?.name ?: if (state.hostMac) "Mac" else "Windows"
    val isLive = state.sessionPhase == SessionPhase.Connected

    Box(
        modifier = modifier
            .fillMaxWidth()
            .heightIn(min = 48.dp)
            .padding(horizontal = 10.dp, vertical = 4.dp),
    ) {
        NavBackButton(
            onClick = onBackToDevices,
            modifier = Modifier.align(Alignment.CenterStart),
        )

        Row(
            modifier = Modifier
                .align(Alignment.Center)
                .padding(horizontal = 52.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Box(
                modifier = Modifier.size(6.dp),
                contentAlignment = Alignment.Center,
            ) {
                if (isLive) {
                    StatusDot(color = c.green, size = 6.dp)
                }
            }
            Text(
                text = devName,
                color = c.label,
                style = TextStyle(
                    fontSize = 16.sp,
                    lineHeight = 19.sp,
                    fontWeight = FontWeight.SemiBold,
                    platformStyle = PlatformTextStyle(includeFontPadding = false),
                ),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f, fill = false),
            )
            HubConnectionStatusText(
                sessionPhase = state.sessionPhase,
                liveStats = liveStats,
            )
        }

        LiquidNavCircleButton(
            onClick = onToggleOrientation,
            contentDescription = s.rotateScreen,
            modifier = Modifier.align(Alignment.CenterEnd),
        ) {
            Icon(
                imageVector = Icons.Rounded.ScreenRotation,
                contentDescription = null,
                tint = c.label,
                modifier = Modifier.size(18.dp),
            )
        }
    }
}

@Composable
private fun WideHubTopBar(
    state: RcUiState,
    liveStats: State<LiveStats>,
    compact: Boolean,
    showSpacesPill: Boolean,
    canCreateVirtual: Boolean,
    hotMonitorIndex: Int? = null,
    onMonitorPillBounds: ((Int, Rect) -> Unit)? = null,
    onBackToDevices: () -> Unit,
    onSelectMonitor: (Int) -> Unit,
    onOpenCreateVirtualDisplay: () -> Unit,
    onCloseVirtualDisplay: (String) -> Unit,
    onToggleOrientation: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val c = RcThemeColors.current
    val s = RcL10n.current
    val devName = state.activeDevice?.name ?: if (state.hostMac) "Mac" else "Windows"
    val isLive = state.sessionPhase == SessionPhase.Connected

    Row(
        modifier = modifier
            .fillMaxWidth()
            .heightIn(min = if (compact) 44.dp else 48.dp)
            .padding(
                start = if (compact) 14.dp else 16.dp,
                end = if (compact) 14.dp else 16.dp,
                top = 4.dp,
                bottom = 2.dp,
            ),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(7.dp),
        ) {
            NavBackButton(
                onClick = onBackToDevices,
                compact = compact,
            )

            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Box(
                    modifier = Modifier.size(6.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    if (isLive) {
                        StatusDot(color = c.green, size = 6.dp)
                    }
                }
                Text(
                    text = devName,
                    color = c.label,
                    style = TextStyle(
                        fontSize = 15.sp,
                        lineHeight = 18.sp,
                        fontWeight = FontWeight.SemiBold,
                        platformStyle = PlatformTextStyle(includeFontPadding = false),
                    ),
                    maxLines = 1,
                )
                HubConnectionStatusText(
                    sessionPhase = state.sessionPhase,
                    liveStats = liveStats,
                )
            }
        }

        // Inline compact full-pill monitor switcher aligned over the left desktop video
        Box(
            modifier = Modifier.weight(1f),
            contentAlignment = Alignment.CenterStart,
        ) {
            if (showSpacesPill) {
                MonitorSpacesPill(
                    monitors = state.monitors,
                    currentIndex = state.currentMonitorIndex,
                    canCreate = canCreateVirtual,
                    hotMonitorIndex = hotMonitorIndex,
                    onMonitorPillBounds = onMonitorPillBounds,
                    onSelect = onSelectMonitor,
                    onOpenCreate = if (state.hostMac && state.vdriverStatus != VDRIVER_INSTALLED) null else onOpenCreateVirtualDisplay,
                    onCloseVirtual = onCloseVirtualDisplay,
                )
            }
        }

        LiquidNavCircleButton(
            onClick = onToggleOrientation,
            contentDescription = s.rotateScreen,
            size = if (compact) 34.dp else 36.dp,
        ) {
            Icon(
                imageVector = Icons.Rounded.ScreenRotation,
                contentDescription = null,
                tint = c.label,
                modifier = Modifier.size(17.dp),
            )
        }
    }
}

/**
 * Compact centered full-rounded pill capsule (`999dp`) for monitors + `＋` create virtual display button.
 * Features a true gliding elastic selection thumb matching `android.html` `.mons` + `glideAll()`.
 */
@Composable
private fun MonitorSpacesPill(
    monitors: List<MonitorInfo>,
    currentIndex: Int,
    canCreate: Boolean,
    hotMonitorIndex: Int? = null,
    onMonitorPillBounds: ((Int, Rect) -> Unit)? = null,
    onSelect: (Int) -> Unit,
    onOpenCreate: (() -> Unit)?,
    onCloseVirtual: ((String) -> Unit)?,
    modifier: Modifier = Modifier,
) {
    val c = RcThemeColors.current
    val s = RcL10n.current
    val density = LocalDensity.current
    val pillShape = RoundedCornerShape(999.dp)
    val tabBounds = remember { mutableStateMapOf<Int, Pair<Float, Float>>() }
    val activeBounds = tabBounds[currentIndex]
    val thumbLeftAnim = remember { Animatable(0f) }
    val thumbWidthAnim = remember { Animatable(0f) }
    var thumbInitialized by remember { mutableStateOf(false) }

    LaunchedEffect(activeBounds) {
        val bounds = activeBounds ?: return@LaunchedEffect
        if (!thumbInitialized) {
            thumbInitialized = true
            thumbLeftAnim.snapTo(bounds.first)
            thumbWidthAnim.snapTo(bounds.second)
        } else {
            val spec = spring<Float>(dampingRatio = Spring.DampingRatioNoBouncy, stiffness = 520f)
            launch { thumbLeftAnim.animateTo(bounds.first, spec) }
            launch { thumbWidthAnim.animateTo(bounds.second, spec) }
        }
    }

    Box(
        modifier = modifier
            .clip(pillShape)
            .background(c.segTrack)
            .padding(3.dp)
            .horizontalScroll(rememberScrollState()),
    ) {
        val thumbLeftPx = if (thumbInitialized) thumbLeftAnim.value else (activeBounds?.first ?: 0f)
        val thumbWidthPx = if (thumbInitialized) thumbWidthAnim.value else (activeBounds?.second ?: 0f)
        if (activeBounds != null && thumbWidthPx > 1f) {
            val leftDp = with(density) { thumbLeftPx.toDp() }
            val widthDp = with(density) { thumbWidthPx.toDp() }
            Box(
                modifier = Modifier
                    .offset(x = leftDp)
                    .width(widthDp)
                    .height(30.dp)
                    .then(
                        if (!c.isDark) {
                            Modifier.shadow(
                                elevation = 3.dp,
                                shape = pillShape,
                                ambientColor = Color(0x28000000),
                                spotColor = Color(0x28000000),
                            )
                        } else {
                            Modifier
                        },
                    )
                    .clip(pillShape)
                    .background(c.segThumb)
                    .border(
                        width = 0.5.dp,
                        color = if (c.isDark) Color(0x2EFFFFFF) else Color(0x59FFFFFF),
                        shape = pillShape,
                    ),
            )
        }

        Row(
            horizontalArrangement = Arrangement.spacedBy(2.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            monitors.forEachIndexed { pos, m ->
                val active = m.index == currentIndex
                val isDropHot = hotMonitorIndex == m.index
                val kindLabel = s.monitorKind(m.kind)
                val canClose = m.isVirtual && m.kind != VDISP_KIND_PERSISTENT && m.id.isNotEmpty() && onCloseVirtual != null
                val textColor by animateColorAsState(
                    targetValue = if (active || isDropHot) c.label else c.label2,
                    animationSpec = tween(180),
                    label = "monTabCol",
                )
                val hotScale by animateFloatAsState(
                    targetValue = if (isDropHot) 1.05f else 1f,
                    animationSpec = spring(dampingRatio = 0.72f, stiffness = 500f),
                    label = "monHotScale",
                )

                Row(
                    modifier = Modifier
                        .onGloballyPositioned { coords ->
                            tabBounds[m.index] = coords.positionInParent().x to coords.size.width.toFloat()
                            onMonitorPillBounds?.invoke(m.index, coords.boundsInRoot())
                        }
                        .graphicsLayer {
                            scaleX = hotScale
                            scaleY = hotScale
                        }
                        .drawBehind {
                            if (isDropHot) {
                                val spread = 3.dp.toPx()
                                val r = size.height * 0.5f + spread
                                drawRoundRect(
                                    color = if (c.isDark) Color(0x2EFFFFFF) else Color(0x330A84FF),
                                    topLeft = Offset(-spread, -spread),
                                    size = Size(size.width + spread * 2f, size.height + spread * 2f),
                                    cornerRadius = CornerRadius(r, r),
                                )
                            }
                        }
                        .clip(pillShape)
                        .then(
                            if (isDropHot) {
                                Modifier
                                    .background(if (c.isDark) Color(0x24FFFFFF) else Color(0x1F0A84FF))
                                    .border(
                                        width = 2.dp,
                                        color = if (c.isDark) Color(0xEBFFFFFF) else c.accent,
                                        shape = pillShape,
                                    )
                            } else {
                                Modifier
                            },
                        )
                        .height(30.dp)
                        .liquidPress(pressedScale = 0.94f) { onSelect(m.index) }
                        .padding(start = 12.dp, end = if (canClose) 8.dp else 12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(5.dp),
                ) {
                    Text(
                        text = s.monitorTitle(monitors, pos),
                        color = textColor,
                        style = TextStyle(
                            fontSize = 12.5.sp,
                            lineHeight = 15.sp,
                            fontWeight = FontWeight.SemiBold,
                            platformStyle = PlatformTextStyle(includeFontPadding = false),
                        ),
                        maxLines = 1,
                    )
                    if (m.isVirtual && kindLabel.isNotEmpty()) {
                        Box(
                            modifier = Modifier
                                .clip(pillShape)
                                .background(c.bgField)
                                .padding(horizontal = 6.dp, vertical = 1.dp),
                        ) {
                            Text(
                                text = kindLabel,
                                color = c.label2,
                                style = TextStyle(
                                    fontSize = 10.sp,
                                    lineHeight = 12.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    platformStyle = PlatformTextStyle(includeFontPadding = false),
                                ),
                                maxLines = 1,
                            )
                        }
                    }
                    if (m.shortRes.isNotEmpty()) {
                        Text(
                            text = m.shortRes,
                            color = textColor.copy(alpha = 0.58f),
                            style = TextStyle(
                                fontSize = 11.sp,
                                lineHeight = 13.sp,
                                fontWeight = FontWeight.Medium,
                                platformStyle = PlatformTextStyle(includeFontPadding = false),
                            ),
                            maxLines = 1,
                        )
                    }
                    if (canClose) {
                        Box(
                            modifier = Modifier
                                .size(17.dp)
                                .clip(CircleShape)
                                .background(if (c.isDark) Color(0x1CFFFFFF) else Color(0x14000000))
                                .liquidPress(pressedScale = 0.86f) { onCloseVirtual(m.id) },
                            contentAlignment = Alignment.Center,
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.Close,
                                contentDescription = s.closeVirtualDisplay,
                                tint = textColor.copy(alpha = 0.82f),
                                modifier = Modifier.size(10.dp),
                            )
                        }
                    }
                }
            }

            if (onOpenCreate != null) Box(
                modifier = Modifier
                    .alpha(if (canCreate) 1f else 0.35f)
                    .size(30.dp)
                    .clip(pillShape)
                    .liquidPress(enabled = canCreate, pressedScale = 0.9f, onClick = onOpenCreate),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = Icons.Rounded.Add,
                    contentDescription = s.createVirtualDisplay,
                    tint = c.label2,
                    modifier = Modifier.size(15.dp),
                )
            }
        }
    }
}

private fun smoothstep(e0: Float, e1: Float, x: Float): Float {
    val t = ((x - e0) / (e1 - e0)).coerceIn(0f, 1f)
    return t * t * (3f - 2f * t)
}

/**
 * Exact Kotlin port of `ambientGlowCss(rgb, isDark)` in `android.html`:
 * - Chroma-gated (`smoothstep(0.08, 0.34, chroma)`): pure white docs & monochrome dark terminals
 *   yield `Color.Transparent` so the frosted stage stays crystal clean with zero muddy gray wash.
 * - Colorful scenes produce a theme-safe luminance-clamped radial wash fading gently to 0.
 */
private fun computeChromaGatedAmbient(
    r: Float,
    g: Float,
    b: Float,
    isDark: Boolean,
): Pair<Color, Color> {
    val mx = maxOf(r, g, b)
    val mn = minOf(r, g, b)
    val chroma = mx - mn
    val w = smoothstep(0.08f, 0.34f, chroma)
    if (w <= 0.01f) return Color.Transparent to Color.Transparent
    val l = (mx + mn) * 0.5f
    val sRaw = if (chroma > 1e-4f) {
        if (l > 0.5f) chroma / (2f - mx - mn) else chroma / (mx + mn)
    } else {
        0f
    }
    val hDeg = when {
        chroma <= 1e-4f -> 0f
        mx == r -> (((g - b) / chroma) + if (g < b) 6f else 0f) * 60f
        mx == g -> (((b - r) / chroma) + 2f) * 60f
        else -> (((r - g) / chroma) + 4f) * 60f
    }
    val s = if (isDark) (sRaw * 0.85f).coerceIn(0.48f, 0.78f) else (sRaw * 0.75f).coerceIn(0.38f, 0.68f)
    val lum = if (isDark) 0.52f else 0.62f
    // HSL -> RGB
    val cVal = (1f - kotlin.math.abs(2f * lum - 1f)) * s
    val xVal = cVal * (1f - kotlin.math.abs((hDeg / 60f) % 2f - 1f))
    val mVal = lum - cVal * 0.5f
    val (rr, gg, bb) = when {
        hDeg < 60f -> Triple(cVal, xVal, 0f)
        hDeg < 120f -> Triple(xVal, cVal, 0f)
        hDeg < 180f -> Triple(0f, cVal, xVal)
        hDeg < 240f -> Triple(0f, xVal, cVal)
        hDeg < 300f -> Triple(xVal, 0f, cVal)
        else -> Triple(cVal, 0f, xVal)
    }
    val base = Color(
        red = (rr + mVal).coerceIn(0f, 1f),
        green = (gg + mVal).coerceIn(0f, 1f),
        blue = (bb + mVal).coerceIn(0f, 1f),
    )
    val a0 = (if (isDark) 0.36f else 0.25f) * w
    val a1 = (if (isDark) 0.14f else 0.09f) * w
    return base.copy(alpha = a0) to base.copy(alpha = a1)
}

private val PrismSweepColors = intArrayOf(
    0xFF5AC8FA.toInt(),
    0xFF0A84FF.toInt(),
    0xFFBF5AF2.toInt(),
    0xFFFF375F.toInt(),
    0xFFFF9F0A.toInt(),
    0xFF5AC8FA.toInt(),
)

private const val PRISM_MASK_SCALE = 0.5f

/**
 * Pre-baked half-res ALPHA_8 elliptical edge mask for `.tv-prism` inside [HubLiveDesktop].
 * Only the [SweepGradient] local matrix rotates each frame — zero rotated geometry, zero
 * offscreen compositing layer, zero BlendMode.DstOut, silky edge-only prismatic refraction.
 */
private class PrismEdgeCache {
    private var w = 0f
    private var h = 0f
    private var cornerPx = 0f
    var mask: Bitmap? = null
        private set
    val dst = RectF()
    val matrix = Matrix()
    var shader: SweepGradient? = null
        private set
    val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)

    fun release() {
        mask?.recycle()
        mask = null
    }

    fun update(w: Float, h: Float, cornerPx: Float) {
        if (mask != null && w == this.w && h == this.h && cornerPx == this.cornerPx) return
        this.w = w
        this.h = h
        this.cornerPx = cornerPx
        val bw = ceil(w * PRISM_MASK_SCALE).toInt().coerceAtLeast(1)
        val bh = ceil(h * PRISM_MASK_SCALE).toInt().coerceAtLeast(1)
        mask?.recycle()
        val bmp = Bitmap.createBitmap(bw, bh, Bitmap.Config.ALPHA_8)
        val cv = AndroidCanvas(bmp)
        cv.scale(PRISM_MASK_SCALE, PRISM_MASK_SCALE)
        // Smooth elliptical radial fade matching CSS `.tv-prism`:
        // alpha = 0 across the center (0..42%), soft rise through 72%, full alpha along outer perimeter (78..100%).
        val radial = RadialGradient(
            0f,
            0f,
            1f,
            intArrayOf(
                0x00000000,
                0x00000000,
                0x59000000,
                0xE6000000.toInt(),
                0xFF000000.toInt(),
            ),
            floatArrayOf(0f, 0.42f, 0.72f, 0.90f, 1f),
            Shader.TileMode.CLAMP,
        )
        val radMatrix = Matrix().apply {
            setScale(w * 0.56f, h * 0.56f)
            postTranslate(w * 0.5f, h * 0.5f)
        }
        radial.setLocalMatrix(radMatrix)
        val maskPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = radial
        }
        cv.drawRoundRect(0f, 0f, w, h, cornerPx, cornerPx, maskPaint)
        mask = bmp
        dst.set(0f, 0f, w, h)
        shader = SweepGradient(w * 0.5f, h * 0.5f, PrismSweepColors, null)
        paint.shader = shader
    }
}

private fun computeHubStage(
    state: RcUiState,
    tvWidthDp: Float,
    tvHeightDp: Float,
    cornerRadiusDp: Float,
): Pair<HubStageFitResult, Boolean> {
    val noDisplay = state.hintCode == HINT_NO_DISPLAY
    val showPc = state.monitors.isNotEmpty() &&
        state.sessionPhase != SessionPhase.Connecting &&
        state.sessionPhase != SessionPhase.WaitingConsent
    val activeMon = state.monitors.getOrNull(state.currentMonitorIndex)
    val picSrcW = when {
        state.hasFirstFrame && state.streamMeta.width > 0 && state.streamMeta.height > 0 ->
            state.streamMeta.width.toFloat()
        activeMon != null && activeMon.width > 0 && activeMon.height > 0 ->
            activeMon.width.toFloat()
        else -> tvWidthDp
    }
    val picSrcH = when {
        state.hasFirstFrame && state.streamMeta.width > 0 && state.streamMeta.height > 0 ->
            state.streamMeta.height.toFloat()
        activeMon != null && activeMon.width > 0 && activeMon.height > 0 ->
            activeMon.height.toFloat()
        else -> tvHeightDp
    }
    val stage = HubStageFit.compute(tvWidthDp, tvHeightDp, picSrcW, picSrcH, cornerRadiusDp)
    return stage to (showPc && stage.tray && !noDisplay)
}

internal fun showHubNoDisplay(phase: SessionPhase, hintCode: Int): Boolean =
    hintCode == HINT_NO_DISPLAY && (phase == SessionPhase.Connecting ||
        phase == SessionPhase.WaitingConsent || phase == SessionPhase.Connected)

@Composable
private fun HubLiveDesktop(
    state: RcUiState,
    tvWidthDp: Float,
    tvHeightDp: Float,
    cornerRadius: Dp,
    halo: HaloState,
    routeSettled: Boolean,
    heroTransitionActive: Boolean,
    onVideoBoundsChanged: (Rect) -> Unit,
    onRegisterHeroEnterCapture: ((() -> Bitmap?)?) -> Unit,
    onFirstRealFrameRendered: (() -> Unit)?,
    onEnterFullscreen: () -> Unit,
    onOpenCreateVirtualDisplay: () -> Unit,
    onInstallVirtualDisplayDriver: () -> Unit,
    onReconnect: () -> Unit,
    onSurfaceReady: (Surface) -> Unit,
    onSurfaceDestroyed: (Surface) -> Unit,
    modifier: Modifier = Modifier,
    backdrop: GlassBackdrop? = null,
    isDropHot: Boolean = false,
) {
    val c = RcThemeColors.current
    val s = RcL10n.current
    val isLive = state.sessionPhase == SessionPhase.Connected
    val noDisplay = state.hintCode == HINT_NO_DISPLAY
    val showPc = state.monitors.isNotEmpty() &&
        state.sessionPhase != SessionPhase.Connecting &&
        state.sessionPhase != SessionPhase.WaitingConsent
    val outerShape = RoundedCornerShape(cornerRadius)
    val prismCache = remember { PrismEdgeCache() }
    DisposableEffect(prismCache) {
        onDispose { prismCache.release() }
    }

    // Always prefer live decoded stream dimensions so tapping a window on a portrait/ultrawide
    // monitor smoothly transitions into the Scheme 2 Liquid Glass tray even before monitor-tab sync.
    val (stage, isTray) = remember(
        state.monitors,
        state.currentMonitorIndex,
        state.sessionPhase,
        state.hintCode,
        state.hasFirstFrame,
        state.streamMeta.width,
        state.streamMeta.height,
        tvWidthDp,
        tvHeightDp,
        cornerRadius,
    ) {
        computeHubStage(state, tvWidthDp, tvHeightDp, cornerRadius.value)
    }

    var textureViewRef by remember { mutableStateOf<GlVideoTextureView?>(null) }
    var outerBoundsInRoot by remember { mutableStateOf(Rect.Zero) }
    val latestStage by rememberUpdatedState(stage)
    val latestTvW by rememberUpdatedState(tvWidthDp)
    val latestTvH by rememberUpdatedState(tvHeightDp)
    val latestOnVideoBoundsChanged by rememberUpdatedState(onVideoBoundsChanged)
    val latestOnRegisterHeroEnterCapture by rememberUpdatedState(onRegisterHeroEnterCapture)

    LaunchedEffect(outerBoundsInRoot, stage, tvWidthDp, tvHeightDp) {
        if (!outerBoundsInRoot.isEmpty && tvWidthDp > 0f && tvHeightDp > 0f) {
            val sx = outerBoundsInRoot.width / tvWidthDp
            val sy = outerBoundsInRoot.height / tvHeightDp
            val videoRect = Rect(
                left = outerBoundsInRoot.left + stage.x * sx,
                top = outerBoundsInRoot.top + stage.y * sy,
                right = outerBoundsInRoot.left + (stage.x + stage.w) * sx,
                bottom = outerBoundsInRoot.top + (stage.y + stage.h) * sy,
            )
            latestOnVideoBoundsChanged(videoRect)
        }
    }

    DisposableEffect(Unit) {
        latestOnRegisterHeroEnterCapture {
            val view = textureViewRef ?: return@latestOnRegisterHeroEnterCapture null
            if (!view.isAvailable || view.width <= 0 || view.height <= 0) {
                return@latestOnRegisterHeroEnterCapture null
            }
            try {
                val vw = view.width
                val vh = view.height
                val longEdge = maxOf(vw, vh)
                val scale = if (longEdge > 720) 720f / longEdge else 1f
                val bw = (vw * scale).roundToInt().coerceAtLeast(1)
                val bh = (vh * scale).roundToInt().coerceAtLeast(1)
                val full = view.getBitmap(bw, bh) ?: return@latestOnRegisterHeroEnterCapture null
                val st = latestStage
                if (!st.tray || latestTvW <= 0f || latestTvH <= 0f) {
                    full
                } else {
                    val cx = ((st.x / latestTvW) * full.width).roundToInt().coerceIn(0, full.width - 1)
                    val cy = ((st.y / latestTvH) * full.height).roundToInt().coerceIn(0, full.height - 1)
                    val cw = ((st.w / latestTvW) * full.width).roundToInt().coerceIn(1, full.width - cx)
                    val ch = ((st.h / latestTvH) * full.height).roundToInt().coerceIn(1, full.height - cy)
                    val cropped = Bitmap.createBitmap(full, cx, cy, cw, ch)
                    if (cropped !== full) full.recycle()
                    cropped
                }
            } catch (_: Throwable) {
                null
            }
        }
        onDispose {
            latestOnRegisterHeroEnterCapture(null)
        }
    }

    // Increment synchronously on monitor change so the GL renderer snapshots the previous
    // monitor's frame immediately (before the new monitor's keyframe arrives) for a seamless
    // cross-dissolve + aspect morph with zero veil flash.
    val activeMonKey = state.monitors.getOrNull(state.currentMonitorIndex)?.id
        ?.ifEmpty { state.currentMonitorIndex.toString() }
        ?: state.currentMonitorIndex.toString()
    var lastMonKey by remember { mutableStateOf<String?>(null) }
    var switchToken by remember { mutableIntStateOf(0) }
    if (lastMonKey != activeMonKey) {
        if (lastMonKey != null && isLive && state.hasFirstFrame && showPc) {
            switchToken += 1
        }
        lastMonKey = activeMonKey
    }

    // Smoothly fade the Liquid Glass tray backdrop in/out in lockstep with the GPU video morph
    // instead of abruptly toggling between a plain dark box and full glass+prism.
    val trayAlpha by animateFloatAsState(
        targetValue = if (isTray) 1f else 0f,
        animationSpec = tween(200, easing = FastOutSlowInEasing),
        label = "hubTrayAlpha",
    )

    // Event-driven chroma-gated ambient color sampled on GPU thread ONLY while in tray mode
    var sampledRgb by remember { mutableStateOf<Triple<Float, Float, Float>?>(null) }
    LaunchedEffect(isTray, state.currentMonitorIndex) {
        if (!isTray) sampledRgb = null
    }
    val (targetAmbCenter, targetAmbMid) = remember(sampledRgb, isTray, c.isDark) {
        val rgb = sampledRgb
        if (isTray && rgb != null) {
            computeChromaGatedAmbient(rgb.first, rgb.second, rgb.third, c.isDark)
        } else {
            Color.Transparent to Color.Transparent
        }
    }
    val ambCenterState = animateColorAsState(targetAmbCenter, tween(360), label = "ambC")
    val ambMidState = animateColorAsState(targetAmbMid, tween(360), label = "ambM")

    val trayVisible by remember { derivedStateOf { trayAlpha > 0.005f } }
    val frostedTray = backdrop != null && supportsBackdropBlur
    val opaqueFallbackTray = backdrop != null && !supportsBackdropBlur
    val trayFill = when {
        opaqueFallbackTray && c.isDark ->
            Brush.verticalGradient(listOf(Color(0xDE1A1C28), Color(0xEB0C0D14)))
        opaqueFallbackTray ->
            Brush.verticalGradient(listOf(Color(0xE3E2E9F5), Color(0xD9EBF0F8)))
        frostedTray && c.isDark ->
            Brush.verticalGradient(listOf(Color(0xA61C1E2A), Color(0xC70C0D14)))
        frostedTray ->
            Brush.verticalGradient(listOf(Color(0xA6E2E9F5), Color(0x8AEBF0F8)))
        c.isDark ->
            Brush.verticalGradient(listOf(Color(0x991C1E2A), Color(0xBD0C0D14)))
        else ->
            Brush.verticalGradient(listOf(Color(0x94E0E7F3), Color(0x70ECF0F8)))
    }
    val trayRim = if (c.isDark) {
        Brush.linearGradient(
            0.0f to Color(0x6BFFFFFF),
            0.32f to Color(0x1AFFFFFF),
            0.62f to Color(0x08FFFFFF),
            1.0f to Color(0x2EFFFFFF),
        )
    } else {
        Brush.linearGradient(
            0.0f to Color(0xFAFFFFFF),
            0.35f to Color(0x59FFFFFF),
            0.65f to Color(0x26FFFFFF),
            1.0f to Color(0xD1FFFFFF),
        )
    }
    val stageShadow = if (c.isDark) Color(0x94000000) else Color(0x3D14203C)
    val tvPlainBg = if (c.isDark) Color(0xFF101116) else Color(0xFFDFE4EE)
    val tvPlainRim = if (c.isDark) Color(0x1FFFFFFF) else Color(0x1A0F172A)
    val tvHotScale by animateFloatAsState(
        targetValue = if (isDropHot) 1.02f else 1f,
        animationSpec = spring(dampingRatio = 0.74f, stiffness = 460f),
        label = "tvHotScale",
    )

    Box(
        modifier = modifier
            .onGloballyPositioned { outerBoundsInRoot = it.boundsInRoot() }
            .graphicsLayer {
                scaleX = tvHotScale
                scaleY = tvHotScale
                alpha = if (heroTransitionActive) 0f else 1f
            }
            .drawBehind {
                if (isDropHot) {
                    val spread = 6.dp.toPx()
                    val r = (cornerRadius + 6.dp).toPx()
                    drawRoundRect(
                        color = if (c.isDark) Color(0x29FFFFFF) else Color(0x2E0A84FF),
                        topLeft = Offset(-spread, -spread),
                        size = Size(size.width + spread * 2f, size.height + spread * 2f),
                        cornerRadius = CornerRadius(r, r),
                    )
                }
            }
            .shadow(
                elevation = if (c.isDark) 16.dp else 14.dp,
                shape = outerShape,
                ambientColor = stageShadow,
                spotColor = stageShadow,
            )
            .liquidPress(
                enabled = isLive && !noDisplay,
                pressedScale = 0.99f,
                onClick = onEnterFullscreen,
            ),
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .clip(outerShape)
                .background(tvPlainBg)
                .border(
                    width = if (isDropHot) 2.dp else if (c.isDark) 0.75.dp else 0.5.dp,
                    color = if (isDropHot) {
                        if (c.isDark) Color(0xEBFFFFFF) else c.accent
                    } else {
                        tvPlainRim
                    },
                    shape = outerShape,
                ),
        ) {
            // Smoothly faded Liquid Glass tray layer beneath the transparent video TextureView:
            // frosted backdrop blur, translucent specular fill, prism edge refraction, ambient wash.
            if (trayVisible) {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .graphicsLayer { alpha = trayAlpha }
                        .then(
                            if (frostedTray) {
                                Modifier.glassBackdropBlur(
                                    backdrop = backdrop!!,
                                    pageColor = c.bg,
                                    radius = scaleGlassBlurRadius(16.dp, LocalGlassBlur.current),
                                    saturation = 1.85f,
                                )
                            } else {
                                Modifier
                            },
                        )
                        .background(trayFill)
                        .drawBehind {
                            // Subtle Apple Liquid Glass top specular sheen matching `--stage-depth`
                            val r = cornerRadius.toPx().coerceAtMost(size.minDimension / 2f)
                            drawRoundRect(
                                brush = Brush.verticalGradient(
                                    0.0f to Color.White.copy(alpha = if (c.isDark) 0.11f else 0.34f),
                                    0.16f to Color.Transparent,
                                ),
                                cornerRadius = CornerRadius(r, r),
                            )
                        }
                        .border(0.95.dp, trayRim, outerShape),
                ) {
                    if (isLive) {
                        val prismAlpha = if (c.isDark) 0.17f else 0.13f
                        Canvas(modifier = Modifier.fillMaxSize()) {
                            val w = size.width
                            val h = size.height
                            if (w <= 0f || h <= 0f) return@Canvas
                            prismCache.update(w, h, cornerRadius.toPx())
                            val mask = prismCache.mask ?: return@Canvas
                            prismCache.matrix.setRotate(halo.angle.floatValue, w * 0.5f, h * 0.5f)
                            prismCache.shader?.setLocalMatrix(prismCache.matrix)
                            prismCache.paint.alpha = (prismAlpha * 255f).roundToInt()
                            drawContext.canvas.nativeCanvas.drawBitmap(mask, null, prismCache.dst, prismCache.paint)
                        }
                    }

                    Canvas(modifier = Modifier.fillMaxSize()) {
                        val ambCenter = ambCenterState.value
                        if (ambCenter.alpha <= 0.005f) return@Canvas
                        val ambMid = ambMidState.value
                        drawRect(
                            brush = Brush.radialGradient(
                                0.0f to ambCenter,
                                0.52f to ambMid,
                                0.86f to Color.Transparent,
                                center = center,
                                radius = maxOf(size.width, size.height) * 0.55f,
                            ),
                        )
                    }
                }
            }

            // Fixed-size transparent RGBA TextureView filling the outer TV box: GPU shader draws
            // the rounded floating video card, soft shadow, glass rim, smooth aspect morph, and
            // 1-FBO cross-dissolve — zero SurfaceView resize wobble and full Liquid Glass visibility.
            // Defer cold TextureView + EGL/shader init until the Devices -> Hub route settles;
            // Fullscreen -> Hub already has a frame and mounts at once.
            var stageSurfaceReady by remember { mutableStateOf(state.hasFirstFrame || routeSettled) }
            LaunchedEffect(state.hasFirstFrame, routeSettled) {
                if (!stageSurfaceReady && (state.hasFirstFrame || routeSettled)) {
                    stageSurfaceReady = true
                }
            }
            if (stageSurfaceReady) {
                HubStageVideoSurface(
                    streamWidth = state.streamMeta.width,
                    streamHeight = state.streamMeta.height,
                    outerCornerRadius = cornerRadius,
                    darkTheme = c.isDark,
                    switchToken = switchToken,
                    onSurfaceReady = onSurfaceReady,
                    onSurfaceDestroyed = onSurfaceDestroyed,
                    onTextureViewChanged = { textureViewRef = it },
                    onFirstRealFrameRendered = onFirstRealFrameRendered,
                    sampleColor = isTray && isLive && state.hasFirstFrame,
                    onDominantColor = { r, g, b ->
                        val prev = sampledRgb
                        if (prev == null ||
                            abs(prev.first - r) > 0.025f ||
                            abs(prev.second - g) > 0.025f ||
                            abs(prev.third - b) > 0.025f
                        ) {
                            sampledRgb = Triple(r, g, b)
                        }
                    },
                    modifier = Modifier.fillMaxSize(),
                )
            }

            // Bottom-right translucent glass "进入全屏" pill matching android.html `.tv-full`
            AnimatedVisibility(
                visible = isLive && state.hasFirstFrame && !noDisplay && !heroTransitionActive,
                enter = fadeIn(tween(160, delayMillis = 60, easing = IosNavEasing)) + scaleIn(
                    tween(160, delayMillis = 60, easing = IosNavEasing),
                    initialScale = 0.94f,
                ),
                exit = fadeOut(tween(100)),
                modifier = Modifier
                    .align(Alignment.BottomEnd)
                    .padding(10.dp),
            ) {
                Row(
                    modifier = Modifier
                        .shadow(
                            elevation = 8.dp,
                            shape = RoundedCornerShape(999.dp),
                            ambientColor = Color(0x4D000000),
                            spotColor = Color(0x4D000000),
                        )
                        .height(28.dp)
                        .clip(RoundedCornerShape(999.dp))
                        .background(Color(0xA314161C))
                        .border(0.75.dp, Color(0x3DFFFFFF), RoundedCornerShape(999.dp))
                        .liquidPress(pressedScale = 0.92f, onClick = onEnterFullscreen)
                        .padding(start = 10.dp, end = 11.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(5.dp),
                ) {
                    Icon(
                        imageVector = Icons.Rounded.OpenInFull,
                        contentDescription = null,
                        tint = Color.White,
                        modifier = Modifier.size(13.dp),
                    )
                    Text(
                        text = s.hubEnterFullscreen,
                        color = Color.White,
                        style = TextStyle(
                            fontSize = 12.sp,
                            lineHeight = 14.sp,
                            fontWeight = FontWeight.SemiBold,
                            platformStyle = PlatformTextStyle(includeFontPadding = false),
                        ),
                        maxLines = 1,
                    )
                }
            }

            if (isLive && state.hasFirstFrame &&
                (state.hintCode == HINT_LOCKED || (state.hintCode == HINT_ELEVATED && state.hintMessage.isNotBlank()))
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(5.dp),
                    modifier = Modifier
                        .align(Alignment.TopCenter)
                        .padding(horizontal = 10.dp, vertical = 8.dp)
                        .clip(RoundedCornerShape(999.dp))
                        .background(Color(0xD91A1610))
                        .border(0.75.dp, Color(0x80FFC865), RoundedCornerShape(999.dp))
                        .padding(horizontal = 10.dp, vertical = 5.dp),
                ) {
                    if (state.hintCode == HINT_LOCKED) {
                        val en = state.appLanguage == com.rc.android.model.AppLanguage.En
                        Icon(
                            imageVector = Icons.Rounded.Lock,
                            contentDescription = null,
                            tint = Color(0xFFFFD480),
                            modifier = Modifier.size(12.dp),
                        )
                        Text(
                            text = if (en) "Locked or screensaver" else "已锁屏或正在屏保",
                            color = Color(0xFFFFD480),
                            fontSize = 11.sp,
                            lineHeight = 14.sp,
                            fontWeight = FontWeight.Medium,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    } else {
                        Text(
                            text = state.hintMessage,
                            color = Color(0xFFFFD480),
                            fontSize = 11.sp,
                            lineHeight = 14.sp,
                            fontWeight = FontWeight.Medium,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
            }

            // Theme-aware frosted overlay (`.tv-over` in android.html: light bright frost / dark obsidian frost)
            val showBlockingHint = isBlockingHint(state.hintCode, state.hasFirstFrame)
            val showOverlay = !isLive || !state.hasFirstFrame || showBlockingHint
            val showNoDisplay = showHubNoDisplay(state.sessionPhase, state.hintCode)
            val darkOverlay = c.isDark || showNoDisplay // Both no-display panels draw white text.
            val overBg = if (darkOverlay) Color(0xD10C0D12) else Color(0xDBF4F6FB)
            val overInk = if (darkOverlay) Color.White else Color(0xFF1D1D1F)
            val overPillBg = if (darkOverlay) Color(0x24FFFFFF) else Color(0xE0FFFFFF)
            val overPillBorder = if (darkOverlay) Color(0x3DFFFFFF) else Color(0x10000000)

            AnimatedVisibility(
                visible = showOverlay,
                enter = fadeIn(tween(240)),
                exit = fadeOut(tween(200, easing = IosNavEasing)),
                modifier = Modifier.fillMaxSize(),
            ) {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .background(overBg),
                    contentAlignment = Alignment.Center,
                ) {
                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(12.dp),
                        modifier = Modifier.padding(horizontal = 24.dp)
                            .then(if (showNoDisplay) Modifier.verticalScroll(rememberScrollState()) else Modifier),
                    ) {
                        if (showNoDisplay) {
                            if (state.hostMac && state.vdriverStatus != VDRIVER_INSTALLED) {
                                MacNoDisplayHintContent(compact = true)
                            } else {
                                NoDisplayHintContent(
                                    vdriverStatus = state.vdriverStatus,
                                    vdriverError = state.vdriverError,
                                    compact = true,
                                    onInstallDriver = onInstallVirtualDisplayDriver,
                                    onOpenCreate = onOpenCreateVirtualDisplay,
                                )
                            }
                        } else when (state.sessionPhase) {
                            SessionPhase.Connecting, SessionPhase.WaitingConsent -> {
                                SubtleGlassRing(size = 58.dp, lightSurface = !c.isDark) {
                                    Icon(
                                        imageVector = if (state.hostMac) Icons.Outlined.DesktopMac else Icons.Outlined.DesktopWindows,
                                        contentDescription = null,
                                        tint = overInk.copy(alpha = 0.85f),
                                        modifier = Modifier.size(22.dp),
                                    )
                                }
                                Text(
                                    text = state.sessionMessage.ifEmpty {
                                        if (state.sessionPhase == SessionPhase.WaitingConsent) {
                                            s.hubWaitingConsent
                                        } else {
                                            s.hubConnecting
                                        }
                                    },
                                    color = overInk,
                                    fontSize = 13.5.sp,
                                    fontWeight = FontWeight.Medium,
                                )
                            }

                            SessionPhase.Connected -> {
                                if (showBlockingHint) {
                                    Text(
                                        text = state.hintMessage,
                                        color = c.warnText,
                                        fontSize = 13.5.sp,
                                    )
                                } else {
                                    SubtleGlassRing(size = 58.dp, lightSurface = !c.isDark) {
                                        StatusDot(color = c.green, breathing = true, size = 11.dp)
                                    }
                                    Text(
                                        text = s.hubLoadingFrame,
                                        color = overInk.copy(alpha = 0.78f),
                                        fontSize = 13.sp,
                                        fontWeight = FontWeight.Medium,
                                    )
                                }
                            }

                            SessionPhase.Paused -> {
                                Text(
                                    text = state.sessionMessage,
                                    color = c.warnText,
                                    fontSize = 13.5.sp,
                                )
                            }

                            SessionPhase.Disconnected, SessionPhase.Error -> {
                                Text(
                                    text = state.sessionMessage.ifEmpty { s.hubDisconnected },
                                    color = c.redText,
                                    fontSize = 13.5.sp,
                                    fontWeight = FontWeight.SemiBold,
                                )
                            }

                            SessionPhase.Idle -> {}
                        }
                        if (showNoDisplay || state.sessionPhase == SessionPhase.Disconnected || state.sessionPhase == SessionPhase.Error) {
                            Row(
                                modifier = Modifier
                                    .shadow(
                                        elevation = 6.dp,
                                        shape = RoundedCornerShape(999.dp),
                                        ambientColor = Color(0x2E141E3C),
                                        spotColor = Color(0x2E141E3C),
                                    )
                                    .height(32.dp)
                                    .clip(RoundedCornerShape(999.dp))
                                    .background(overPillBg)
                                    .border(0.75.dp, overPillBorder, RoundedCornerShape(999.dp))
                                    .liquidPress(pressedScale = 0.93f, onClick = onReconnect)
                                    .padding(horizontal = 14.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(5.dp),
                            ) {
                                Icon(
                                    imageVector = Icons.Rounded.Refresh,
                                    contentDescription = null,
                                    tint = overInk,
                                    modifier = Modifier.size(14.dp),
                                )
                                Text(
                                    text = s.hubReconnect,
                                    color = overInk,
                                    fontSize = 12.5.sp,
                                    fontWeight = FontWeight.SemiBold,
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

/**
 * A2+ Mission Control window grid — zero redundant section header, zero filter chip row.
 * Tapping an app in the floating Dock floats its windows to index 0 and scrolls smoothly to top.
 */
@Composable
private fun MissionControlWindowsSection(
    windows: List<RunningWindowItem>,
    hubAssetsFlow: StateFlow<HubAssetsState>,
    selectedWindowHwnd: Long?,
    pinnedAppKey: String?,
    pulseToken: Int,
    columns: Int,
    topClearance: Dp,
    bottomClearance: Dp,
    topFeather: Boolean = false,
    topFeatherSolid: Dp = 0.dp,
    bottomFeather: Boolean = false,
    onTapWindow: (RunningWindowItem) -> Unit,
    flingEnabled: Boolean = false,
    draggingWindowHwnd: Long? = null,
    onFlingStart: (RunningWindowItem, Offset) -> Unit = { _, _ -> },
    onFlingMove: (Offset) -> Unit = {},
    onFlingEnd: () -> Unit = {},
    onFlingCancel: () -> Unit = {},
    modifier: Modifier = Modifier,
) {
    val assets by hubAssetsFlow.collectAsState()
    val appIcons = assets.appIcons
    val windowThumbs = assets.windowThumbs
    val c = RcThemeColors.current
    val s = RcL10n.current
    val gridState = rememberLazyGridState()
    val compact = false

    var lastScrollTrigger by remember { mutableStateOf(pinnedAppKey to pulseToken) }
    LaunchedEffect(pinnedAppKey, pulseToken) {
        val trigger = pinnedAppKey to pulseToken
        if (trigger == lastScrollTrigger) return@LaunchedEffect
        lastScrollTrigger = trigger
        if (windows.isNotEmpty()) {
            gridState.animateScrollToItem(0)
        }
    }

    val canScrollForward by remember(gridState) { derivedStateOf { gridState.canScrollForward } }
    val bottomFadeStrength by animateFloatAsState(
        targetValue = if (bottomFeather && canScrollForward) 1f else 0f,
        animationSpec = tween(180),
        label = "hubGridBottomFade",
    )

    val featherModifier = if (windows.isNotEmpty() && (topFeather || bottomFeather)) {
        Modifier
            .graphicsLayer(compositingStrategy = CompositingStrategy.Offscreen)
            .drawWithCache {
                val fadePx = 28.dp.toPx().coerceAtMost(size.height * 0.2f)
                val solidTopPx = if (topFeather) {
                    topFeatherSolid.toPx().coerceIn(0f, (size.height - fadePx).coerceAtLeast(0f))
                } else {
                    0f
                }
                val topFade = if (topFeather && fadePx > 1f) {
                    Brush.verticalGradient(
                        0f to Color.Transparent, 0.5f to Color(0x99000000), 1f to Color.Black,
                        startY = solidTopPx, endY = solidTopPx + fadePx,
                    )
                } else {
                    null
                }
                val bottomStartY = (size.height - fadePx).coerceAtLeast(0f)
                val bottomCutout = if (bottomFeather && fadePx > 1f) {
                    Brush.verticalGradient(
                        0f to Color.Transparent,
                        0.5f to Color(0x66000000),
                        1f to Color.Black,
                        startY = bottomStartY,
                        endY = size.height,
                    )
                } else {
                    null
                }
                onDrawWithContent {
                    drawContent()
                    if (solidTopPx > 0.5f) {
                        drawRect(
                            color = Color.Transparent,
                            topLeft = Offset.Zero,
                            size = Size(size.width, solidTopPx),
                            blendMode = BlendMode.DstIn,
                        )
                    }
                    if (topFade != null) {
                        drawRect(
                            brush = topFade,
                            topLeft = Offset(0f, solidTopPx),
                            size = Size(size.width, fadePx),
                            blendMode = BlendMode.DstIn,
                        )
                    }
                    val strength = bottomFadeStrength
                    if (bottomCutout != null && strength > 0.01f) {
                        drawRect(
                            brush = bottomCutout,
                            topLeft = Offset(0f, bottomStartY),
                            size = Size(size.width, fadePx),
                            alpha = strength,
                            blendMode = BlendMode.DstOut,
                        )
                    }
                }
            }
    } else {
        Modifier
    }

    val hasWindows = windows.isNotEmpty()
    val gridAppearState = animateFloatAsState(
        targetValue = if (hasWindows) 1f else 0f,
        animationSpec = tween(180, easing = IosNavEasing),
        label = "hubGridAppear",
    )
    var showEmptyHint by remember { mutableStateOf(false) }
    LaunchedEffect(hasWindows) {
        if (hasWindows) {
            showEmptyHint = false
        } else {
            delay(500L)
            showEmptyHint = true
        }
    }

    Box(modifier = modifier.then(featherModifier)) {
        if (!hasWindows) {
            androidx.compose.animation.AnimatedVisibility(
                visible = showEmptyHint,
                enter = fadeIn(tween(180, easing = IosNavEasing)),
                exit = fadeOut(tween(100)),
            ) {
                Box(
                    modifier = Modifier
                        .padding(top = topClearance)
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(15.dp))
                        .background(c.bgCard)
                        .padding(horizontal = 16.dp, vertical = 22.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = s.hubWaitingWindows,
                        color = c.label3,
                        fontSize = 12.sp,
                        lineHeight = 18.sp,
                    )
                }
            }
        } else {
            LazyVerticalGrid(
                state = gridState,
                columns = GridCells.Fixed(columns),
                modifier = Modifier
                    .fillMaxSize()
                    .graphicsLayer {
                        val a = gridAppearState.value
                        alpha = a
                        translationY = (1f - a) * 6.dp.toPx()
                    },
                contentPadding = PaddingValues(top = topClearance, bottom = bottomClearance),
                horizontalArrangement = Arrangement.spacedBy(HubLayout.CARD_GAP.dp),
                verticalArrangement = Arrangement.spacedBy(HubLayout.CARD_GAP.dp),
            ) {
                items(windows, key = { it.id }) { win ->
                    val isPinned = pinnedAppKey != null && win.appKey == pinnedAppKey
                    val isSelected = selectedWindowHwnd != null && win.hwnd == selectedWindowHwnd
                    val isDragging = draggingWindowHwnd != null && win.hwnd == draggingWindowHwnd
                    WindowThumbCard(
                        window = win,
                        realIcon = appIcons[win.appKey],
                        thumb = windowThumbs[win.hwnd],
                        selected = isSelected,
                        pinned = isPinned,
                        pulseToken = if (isPinned) pulseToken else 0,
                        compact = compact,
                        onClick = { onTapWindow(win) },
                        flingEnabled = flingEnabled,
                        isDragging = isDragging,
                        onFlingStart = onFlingStart,
                        onFlingMove = onFlingMove,
                        onFlingEnd = onFlingEnd,
                        onFlingCancel = onFlingCancel,
                        modifier = Modifier.animateItem(
                            placementSpec = spring(
                                dampingRatio = 0.82f,
                                stiffness = Spring.StiffnessMediumLow,
                            ),
                        ),
                    )
                }
            }
        }
    }
}

private fun cleanWindowSubtitle(rawTitle: String, appName: String): String {
    val t = rawTitle.trim()
    val app = appName.trim()
    if (t.isEmpty() || t.equals(app, ignoreCase = true)) return ""
    val suffixes = listOf(
        " - $app",
        " — $app",
        " – $app",
        " | $app",
        " - Visual Studio Code",
        " - Google Chrome",
        " - Microsoft Edge",
        " — Mozilla Firefox",
    )
    var cleaned = t
    for (suffix in suffixes) {
        if (cleaned.endsWith(suffix, ignoreCase = true) && cleaned.length > suffix.length) {
            cleaned = cleaned.dropLast(suffix.length).trim()
            break
        }
    }
    return if (cleaned.equals(app, ignoreCase = true)) "" else cleaned
}

private val WindowCardRadius = 16.dp
private val WindowCardShape = RoundedCornerShape(WindowCardRadius)
private val WindowCardScrimBrush = Brush.verticalGradient(
    0.0f to Color.Transparent,
    1.0f to Color(0x94000000),
)

/**
 * A2+ Pure Apple Thumbnail Card:
 * - Zero solid black footer; full-bleed 16:10.5 rounded window thumbnail
 * - Soft app-tinted radial glow backdrop when minimized / no thumbnail yet
 * - Bottom progressive scrim + floating frosted glass pill `[icon] AppName · shortTitle`
 */
@Composable
private fun WindowThumbCard(
    window: RunningWindowItem,
    realIcon: ImageBitmap?,
    thumb: ImageBitmap?,
    selected: Boolean,
    pinned: Boolean,
    pulseToken: Int,
    compact: Boolean,
    onClick: () -> Unit,
    flingEnabled: Boolean = false,
    isDragging: Boolean = false,
    onFlingStart: (RunningWindowItem, Offset) -> Unit = { _, _ -> },
    onFlingMove: (Offset) -> Unit = {},
    onFlingEnd: () -> Unit = {},
    onFlingCancel: () -> Unit = {},
    modifier: Modifier = Modifier,
) {
    val c = RcThemeColors.current
    val s = RcL10n.current
    val style = remember(window.appKey) { appVisualFor(window.appKey) }
    val cardRadius = WindowCardRadius
    val cardShape = WindowCardShape
    val fallbackGlowBrush = remember(style, c.isDark) {
        Brush.radialGradient(
            colors = listOf(
                style.topColor.copy(alpha = if (c.isDark) 0.28f else 0.16f),
                Color.Transparent,
            ),
            center = Offset(0.5f, 0.38f),
            radius = 420f,
        )
    }
    val fallbackIconBrush = remember(style) {
        Brush.verticalGradient(listOf(style.topColor, style.bottomColor))
    }
    val subtitle = remember(window.title, window.appName) {
        cleanWindowSubtitle(window.title, window.appName)
    }
    val displayApp = window.appName.ifEmpty { window.title.ifEmpty { if (s.isEn) "Window" else "窗口" } }

    var cardTopLeftInRoot by remember { mutableStateOf(Offset.Zero) }
    val latestWindow by rememberUpdatedState(window)
    val latestFlingStart by rememberUpdatedState(onFlingStart)
    val latestFlingMove by rememberUpdatedState(onFlingMove)
    val latestFlingEnd by rememberUpdatedState(onFlingEnd)
    val latestFlingCancel by rememberUpdatedState(onFlingCancel)

    // Pure HTML `.card.pop` spring bounce when floated via Dock (`0.96 -> 1.035 -> 1.0`) — zero extraneous blue wash
    val popScale = remember { Animatable(1f) }
    LaunchedEffect(pinned, pulseToken) {
        if (pinned && pulseToken > 0) {
            popScale.snapTo(0.96f)
            popScale.animateTo(
                targetValue = 1.035f,
                animationSpec = spring(dampingRatio = 0.52f, stiffness = Spring.StiffnessMedium),
            )
            popScale.animateTo(
                targetValue = 1f,
                animationSpec = spring(dampingRatio = 0.72f, stiffness = Spring.StiffnessMediumLow),
            )
        } else if (popScale.value != 1f) {
            popScale.animateTo(
                targetValue = 1f,
                animationSpec = spring(dampingRatio = 0.72f, stiffness = Spring.StiffnessMediumLow),
            )
        }
    }

    val borderWidth by animateDpAsState(
        targetValue = if (selected) 2.dp else 0.75.dp,
        animationSpec = tween(200),
        label = "cardRimW",
    )
    val borderColor by animateColorAsState(
        targetValue = when {
            selected -> c.accent
            c.isDark -> Color(0x1FFFFFFF)
            else -> Color(0x14000000)
        },
        animationSpec = tween(200),
        label = "cardRimC",
    )
    // Outer 3dp soft selection halo (`0 0 0 3px var(--accent-tint)` in android.html `.card.sel`)
    // drawn outside the card bounds so selecting never shrinks or shifts the card geometry.
    Box(
        modifier = modifier
            .fillMaxWidth()
            .onGloballyPositioned { cardTopLeftInRoot = it.positionInRoot() }
            .graphicsLayer {
                val scale = popScale.value * if (isDragging) 0.96f else 1f
                scaleX = scale
                scaleY = scale
                alpha = if (isDragging) 0.55f else 1f
            }
            .then(
                if (flingEnabled) {
                    Modifier.pointerInput(window.hwnd) {
                        detectDragGesturesAfterLongPress(
                            onDragStart = { startOffset ->
                                latestFlingStart(latestWindow, cardTopLeftInRoot + startOffset)
                            },
                            onDrag = { change, _ ->
                                change.consume()
                                latestFlingMove(cardTopLeftInRoot + change.position)
                            },
                            onDragEnd = { latestFlingEnd() },
                            onDragCancel = { latestFlingCancel() },
                        )
                    }
                } else {
                    Modifier
                },
            )
            .liquidPress(pressedScale = 0.96f, onClick = onClick)
            .drawBehind {
                if (selected) {
                    val spread = 3.dp.toPx()
                    val r = (cardRadius + 3.dp).toPx()
                    drawRoundRect(
                        color = c.accentTint,
                        topLeft = Offset(-spread, -spread),
                        size = Size(size.width + spread * 2f, size.height + spread * 2f),
                        cornerRadius = CornerRadius(r, r),
                    )
                }
            },
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .aspectRatio(16f / 10.8f)
                .shadow(
                    elevation = if (selected) 11.dp else 7.dp,
                    shape = cardShape,
                    ambientColor = if (selected) Color(0x73000000) else Color(0x5E000000),
                    spotColor = if (selected) Color(0x73000000) else Color(0x5E000000),
                )
                .clip(cardShape)
                .background(if (c.isDark) Color(0xFF15161B) else Color(0xFFE9EBEF))
                .border(
                    width = borderWidth,
                    color = borderColor,
                    shape = cardShape,
                ),
        ) {
            if (thumb != null) {
                Image(
                    bitmap = thumb,
                    contentDescription = window.title,
                    contentScale = ContentScale.Crop,
                    alignment = Alignment.TopCenter,
                    modifier = Modifier
                        .fillMaxSize()
                        .alpha(if (window.minimized) 0.6f else 1f),
                )
            } else {
                val baseBg = if (c.isDark) Color(0xFF15161B) else Color(0xFFECEEF3)
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .background(baseBg)
                        .background(fallbackGlowBrush),
                    contentAlignment = Alignment.Center,
                ) {
                    val iconSize = if (compact) 30.dp else 36.dp
                    if (realIcon != null) {
                        Image(
                            bitmap = realIcon,
                            contentDescription = displayApp,
                            contentScale = ContentScale.Fit,
                            modifier = Modifier
                                .padding(bottom = 14.dp)
                                .size(iconSize)
                                .alpha(0.9f),
                        )
                    } else {
                        Box(
                            modifier = Modifier
                                .padding(bottom = 14.dp)
                                .size(iconSize)
                                .clip(RoundedCornerShape(10.dp))
                                .background(fallbackIconBrush),
                            contentAlignment = Alignment.Center,
                        ) {
                            Icon(
                                imageVector = style.icon,
                                contentDescription = null,
                                tint = Color.White,
                                modifier = Modifier.size(iconSize * 0.56f),
                            )
                        }
                    }
                }
            }

            // Minimal top-right badge when minimized (`.card .minb`)
            if (window.minimized) {
                Box(
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .padding(7.dp)
                        .clip(RoundedCornerShape(999.dp))
                        .background(Color(0x85000000))
                        .padding(horizontal = 7.dp, vertical = 2.dp),
                ) {
                    Text(
                        text = s.hubMinimized,
                        color = Color.White,
                        style = TextStyle(
                            fontSize = 10.sp,
                            lineHeight = 12.sp,
                            fontWeight = FontWeight.SemiBold,
                            platformStyle = PlatformTextStyle(includeFontPadding = false),
                        ),
                    )
                }
            }

            // Bottom progressive scrim matching `.card .scrimb` (`height: 42%`, `rgba(0,0,0,.58)`)
            Box(
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .fillMaxWidth()
                    .fillMaxHeight(0.42f)
                    .background(WindowCardScrimBrush),
            )

            // Centered glass cue pill on selected non-minimized card (`.card .go-cue`, top 44%, spring `cue-in`)
            AnimatedVisibility(
                visible = selected && !window.minimized,
                enter = fadeIn(tween(150)) + scaleIn(
                    initialScale = 0.82f,
                    animationSpec = spring(dampingRatio = 0.62f, stiffness = 460f),
                ),
                exit = fadeOut(tween(110)) + scaleOut(targetScale = 0.88f, animationSpec = tween(110)),
                modifier = Modifier.align(BiasAlignment(0f, -0.12f)),
            ) {
                Row(
                    modifier = Modifier
                        .shadow(
                            elevation = 8.dp,
                            shape = RoundedCornerShape(999.dp),
                            ambientColor = Color(0x6B000000),
                            spotColor = Color(0x6B000000),
                        )
                        .height(28.dp)
                        .clip(RoundedCornerShape(999.dp))
                        .background(Color(0xB814161C))
                        .border(0.75.dp, Color(0x47FFFFFF), RoundedCornerShape(999.dp))
                        .padding(horizontal = 11.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(5.dp),
                ) {
                    Icon(
                        imageVector = Icons.Rounded.OpenInFull,
                        contentDescription = null,
                        tint = Color.White,
                        modifier = Modifier.size(12.5.dp),
                    )
                    Text(
                        text = s.hubTapFullscreen,
                        color = Color.White,
                        style = TextStyle(
                            fontSize = 11.5.sp,
                            lineHeight = 14.sp,
                            fontWeight = FontWeight.SemiBold,
                            platformStyle = PlatformTextStyle(includeFontPadding = false),
                        ),
                        maxLines = 1,
                    )
                }
            }

            // Crisp balanced bottom pill matching `.card .lab span` (exact 22dp height, 13dp icon, zero font padding drift)
            Row(
                modifier = Modifier
                    .align(Alignment.BottomStart)
                    .padding(6.dp)
                    .height(22.dp)
                    .clip(RoundedCornerShape(999.dp))
                    .background(Color(0xA816181E))
                    .border(0.75.dp, Color(0x2EFFFFFF), RoundedCornerShape(999.dp))
                    .padding(start = 5.dp, end = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                if (realIcon != null) {
                    Image(
                        bitmap = realIcon,
                        contentDescription = displayApp,
                        contentScale = ContentScale.Fit,
                        modifier = Modifier
                            .size(13.dp)
                            .clip(RoundedCornerShape(3.5.dp)),
                    )
                } else {
                    Box(
                        modifier = Modifier
                            .size(13.dp)
                            .clip(RoundedCornerShape(3.5.dp))
                            .background(fallbackIconBrush),
                        contentAlignment = Alignment.Center,
                    ) {
                        Icon(
                            imageVector = style.icon,
                            contentDescription = null,
                            tint = Color.White,
                            modifier = Modifier.size(8.5.dp),
                        )
                    }
                }

                val pillText = remember(displayApp, subtitle) {
                    buildAnnotatedString {
                        withStyle(SpanStyle(color = Color.White, fontWeight = FontWeight.SemiBold)) {
                            append(displayApp)
                        }
                        if (subtitle.isNotEmpty()) {
                            withStyle(SpanStyle(color = Color(0xB8FFFFFF), fontWeight = FontWeight.Normal)) {
                                append(" · ")
                                append(subtitle)
                            }
                        }
                    }
                }

                Text(
                    text = pillText,
                    style = TextStyle(
                        fontSize = 10.5.sp,
                        lineHeight = 13.sp,
                        platformStyle = PlatformTextStyle(includeFontPadding = false),
                    ),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}

internal data class DockMetrics(
    val tileDp: Float,
    val gapDp: Float,
    val needsScroll: Boolean,
)

internal fun computeDockMetrics(
    availW: Float,
    totalIcons: Int,
    compact: Boolean,
): DockMetrics {
    val baseTile = if (compact) 50f else 56f
    val minTile = if (compact) 44f else 48f
    val baseGap = if (compact) 6f else 8f
    val minGap = if (compact) 4f else 6f
    val padH = if (compact) 10f else 12f
    // Rendered width is 2*padH + divider (1dp + gap + (gap-2)) + inner row padding (4dp)
    // = 2*padH + 3 + totalIcons*(tile + gap), plus 2dp rounding cushion.
    val fixed = padH * 2f + 5f
    val fullNeed = fixed + totalIcons * (baseTile + baseGap)
    val minNeed = fixed + totalIcons * (minTile + minGap)
    return when {
        availW <= 0f || fullNeed <= availW -> DockMetrics(baseTile, baseGap, needsScroll = false)
        minNeed <= availW -> {
            val frac = ((availW - minNeed) / (fullNeed - minNeed).coerceAtLeast(1f)).coerceIn(0f, 1f)
            val t = (minTile + frac * (baseTile - minTile)).coerceIn(minTile, baseTile)
            val g = (minGap + frac * (baseGap - minGap)).coerceIn(minGap, baseGap)
            DockMetrics(t, g, needsScroll = false)
        }
        else -> DockMetrics(minTile, minGap, needsScroll = true)
    }
}

private val TahoeAirDarkRim = Brush.linearGradient(
    0.00f to Color(0xADFFFFFF),
    0.34f to Color(0x29FFFFFF),
    0.64f to Color(0x14FFFFFF),
    1.00f to Color(0x66FFFFFF),
)
private val TahoeAirLightRim = Brush.linearGradient(
    0.00f to Color(0xF5FFFFFF),
    0.34f to Color(0x140F172A),
    0.64f to Color(0x1F0F172A),
    1.00f to Color(0xD9FFFFFF),
)
private val TahoeAirDarkSheen = Brush.verticalGradient(
    0.00f to Color(0x2EFFFFFF),
    0.36f to Color(0x0AFFFFFF),
    0.58f to Color.Transparent,
    1.00f to Color(0x14FFFFFF),
)
private val TahoeAirLightSheen = Brush.verticalGradient(
    0.00f to Color(0x80FFFFFF),
    0.36f to Color(0x14FFFFFF),
    0.58f to Color.Transparent,
    1.00f to Color(0x14FFFFFF),
)
private val TahoeAirDarkInnerMeniscus = Brush.verticalGradient(
    0.00f to Color(0x70FFFFFF),
    0.20f to Color.Transparent,
    0.80f to Color.Transparent,
    1.00f to Color(0x24FFFFFF),
)
private val TahoeAirLightInnerMeniscus = Brush.verticalGradient(
    0.00f to Color(0xEBFFFFFF),
    0.20f to Color.Transparent,
    0.80f to Color.Transparent,
    1.00f to Color(0x100F172A),
)
private val TahoeLensDarkFill = Brush.verticalGradient(
    0.00f to Color(0x47FFFFFF),
    0.55f to Color(0x26FFFFFF),
    1.00f to Color(0x1CFFFFFF),
)
private val TahoeLensDarkAccentGlow = Brush.verticalGradient(
    0.00f to Color(0x334DA3FF),
    1.00f to Color(0x260A84FF),
)
private val TahoeLensLightFill = Brush.verticalGradient(
    0.00f to Color(0xDBFFFFFF),
    1.00f to Color(0xADFFFFFF),
)
private val TahoeLensLightAccentGlow = Brush.verticalGradient(
    0.00f to Color(0x14007AFF),
    1.00f to Color(0x1F007AFF),
)
private val TahoeLensDarkRim = Brush.linearGradient(
    0.00f to Color(0xB8FFFFFF),
    0.42f to Color(0x4D78BCFF),
    1.00f to Color(0x33FFFFFF),
)
private val TahoeLensLightRim = Brush.linearGradient(
    0.00f to Color.White,
    0.55f to Color(0xCCFFFFFF),
    1.00f to Color(0x40007AFF),
)

@Composable
private fun TahoeAirDockTray(
    cornerRadius: Dp,
    backdrop: GlassBackdrop?,
    modifier: Modifier = Modifier,
) {
    val c = RcThemeColors.current
    val translucency = LocalGlassTranslucency.current
    val shape = remember(cornerRadius) { RoundedCornerShape(cornerRadius) }
    val frosted = backdrop != null && supportsBackdropBlur
    val fillBrush = remember(frosted, c.isDark, translucency) {
        val (top, mid, bot) = when {
            frosted && c.isDark -> Triple(Color(0x1CFFFFFF), Color(0x2B141824), Color(0x3D0D101A))
            frosted -> Triple(Color(0x66FFFFFF), Color(0x45F4F7FC), Color(0x59ECEFF8))
            c.isDark -> Triple(Color(0x78242834), Color(0x8F181C26), Color(0xA310141E))
            else -> Triple(Color(0xBAFFFFFF), Color(0xA6F2F5FA), Color(0xB5EAEFF6))
        }
        val minFactor = if (c.isDark) 0.30f else 0.34f
        val maxFactor = if (c.isDark) 1.38f else 1.25f
        Brush.verticalGradient(
            0.00f to top.withGlassTranslucency(translucency, minFactor = minFactor, maxFactor = maxFactor),
            0.48f to mid.withGlassTranslucency(translucency, minFactor = minFactor, maxFactor = maxFactor),
            1.00f to bot.withGlassTranslucency(translucency, minFactor = minFactor, maxFactor = maxFactor),
        )
    }
    val shadowAmbient = if (c.isDark) Color(0x66000000) else Color(0x260F172A)
    val rimBrush = if (c.isDark) TahoeAirDarkRim else TahoeAirLightRim
    val sheenBrush = if (c.isDark) TahoeAirDarkSheen else TahoeAirLightSheen
    val meniscusBrush = if (c.isDark) TahoeAirDarkInnerMeniscus else TahoeAirLightInnerMeniscus

    Box(
        modifier = modifier
            .shadow(
                elevation = if (c.isDark) 14.dp else 12.dp,
                shape = shape,
                ambientColor = shadowAmbient,
                spotColor = shadowAmbient,
            )
            .clip(shape)
            .then(
                if (frosted) {
                    Modifier.glassBackdropBlur(
                        backdrop = backdrop!!,
                        pageColor = c.bg,
                        radius = scaleGlassBlurRadius(14.dp, LocalGlassBlur.current),
                        saturation = 2.0f,
                    )
                } else {
                    Modifier
                },
            )
            .background(fillBrush)
            .drawBehind {
                val r = cornerRadius.toPx().coerceAtMost(size.minDimension / 2f)
                drawRoundRect(
                    brush = sheenBrush,
                    cornerRadius = CornerRadius(r, r),
                )
                val inset = 1.dp.toPx()
                val innerR = (r - inset).coerceAtLeast(0f)
                drawRoundRect(
                    brush = meniscusBrush,
                    topLeft = Offset(inset, inset),
                    size = Size((size.width - inset * 2f).coerceAtLeast(0f), (size.height - inset * 2f).coerceAtLeast(0f)),
                    cornerRadius = CornerRadius(innerR, innerR),
                    style = Stroke(width = 1.dp.toPx()),
                )
            }
            .border(width = 1.dp, brush = rimBrush, shape = shape),
    )
}

/**
 * macOS 26 Tahoe Air Liquid Glass floating Dock:
 * - Ultra-clear Air glass tray (blur 20dp, saturation 195%, 142deg diagonal specular rim, dual
 *   top/bottom inner reflections) with strictly symmetric vertical padding.
 * - Smooth sliding Liquid Lens capsule concentrically framing the selected icon; zero dots.
 * - Elastic rubbery press-down squish ("pinch") + spring bounce + immediate neighbor wave.
 */
@Composable
private fun MacOsFloatingDock(
    appGroups: List<DockAppGroup>,
    hubAssetsFlow: StateFlow<HubAssetsState>,
    selectedAppKey: String?,
    backdrop: GlassBackdrop?,
    compact: Boolean,
    availWidthDp: Float,
    onSelectAll: () -> Unit,
    onTapApp: (String) -> Unit,
    modifier: Modifier = Modifier,
) {
    val assets by hubAssetsFlow.collectAsState()
    val appIcons = assets.appIcons
    val dockIcons = assets.dockIcons
    val c = RcThemeColors.current
    val s = RcL10n.current
    val density = LocalDensity.current
    val dockRadius = if (compact) 22.dp else 24.dp
    val padH = if (compact) 10.dp else 12.dp
    val padV = if (compact) 7.dp else 9.dp

    // Dock-wide tap wave: index 0 = "All", indices 1..n = apps
    var waveIndex by remember { mutableIntStateOf(-1) }
    var waveToken by remember { mutableIntStateOf(0) }

    val selectedIndex = remember(selectedAppKey, appGroups) {
        if (selectedAppKey == null) 0
        else appGroups.indexOfFirst { it.appKey == selectedAppKey }.let { if (it >= 0) it + 1 else 0 }
    }

    Box(
        modifier = modifier,
        contentAlignment = Alignment.BottomCenter,
    ) {
        val availW = availWidthDp
        val totalIcons = 1 + appGroups.size
        val metrics = remember(availW, totalIcons, compact) {
            computeDockMetrics(availW = availW, totalIcons = totalIcons, compact = compact)
        }
        val tileSizeDp = metrics.tileDp.dp
        val gapDp = metrics.gapDp.dp
        val needsScroll = metrics.needsScroll
        // Uniform 7dp (portrait) / 6dp (landscape) Liquid Lens cushion on all 4 sides of every icon
        val lensInsetDp = if (compact) 6.dp else 7.dp
        val iconSizeDp = (tileSizeDp - lensInsetDp * 2f).coerceAtLeast(28.dp)
        val iconCornerRadius = (iconSizeDp.value * 0.245f).dp
        val iconGlyphSize = (iconSizeDp.value * 0.54f).dp
        val sepHeight = iconSizeDp * 0.72f
        val sepColor = if (c.isDark) Color(0x38FFFFFF) else Color(0x290F172A)

        var trayRootX by remember { mutableFloatStateOf(Float.NaN) }
        var scrollClipLeft by remember { mutableFloatStateOf(Float.NaN) }
        var scrollClipRight by remember { mutableFloatStateOf(Float.NaN) }
        val tileRootBounds = remember { mutableStateMapOf<Int, Pair<Float, Float>>() }
        val lensLeftPx = remember { Animatable(Float.NaN) }
        val lensWidthPx = remember { Animatable(0f) }
        var lastLensIndex by remember { mutableIntStateOf(-1) }

        val targetRaw = tileRootBounds[selectedIndex]
        val targetRelX = if (trayRootX.isFinite() && targetRaw != null) {
            targetRaw.first - trayRootX
        } else {
            Float.NaN
        }
        val targetWidth = targetRaw?.second ?: 0f
        LaunchedEffect(selectedIndex, targetRelX, targetWidth) {
            if (!targetRelX.isFinite() || targetWidth <= 0f) return@LaunchedEffect
            val firstMount = !lensLeftPx.value.isFinite() || lensWidthPx.value <= 0f
            val sameSelectionMoved = lastLensIndex == selectedIndex
            lastLensIndex = selectedIndex
            if (firstMount || sameSelectionMoved) {
                lensLeftPx.snapTo(targetRelX)
                lensWidthPx.snapTo(targetWidth)
            } else {
                val spec = spring<Float>(dampingRatio = 0.78f, stiffness = 360f)
                coroutineScope {
                    launch { lensLeftPx.animateTo(targetRelX, spec) }
                    launch { lensWidthPx.animateTo(targetWidth, spec) }
                }
            }
        }

        val lensTopPx = with(density) { padV.toPx() }
        val lensHeightPx = with(density) { tileSizeDp.toPx() }
        val lensCornerPx = with(density) { (tileSizeDp.value * 0.285f).dp.toPx() }
        val lensFill = if (c.isDark) TahoeLensDarkFill else TahoeLensLightFill
        val lensAccentGlow = if (c.isDark) TahoeLensDarkAccentGlow else TahoeLensLightAccentGlow
        val lensRim = if (c.isDark) TahoeLensDarkRim else TahoeLensLightRim
        val lensShadowColor = if (c.isDark) Color(0x52000000) else Color(0x1A0F172A)
        val lensTopSpec = if (c.isDark) Color(0xCCFFFFFF) else Color.White

        Box(
            modifier = Modifier.onGloballyPositioned { coords ->
                trayRootX = coords.positionInRoot().x
            },
            contentAlignment = Alignment.Center,
        ) {
            // Air Liquid Glass tray with symmetric top & bottom padding
            TahoeAirDockTray(
                cornerRadius = dockRadius,
                backdrop = backdrop,
                modifier = Modifier.matchParentSize(),
            )

            // Sliding Liquid Lens droplet concentrically framing the selected icon (zero dots)
            Box(
                modifier = Modifier
                    .matchParentSize()
                    .drawBehind {
                        val lx = lensLeftPx.value
                        val lw = lensWidthPx.value
                        if (!lx.isFinite() || lw <= 0f) return@drawBehind
                        val r = lensCornerPx.coerceAtMost(minOf(lw, lensHeightPx) / 2f)
                        val clipLeft = if (needsScroll && selectedIndex > 0 && scrollClipLeft.isFinite()) {
                            scrollClipLeft
                        } else {
                            0f
                        }
                        val clipRight = if (needsScroll && selectedIndex > 0 && scrollClipRight.isFinite()) {
                            scrollClipRight
                        } else {
                            size.width
                        }
                        if (clipRight <= clipLeft) return@drawBehind
                        clipRect(left = clipLeft, top = 0f, right = clipRight, bottom = size.height) {
                            val topLeft = Offset(lx, lensTopPx)
                            val lensSize = Size(lw, lensHeightPx)
                            val cr = CornerRadius(r, r)
                            // Soft grounded contact shadow separating the droplet from the Air tray
                            val shadowDy = 1.5.dp.toPx()
                            drawRoundRect(
                                color = lensShadowColor,
                                topLeft = Offset(lx, lensTopPx + shadowDy),
                                size = lensSize,
                                cornerRadius = cr,
                            )
                            // Luminous crystal glass body + restrained Apple ice-blue optical glow
                            drawRoundRect(
                                brush = lensFill,
                                topLeft = topLeft,
                                size = lensSize,
                                cornerRadius = cr,
                            )
                            drawRoundRect(
                                brush = lensAccentGlow,
                                topLeft = topLeft,
                                size = lensSize,
                                cornerRadius = cr,
                            )
                            val strokePx = 1.dp.toPx()
                            drawRoundRect(
                                brush = lensRim,
                                topLeft = topLeft,
                                size = lensSize,
                                cornerRadius = cr,
                                style = Stroke(width = strokePx),
                            )
                            // Crisp top internal meniscus reflection inside the lens
                            drawRoundRect(
                                brush = Brush.verticalGradient(
                                    0.00f to lensTopSpec,
                                    0.24f to Color.Transparent,
                                    startY = lensTopPx,
                                    endY = lensTopPx + lensHeightPx,
                                ),
                                topLeft = Offset(lx + strokePx, lensTopPx + strokePx),
                                size = Size(
                                    (lw - strokePx * 2f).coerceAtLeast(0f),
                                    (lensHeightPx - strokePx * 2f).coerceAtLeast(0f),
                                ),
                                cornerRadius = CornerRadius((r - strokePx).coerceAtLeast(0f)),
                                style = Stroke(width = 0.85.dp.toPx()),
                            )
                        }
                    },
            )

            Row(
                modifier = Modifier.padding(
                    horizontal = padH,
                    vertical = padV,
                ),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                DockItemTile(
                    slotSize = tileSizeDp,
                    iconSize = iconSizeDp,
                    iconCornerRadius = iconCornerRadius,
                    label = s.hubAllApps,
                    dockAsset = null,
                    realIcon = null,
                    fallbackStyle = null,
                    isAllButton = true,
                    iconGlyphSize = iconGlyphSize,
                    selected = selectedIndex == 0,
                    itemIndex = 0,
                    waveIndex = waveIndex,
                    waveToken = waveToken,
                    onBoundsInRoot = { rootX, widthPx ->
                        if (widthPx > 0f) {
                            tileRootBounds[0] = rootX to widthPx
                        }
                    },
                    onClick = {
                        waveIndex = 0
                        waveToken += 1
                        onSelectAll()
                    },
                )

                if (appGroups.isNotEmpty()) {
                    Box(
                        modifier = Modifier
                            .padding(
                                start = gapDp,
                                end = (gapDp - 2.dp).coerceAtLeast(2.dp),
                            )
                            .width(1.dp)
                            .height(sepHeight)
                            .background(sepColor),
                    )

                    val dockScroll = rememberScrollState()
                    val fadeRight = needsScroll && dockScroll.canScrollForward
                    val fadeLeft = needsScroll && dockScroll.canScrollBackward
                    val needsFade = fadeLeft || fadeRight
                    Row(
                        modifier = Modifier
                            .weight(1f, fill = false)
                            .onGloballyPositioned { coords ->
                                if (trayRootX.isFinite()) {
                                    val left = coords.positionInRoot().x - trayRootX
                                    scrollClipLeft = left
                                    scrollClipRight = left + coords.size.width.toFloat()
                                }
                            }
                            .then(
                                if (needsFade) {
                                    Modifier
                                        .graphicsLayer(compositingStrategy = CompositingStrategy.Offscreen)
                                        .drawWithCache {
                                            val edgePx = 22.dp.toPx().coerceAtMost(size.width * 0.18f)
                                            val edgeSize = Size(edgePx, size.height)
                                            val rightOrigin = Offset(size.width - edgePx, 0f)
                                            val right = if (fadeRight && edgePx > 1f) Brush.horizontalGradient(
                                                0f to Color.Black, 1f to Color.Transparent,
                                                startX = rightOrigin.x, endX = size.width,
                                            ) else null
                                            val left = if (fadeLeft && edgePx > 1f) Brush.horizontalGradient(
                                                0f to Color.Transparent, 1f to Color.Black,
                                                startX = 0f, endX = edgePx,
                                            ) else null
                                            onDrawWithContent {
                                                drawContent()
                                                if (right != null) drawRect(right, rightOrigin, edgeSize, blendMode = BlendMode.DstIn)
                                                if (left != null) drawRect(left, size = edgeSize, blendMode = BlendMode.DstIn)
                                            }
                                        }
                                } else {
                                    Modifier
                                },
                            )
                            .then(if (needsScroll) Modifier.horizontalScroll(dockScroll) else Modifier)
                            .padding(start = 2.dp, end = 2.dp),
                        horizontalArrangement = Arrangement.spacedBy(gapDp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        appGroups.forEachIndexed { idx, g ->
                            key(g.appKey) {
                                val style = remember(g.appKey) { appVisualFor(g.appKey) }
                                val itemIdx = idx + 1
                                DockItemTile(
                                    slotSize = tileSizeDp,
                                    iconSize = iconSizeDp,
                                    iconCornerRadius = iconCornerRadius,
                                    label = g.appName,
                                    dockAsset = dockIcons[g.appKey],
                                    realIcon = appIcons[g.appKey],
                                    fallbackStyle = style,
                                    isAllButton = false,
                                    iconGlyphSize = iconGlyphSize,
                                    selected = selectedIndex == itemIdx,
                                    itemIndex = itemIdx,
                                    waveIndex = waveIndex,
                                    waveToken = waveToken,
                                    onBoundsInRoot = { rootX, widthPx ->
                                        if (widthPx > 0f) {
                                            tileRootBounds[itemIdx] = rootX to widthPx
                                        }
                                    },
                                    onClick = {
                                        waveIndex = itemIdx
                                        waveToken += 1
                                        onTapApp(g.appKey)
                                    },
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun LaunchpadGridIcon(
    isDark: Boolean,
    selected: Boolean,
    size: Dp,
    modifier: Modifier = Modifier,
) {
    val brush = when {
        selected && isDark -> Brush.verticalGradient(listOf(Color(0xFF5CB0FF), Color(0xFF0A84FF)))
        selected -> Brush.verticalGradient(listOf(Color(0xFF0A84FF), Color(0xFF0066D6)))
        isDark -> Brush.verticalGradient(listOf(Color(0x94FFFFFF), Color(0x80DDE1EB)))
        else -> Brush.verticalGradient(listOf(Color(0x8C2D2E33), Color(0x82141518)))
    }
    Canvas(modifier = modifier.size(size)) {
        val u = this.size.minDimension / 24f
        val sq = Size(6.5f * u, 6.5f * u)
        val cr = CornerRadius(1.7f * u, 1.7f * u)
        drawRoundRect(brush = brush, topLeft = Offset(4f * u, 4f * u), size = sq, cornerRadius = cr)
        drawRoundRect(brush = brush, topLeft = Offset(13.5f * u, 4f * u), size = sq, cornerRadius = cr)
        drawRoundRect(brush = brush, topLeft = Offset(4f * u, 13.5f * u), size = sq, cornerRadius = cr)
        drawRoundRect(brush = brush, topLeft = Offset(13.5f * u, 13.5f * u), size = sq, cornerRadius = cr)
    }
}

@Composable
private fun DockItemTile(
    slotSize: Dp,
    iconSize: Dp,
    iconCornerRadius: Dp,
    label: String,
    dockAsset: DockIconAsset?,
    realIcon: ImageBitmap?,
    fallbackStyle: AppVisualStyle?,
    isAllButton: Boolean,
    iconGlyphSize: Dp,
    selected: Boolean,
    itemIndex: Int,
    waveIndex: Int,
    waveToken: Int,
    onBoundsInRoot: (rootX: Float, widthPx: Float) -> Unit,
    onClick: () -> Unit,
) {
    val c = RcThemeColors.current
    val context = LocalContext.current
    val currentFeedbackPrefs by rememberUpdatedState(LocalFeedbackPrefs.current)
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()

    // Subtle tactile haptic right when the finger pinches down
    LaunchedEffect(pressed) {
        if (pressed) {
            playTouchHaptic(context, currentFeedbackPrefs.uiHaptic)
        }
    }

    // Finger press-down rubbery pinch/squish (applied ONLY to the icon tile)
    val pressSX by animateFloatAsState(
        targetValue = if (pressed) 1.07f else 1f,
        animationSpec = if (pressed) {
            tween(65, easing = FastOutSlowInEasing)
        } else {
            spring(dampingRatio = 0.78f, stiffness = 580f)
        },
        label = "dockPressSX",
    )
    val pressSY by animateFloatAsState(
        targetValue = if (pressed) 0.82f else 1f,
        animationSpec = if (pressed) {
            tween(65, easing = FastOutSlowInEasing)
        } else {
            spring(dampingRatio = 0.78f, stiffness = 580f)
        },
        label = "dockPressSY",
    )
    val pressYDp by animateFloatAsState(
        targetValue = if (pressed) 1.5f else 0f,
        animationSpec = if (pressed) {
            tween(65, easing = FastOutSlowInEasing)
        } else {
            spring(dampingRatio = 0.78f, stiffness = 580f)
        },
        label = "dockPressY",
    )

    // Tap release 3-phase macOS bounce + companion neighbor wave
    var bounceToken by remember { mutableIntStateOf(0) }
    val waveLatch = remember { IntArray(2) } // [0] = lastSeenWaveToken, [1] = activeNeighborTrigger
    if (waveToken != waveLatch[0]) {
        waveLatch[0] = waveToken
        if (waveToken > 0 && waveIndex >= 0 && abs(itemIndex - waveIndex) == 1) {
            waveLatch[1] = waveToken
        }
    }
    val neighborTrigger = waveLatch[1]
    val lastBounceRun = remember { IntArray(1) }

    val jumpYDp = remember { Animatable(0f) }
    val bounceSX = remember { Animatable(1f) }
    val bounceSY = remember { Animatable(1f) }

    LaunchedEffect(bounceToken, neighborTrigger) {
        val runSelf = bounceToken > 0 && bounceToken != lastBounceRun[0]
        if (runSelf) {
            lastBounceRun[0] = bounceToken
            // Phase 1: Crisp lift & magnify inside the slot
            coroutineScope {
                launch { jumpYDp.animateTo(-4.5f, tween(110, easing = FastOutSlowInEasing)) }
                launch { bounceSX.animateTo(1.08f, tween(110, easing = FastOutSlowInEasing)) }
                launch { bounceSY.animateTo(1.12f, tween(110, easing = FastOutSlowInEasing)) }
            }
            // Phase 2: Elastic soft landing squish
            coroutineScope {
                launch { jumpYDp.animateTo(1.0f, tween(90, easing = FastOutSlowInEasing)) }
                launch { bounceSX.animateTo(1.04f, tween(90, easing = FastOutSlowInEasing)) }
                launch { bounceSY.animateTo(0.95f, tween(90, easing = FastOutSlowInEasing)) }
            }
            // Phase 3: Spring settle strictly back to exact center
            val settle = spring<Float>(dampingRatio = 0.54f, stiffness = 440f)
            coroutineScope {
                launch { jumpYDp.animateTo(0f, settle) }
                launch { bounceSX.animateTo(1f, settle) }
                launch { bounceSY.animateTo(1f, settle) }
            }
        } else if (neighborTrigger > 0) {
            // Companion macOS Dock wave for immediate left/right neighbors
            coroutineScope {
                launch { jumpYDp.animateTo(-2.0f, tween(105, easing = FastOutSlowInEasing)) }
                launch { bounceSX.animateTo(1.05f, tween(105, easing = FastOutSlowInEasing)) }
                launch { bounceSY.animateTo(1.05f, tween(105, easing = FastOutSlowInEasing)) }
            }
            val waveSettle = spring<Float>(dampingRatio = 0.56f, stiffness = 420f)
            coroutineScope {
                launch { jumpYDp.animateTo(0f, waveSettle) }
                launch { bounceSX.animateTo(1f, waveSettle) }
                launch { bounceSY.animateTo(1f, waveSettle) }
            }
        }
    }

    val selectedScale by animateFloatAsState(
        targetValue = if (selected) 1.04f else 0.94f,
        animationSpec = spring(dampingRatio = 0.78f, stiffness = 420f),
        label = "dockSelScale",
    )
    val selectedAlpha by animateFloatAsState(
        targetValue = if (selected) 1f else if (c.isDark) 0.56f else 0.54f,
        animationSpec = tween(200),
        label = "dockSelAlpha",
    )

    val iconShape = RoundedCornerShape(iconCornerRadius)
    val shadowColor = if (c.isDark) Color(0x7A000000) else Color(0x3819243E)
    val hasRealAppIcon = !isAllButton && (dockAsset != null || realIcon != null)

    Box(
        contentAlignment = Alignment.Center,
        modifier = Modifier
            .size(slotSize)
            .onGloballyPositioned { coords ->
                onBoundsInRoot(coords.positionInRoot().x, coords.size.width.toFloat())
            }
            .semantics { contentDescription = label }
            .clickable(
                interactionSource = interaction,
                indication = null,
            ) {
                bounceToken += 1
                onClick()
            },
    ) {
        Box(
            modifier = Modifier
                .size(iconSize)
                .graphicsLayer {
                    transformOrigin = TransformOrigin.Center
                    scaleX = pressSX * bounceSX.value * selectedScale
                    scaleY = pressSY * bounceSY.value * selectedScale
                    translationY = (pressYDp + jumpYDp.value).dp.toPx()
                    alpha = selectedAlpha
                },
            contentAlignment = Alignment.Center,
        ) {
            when {
                // Real Windows app icons float PURE and UNBOXED centered inside the slot
                hasRealAppIcon -> {
                    Image(
                        bitmap = dockAsset?.bitmap ?: realIcon!!,
                        contentDescription = null,
                        contentScale = ContentScale.Fit,
                        modifier = Modifier.fillMaxSize(),
                    )
                }
                // System Launchpad ("All Apps") & vector fallback icons use an Apple squircle
                // matching the exact iconSize so all icons sit strictly concentric in their Liquid Lens.
                else -> {
                    val squircleBg = when {
                        isAllButton && c.isDark ->
                            Brush.verticalGradient(listOf(Color(0xFF424652), Color(0xFF20222B)))
                        isAllButton ->
                            Brush.verticalGradient(listOf(Color(0xFFFFFFFF), Color(0xFFE4EAF4)))
                        fallbackStyle != null ->
                            Brush.verticalGradient(listOf(fallbackStyle.topColor, fallbackStyle.bottomColor))
                        else ->
                            Brush.verticalGradient(listOf(Color(0xFF434752), Color(0xFF2A2D35)))
                    }
                    val squircleRim = when {
                        isAllButton && selected && c.isDark -> Color(0x664DA3FF)
                        isAllButton && selected -> Color(0x4D007AFF)
                        isAllButton && c.isDark -> Color(0x30FFFFFF)
                        isAllButton -> Color(0x1C0F172A)
                        else -> if (c.isDark) Color(0x2EFFFFFF) else Color(0x1F0F172A)
                    }
                    Box(
                        modifier = Modifier
                            .fillMaxSize()
                            .shadow(
                                elevation = if (c.isDark) 5.dp else 4.dp,
                                shape = iconShape,
                                ambientColor = shadowColor,
                                spotColor = shadowColor,
                            )
                            .clip(iconShape)
                            .background(squircleBg)
                            .then(
                                if (isAllButton) {
                                    Modifier.drawWithContent {
                                        drawContent()
                                        val r = iconCornerRadius.toPx().coerceAtMost(this.size.minDimension / 2f)
                                        drawRoundRect(
                                            brush = Brush.verticalGradient(
                                                0.0f to Color.White.copy(alpha = if (c.isDark) 0.16f else 0.72f),
                                                0.38f to Color.Transparent,
                                            ),
                                            cornerRadius = CornerRadius(r, r),
                                        )
                                    }
                                } else {
                                    Modifier
                                },
                            )
                            .border(width = 0.55.dp, color = squircleRim, shape = iconShape),
                        contentAlignment = Alignment.Center,
                    ) {
                        if (isAllButton) {
                            LaunchpadGridIcon(
                                isDark = c.isDark,
                                selected = selected,
                                size = iconGlyphSize,
                            )
                        } else if (fallbackStyle != null) {
                            Icon(
                                imageVector = fallbackStyle.icon,
                                contentDescription = null,
                                tint = Color.White,
                                modifier = Modifier.size(iconGlyphSize),
                            )
                        }
                    }
                }
            }
        }
    }
}

private data class AppVisualStyle(
    val topColor: Color,
    val bottomColor: Color,
    val icon: ImageVector,
)

private fun appVisualFor(appKey: String): AppVisualStyle = when (appKey.lowercase()) {
    "vscode", "code" -> AppVisualStyle(Color(0xFF2574B8), Color(0xFF195690), Icons.Rounded.Code)
    "cursor" -> AppVisualStyle(Color(0xFF2E3440), Color(0xFF191D24), Icons.Rounded.Code)
    "chrome" -> AppVisualStyle(Color(0xFF3F4654), Color(0xFF272C36), Icons.Rounded.Language)
    "edge", "msedge" -> AppVisualStyle(Color(0xFF1D6B8A), Color(0xFF154E6B), Icons.Rounded.Language)
    "firefox" -> AppVisualStyle(Color(0xFFC2592B), Color(0xFF8F3816), Icons.Rounded.Language)
    "brave" -> AppVisualStyle(Color(0xFFB94D2B), Color(0xFF873018), Icons.Rounded.Shield)
    "wechat", "weixin" -> AppVisualStyle(Color(0xFF2AA259), Color(0xFF1F7F44), Icons.Rounded.Forum)
    "qq" -> AppVisualStyle(Color(0xFF374151), Color(0xFF1F2937), Icons.Rounded.Forum)
    "telegram" -> AppVisualStyle(Color(0xFF2A87B8), Color(0xFF1B6189), Icons.AutoMirrored.Rounded.Send)
    "discord" -> AppVisualStyle(Color(0xFF535BB8), Color(0xFF3B418B), Icons.Rounded.HeadsetMic)
    "slack" -> AppVisualStyle(Color(0xFF5A3762), Color(0xFF3D2343), Icons.Rounded.Tag)
    "feishu", "lark" -> AppVisualStyle(Color(0xFF2475B8), Color(0xFF185489), Icons.Rounded.Forum)
    "dingtalk" -> AppVisualStyle(Color(0xFF2276BA), Color(0xFF16558A), Icons.Rounded.Forum)
    "onenote" -> AppVisualStyle(Color(0xFF6D3B8E), Color(0xFF4F286A), Icons.Rounded.Description)
    "notion" -> AppVisualStyle(Color(0xFF383A40), Color(0xFF202226), Icons.Rounded.Description)
    "obsidian" -> AppVisualStyle(Color(0xFF60439B), Color(0xFF412B70), Icons.Rounded.Description)
    "term", "terminal", "windowsterminal", "wt", "pwsh", "powershell", "cmd" ->
        AppVisualStyle(Color(0xFF2C2D31), Color(0xFF191A1D), Icons.Rounded.Terminal)
    "folder", "explorer" -> AppVisualStyle(Color(0xFF4B89D8), Color(0xFF3068B5), Icons.Rounded.Folder)
    "music", "cloudmusic" -> AppVisualStyle(Color(0xFFB83B3B), Color(0xFF8B2828), Icons.Rounded.MusicNote)
    "spotify" -> AppVisualStyle(Color(0xFF26934B), Color(0xFF196834), Icons.Rounded.MusicNote)
    "qqmusic" -> AppVisualStyle(Color(0xFF2B8C59), Color(0xFF1C663F), Icons.Rounded.MusicNote)
    "winword" -> AppVisualStyle(Color(0xFF285EA8), Color(0xFF1B427A), Icons.Rounded.Description)
    "excel" -> AppVisualStyle(Color(0xFF277B4A), Color(0xFF1A5733), Icons.Rounded.TableChart)
    "powerpnt" -> AppVisualStyle(Color(0xFFB84E32), Color(0xFF87331D), Icons.Rounded.Slideshow)
    "notepad", "notepad++" -> AppVisualStyle(Color(0xFF3B6682), Color(0xFF26475D), Icons.Rounded.EditNote)
    "steam" -> AppVisualStyle(Color(0xFF2A3E59), Color(0xFF192638), Icons.Rounded.SportsEsports)
    "v2rayn", "clash" -> AppVisualStyle(Color(0xFF34567A), Color(0xFF213A55), Icons.Rounded.Public)
    "remote-control" -> AppVisualStyle(Color(0xFF2F5E9E), Color(0xFF1E4172), Icons.Outlined.DesktopWindows)
    else -> AppVisualStyle(Color(0xFF434752), Color(0xFF2A2D35), Icons.Rounded.WebAsset)
}

private fun formatConnectionStatus(sessionPhase: SessionPhase, stats: LiveStats, s: RcStrings): String {
    return when (sessionPhase) {
        SessionPhase.Connected -> buildString {
            val route = when (stats.pathKind) {
                "direct" -> s.statusDirect
                "relay" -> s.statusRelay
                "public" -> s.statusTryingDirect
                else -> ""
            }
            if (route.isNotEmpty()) append(route)
            if (stats.rttMs > 0) {
                if (isNotEmpty()) append(" · ")
                append("${stats.rttMs} ms")
            }
            if (isEmpty()) append(s.hubConnected)
        }
        SessionPhase.WaitingConsent -> s.hubWaitingConsent
        SessionPhase.Connecting -> s.hubConnecting
        SessionPhase.Paused -> s.hubWaitingDirect
        SessionPhase.Disconnected -> s.hubDisconnected
        SessionPhase.Error -> s.hubConnFailed
        SessionPhase.Idle -> ""
    }
}
