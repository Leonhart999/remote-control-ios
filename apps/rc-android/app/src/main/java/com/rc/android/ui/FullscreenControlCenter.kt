package com.rc.android.ui

import android.os.SystemClock
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.automirrored.rounded.ViewSidebar
import androidx.compose.material.icons.automirrored.rounded.VolumeOff
import androidx.compose.material.icons.automirrored.rounded.VolumeUp
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.ContentPaste
import androidx.compose.material.icons.rounded.DesktopAccessDisabled
import androidx.compose.material.icons.rounded.Download
import androidx.compose.material.icons.rounded.Folder
import androidx.compose.material.icons.rounded.Keyboard
import androidx.compose.material.icons.rounded.Lock
import androidx.compose.material.icons.rounded.Mouse
import androidx.compose.material.icons.rounded.PowerSettingsNew
import androidx.compose.material.icons.rounded.Shield
import androidx.compose.material.icons.rounded.SportsEsports
import androidx.compose.material.icons.rounded.TouchApp
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material.icons.rounded.Upload
import androidx.compose.material.icons.rounded.VisibilityOff
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.rc.android.input.KbmBlankTapMode
import com.rc.android.input.KbmCameraMode
import com.rc.android.input.KbmGyroMode
import com.rc.android.input.KbmImportResult
import com.rc.android.input.KbmProfile
import com.rc.android.input.VirtualGamepadHaptics
import com.rc.android.input.VirtualGamepadLayoutConfig
import com.rc.android.model.AudioState
import com.rc.android.model.FeedbackPrefs
import com.rc.android.model.GDRIVER_FAILED
import com.rc.android.model.GDRIVER_INSTALLED
import com.rc.android.model.GDRIVER_INSTALLING
import com.rc.android.model.GDRIVER_NOT_INSTALLED
import com.rc.android.model.LiveStats
import com.rc.android.model.MAX_VIRTUAL_DISPLAYS
import com.rc.android.model.QualityPrefs
import com.rc.android.model.RcUiState
import com.rc.android.model.SessionPhase
import com.rc.android.model.TouchMode
import com.rc.android.model.VDISP_KIND_PERSISTENT
import com.rc.android.model.VDRIVER_INSTALLED
import com.rc.android.state.FileTransferSnapshot
import kotlin.math.abs
import kotlin.math.roundToInt

// Apple iOS 26 Dark Liquid Glass tokens (strictly monochrome white-active, zero blue)
private val CcSheetGradTop = Color(0xDF181C26)
private val CcSheetGradBottom = Color(0xEB0D1119)
private val CcSheetRim = Color(0x26FFFFFF)
private val CcGlassCardBg = Color(0x14FFFFFF)
private val CcGlassCardRim = Color(0x24FFFFFF)
private val CcHairline = Color(0x1CFFFFFF)
private val CcTrackDark = Color(0x5C000000)
private val CcWhiteActive = Color(0xF5FFFFFF)
private val CcInkDark = Color(0xFF141519)
private val CcText1 = Color(0xFAFFFFFF)
private val CcText2 = Color(0xC2FFFFFF)
private val CcText3 = Color(0x8FFFFFFF)
private val CcTextOff = Color(0x75FFFFFF)
private val CcGreen = Color(0xFF38D862)
private val CcDanger = Color(0xFFFF6961)
private val CcDangerBg = Color(0x29FF453A)
private val CcDangerRim = Color(0x47FF453A)
private val CcWarn = Color(0xFFFFD166)

internal enum class ControlCenterPage {
    Root,
    Display,
    Quality,
    Audio,
    Files,
    Gamepad,
    KeyboardMouse,
    KeyboardMouseProfiles,
    Security,
    KeyboardShortcuts,
    TouchFeedback,
    Guide,
}

@Composable
internal fun FullscreenControlCenterPopover(
    state: RcUiState,
    liveStats: State<LiveStats>,
    menuPage: ControlCenterPage,
    onClose: () -> Unit = {},
    gameMouseActive: Boolean = false,
    onToggleGameMouse: (() -> Unit)? = null,
    onSetClipboardSyncEnabled: (Boolean) -> Unit = {},
    onNavigate: (ControlCenterPage) -> Unit,
    gamepadLayout: VirtualGamepadLayoutConfig,
    onGamepadLayoutChange: (VirtualGamepadLayoutConfig) -> Unit,
    onSelectMonitor: (Int) -> Unit,
    onOpenCreateVirtualDisplay: () -> Unit,
    onCloseVirtualDisplay: (String) -> Unit,
    onSetMonitorDpi: (String, Int) -> Unit,
    onToggleRememberMonitorDpi: () -> Unit,
    onUpdateQuality: ((QualityPrefs) -> QualityPrefs) -> Unit,
    onToggleAudioEnabled: () -> Unit,
    onSetAudioVolume: (Int, Boolean) -> Unit,
    onToggleHostAudioMute: () -> Unit,
    onSetHostAudioVolume: (Int, Boolean) -> Unit,
    onSetAudioLossless: (Boolean) -> Unit,
    onSetAudioChannels: (Int) -> Unit,
    onToggleVirtualGamepad: (Boolean) -> Unit,
    onStartEditGamepadLayout: () -> Unit,
    onInstallGamepadDriver: () -> Unit,
    activeKbmProfile: KbmProfile,
    kbmProfiles: List<KbmProfile>,
    deletedKbmProfileName: String?,
    onToggleVirtualKbm: (Boolean) -> Unit,
    onSelectKbmProfile: (String) -> Unit,
    onSetKbmCameraMode: (KbmCameraMode) -> Unit,
    onSetKbmBlankTapMode: (KbmBlankTapMode) -> Unit,
    onSetKbmSensitivity: (Float) -> Unit,
    onSetKbmOpacity: (Float) -> Unit,
    onPreviewKbmOpacity: (Float?) -> Unit = {},
    hasGyroscope: Boolean = true,
    onSetKbmGyroMode: (KbmGyroMode) -> Unit = {},
    onSetKbmGyroSensitivity: (Float) -> Unit = {},
    onStartEditKbmLayout: () -> Unit,
    onCreateKbmProfile: () -> Unit,
    onRenameKbmProfile: (String, String) -> Unit,
    onDuplicateKbmProfile: (String) -> Unit,
    onDeleteKbmProfile: (String) -> Unit,
    onUndoDeleteKbmProfile: () -> Unit,
    onExportKbmShareCode: (KbmProfile) -> String,
    onImportKbmShareCode: (String) -> KbmImportResult,
    onTogglePrivacyScreen: () -> Unit,
    onToggleAutoPrivacy: () -> Unit,
    onSetPrivacyOverlay: (Boolean) -> Unit,
    onToggleLockOnDisconnect: () -> Unit,
    onUnlockNow: () -> Unit,
    onSendCtrlAltDel: () -> Unit,
    onDisconnect: () -> Unit,
    edgeAutoHide: Boolean,
    onToggleEdgeAutoHide: (Boolean) -> Unit,
    onNativeMultiTouchChange: (Boolean) -> Unit,
    onUpdateFeedbackPrefs: ((FeedbackPrefs) -> FeedbackPrefs) -> Unit = {},
    onResetFeedbackPrefs: () -> Unit = {},
    morphOrder: List<String>,
    onMorphOrderChange: (List<String>) -> Unit,
    customMorphKeys: List<MorphShortcutDef>,
    onAddCustomMorphKey: (MorphShortcutDef) -> Unit,
    onDeleteCustomMorphKey: (String) -> Unit,
    morphWidthPct: Int,
    onMorphWidthPctChange: (Int) -> Unit,
    onResetMorphShortcuts: () -> Unit,
    fileTransfers: List<FileTransferSnapshot> = emptyList(),
    onSendFiles: () -> Unit = {},
    onCancelTransfer: (String) -> Unit = {},
    onRetryTransfer: (String) -> Unit = {},
    onReplayTouchDemo: () -> Unit,
    onResetOnboarding: () -> Unit,
    onShowToast: (String) -> Unit,
) {
    val s = RcL10n.current
    val cfg = LocalConfiguration.current
    val canCreateVirtualDisplay = state.sessionPhase == SessionPhase.Connected &&
        state.monitors.count { it.isVirtual } < MAX_VIRTUAL_DISPLAYS

    // Universal Clamped Layout driven purely by available container size
    BoxWithConstraints(
        modifier = Modifier
            .fillMaxSize()
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                onClick = onClose,
            ),
        contentAlignment = Alignment.Center,
    ) {
        val isDual = maxWidth >= 580.dp
        val isTablet = maxWidth >= 960.dp && maxHeight >= 560.dp
        val isNarrow = maxWidth < 390.dp

        val horizontalMargin = 24.dp
        val verticalMargin = 24.dp
        val sheetWidth = if (isDual) {
            minOf(maxWidth - horizontalMargin, if (isTablet) 820.dp else 760.dp).coerceAtLeast(320.dp)
        } else {
            minOf(maxWidth - horizontalMargin, 420.dp).coerceAtLeast(260.dp)
        }
        val sheetMaxHeight = if (isDual) {
            minOf(maxHeight - verticalMargin, if (maxHeight >= 560.dp) 440.dp else maxHeight - verticalMargin)
                .coerceAtLeast(220.dp)
        } else {
            minOf(maxHeight - verticalMargin, 680.dp).coerceAtLeast(220.dp)
        }
        val sheetCorner = when {
            isTablet -> 30.dp
            isNarrow -> 26.dp
            else -> 28.dp
        }
        val sheetPadH = if (isTablet) 20.dp else if (isNarrow) 14.dp else 16.dp
        val sheetPadV = if (isTablet) 16.dp else 14.dp
        val sheetShape = RoundedCornerShape(sheetCorner)

        FloatingGlass(
            cornerRadius = sheetCorner,
            darkOverlay = true,
            elevation = 24.dp,
            modifier = Modifier
                .width(sheetWidth)
                .heightIn(max = sheetMaxHeight),
        ) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(Brush.verticalGradient(listOf(CcSheetGradTop, CcSheetGradBottom)))
                    .background(Brush.verticalGradient(listOf(Color(0x16FFFFFF), Color.Transparent), endY = 120f))
                    .border(0.85.dp, CcSheetRim, sheetShape)
                    .clickable(
                        interactionSource = remember { MutableInteractionSource() },
                        indication = null,
                    ) {},
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .verticalScroll(rememberScrollState())
                        .padding(horizontal = sheetPadH, vertical = sheetPadV),
                ) {
                    AnimatedContent(
                        targetState = menuPage,
                        transitionSpec = {
                            val goingForward = (targetState != ControlCenterPage.Root && initialState == ControlCenterPage.Root) ||
                                (initialState == ControlCenterPage.KeyboardMouse && targetState == ControlCenterPage.KeyboardMouseProfiles)
                            if (goingForward) {
                                (fadeIn(tween(150)) + slideInHorizontally(tween(170)) { it / 5 }) togetherWith
                                    (fadeOut(tween(110)) + slideOutHorizontally(tween(150)) { -it / 6 })
                            } else {
                                (fadeIn(tween(150)) + slideInHorizontally(tween(170)) { -it / 5 }) togetherWith
                                    (fadeOut(tween(110)) + slideOutHorizontally(tween(150)) { it / 6 })
                            }
                        },
                        label = "controlCenterPage",
                    ) { page ->
                        when (page) {
                            ControlCenterPage.Root -> ControlCenterRootPage(
                                state = state,
                                liveStats = liveStats,
                                isDual = isDual,
                                isTablet = isTablet,
                                isNarrow = isNarrow,
                                canCreateVirtualDisplay = canCreateVirtualDisplay,
                                fileTransfers = fileTransfers,
                                gameMouseActive = gameMouseActive,
                                onToggleGameMouse = onToggleGameMouse,
                                onSetClipboardSyncEnabled = onSetClipboardSyncEnabled,
                                onTogglePrivacyScreen = onTogglePrivacyScreen,
                                onToggleVirtualGamepad = onToggleVirtualGamepad,
                                onToggleVirtualKbm = onToggleVirtualKbm,
                                onSelectMonitor = onSelectMonitor,
                                onOpenCreateVirtualDisplay = onOpenCreateVirtualDisplay,
                                onToggleAudioEnabled = onToggleAudioEnabled,
                                onSetAudioVolume = onSetAudioVolume,
                                onToggleHostAudioMute = onToggleHostAudioMute,
                                onSetHostAudioVolume = onSetHostAudioVolume,
                                edgeAutoHide = edgeAutoHide,
                                onToggleEdgeAutoHide = onToggleEdgeAutoHide,
                                onNativeMultiTouchChange = onNativeMultiTouchChange,
                                morphOrderCount = morphOrder.size,
                                onSendFiles = onSendFiles,
                                onShowToast = onShowToast,
                                onClose = onClose,
                                onNavigate = onNavigate,
                            )

                            ControlCenterPage.Files -> ControlCenterFilesPage(
                                peerName = state.activeDevice?.name.orEmpty(),
                                transfers = fileTransfers,
                                onSendFiles = onSendFiles,
                                onCancel = onCancelTransfer,
                                onRetry = onRetryTransfer,
                                onBack = { onNavigate(ControlCenterPage.Root) },
                                onClose = onClose,
                            )

                            ControlCenterPage.Display -> ControlCenterDisplayPage(
                                state = state,
                                onSetMonitorDpi = onSetMonitorDpi,
                                onToggleRememberMonitorDpi = onToggleRememberMonitorDpi,
                                canCreate = canCreateVirtualDisplay,
                                onBack = { onNavigate(ControlCenterPage.Root) },
                                onClose = onClose,
                                onSelectMonitor = onSelectMonitor,
                                onCloseVirtualDisplay = onCloseVirtualDisplay,
                                onOpenCreateVirtualDisplay = onOpenCreateVirtualDisplay,
                            )

                            ControlCenterPage.Quality -> ControlCenterQualityPage(
                                state = state,
                                liveStats = liveStats,
                                onBack = { onNavigate(ControlCenterPage.Root) },
                                onClose = onClose,
                                onUpdateQuality = onUpdateQuality,
                            )

                            ControlCenterPage.Audio -> ControlCenterAudioPage(
                                audio = state.audio,
                                onBack = { onNavigate(ControlCenterPage.Root) },
                                onClose = onClose,
                                onSetLossless = onSetAudioLossless,
                                onSetChannels = onSetAudioChannels,
                            )

                            ControlCenterPage.Gamepad -> ControlCenterGamepadPage(
                                virtualGamepadOpen = state.virtualGamepadOpen,
                                gamepadDriverStatus = state.gamepadDriverStatus,
                                gamepadDriverError = state.gamepadDriverError,
                                layout = gamepadLayout,
                                onBack = { onNavigate(ControlCenterPage.Root) },
                                onClose = onClose,
                                onToggleGamepad = onToggleVirtualGamepad,
                                onStartEditLayout = onStartEditGamepadLayout,
                                onLayoutChange = onGamepadLayoutChange,
                                onInstallDriver = onInstallGamepadDriver,
                            )

                            ControlCenterPage.KeyboardMouse -> ControlCenterKbmPage(
                                enabled = state.virtualKbmOpen,
                                activeProfile = activeKbmProfile,
                                profiles = kbmProfiles,
                                strings = s.kbmStrings,
                                onBack = { onNavigate(ControlCenterPage.Root) },
                                onToggleEnabled = onToggleVirtualKbm,
                                onSelectProfile = onSelectKbmProfile,
                                onOpenManageProfiles = { onNavigate(ControlCenterPage.KeyboardMouseProfiles) },
                                onSetCameraMode = onSetKbmCameraMode,
                                onSetBlankTapMode = onSetKbmBlankTapMode,
                                onSetSensitivity = onSetKbmSensitivity,
                                onSetOpacity = onSetKbmOpacity,
                                onPreviewOpacity = onPreviewKbmOpacity,
                                hasGyroscope = hasGyroscope,
                                onSetGyroMode = onSetKbmGyroMode,
                                onSetGyroSensitivity = onSetKbmGyroSensitivity,
                                onOpenEditLayout = onStartEditKbmLayout,
                            )

                            ControlCenterPage.KeyboardMouseProfiles -> ControlCenterKbmProfilesPage(
                                activeProfileId = activeKbmProfile.id,
                                profiles = kbmProfiles,
                                isPortrait = cfg.orientation == android.content.res.Configuration.ORIENTATION_PORTRAIT,
                                strings = s.kbmStrings,
                                onBack = { onNavigate(ControlCenterPage.KeyboardMouse) },
                                onSelectProfile = onSelectKbmProfile,
                                onCreateProfile = onCreateKbmProfile,
                                onRenameProfile = onRenameKbmProfile,
                                onDuplicateProfile = onDuplicateKbmProfile,
                                onDeleteProfile = onDeleteKbmProfile,
                                deletedProfileName = deletedKbmProfileName,
                                onUndoDelete = onUndoDeleteKbmProfile,
                                onExportShareCode = onExportKbmShareCode,
                                onImportShareCode = onImportKbmShareCode,
                            )

                            ControlCenterPage.Security -> ControlCenterSecurityPage(
                                state = state,
                                onBack = { onNavigate(ControlCenterPage.Root) },
                                onClose = onClose,
                                onTogglePrivacyScreen = onTogglePrivacyScreen,
                                onToggleAutoPrivacy = onToggleAutoPrivacy,
                                onSetPrivacyOverlay = onSetPrivacyOverlay,
                                onToggleLockOnDisconnect = onToggleLockOnDisconnect,
                                onUnlockNow = onUnlockNow,
                                onSendCtrlAltDel = onSendCtrlAltDel,
                                onDisconnect = onDisconnect,
                                onShowToast = onShowToast,
                            )

                            ControlCenterPage.KeyboardShortcuts -> MorphShortcutCustomizerContent(
                                isEn = s.isEn,
                                order = morphOrder,
                                customKeys = customMorphKeys,
                                onAddCustomKey = onAddCustomMorphKey,
                                onDeleteCustomKey = onDeleteCustomMorphKey,
                                widthPct = morphWidthPct,
                                onWidthPctChange = onMorphWidthPctChange,
                                onBack = { onNavigate(ControlCenterPage.Root) },
                                onOrderChange = onMorphOrderChange,
                                onResetDefault = onResetMorphShortcuts,
                                onShowToast = onShowToast,
                                macHost = state.hostMac,
                            )

                            ControlCenterPage.TouchFeedback -> ControlCenterTouchFeedbackPage(
                                prefs = state.feedbackPrefs,
                                onUpdate = onUpdateFeedbackPrefs,
                                onReset = onResetFeedbackPrefs,
                                onBack = { onNavigate(ControlCenterPage.Root) },
                                onClose = onClose,
                            )

                            ControlCenterPage.Guide -> ControlCenterGuidePage(
                                activeMode = state.touchMode,
                                isEn = s.isEn,
                                onBack = { onNavigate(ControlCenterPage.Root) },
                                onReplayTouchDemo = onReplayTouchDemo,
                                onResetGuide = onResetOnboarding,
                                macHost = state.hostMac,
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun ControlCenterRootPage(
    state: RcUiState,
    liveStats: State<LiveStats>,
    isDual: Boolean,
    isTablet: Boolean,
    isNarrow: Boolean,
    canCreateVirtualDisplay: Boolean,
    fileTransfers: List<FileTransferSnapshot>,
    gameMouseActive: Boolean,
    onToggleGameMouse: (() -> Unit)?,
    onSetClipboardSyncEnabled: (Boolean) -> Unit,
    onTogglePrivacyScreen: () -> Unit,
    onToggleVirtualGamepad: (Boolean) -> Unit,
    onToggleVirtualKbm: (Boolean) -> Unit,
    onSelectMonitor: (Int) -> Unit,
    onOpenCreateVirtualDisplay: () -> Unit,
    onToggleAudioEnabled: () -> Unit,
    onSetAudioVolume: (Int, Boolean) -> Unit,
    onToggleHostAudioMute: () -> Unit,
    onSetHostAudioVolume: (Int, Boolean) -> Unit,
    edgeAutoHide: Boolean,
    onToggleEdgeAutoHide: (Boolean) -> Unit,
    onNativeMultiTouchChange: (Boolean) -> Unit,
    morphOrderCount: Int,
    onSendFiles: () -> Unit,
    onShowToast: (String) -> Unit,
    onClose: () -> Unit,
    onNavigate: (ControlCenterPage) -> Unit,
) {
    val s = RcL10n.current
    val stats = liveStats.value
    val fallbackPc = if (s.isEn) "Computer" else "电脑"
    val deviceTitle = state.activeDevice?.name?.ifBlank { fallbackPc } ?: fallbackPc
    val resSummary = when (state.quality.resPreset) {
        0 -> s.fsAuto
        1 -> s.fsNative
        else -> "${state.quality.resPreset}p"
    }
    val fpsSummary = if (state.quality.fpsPreset == 0) s.fsAuto else "${state.quality.fpsPreset}fps"
    val pathShort = when (stats.pathKind) {
        "direct" -> if (s.isEn) "Direct" else "直连"
        "relay" -> if (s.isEn) "Relay" else "中转"
        else -> ""
    }
    val qualitySummary = if (pathShort.isNotEmpty()) {
        "$pathShort · $resSummary · $fpsSummary"
    } else {
        "$resSummary · $fpsSummary"
    }

    Column(
        modifier = Modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(if (isDual) 12.dp else 11.dp),
    ) {
        // Top Bar: ● <DeviceName> | <fps> fps · <rtt> ms + monitor pills | right ONLY circular × close button
        ControlCenterTopBar(
            deviceTitle = deviceTitle,
            fps = stats.fps,
            rttMs = stats.rttMs,
            state = state,
            isDual = isDual,
            canCreateVirtualDisplay = canCreateVirtualDisplay,
            onSelectMonitor = onSelectMonitor,
            onOpenCreateVirtualDisplay = onOpenCreateVirtualDisplay,
            onManageDisplays = { onNavigate(ControlCenterPage.Display) },
            onClose = onClose,
        )

        val showVpnHint = state.proxyVpnActive && (
            state.sessionPhase == SessionPhase.Paused ||
                stats.pathKind == "public" ||
                (stats.pathKind == "relay" && stats.rttMs >= 150)
            )
        if (showVpnHint) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(12.dp))
                    .background(Color(0x1FFFD166))
                    .border(0.75.dp, Color(0x40FFD166), RoundedCornerShape(12.dp))
                    .padding(horizontal = 10.dp, vertical = 6.dp),
            ) {
                Text(
                    text = s.fsVpnDegradeHint,
                    color = CcWarn,
                    fontSize = 11.sp,
                    lineHeight = 15.sp,
                )
            }
        }

        val leftColumn: @Composable (Modifier) -> Unit = { colModifier ->
            Column(
                modifier = colModifier,
                verticalArrangement = Arrangement.spacedBy(if (isDual) 11.dp else 10.dp),
            ) {
                ControlCenterOrbRow(
                    state = state,
                    isTablet = isTablet,
                    isNarrow = isNarrow,
                    gameMouseActive = gameMouseActive,
                    onToggleGameMouse = onToggleGameMouse,
                    onSetClipboardSyncEnabled = onSetClipboardSyncEnabled,
                    onTogglePrivacyScreen = onTogglePrivacyScreen,
                    edgeAutoHide = edgeAutoHide,
                    onToggleEdgeAutoHide = onToggleEdgeAutoHide,
                    onNativeMultiTouchChange = onNativeMultiTouchChange,
                    onShowToast = onShowToast,
                )

                ControlCenterSplitPills(
                    state = state,
                    isTablet = isTablet,
                    isNarrow = isNarrow,
                    onToggleVirtualGamepad = onToggleVirtualGamepad,
                    onToggleVirtualKbm = onToggleVirtualKbm,
                    onOpenGamepad = { onNavigate(ControlCenterPage.Gamepad) },
                    onOpenKbm = { onNavigate(ControlCenterPage.KeyboardMouse) },
                )

                ControlCenterAudioCard(
                    audio = state.audio,
                    isTablet = isTablet,
                    onToggleHostAudioMute = onToggleHostAudioMute,
                    onSetHostAudioVolume = onSetHostAudioVolume,
                    onToggleAudioEnabled = onToggleAudioEnabled,
                    onSetAudioVolume = onSetAudioVolume,
                    onOpenAudioSettings = { onNavigate(ControlCenterPage.Audio) },
                )
            }
        }

        val rightColumn: @Composable (Modifier) -> Unit = { colModifier ->
            Column(
                modifier = colModifier,
                verticalArrangement = Arrangement.spacedBy(if (isDual) 11.dp else 10.dp),
            ) {
                ControlCenterUnifiedNavCard(
                    state = state,
                    qualitySummary = qualitySummary,
                    morphOrderCount = morphOrderCount,
                    onNavigate = onNavigate,
                )

                ControlCenterFileTransferCard(
                    fileTransfers = fileTransfers,
                    isDual = isDual,
                    isTablet = isTablet,
                    isNarrow = isNarrow,
                    onSendFiles = onSendFiles,
                    onOpenFiles = { onNavigate(ControlCenterPage.Files) },
                )
            }
        }

        if (isDual) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(16.dp),
                verticalAlignment = Alignment.Top,
            ) {
                leftColumn(Modifier.weight(0.48f))
                rightColumn(Modifier.weight(0.52f))
            }
        } else {
            leftColumn(Modifier.fillMaxWidth())
            rightColumn(Modifier.fillMaxWidth())
        }
    }
}

@Composable
private fun ControlCenterTopBar(
    deviceTitle: String,
    fps: Int,
    rttMs: Int,
    state: RcUiState,
    isDual: Boolean,
    canCreateVirtualDisplay: Boolean,
    onSelectMonitor: (Int) -> Unit,
    onOpenCreateVirtualDisplay: () -> Unit,
    onManageDisplays: () -> Unit,
    onClose: () -> Unit,
) {
    val s = RcL10n.current
    val monitorPills: @Composable (Modifier) -> Unit = { pillsModifier ->
        Row(
            modifier = pillsModifier
                .horizontalScroll(rememberScrollState()),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(5.dp),
        ) {
            if (state.monitors.isEmpty()) {
                Text(
                    text = s.vdNoDisplayTitle,
                    color = CcText3,
                    fontSize = 11.5.sp,
                    maxLines = 1,
                )
            } else {
                state.monitors.forEachIndexed { idx, _ ->
                    val active = idx == state.currentMonitorIndex
                    val title = s.monitorTitle(state.monitors, idx)
                    Box(
                        modifier = Modifier
                            .height(26.dp)
                            .clip(CircleShape)
                            .background(if (active) CcWhiteActive else CcGlassCardBg)
                            .border(
                                width = 0.75.dp,
                                color = if (active) Color.Transparent else CcGlassCardRim,
                                shape = CircleShape,
                            )
                            .liquidPress(pressedScale = 0.94f) { onSelectMonitor(idx) }
                            .padding(horizontal = 10.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            text = title,
                            color = if (active) CcInkDark else CcText2,
                            fontSize = 11.5.sp,
                            fontWeight = if (active) FontWeight.SemiBold else FontWeight.Medium,
                            maxLines = 1,
                        )
                    }
                }
            }

            if (!state.hostMac || state.vdriverStatus == VDRIVER_INSTALLED) {
                Box(
                    modifier = Modifier
                        .size(26.dp)
                        .clip(CircleShape)
                        .background(CcGlassCardBg)
                        .border(0.75.dp, CcGlassCardRim, CircleShape)
                        .alpha(if (canCreateVirtualDisplay) 1f else 0.42f)
                        .semantics { contentDescription = s.createVirtualDisplay }
                        .then(
                            if (canCreateVirtualDisplay) {
                                Modifier.liquidPress(pressedScale = 0.9f, onClick = onOpenCreateVirtualDisplay)
                            } else {
                                Modifier
                            },
                        ),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Add,
                        contentDescription = null,
                        tint = CcText1,
                        modifier = Modifier.size(14.dp),
                    )
                }
            }

            Row(
                modifier = Modifier
                    .height(26.dp)
                    .clip(CircleShape)
                    .background(CcGlassCardBg)
                    .border(0.75.dp, CcGlassCardRim, CircleShape)
                    .liquidPress(pressedScale = 0.94f, onClick = onManageDisplays)
                    .padding(start = 9.dp, end = 6.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(1.dp),
            ) {
                Text(
                    text = s.fsManage,
                    color = CcText2,
                    fontSize = 11.5.sp,
                    fontWeight = FontWeight.Medium,
                    maxLines = 1,
                )
                Icon(
                    imageVector = Icons.AutoMirrored.Rounded.KeyboardArrowRight,
                    contentDescription = null,
                    tint = CcText3,
                    modifier = Modifier.size(14.dp),
                )
            }
        }
    }

    val closeButton: @Composable () -> Unit = {
        Box(
            modifier = Modifier
                .size(28.dp)
                .clip(CircleShape)
                .background(Color(0x1FFFFFFF))
                .border(0.75.dp, CcGlassCardRim, CircleShape)
                .semantics { contentDescription = s.close }
                .liquidPress(pressedScale = 0.9f, onClick = onClose),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                imageVector = Icons.Rounded.Close,
                contentDescription = null,
                tint = CcText1,
                modifier = Modifier.size(15.dp),
            )
        }
    }

    if (isDual) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = 30.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            StatusDot(color = CcGreen, size = 6.5.dp)
            Text(
                text = deviceTitle,
                color = CcText1,
                fontSize = 13.5.sp,
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.widthIn(max = 156.dp),
            )
            Box(
                modifier = Modifier
                    .width(0.75.dp)
                    .height(12.dp)
                    .background(CcHairline),
            )
            Text(
                text = "$fps fps · $rttMs ms",
                color = CcText2,
                fontSize = 11.5.sp,
                style = TextStyle(fontFeatureSettings = "tnum"),
                maxLines = 1,
            )
            Box(
                modifier = Modifier
                    .width(0.75.dp)
                    .height(12.dp)
                    .background(CcHairline),
            )
            monitorPills(Modifier.weight(1f))
            closeButton()
        }
    } else {
        Column(
            modifier = Modifier.fillMaxWidth(),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 28.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(7.dp),
            ) {
                StatusDot(color = CcGreen, size = 6.5.dp)
                Text(
                    text = deviceTitle,
                    color = CcText1,
                    fontSize = 13.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
                Text(
                    text = "$fps fps · $rttMs ms",
                    color = CcText2,
                    fontSize = 11.sp,
                    style = TextStyle(fontFeatureSettings = "tnum"),
                    maxLines = 1,
                )
                closeButton()
            }
            monitorPills(Modifier.fillMaxWidth())
        }
    }
}

@Composable
private fun ControlCenterOrbRow(
    state: RcUiState,
    isTablet: Boolean,
    isNarrow: Boolean,
    gameMouseActive: Boolean,
    onToggleGameMouse: (() -> Unit)?,
    onSetClipboardSyncEnabled: (Boolean) -> Unit,
    onTogglePrivacyScreen: () -> Unit,
    edgeAutoHide: Boolean,
    onToggleEdgeAutoHide: (Boolean) -> Unit,
    onNativeMultiTouchChange: (Boolean) -> Unit,
    onShowToast: (String) -> Unit,
) {
    val s = RcL10n.current
    val orbSize = when {
        isTablet -> 46.dp
        isNarrow -> 40.dp
        else -> 44.dp
    }
    val privacyChecked = state.pendingPrivacy ?: state.privacyScreen
    val canTogglePrivacy = state.sessionPhase == SessionPhase.Connected &&
        state.privacyAllowed &&
        state.pendingPrivacy == null
    val direct = state.touchMode == TouchMode.Direct
    val canUseNativeTouch = !state.hostMac && direct && state.hostSupportsMultiTouch
    val nativeChecked = canUseNativeTouch && state.nativeMultiTouch

    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(4.dp),
        verticalAlignment = Alignment.Top,
    ) {
        OrbToggleItem(
            icon = Icons.Rounded.VisibilityOff,
            label = if (s.isEn) "Privacy" else "隐私屏",
            active = privacyChecked,
            enabled = canTogglePrivacy,
            orbSize = orbSize,
            onClick = {
                if (canTogglePrivacy) {
                    onTogglePrivacyScreen()
                } else if (!state.privacyAllowed) {
                    onShowToast(s.privacyNoPerm)
                }
            },
            modifier = Modifier.weight(1f),
        )
        OrbToggleItem(
            icon = Icons.Rounded.Mouse,
            label = if (s.isEn) "Game Mouse" else "游戏鼠标",
            active = gameMouseActive,
            enabled = onToggleGameMouse != null,
            orbSize = orbSize,
            onClick = { onToggleGameMouse?.invoke() },
            modifier = Modifier.weight(1f),
        )
        OrbToggleItem(
            icon = Icons.Rounded.ContentPaste,
            label = if (s.isEn) "Clipboard" else "剪贴板同步",
            active = state.clipboardSyncEnabled,
            enabled = true,
            orbSize = orbSize,
            onClick = { onSetClipboardSyncEnabled(!state.clipboardSyncEnabled) },
            modifier = Modifier.weight(1f),
        )
        OrbToggleItem(
            icon = Icons.Rounded.TouchApp,
            label = if (s.isEn) "Multi-Touch" else "原生多点触控",
            active = nativeChecked,
            enabled = canUseNativeTouch,
            orbSize = orbSize,
            onClick = {
                if (canUseNativeTouch) {
                    onNativeMultiTouchChange(!state.nativeMultiTouch)
                } else {
                    val hint = when {
                        state.hostMac -> if (s.isEn) "Unavailable on Mac host" else "Mac 被控端暂不支持原生多点触控"
                        !direct -> if (s.isEn) "Switch to Direct mode first" else "请先切换到直触模式"
                        else -> if (s.isEn) "Host does not support native multi-touch" else "需要支持此功能的 Windows 被控端"
                    }
                    onShowToast(hint)
                }
            },
            modifier = Modifier.weight(1f),
        )
        OrbToggleItem(
            icon = Icons.AutoMirrored.Rounded.ViewSidebar,
            label = if (s.isEn) "Edge Hide" else "胶囊缩光条",
            active = edgeAutoHide,
            enabled = true,
            orbSize = orbSize,
            onClick = { onToggleEdgeAutoHide(!edgeAutoHide) },
            modifier = Modifier.weight(1f),
        )
    }
}

@Composable
private fun OrbToggleItem(
    icon: ImageVector,
    label: String,
    active: Boolean,
    enabled: Boolean,
    orbSize: Dp,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val s = RcL10n.current
    val bg by animateColorAsState(
        targetValue = if (active) CcWhiteActive else Color(0x1AFFFFFF),
        animationSpec = tween(160),
        label = "orbBg",
    )
    val rim by animateColorAsState(
        targetValue = if (active) Color.Transparent else CcGlassCardRim,
        animationSpec = tween(160),
        label = "orbRim",
    )
    val iconTint by animateColorAsState(
        targetValue = if (active) CcInkDark else CcText1,
        animationSpec = tween(160),
        label = "orbIcon",
    )
    Column(
        modifier = modifier.alpha(if (enabled) 1f else 0.48f),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Box(
            modifier = Modifier
                .size(orbSize)
                .clip(CircleShape)
                .background(bg)
                .border(0.75.dp, rim, CircleShape)
                .liquidPress(pressedScale = 0.9f, onClick = onClick),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                imageVector = icon,
                contentDescription = label,
                tint = iconTint,
                modifier = Modifier.size(19.dp),
            )
        }
        Text(
            text = label,
            color = if (active) CcText1 else CcText2,
            fontSize = 10.sp,
            lineHeight = 12.sp,
            fontWeight = if (active) FontWeight.SemiBold else FontWeight.Medium,
            textAlign = TextAlign.Center,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
        Text(
            text = if (active) s.fsStateOn else s.fsStateOff,
            color = if (active) CcText2 else CcTextOff,
            fontSize = 9.sp,
            lineHeight = 11.sp,
            maxLines = 1,
        )
    }
}

@Composable
private fun ControlCenterSplitPills(
    state: RcUiState,
    isTablet: Boolean,
    isNarrow: Boolean,
    onToggleVirtualGamepad: (Boolean) -> Unit,
    onToggleVirtualKbm: (Boolean) -> Unit,
    onOpenGamepad: () -> Unit,
    onOpenKbm: () -> Unit,
) {
    val s = RcL10n.current
    val pillH = when {
        isTablet -> 52.dp
        isNarrow -> 46.dp
        else -> 50.dp
    }
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(9.dp),
    ) {
        if (!state.hostMac) {
            SplitTogglePill(
                icon = Icons.Rounded.SportsEsports,
                title = if (s.isEn) "Gamepad" else "虚拟手柄",
                active = state.virtualGamepadOpen,
                height = pillH,
                onToggle = { onToggleVirtualGamepad(!state.virtualGamepadOpen) },
                onOpenDetail = onOpenGamepad,
                modifier = Modifier.weight(1f),
            )
        }
        SplitTogglePill(
            icon = VirtualKbmIcon,
            title = s.kbmStrings.title,
            active = state.virtualKbmOpen,
            height = pillH,
            onToggle = { onToggleVirtualKbm(!state.virtualKbmOpen) },
            onOpenDetail = onOpenKbm,
            modifier = Modifier.weight(1f),
        )
    }
}

@Composable
private fun SplitTogglePill(
    icon: ImageVector,
    title: String,
    active: Boolean,
    height: Dp,
    onToggle: () -> Unit,
    onOpenDetail: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val s = RcL10n.current
    val bg by animateColorAsState(
        targetValue = if (active) CcWhiteActive else CcGlassCardBg,
        animationSpec = tween(160),
        label = "splitBg",
    )
    val rim by animateColorAsState(
        targetValue = if (active) Color.Transparent else CcGlassCardRim,
        animationSpec = tween(160),
        label = "splitRim",
    )
    val fg by animateColorAsState(
        targetValue = if (active) CcInkDark else CcText1,
        animationSpec = tween(160),
        label = "splitFg",
    )
    val subFg by animateColorAsState(
        targetValue = if (active) Color(0xA6141519) else CcText3,
        animationSpec = tween(160),
        label = "splitSubFg",
    )
    val sepColor = if (active) Color(0x1F141519) else CcHairline

    Row(
        modifier = modifier
            .height(height)
            .clip(CircleShape)
            .background(bg)
            .border(0.75.dp, rim, CircleShape),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Row(
            modifier = Modifier
                .weight(1f)
                .fillMaxHeight()
                .liquidPress(pressedScale = 0.96f, onClick = onToggle)
                .padding(start = 12.dp, end = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                tint = fg,
                modifier = Modifier.size(18.dp),
            )
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = title,
                    color = fg,
                    fontSize = 12.sp,
                    lineHeight = 14.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    text = if (active) s.fsStateOn else s.fsStateOff,
                    color = subFg,
                    fontSize = 10.sp,
                    lineHeight = 12.sp,
                    maxLines = 1,
                )
            }
        }
        Box(
            modifier = Modifier
                .width(0.75.dp)
                .height(22.dp)
                .background(sepColor),
        )
        Box(
            modifier = Modifier
                .width(34.dp)
                .fillMaxHeight()
                .liquidPress(pressedScale = 0.9f, onClick = onOpenDetail),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                imageVector = Icons.AutoMirrored.Rounded.KeyboardArrowRight,
                contentDescription = null,
                tint = subFg,
                modifier = Modifier.size(16.dp),
            )
        }
    }
}

@Composable
private fun ControlCenterAudioCard(
    audio: AudioState,
    isTablet: Boolean,
    onToggleHostAudioMute: () -> Unit,
    onSetHostAudioVolume: (Int, Boolean) -> Unit,
    onToggleAudioEnabled: () -> Unit,
    onSetAudioVolume: (Int, Boolean) -> Unit,
    onOpenAudioSettings: () -> Unit,
) {
    val s = RcL10n.current
    val cardShape = RoundedCornerShape(24.dp)
    val sliderH = if (isTablet) 36.dp else 34.dp

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(cardShape)
            .background(CcGlassCardBg)
            .border(0.75.dp, CcGlassCardRim, cardShape)
            .padding(horizontal = 13.dp, vertical = 11.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Text(
                text = s.fsAudio,
                color = CcText1,
                fontSize = 12.sp,
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
            )
            Spacer(modifier = Modifier.weight(1f))
            Row(
                modifier = Modifier
                    .clip(CircleShape)
                    .liquidPress(pressedScale = 0.95f, onClick = onOpenAudioSettings)
                    .padding(horizontal = 4.dp, vertical = 1.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(2.dp),
            ) {
                Text(
                    text = audio.statusSummary,
                    color = CcText3,
                    fontSize = 11.sp,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.widthIn(max = 180.dp),
                )
                Icon(
                    imageVector = Icons.AutoMirrored.Rounded.KeyboardArrowRight,
                    contentDescription = null,
                    tint = CcText3,
                    modifier = Modifier.size(14.dp),
                )
            }
        }

        LiquidCapsuleSlider(
            label = s.fsHostSpeaker,
            volume = audio.displayHostVolume,
            active = audio.displayHostVolume > 0,
            height = sliderH,
            onToggleMute = onToggleHostAudioMute,
            onSetVolume = onSetHostAudioVolume,
        )

        LiquidCapsuleSlider(
            label = s.fsStreamToPhone,
            volume = audio.displayVolume,
            active = audio.enabled && audio.volume > 0,
            height = sliderH,
            onToggleMute = onToggleAudioEnabled,
            onSetVolume = onSetAudioVolume,
        )
    }
}

/**
 * In-bar capsule slider: full pill, NO circular knob, rounded pill fill (never flat cut),
 * dual-layer inverted-color clipping (#141519 dark ink on white fill, #FFFFFF on dark track).
 * Tapping the icon zone toggles mute; dragging or tapping elsewhere scrubs volume.
 */
@Composable
private fun LiquidCapsuleSlider(
    label: String,
    volume: Int,
    active: Boolean,
    height: Dp,
    onToggleMute: () -> Unit,
    onSetVolume: (Int, Boolean) -> Unit,
    modifier: Modifier = Modifier,
) {
    val context = LocalContext.current
    val density = LocalDensity.current
    val currentFeedbackPrefs by rememberUpdatedState(LocalFeedbackPrefs.current)
    val currentOnToggleMute by rememberUpdatedState(onToggleMute)
    val currentOnSetVolume by rememberUpdatedState(onSetVolume)

    var dragging by remember { mutableStateOf(false) }
    var dragFraction by remember { mutableStateOf(volume / 100f) }

    val shownVolume = if (dragging) (dragFraction * 100f).roundToInt().coerceIn(0, 100) else volume.coerceIn(0, 100)
    val fraction = if (dragging) dragFraction.coerceIn(0f, 1f) else (if (active) volume / 100f else 0f).coerceIn(0f, 1f)
    val isNowActive = if (dragging) shownVolume > 0 else active
    val iconTapZonePx = with(density) { (height * 1.15f).toPx() }
    val heightPx = with(density) { height.toPx() }

    BoxWithConstraints(
        modifier = modifier
            .fillMaxWidth()
            .height(height)
            .clip(CircleShape)
            .background(CcTrackDark)
            .border(0.75.dp, CcGlassCardRim, CircleShape)
            .pointerInput(iconTapZonePx) {
                fun xToFraction(xPx: Float): Float {
                    val w = size.width.toFloat().coerceAtLeast(1f)
                    return (xPx / w).coerceIn(0f, 1f)
                }

                val touchSlop = viewConfiguration.touchSlop
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = true)
                    var claimed = false
                    var lastFrac = xToFraction(down.position.x)
                    var lastPct = (lastFrac * 100f).roundToInt().coerceIn(0, 100)

                    while (true) {
                        val event = awaitPointerEvent()
                        val change = event.changes.firstOrNull { it.id == down.id } ?: break
                        if (change.isConsumed) return@awaitEachGesture
                        if (!change.pressed) {
                            change.consume()
                            if (down.position.x <= iconTapZonePx) {
                                playTouchHaptic(context, currentFeedbackPrefs.uiHaptic)
                                currentOnToggleMute()
                            } else {
                                lastFrac = xToFraction(change.position.x)
                                playTouchHaptic(context, currentFeedbackPrefs.uiHaptic)
                                currentOnSetVolume((lastFrac * 100f).roundToInt().coerceIn(0, 100), true)
                            }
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
                                lastPct = (lastFrac * 100f).roundToInt().coerceIn(0, 100)
                                playTouchHaptic(context, currentFeedbackPrefs.uiHaptic)
                                currentOnSetVolume(lastPct, false)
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
                            if (change.positionChange() != androidx.compose.ui.geometry.Offset.Zero) {
                                change.consume()
                                lastFrac = xToFraction(change.position.x)
                                dragFraction = lastFrac
                                val pct = (lastFrac * 100f).roundToInt().coerceIn(0, 100)
                                if (pct != lastPct) {
                                    lastPct = pct
                                    currentOnSetVolume(pct, false)
                                }
                            }
                        }
                    } finally {
                        dragging = false
                        currentOnSetVolume((lastFrac * 100f).roundToInt().coerceIn(0, 100), true)
                    }
                }
            },
        contentAlignment = Alignment.CenterStart,
    ) {
        val trackWidthPx = with(density) { maxWidth.toPx() }.coerceAtLeast(1f)
        val fillWidthPx = if (fraction <= 0.001f) {
            0f
        } else {
            (fraction * trackWidthPx).coerceIn(heightPx * 0.88f, trackWidthPx)
        }
        val fillWidthDp = with(density) { fillWidthPx.toDp() }

        // Rounded pill fill (never a flat vertical cut)
        if (fillWidthPx > 0f) {
            Box(
                modifier = Modifier
                    .width(fillWidthDp)
                    .fillMaxHeight()
                    .clip(CircleShape)
                    .background(CcWhiteActive),
            )
        }

        val contentRow: @Composable (Color, Color, Modifier) -> Unit = { primaryInk, secondaryInk, rowMod ->
            Row(
                modifier = rowMod
                    .fillMaxSize()
                    .padding(horizontal = 11.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(7.dp),
            ) {
                Icon(
                    imageVector = if (isNowActive) {
                        Icons.AutoMirrored.Rounded.VolumeUp
                    } else {
                        Icons.AutoMirrored.Rounded.VolumeOff
                    },
                    contentDescription = label,
                    tint = primaryInk,
                    modifier = Modifier.size(15.dp),
                )
                Text(
                    text = label,
                    color = primaryInk,
                    fontSize = 11.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
                Text(
                    text = "$shownVolume%",
                    color = secondaryInk,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.SemiBold,
                    style = TextStyle(fontFeatureSettings = "tnum"),
                    maxLines = 1,
                )
            }
        }

        // Layer 1: Light text/icon on dark unfilled track
        contentRow(CcText1, CcText2, Modifier)

        // Layer 2: Dark ink clipped strictly to the white pill fill
        if (fillWidthPx > 0f) {
            contentRow(
                CcInkDark,
                Color(0xC2141519),
                Modifier.drawWithContent {
                    clipRect(right = fillWidthPx) {
                        this@drawWithContent.drawContent()
                    }
                },
            )
        }
    }
}

@Composable
private fun ControlCenterUnifiedNavCard(
    state: RcUiState,
    qualitySummary: String,
    morphOrderCount: Int,
    onNavigate: (ControlCenterPage) -> Unit,
) {
    val s = RcL10n.current
    val cardShape = RoundedCornerShape(24.dp)

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(cardShape)
            .background(CcGlassCardBg)
            .border(0.75.dp, CcGlassCardRim, cardShape),
    ) {
        UnifiedNavRow(
            icon = Icons.Rounded.Tune,
            title = s.fsNavQualityTitle,
            summary = qualitySummary,
            onClick = { onNavigate(ControlCenterPage.Quality) },
        )
        NavHairline()
        UnifiedNavRow(
            icon = Icons.Rounded.Shield,
            title = s.fsNavSecurityTitle,
            summary = if (state.privacyScreen) s.fsPrivacyOnShort else s.fsSystemControlShort,
            onClick = { onNavigate(ControlCenterPage.Security) },
        )
        NavHairline()
        UnifiedNavRow(
            icon = Icons.Rounded.Keyboard,
            title = if (s.isEn) "Keyboard Shortcuts" else "自定义键盘快捷键",
            summary = if (s.isEn) "$morphOrderCount keys" else "$morphOrderCount 键",
            onClick = { onNavigate(ControlCenterPage.KeyboardShortcuts) },
        )
        NavHairline()
        UnifiedNavRow(
            icon = Icons.Rounded.TouchApp,
            title = s.secTouchFeedback,
            summary = if (state.feedbackPrefs == FeedbackPrefs()) {
                if (s.isEn) "Default" else "默认"
            } else {
                if (s.isEn) "Custom" else "已自定义"
            },
            onClick = { onNavigate(ControlCenterPage.TouchFeedback) },
        )
        NavHairline()
        UnifiedNavRow(
            icon = Icons.Rounded.DesktopAccessDisabled,
            title = if (s.isEn) "Gesture & UI Guide" else "操作指南",
            summary = if (state.touchMode == TouchMode.Direct) {
                if (s.isEn) "Direct" else "直触"
            } else {
                if (s.isEn) "Trackpad" else "触控板"
            },
            onClick = { onNavigate(ControlCenterPage.Guide) },
        )
    }
}

@Composable
private fun NavHairline() {
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 14.dp)
            .height(0.5.dp)
            .background(CcHairline),
    )
}

@Composable
private fun UnifiedNavRow(
    icon: ImageVector,
    title: String,
    summary: String,
    onClick: () -> Unit,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 42.dp)
            .liquidPress(pressedScale = 0.985f, onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 9.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Icon(
            imageVector = icon,
            contentDescription = null,
            tint = CcText2,
            modifier = Modifier.size(16.dp),
        )
        Text(
            text = title,
            color = CcText1,
            fontSize = 12.5.sp,
            fontWeight = FontWeight.Medium,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        Text(
            text = summary,
            color = CcText3,
            fontSize = 11.5.sp,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.widthIn(max = 136.dp),
        )
        Icon(
            imageVector = Icons.AutoMirrored.Rounded.KeyboardArrowRight,
            contentDescription = null,
            tint = CcText3,
            modifier = Modifier.size(15.dp),
        )
    }
}

@Composable
private fun ControlCenterFileTransferCard(
    fileTransfers: List<FileTransferSnapshot>,
    isDual: Boolean,
    isTablet: Boolean,
    isNarrow: Boolean,
    onSendFiles: () -> Unit,
    onOpenFiles: () -> Unit,
) {
    val s = RcL10n.current
    val cardH = when {
        isTablet -> 58.dp
        isDual -> 56.dp
        isNarrow -> 52.dp
        else -> 54.dp
    }
    val cardShape = RoundedCornerShape(22.dp)
    val active = fileTransfers.filter { it.isActive }
    val subtitle = when {
        active.isNotEmpty() -> {
            val first = active.first()
            val pct = (first.progressFraction * 100f).roundToInt().coerceIn(0, 100)
            if (s.isEn) "${active.size} active · $pct%" else "${active.size} 项传输中 · $pct%"
        }
        fileTransfers.isNotEmpty() -> {
            if (s.isEn) "${fileTransfers.size} transfer records" else "共 ${fileTransfers.size} 条传输记录"
        }
        else -> {
            if (s.isEn) "Send files & view progress" else "传输文件与查看进度"
        }
    }

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .height(cardH)
            .clip(cardShape)
            .background(CcGlassCardBg)
            .border(0.75.dp, CcGlassCardRim, cardShape)
            .liquidPress(pressedScale = 0.985f, onClick = onOpenFiles)
            .padding(start = 13.dp, end = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Box(
            modifier = Modifier
                .size(32.dp)
                .clip(CircleShape)
                .background(Color(0x1AFFFFFF)),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                imageVector = Icons.Rounded.Folder,
                contentDescription = null,
                tint = CcText1,
                modifier = Modifier.size(16.dp),
            )
        }
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = s.fileSend,
                color = CcText1,
                fontSize = 13.sp,
                lineHeight = 15.sp,
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = subtitle,
                color = CcText3,
                fontSize = 10.5.sp,
                lineHeight = 13.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        Row(
            modifier = Modifier
                .height(30.dp)
                .clip(CircleShape)
                .background(CcWhiteActive)
                .liquidPress(pressedScale = 0.93f, onClick = onSendFiles)
                .padding(horizontal = 11.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            Icon(
                imageVector = Icons.Rounded.Upload,
                contentDescription = null,
                tint = CcInkDark,
                modifier = Modifier.size(13.dp),
            )
            Text(
                text = if (s.isEn) "Send" else "发文件",
                color = CcInkDark,
                fontSize = 11.5.sp,
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
            )
        }
        Icon(
            imageVector = Icons.AutoMirrored.Rounded.KeyboardArrowRight,
            contentDescription = null,
            tint = CcText3,
            modifier = Modifier.size(16.dp),
        )
    }
}

@Composable
private fun ControlCenterFilesPage(
    peerName: String,
    transfers: List<FileTransferSnapshot>,
    onSendFiles: () -> Unit,
    onCancel: (String) -> Unit,
    onRetry: (String) -> Unit,
    onBack: () -> Unit,
    onClose: () -> Unit,
) {
    val s = RcL10n.current
    var dismissedJobIds by remember { mutableStateOf<Set<String>>(emptySet()) }
    val visibleTransfers = remember(transfers, dismissedJobIds) {
        transfers.filterNot { it.jobId in dismissedJobIds }
    }

    Column(
        modifier = Modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        P2SubHeader(title = s.fileSend, onBack = onBack, onClose = onClose)

        Row(
            modifier = Modifier
                .fillMaxWidth()
                .height(38.dp)
                .clip(CircleShape)
                .background(CcWhiteActive)
                .liquidPress(pressedScale = 0.97f, onClick = onSendFiles),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally),
        ) {
            Icon(
                imageVector = Icons.Rounded.Upload,
                contentDescription = null,
                tint = CcInkDark,
                modifier = Modifier.size(15.dp),
            )
            Text(
                text = if (s.isEn) "Send Files" else "发文件",
                color = CcInkDark,
                fontSize = 13.sp,
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
            )
        }

        if (visibleTransfers.isEmpty()) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(18.dp))
                    .background(CcGlassCardBg)
                    .border(0.75.dp, CcGlassCardRim, RoundedCornerShape(18.dp))
                    .padding(vertical = 22.dp, horizontal = 14.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = s.fileEmpty,
                    color = CcText3,
                    fontSize = 12.sp,
                    textAlign = TextAlign.Center,
                )
            }
        } else {
            Column(
                modifier = Modifier.fillMaxWidth(),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                visibleTransfers.forEach { job ->
                    key(job.jobId) {
                        ControlCenterFileTransferRow(
                            job = job,
                            peerName = peerName,
                            onCancel = { onCancel(job.jobId) },
                            onRetry = { onRetry(job.jobId) },
                            onDismiss = if (!job.isActive) {
                                { dismissedJobIds = dismissedJobIds + job.jobId }
                            } else {
                                null
                            },
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun ControlCenterFileTransferRow(
    job: FileTransferSnapshot,
    peerName: String,
    onCancel: () -> Unit,
    onRetry: () -> Unit,
    onDismiss: (() -> Unit)?,
) {
    val s = RcL10n.current
    val statusText = when (job.phase) {
        "Preparing" -> s.filePreparing
        "Transferring" -> s.fileRunning
        "Reconnecting" -> s.fileReconnecting
        "Completed" -> s.fileComplete
        "Cancelled" -> s.fileCancelled
        "Failed" -> s.fileFailed
        else -> job.phase
    }
    val statusColor = when (job.phase) {
        "Reconnecting" -> CcWarn
        "Failed" -> CcDanger
        "Completed" -> CcGreen
        else -> CcText2
    }
    val detailText = when {
        job.phase == "Failed" && !job.errorMessage.isNullOrBlank() -> job.errorMessage
        job.progressLine.isNotBlank() -> job.progressLine
        else -> statusText
    }
    val itemShape = RoundedCornerShape(18.dp)

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(itemShape)
            .background(CcGlassCardBg)
            .border(0.75.dp, CcGlassCardRim, itemShape)
            .padding(horizontal = 12.dp, vertical = 10.dp),
        verticalArrangement = Arrangement.spacedBy(7.dp),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Box(
                modifier = Modifier
                    .size(32.dp)
                    .clip(CircleShape)
                    .background(Color(0x1AFFFFFF)),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = if (job.isReceive) Icons.Rounded.Download else Icons.Rounded.Upload,
                    contentDescription = null,
                    tint = CcText1,
                    modifier = Modifier.size(16.dp),
                )
            }
            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(2.dp),
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    Text(
                        text = job.title.ifBlank { s.fileSend },
                        color = CcText1,
                        fontSize = 12.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f),
                    )
                    Text(
                        text = statusText,
                        color = statusColor,
                        fontSize = 11.sp,
                        fontWeight = FontWeight.Medium,
                        maxLines = 1,
                    )
                }
                Text(
                    text = if (peerName.isNotBlank()) "$peerName · $detailText" else detailText,
                    color = if (job.phase == "Failed") CcDanger else CcText3,
                    fontSize = 11.sp,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            if (onDismiss != null) {
                Box(
                    modifier = Modifier
                        .size(24.dp)
                        .clip(CircleShape)
                        .background(Color(0x1AFFFFFF))
                        .border(0.75.dp, CcGlassCardRim, CircleShape)
                        .semantics { contentDescription = s.close }
                        .liquidPress(pressedScale = 0.88f, onClick = onDismiss),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Close,
                        contentDescription = null,
                        tint = CcText2,
                        modifier = Modifier.size(13.dp),
                    )
                }
            }
        }

        if (job.isActive || job.phase == "Completed") {
            val barColor = if (job.phase == "Reconnecting") CcWarn else CcWhiteActive
            if (job.isActive && job.bytesTotal <= 0L) {
                LinearProgressIndicator(
                    color = barColor,
                    trackColor = CcTrackDark,
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(4.dp)
                        .clip(CircleShape),
                )
            } else {
                LinearProgressIndicator(
                    progress = { job.progressFraction },
                    color = barColor,
                    trackColor = CcTrackDark,
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(4.dp)
                        .clip(CircleShape),
                )
            }
        }

        if (job.canCancel || job.canRetry) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.End),
            ) {
                if (job.canRetry) {
                    P2PillButton(label = s.fileRetry, primary = true, onClick = onRetry)
                }
                if (job.canCancel) {
                    P2PillButton(label = s.cancel, danger = true, onClick = onCancel)
                }
            }
        }
    }
}

@Composable
private fun ControlCenterTouchFeedbackPage(
    prefs: FeedbackPrefs,
    onUpdate: ((FeedbackPrefs) -> FeedbackPrefs) -> Unit,
    onReset: () -> Unit,
    onBack: () -> Unit,
    onClose: () -> Unit,
) {
    val s = RcL10n.current
    Column(modifier = Modifier.fillMaxWidth()) {
        P2SubHeader(title = s.secTouchFeedback, onBack = onBack, onClose = onClose)
        FeedbackMatrix(
            prefs = prefs,
            onUpdate = onUpdate,
            onReset = onReset,
            darkOverlay = true,
        )
    }
}

@Composable
private fun ControlCenterDisplayPage(
    state: RcUiState,
    canCreate: Boolean,
    onBack: () -> Unit,
    onClose: () -> Unit,
    onSelectMonitor: (Int) -> Unit,
    onCloseVirtualDisplay: (String) -> Unit,
    onSetMonitorDpi: (String, Int) -> Unit,
    onToggleRememberMonitorDpi: () -> Unit,
    onOpenCreateVirtualDisplay: () -> Unit,
) {
    val s = RcL10n.current
    Column(modifier = Modifier.fillMaxWidth()) {
        val monitors = state.monitors
        val currentIndex = state.currentMonitorIndex
        P2SubHeader(
            title = if (state.hostMac && state.vdriverStatus != VDRIVER_INSTALLED) s.fsNavDisplayTitleMac else s.fsNavDisplayTitle,
            onBack = onBack,
            onClose = onClose,
        )
        P2SectionLabel(s.fsAllDisplays)

        if (monitors.isEmpty()) {
            Text(
                text = s.vdNoDisplayTitle,
                color = CcText3,
                fontSize = 12.sp,
                modifier = Modifier.padding(vertical = 8.dp),
            )
        } else {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(18.dp))
                    .background(CcGlassCardBg)
                    .border(0.75.dp, CcGlassCardRim, RoundedCornerShape(18.dp))
                    .padding(horizontal = 12.dp, vertical = 4.dp),
            ) {
                monitors.forEachIndexed { i, m ->
                    if (i > 0) {
                        Box(
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(0.5.dp)
                                .background(CcHairline),
                        )
                    }
                    val isCurrent = i == currentIndex
                    val title = s.monitorTitle(monitors, i)
                    val kind = s.monitorKind(m.kind)
                    val spec = buildString {
                        append("${m.width}×${m.height} · ${m.hz} Hz${m.scaleLabel}")
                        if (m.isVirtual) {
                            append(" · ${s.monVirtual}")
                            if (kind.isNotEmpty()) append(" ($kind)")
                        }
                    }
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        Column(
                            modifier = Modifier
                                .weight(1f)
                                .clip(RoundedCornerShape(10.dp))
                                .clickable(
                                    interactionSource = remember { MutableInteractionSource() },
                                    indication = null,
                                ) { onSelectMonitor(i) },
                        ) {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                            ) {
                                Text(
                                    text = title,
                                    color = CcText1,
                                    fontSize = 13.sp,
                                    fontWeight = FontWeight.Medium,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                                if (isCurrent) {
                                    Text(
                                        text = "● ${s.fsCurrentBadge}",
                                        color = CcGreen,
                                        fontSize = 11.sp,
                                        fontWeight = FontWeight.Medium,
                                        maxLines = 1,
                                    )
                                }
                            }
                            Text(
                                text = spec,
                                color = CcText3,
                                fontSize = 11.sp,
                                style = TextStyle(fontFeatureSettings = "tnum"),
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.padding(top = 2.dp),
                            )
                        }

                        if (m.isVirtual && m.kind != VDISP_KIND_PERSISTENT && m.id.isNotEmpty()) {
                            P2PillButton(
                                label = s.fsRemove,
                                danger = true,
                                onClick = { onCloseVirtualDisplay(m.id) },
                            )
                        } else {
                            P2PillButton(
                                label = if (isCurrent) s.fsInUse else s.fsSwitch,
                                primary = isCurrent,
                                onClick = { onSelectMonitor(i) },
                            )
                        }
                    }
                }
            }
        }

        Spacer(modifier = Modifier.height(8.dp))
        if (state.dpiMonitor != null) {
            MonitorDpiRow(
                state = state,
                onSet = onSetMonitorDpi,
                onToggleRememberMonitorDpi = onToggleRememberMonitorDpi,
                darkSurface = true,
            )
            Spacer(modifier = Modifier.height(8.dp))
        }
        if (!state.hostMac || state.vdriverStatus == VDRIVER_INSTALLED) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(38.dp)
                    .clip(CircleShape)
                    .background(if (canCreate) CcWhiteActive else CcGlassCardBg)
                    .border(0.75.dp, if (canCreate) Color.Transparent else CcGlassCardRim, CircleShape)
                    .alpha(if (canCreate) 1f else 0.45f)
                    .then(
                        if (canCreate) {
                            Modifier.liquidPress(pressedScale = 0.97f, onClick = onOpenCreateVirtualDisplay)
                        } else {
                            Modifier
                        },
                    ),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = "＋ ${s.createVirtualDisplay}",
                    color = if (canCreate) CcInkDark else CcText1,
                    fontSize = 12.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                )
            }
        }
    }
}

@Composable
private fun ControlCenterQualityPage(
    state: RcUiState,
    liveStats: State<LiveStats>,
    onBack: () -> Unit,
    onClose: () -> Unit,
    onUpdateQuality: ((QualityPrefs) -> QualityPrefs) -> Unit,
) {
    val s = RcL10n.current
    val q = state.quality
    val stats = liveStats.value
    val showRouteOption = state.ownRelayCount > 0 || state.activeDevice?.hasSelfHostedRelay == true
    val pathLabel = when (stats.pathKind) {
        "direct" -> s.statusDirect
        "relay" -> s.statusRelay
        "public" -> if (s.isEn) "Trying direct" else "等待直连"
        else -> ""
    }

    val resOptions = remember(s) {
        listOf(
            0 to s.fsAuto,
            1 to s.fsNative,
            1440 to "1440p",
            1080 to "1080p",
            720 to "720p",
        )
    }
    val fpsOptions = remember(s) {
        listOf(
            0 to s.fsAuto,
            30 to "30",
            60 to "60",
            90 to "90",
            120 to "120",
            144 to "144",
        )
    }
    val brOptions = remember(s) {
        QualityPrefs.bitrateCapsMbps.map { mbps -> mbps to if (mbps == 0) s.fsAuto else "${mbps}M" }
    }
    val chromaOptions = remember(s) {
        listOf(
            0 to s.fsChromaSave,
            1 to s.fsChromaSharp,
        )
    }

    Column(modifier = Modifier.fillMaxWidth()) {
        P2SubHeader(title = s.fsNavQualityTitle, onBack = onBack, onClose = onClose)

        P2SectionLabel(s.fsResolution)
        P2SegmentedBar(
            options = resOptions,
            selectedValue = q.resPreset,
            onSelect = { v -> onUpdateQuality { it.copy(resPreset = v) } },
            modifier = Modifier.padding(bottom = 10.dp),
        )

        P2SectionLabel("${s.fsFps} (fps)")
        P2SegmentedBar(
            options = fpsOptions,
            selectedValue = q.fpsPreset,
            compactText = true,
            onSelect = { v -> onUpdateQuality { it.copy(fpsPreset = v) } },
            modifier = Modifier.padding(bottom = 10.dp),
        )

        P2SectionLabel(s.fsBitrateLimit)
        P2SegmentedBar(
            options = brOptions,
            selectedValue = q.mbpsPreset,
            compactText = true,
            onSelect = { v -> onUpdateQuality { it.copy(mbpsPreset = v) } },
            modifier = Modifier.padding(bottom = 4.dp),
        )

        P2MenuSep()

        P2SectionLabel(s.fsChromaTitle)
        P2SegmentedBar(
            options = chromaOptions,
            selectedValue = if (q.yuv444) 1 else 0,
            onSelect = { v -> onUpdateQuality { it.copy(yuv444 = v == 1) } },
            modifier = Modifier.padding(bottom = 6.dp),
        )

        if (showRouteOption) {
            P2ToggleRow(
                title = s.fsRelayOnlyTitle,
                subtitle = if (pathLabel.isNotEmpty()) {
                    "${s.fsRelayOnlySub} · ${if (s.isEn) "Now: $pathLabel" else "当前：$pathLabel"}"
                } else {
                    s.fsRelayOnlySub
                },
                checked = q.relayOnly,
                onCheckedChange = { on -> onUpdateQuality { it.copy(relayOnly = on) } },
            )
        }

        P2ToggleRow(
            title = s.fsShowStatsHudTitle,
            checked = q.showStatsHud,
            onCheckedChange = { on -> onUpdateQuality { it.copy(showStatsHud = on) } },
        )
    }
}

@Composable
private fun ControlCenterAudioPage(
    audio: AudioState,
    onBack: () -> Unit,
    onClose: () -> Unit,
    onSetLossless: (Boolean) -> Unit,
    onSetChannels: (Int) -> Unit,
) {
    val s = RcL10n.current
    val codecOptions = remember(s) {
        listOf(
            0 to s.fsAudioStd,
            1 to s.fsAudioLosslessShort,
        )
    }
    val channelOptions = remember(s) {
        listOf(
            2 to s.fsStereo,
            1 to s.fsMono,
        )
    }
    Column(modifier = Modifier.fillMaxWidth()) {
        P2SubHeader(title = s.fsAudioSubTitle, onBack = onBack, onClose = onClose)

        P2SectionLabel(s.fsAudioCodec)
        P2SegmentedBar(
            options = codecOptions,
            selectedValue = if (audio.lossless) 1 else 0,
            onSelect = { onSetLossless(it == 1) },
            modifier = Modifier.padding(bottom = 10.dp),
        )

        P2SectionLabel(s.fsAudioChannel)
        P2SegmentedBar(
            options = channelOptions,
            selectedValue = audio.channels,
            onSelect = { onSetChannels(it) },
        )
    }
}

@Composable
private fun ControlCenterGamepadPage(
    virtualGamepadOpen: Boolean,
    gamepadDriverStatus: Int,
    gamepadDriverError: String,
    layout: VirtualGamepadLayoutConfig,
    onBack: () -> Unit,
    onClose: () -> Unit,
    onToggleGamepad: (Boolean) -> Unit,
    onStartEditLayout: () -> Unit,
    onLayoutChange: (VirtualGamepadLayoutConfig) -> Unit,
    onInstallDriver: () -> Unit,
) {
    val s = RcL10n.current
    val context = LocalContext.current
    var lastPreviewMs by remember { mutableLongStateOf(0L) }

    Column(modifier = Modifier.fillMaxWidth()) {
        P2SubHeader(title = s.fsNavGamepadTitle, onBack = onBack, onClose = onClose)

        P2ToggleRow(
            title = s.fsShowGamepad,
            subtitle = s.fsShowGamepadSub,
            checked = virtualGamepadOpen,
            onCheckedChange = onToggleGamepad,
        )

        val lockForced = layout.pureGamepadMode
        P2ToggleRow(
            title = if (s.isEn) "Lock Touch (No Mouse)" else "防误触锁定（屏蔽鼠标）",
            subtitle = if (lockForced) {
                if (s.isEn) "Locked on in Pure Gamepad mode" else "纯手柄模式下强制开启，防止误触桌面"
            } else {
                if (s.isEn) "Block stray touches outside gamepad buttons" else "拦截空白区触摸，滑出按键也不会甩飞鼠标"
            },
            checked = layout.effectiveLockTouch,
            enabled = !lockForced,
            onCheckedChange = { next ->
                onLayoutChange(layout.copy(lockTouch = next))
            },
        )

        P2ToggleRow(
            title = if (s.isEn) "Pure Gamepad (Black Screen)" else "纯手柄模式（黑屏省电）",
            subtitle = if (s.isEn) "OLED black background, controls only" else "手机纯黑省电只显示按键，无线当手柄用",
            checked = layout.pureGamepadMode,
            onCheckedChange = { next ->
                onLayoutChange(layout.copy(pureGamepadMode = next))
                if (next && !virtualGamepadOpen) {
                    onToggleGamepad(true)
                }
            },
        )

        Spacer(modifier = Modifier.height(6.dp))
        P2ActionRow(
            title = s.fsEditGamepadLayout,
            trailingText = if (s.isEn) "Position · Size · Per-key feel ›" else "位置 · 大小 · 单键手感 ›",
            onClick = onStartEditLayout,
        )
        Spacer(modifier = Modifier.height(8.dp))

        val compact = LocalConfiguration.current.screenWidthDp < 560
        var sliderLayout by remember(compact, layout) { mutableStateOf(layout) }
        val alphaEdit = rememberSliderEdit(compact) { alpha ->
            sliderLayout = sliderLayout.withAlpha(alpha)
            onLayoutChange(sliderLayout)
        }
        val transparency = (1f - (alphaEdit.pending ?: layout.alpha)).coerceIn(0f, 1f)
        val transparencyPct = (transparency * 100f).roundToInt().coerceIn(0, 100)
        P2GamepadSliderRow(
            label = s.fsGpOpacity,
            valueText = "$transparencyPct%",
            fraction = transparency,
            onValueChangeFinished = alphaEdit::finish,
            onFractionChange = { f ->
                alphaEdit.preview(1f - f.coerceIn(0f, 1f))
            },
        )

        Spacer(modifier = Modifier.height(6.dp))

        val rumbleEdit = rememberSliderEdit(Unit) { strength ->
            sliderLayout = sliderLayout.withRumbleStrength(strength)
            onLayoutChange(sliderLayout)
        }
        val rumble = rumbleEdit.pending ?: layout.rumbleStrength
        LaunchedEffect(compact, rumble) {
            VirtualGamepadHaptics.setRumbleStrength(rumble)
            if (rumble <= 0f) VirtualGamepadHaptics.stopGameRumble(context)
        }
        val rumPct = (rumble * 100f).roundToInt().coerceIn(0, 100)
        P2GamepadSliderRow(
            label = s.fsGpGameRumble,
            valueText = if (rumPct == 0) (if (s.isEn) "Off" else "关") else "$rumPct%",
            fraction = rumble.coerceIn(0f, 1f),
            onValueChangeFinished = rumbleEdit::finish,
            onFractionChange = { f ->
                rumbleEdit.preview(f)
                VirtualGamepadHaptics.setRumbleStrength(f)
                if (f <= 0f) VirtualGamepadHaptics.stopGameRumble(context)
                val now = SystemClock.elapsedRealtime()
                if (f > 0.01f && now - lastPreviewMs >= 160L) {
                    lastPreviewMs = now
                    VirtualGamepadHaptics.playRumblePreview(context, f)
                }
            },
        )

        P2MenuSep()

        val driverSub = when (gamepadDriverStatus) {
            GDRIVER_INSTALLED -> s.fsGpDriverReadySub
            GDRIVER_NOT_INSTALLED -> s.fsGpDriverMissingSub
            GDRIVER_INSTALLING -> s.fsGpDriverInstallingSub
            GDRIVER_FAILED -> gamepadDriverError.ifBlank { s.fsGpDriverFailedSub }
            else -> s.fsGpDriverUnknownSub
        }
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = s.fsGpDriverTitle,
                    color = CcText1,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Medium,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    text = driverSub,
                    color = if (gamepadDriverStatus == GDRIVER_FAILED) CcDanger else CcText3,
                    fontSize = 11.sp,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.padding(top = 2.dp),
                )
            }
            when (gamepadDriverStatus) {
                GDRIVER_INSTALLED -> {
                    P2StatusBadge(text = s.fsGpDriverReadyBadge, accentGreen = true)
                }
                GDRIVER_NOT_INSTALLED -> {
                    P2PillButton(
                        label = s.btnInstallGamepadDriver,
                        primary = true,
                        onClick = onInstallDriver,
                    )
                }
                GDRIVER_INSTALLING -> {
                    Box(
                        modifier = Modifier
                            .height(28.dp)
                            .clip(CircleShape)
                            .background(CcGlassCardBg)
                            .border(0.75.dp, CcGlassCardRim, CircleShape)
                            .padding(horizontal = 12.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        CircularProgressIndicator(
                            color = CcText1,
                            strokeWidth = 2.dp,
                            modifier = Modifier.size(14.dp),
                        )
                    }
                }
                GDRIVER_FAILED -> {
                    P2PillButton(
                        label = s.retry,
                        danger = true,
                        onClick = onInstallDriver,
                    )
                }
                else -> {
                    P2StatusBadge(text = s.fsGpDriverOldBadge, accentGreen = false)
                }
            }
        }
    }
}

@Composable
private fun ControlCenterSecurityPage(
    state: RcUiState,
    onBack: () -> Unit,
    onClose: () -> Unit,
    onTogglePrivacyScreen: () -> Unit,
    onToggleAutoPrivacy: () -> Unit,
    onSetPrivacyOverlay: (Boolean) -> Unit,
    onToggleLockOnDisconnect: () -> Unit,
    onUnlockNow: () -> Unit,
    onSendCtrlAltDel: () -> Unit,
    onDisconnect: () -> Unit,
    onShowToast: (String) -> Unit,
) {
    val s = RcL10n.current
    val canTogglePrivacy = state.sessionPhase == SessionPhase.Connected &&
        state.privacyAllowed &&
        state.pendingPrivacy == null
    val lockForced = state.privacyScreen
    val canSwitchMode = state.privacyAllowed && !state.privacyScreen && state.pendingPrivacy == null
    val activeOverlay = if (state.hostLinux) true else if (state.privacyScreen) !state.privacyPhysical else state.vdisplayPref.privacyOverlay
    val privacySub = when {
        !state.privacyAllowed -> s.privacyNoPerm
        state.pendingPrivacy == true -> s.privacyStarting
        state.pendingPrivacy == false -> s.privacyStopping
        state.privacyScreen -> s.privacyOnDesc
        else -> s.privacyOffDesc
    }
    val cardShape = RoundedCornerShape(18.dp)

    Column(modifier = Modifier.fillMaxWidth()) {
        P2SubHeader(title = s.fsNavSecurityTitle, onBack = onBack, onClose = onClose)

        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(cardShape)
                .background(CcGlassCardBg)
                .border(0.75.dp, CcGlassCardRim, cardShape)
                .padding(horizontal = 12.dp, vertical = 4.dp),
        ) {
            P2ToggleRow(
                title = s.privacyScreen,
                subtitle = privacySub,
                checked = state.pendingPrivacy ?: state.privacyScreen,
                enabled = canTogglePrivacy,
                onCheckedChange = { onTogglePrivacyScreen() },
            )

            if (state.privacyNotice.isNotEmpty()) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(top = 2.dp, bottom = 6.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .background(CcDangerBg)
                        .border(0.75.dp, CcDangerRim, RoundedCornerShape(10.dp))
                        .padding(horizontal = 9.dp, vertical = 6.dp),
                ) {
                    Text(
                        text = state.privacyNotice,
                        color = CcDanger,
                        fontSize = 11.5.sp,
                        lineHeight = 15.sp,
                    )
                }
            }

            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(vertical = 2.dp)
                    .height(0.5.dp)
                    .background(CcHairline),
            )

            P2ToggleRow(
                title = s.privacyAutoEnable,
                subtitle = if (s.isEn) "Auto-enable privacy screen next time you connect" else "下次连入该主机时自动启用隐私屏",
                checked = state.vdisplayPref.autoPrivacy,
                enabled = state.privacyAllowed,
                onCheckedChange = { onToggleAutoPrivacy() },
            )

            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(vertical = 2.dp)
                    .height(0.5.dp)
                    .background(CcHairline),
            )

            P2ToggleRow(
                title = s.lockOnDisconnect,
                subtitle = when {
                    lockForced -> s.fsPrivacyForcedLockSub
                    state.hostMac -> s.fsLockOnDiscMacSub
                    else -> s.fsLockOnDiscNormalSub
                },
                checked = state.vdisplayPref.lockOnDisconnect || lockForced,
                enabled = state.privacyAllowed && !lockForced,
                lockedBadge = if (lockForced) s.fsPrivacyLockedBadge else null,
                onDisabledClick = if (lockForced) {
                    { onShowToast(s.fsPrivacyForcedLockSub) }
                } else {
                    null
                },
                onCheckedChange = { onToggleLockOnDisconnect() },
            )
        }

        if (!state.hostMac) {
            Spacer(modifier = Modifier.height(10.dp))

            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(cardShape)
                    .background(CcGlassCardBg)
                    .border(0.75.dp, CcGlassCardRim, cardShape)
                    .padding(horizontal = 12.dp, vertical = 10.dp),
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Text(
                        text = s.privacyModeLabel,
                        color = CcText1,
                        fontSize = 12.5.sp,
                        lineHeight = 16.sp,
                        fontWeight = FontWeight.Medium,
                        maxLines = 1,
                    )
                    if (state.privacyScreen) {
                        Row(
                            modifier = Modifier
                                .clip(CircleShape)
                                .background(Color(0x1AFFFFFF))
                                .border(0.5.dp, CcGlassCardRim, CircleShape)
                                .padding(horizontal = 7.dp, vertical = 2.5.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(3.dp),
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.Lock,
                                contentDescription = null,
                                tint = CcText2,
                                modifier = Modifier.size(10.dp),
                            )
                            Text(
                                text = s.privacyModeSwitchHint,
                                color = CcText2,
                                fontSize = 10.sp,
                                lineHeight = 12.sp,
                                fontWeight = FontWeight.Medium,
                                maxLines = 1,
                            )
                        }
                    }
                }

                Spacer(modifier = Modifier.height(8.dp))

                P2PrivacyModeSelector(
                    overlaySelected = activeOverlay,
                    overlayLabel = s.privacyModeOverlay,
                    physicalLabel = s.privacyModePhysical,
                    enabled = canSwitchMode,
                    physicalEnabled = !state.hostLinux,
                    onSelect = onSetPrivacyOverlay,
                    onDisabledClick = if (state.privacyScreen) {
                        { onShowToast(s.privacyModeSwitchHint) }
                    } else {
                        null
                    },
                )

                Spacer(modifier = Modifier.height(7.dp))

                AnimatedContent(
                    targetState = activeOverlay,
                    transitionSpec = { fadeIn(tween(140)) togetherWith fadeOut(tween(110)) },
                    label = "privacyModeDesc",
                ) { isOverlay ->
                    Text(
                        text = if (isOverlay) s.privacyModeOverlayDesc else s.privacyModePhysicalDesc,
                        color = CcText3,
                        fontSize = 10.5.sp,
                        lineHeight = 14.5.sp,
                        modifier = Modifier.padding(horizontal = 2.dp),
                    )
                }
            }
        }

        P2MenuSep(verticalPadding = 10.dp)

        if (state.remoteLocked && state.remoteCanUnlock) {
            val hasSaved = state.activeDevice?.id?.let { state.unlockVaultMeta.containsKey(it) } == true
            P2ActionRow(
                title = if (s.isEn) {
                    if (hasSaved) "Unlock Now" else "Unlock Screen"
                } else {
                    if (hasSaved) "一键解锁" else "解锁屏幕"
                },
                trailingText = if (s.isEn) {
                    "PIN / Password"
                } else {
                    if (hasSaved) "发送已存凭据" else "输入密码"
                },
                onClick = onUnlockNow,
            )
            Spacer(modifier = Modifier.height(7.dp))
        }
        if (state.hostMac) {
            P2ActionRow(
                title = s.fsForceQuitMac,
                trailingText = "⌥⌘Esc",
                onClick = onSendCtrlAltDel,
            )
        } else {
            P2ActionRow(
                title = s.fsSendCtrlAltDel,
                trailingText = s.fsSecurityScreenHint,
                onClick = onSendCtrlAltDel,
            )
        }
        Spacer(modifier = Modifier.height(7.dp))
        P2ActionRow(
            title = s.fsDisconnectRemote,
            danger = true,
            trailingIcon = Icons.Rounded.PowerSettingsNew,
            onClick = onDisconnect,
        )
    }
}

@Composable
private fun P2PrivacyModeSelector(
    overlaySelected: Boolean,
    overlayLabel: String,
    physicalLabel: String,
    enabled: Boolean,
    physicalEnabled: Boolean = true,
    onSelect: (Boolean) -> Unit,
    onDisabledClick: (() -> Unit)? = null,
) {
    val currentOnSelect by rememberUpdatedState(onSelect)
    val context = LocalContext.current
    val currentFeedbackPrefs by rememberUpdatedState(LocalFeedbackPrefs.current)
    val thumbPos by animateFloatAsState(
        targetValue = if (overlaySelected) 0f else 1f,
        animationSpec = spring(dampingRatio = 0.85f, stiffness = Spring.StiffnessMediumLow),
        label = "privacyModeThumb",
    )
    val pillShape = CircleShape

    BoxWithConstraints(
        modifier = Modifier
            .fillMaxWidth()
            .height(36.dp)
            .alpha(if (enabled) 1f else 0.52f)
            .clip(pillShape)
            .background(CcTrackDark)
            .border(0.75.dp, CcGlassCardRim, pillShape)
            .padding(3.dp),
    ) {
        val segW = maxWidth / 2
        Box(
            modifier = Modifier
                .offset { IntOffset((segW.toPx() * thumbPos).roundToInt(), 0) }
                .width(segW)
                .fillMaxHeight()
                .clip(pillShape)
                .background(CcWhiteActive),
        )
        Row(
            modifier = Modifier.fillMaxSize(),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            listOf(
                Triple(true, Icons.Rounded.VisibilityOff, overlayLabel),
                Triple(false, Icons.Rounded.DesktopAccessDisabled, physicalLabel),
            ).forEach { (isOverlay, icon, label) ->
                val selected = overlaySelected == isOverlay
                val optionAllowed = isOverlay || physicalEnabled
                val itemEnabled = enabled && optionAllowed
                val contentColor by animateColorAsState(
                    targetValue = when {
                        selected -> CcInkDark
                        !optionAllowed -> Color(0x47FFFFFF)
                        else -> CcText2
                    },
                    animationSpec = tween(150),
                    label = "privacyModeOptionColor",
                )
                Row(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxHeight()
                        .clickable(
                            enabled = itemEnabled || (!enabled && onDisabledClick != null),
                            interactionSource = remember { MutableInteractionSource() },
                            indication = null,
                        ) {
                            if (itemEnabled) {
                                if (!selected) {
                                    playTouchHaptic(context, currentFeedbackPrefs.uiHaptic)
                                    currentOnSelect(isOverlay)
                                }
                            } else if (!enabled) {
                                onDisabledClick?.invoke()
                            }
                        }
                        .padding(horizontal = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(5.dp, Alignment.CenterHorizontally),
                ) {
                    Icon(
                        imageVector = icon,
                        contentDescription = null,
                        tint = contentColor,
                        modifier = Modifier.size(14.dp),
                    )
                    Text(
                        text = label,
                        color = contentColor,
                        fontSize = 11.5.sp,
                        fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }
    }
}

@Composable
internal fun P2SubHeader(
    title: String,
    onBack: () -> Unit,
) {
    P2SubHeader(title = title, onBack = onBack, onClose = null)
}

@Composable
internal fun P2SubHeader(
    title: String,
    onBack: () -> Unit,
    onClose: (() -> Unit)?,
) {
    val s = RcL10n.current
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(bottom = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(
            modifier = Modifier
                .height(28.dp)
                .clip(CircleShape)
                .background(Color(0x1AFFFFFF))
                .border(0.75.dp, CcGlassCardRim, CircleShape)
                .liquidPress(pressedScale = 0.94f, onClick = onBack)
                .padding(start = 6.dp, end = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Icon(
                imageVector = Icons.AutoMirrored.Rounded.KeyboardArrowLeft,
                contentDescription = null,
                tint = CcText1,
                modifier = Modifier.size(15.dp),
            )
            Text(
                text = s.back,
                color = CcText1,
                fontSize = 12.sp,
                fontWeight = FontWeight.Medium,
                maxLines = 1,
            )
        }
        Text(
            text = title,
            color = CcText1,
            fontSize = 14.sp,
            fontWeight = FontWeight.SemiBold,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        if (onClose != null) {
            Box(
                modifier = Modifier
                    .size(28.dp)
                    .clip(CircleShape)
                    .background(Color(0x1FFFFFFF))
                    .border(0.75.dp, CcGlassCardRim, CircleShape)
                    .semantics { contentDescription = s.close }
                    .liquidPress(pressedScale = 0.9f, onClick = onClose),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = Icons.Rounded.Close,
                    contentDescription = null,
                    tint = CcText1,
                    modifier = Modifier.size(15.dp),
                )
            }
        }
    }
    P2MenuSep(verticalPadding = 0.dp)
    Spacer(modifier = Modifier.height(10.dp))
}

@Composable
internal fun P2SubHeaderLinkRow(
    left: String,
    right: String,
    onRightClick: () -> Unit,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 2.dp, vertical = 2.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Text(
            text = left,
            color = CcText3,
            fontSize = 11.5.sp,
            lineHeight = 14.sp,
            fontWeight = FontWeight.Normal,
            maxLines = 1,
        )
        Spacer(modifier = Modifier.weight(1f))
        Row(
            modifier = Modifier
                .clip(CircleShape)
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClick = onRightClick,
                )
                .padding(horizontal = 2.dp, vertical = 1.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Text(
                text = right,
                color = CcText2,
                fontSize = 11.5.sp,
                lineHeight = 14.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.widthIn(max = 176.dp),
            )
            Icon(
                imageVector = Icons.AutoMirrored.Rounded.KeyboardArrowRight,
                contentDescription = null,
                tint = CcText3,
                modifier = Modifier.size(14.dp),
            )
        }
    }
}

@Composable
internal fun P2SectionLabel(text: String) {
    Text(
        text = text,
        color = CcText3,
        fontSize = 11.5.sp,
        lineHeight = 14.sp,
        fontWeight = FontWeight.Medium,
        maxLines = 1,
        modifier = Modifier.padding(start = 2.dp, bottom = 5.dp),
    )
}

@Composable
internal fun P2MenuSep(verticalPadding: Dp = 6.dp) {
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = verticalPadding)
            .height(0.5.dp)
            .background(CcHairline),
    )
}

@Composable
internal fun P2ToggleRow(
    title: String,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
    subtitle: String? = null,
    enabled: Boolean = true,
    lockedBadge: String? = null,
    onDisabledClick: (() -> Unit)? = null,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .alpha(if (enabled || lockedBadge != null) 1f else 0.55f)
            .then(
                if (!enabled && onDisabledClick != null) {
                    Modifier.clickable(
                        interactionSource = remember { MutableInteractionSource() },
                        indication = null,
                        onClick = onDisabledClick,
                    )
                } else {
                    Modifier
                },
            )
            .padding(horizontal = 2.dp, vertical = 5.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Column(modifier = Modifier.weight(1f)) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Text(
                    text = title,
                    color = CcText1,
                    fontSize = 13.sp,
                    lineHeight = 16.sp,
                    fontWeight = FontWeight.Medium,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                if (lockedBadge != null) {
                    Row(
                        modifier = Modifier
                            .clip(CircleShape)
                            .background(Color(0x1AFFFFFF))
                            .padding(horizontal = 7.dp, vertical = 2.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(3.dp),
                    ) {
                        Icon(
                            imageVector = Icons.Rounded.Lock,
                            contentDescription = null,
                            tint = CcText2,
                            modifier = Modifier.size(10.dp),
                        )
                        Text(
                            text = lockedBadge,
                            color = CcText2,
                            fontSize = 10.sp,
                            lineHeight = 12.sp,
                            fontWeight = FontWeight.Medium,
                            maxLines = 1,
                        )
                    }
                }
            }
            if (!subtitle.isNullOrEmpty()) {
                Text(
                    text = subtitle,
                    color = CcText3,
                    fontSize = 10.5.sp,
                    lineHeight = 13.5.sp,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.padding(top = 1.dp),
                )
            }
        }
        P2Switch(
            checked = checked,
            enabled = enabled,
            onCheckedChange = onCheckedChange,
            onDisabledClick = onDisabledClick,
        )
    }
}

@Composable
internal fun P2ActionRow(
    title: String,
    trailingText: String? = null,
    trailingIcon: ImageVector? = null,
    danger: Boolean = false,
    onClick: () -> Unit,
) {
    val bg = if (danger) CcDangerBg else CcGlassCardBg
    val border = if (danger) CcDangerRim else CcGlassCardRim
    val contentColor = if (danger) CcDanger else CcText1

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .background(bg)
            .border(0.75.dp, border, RoundedCornerShape(14.dp))
            .liquidPress(pressedScale = 0.98f, onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Text(
            text = title,
            color = contentColor,
            fontSize = 12.5.sp,
            fontWeight = FontWeight.Medium,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        if (trailingText != null) {
            Text(
                text = trailingText,
                color = contentColor.copy(alpha = 0.62f),
                fontSize = 11.5.sp,
                maxLines = 1,
            )
        }
        if (trailingIcon != null) {
            Icon(
                imageVector = trailingIcon,
                contentDescription = null,
                tint = contentColor,
                modifier = Modifier.size(16.dp),
            )
        }
    }
}

@Composable
internal fun P2PillButton(
    label: String,
    primary: Boolean = false,
    danger: Boolean = false,
    onClick: () -> Unit,
) {
    val bg = when {
        primary -> CcWhiteActive
        danger -> CcDangerBg
        else -> CcGlassCardBg
    }
    val border = when {
        primary -> Color.Transparent
        danger -> CcDangerRim
        else -> CcGlassCardRim
    }
    val textColor = when {
        primary -> CcInkDark
        danger -> CcDanger
        else -> CcText1
    }
    Box(
        modifier = Modifier
            .height(28.dp)
            .clip(CircleShape)
            .background(bg)
            .border(0.75.dp, border, CircleShape)
            .liquidPress(pressedScale = 0.94f, onClick = onClick)
            .padding(horizontal = 11.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = label,
            color = textColor,
            fontSize = 11.5.sp,
            fontWeight = if (primary) FontWeight.SemiBold else FontWeight.Medium,
            maxLines = 1,
        )
    }
}

@Composable
internal fun P2StatusBadge(
    text: String,
    accentGreen: Boolean,
) {
    val bg = if (accentGreen) Color(0x1F38D862) else CcGlassCardBg
    val border = if (accentGreen) Color(0x4038D862) else CcGlassCardRim
    val color = if (accentGreen) CcGreen else CcText2
    Box(
        modifier = Modifier
            .height(26.dp)
            .clip(CircleShape)
            .background(bg)
            .border(0.75.dp, border, CircleShape)
            .padding(horizontal = 11.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = text,
            color = color,
            fontSize = 11.5.sp,
            fontWeight = FontWeight.Medium,
            maxLines = 1,
        )
    }
}

@Composable
private fun P2Switch(
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
    enabled: Boolean = true,
    onDisabledClick: (() -> Unit)? = null,
    modifier: Modifier = Modifier,
) {
    val context = LocalContext.current
    val currentFeedbackPrefs by rememberUpdatedState(LocalFeedbackPrefs.current)
    val trackW = 38.dp
    val trackH = 22.dp
    val pad = 2.dp
    val knobSize = 18.dp
    val track by animateColorAsState(
        targetValue = if (checked) CcWhiteActive else Color(0x26FFFFFF),
        animationSpec = tween(180),
        label = "p2SwitchTrack",
    )
    val rim by animateColorAsState(
        targetValue = if (checked) Color.Transparent else CcGlassCardRim,
        animationSpec = tween(180),
        label = "p2SwitchRim",
    )
    val knobColor by animateColorAsState(
        targetValue = if (checked) CcInkDark else Color(0xCCFFFFFF),
        animationSpec = tween(180),
        label = "p2SwitchKnobColor",
    )
    val knobX by animateDpAsState(
        targetValue = if (checked) trackW - pad * 2 - knobSize else 0.dp,
        animationSpec = spring(dampingRatio = 0.72f, stiffness = 460f),
        label = "p2SwitchKnobX",
    )
    Box(
        modifier = modifier
            .size(width = trackW, height = trackH)
            .alpha(if (enabled) 1f else 0.68f)
            .clip(CircleShape)
            .background(track)
            .border(0.75.dp, rim, CircleShape)
            .clickable(
                enabled = enabled || onDisabledClick != null,
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
            ) {
                if (enabled) {
                    playTouchHaptic(context, currentFeedbackPrefs.uiHaptic)
                    onCheckedChange(!checked)
                } else {
                    onDisabledClick?.invoke()
                }
            }
            .padding(pad),
    ) {
        Box(
            modifier = Modifier
                .offset(x = knobX)
                .size(knobSize)
                .clip(CircleShape)
                .background(knobColor),
        )
    }
}

@Composable
internal fun P2SegmentedBar(
    options: List<Pair<Int, String>>,
    selectedValue: Int,
    onSelect: (Int) -> Unit,
    compactText: Boolean = false,
    modifier: Modifier = Modifier,
) {
    if (options.isEmpty()) return
    val currentOnSelect by rememberUpdatedState(onSelect)
    val context = LocalContext.current
    val currentFeedbackPrefs by rememberUpdatedState(LocalFeedbackPrefs.current)
    val selectedIndex = options.indexOfFirst { it.first == selectedValue }.coerceAtLeast(0)
    val thumbPosState = animateFloatAsState(
        targetValue = selectedIndex.toFloat(),
        animationSpec = spring(dampingRatio = 0.85f, stiffness = Spring.StiffnessMediumLow),
        label = "p2SegThumb",
    )
    val pillShape = CircleShape
    BoxWithConstraints(
        modifier = modifier
            .fillMaxWidth()
            .height(34.dp)
            .clip(pillShape)
            .background(CcTrackDark)
            .border(0.75.dp, CcGlassCardRim, pillShape)
            .padding(3.dp),
    ) {
        val segW = maxWidth / options.size
        Box(
            modifier = Modifier
                .offset { IntOffset((segW.toPx() * thumbPosState.value).roundToInt(), 0) }
                .width(segW)
                .fillMaxHeight()
                .clip(pillShape)
                .background(CcWhiteActive),
        )
        Row(modifier = Modifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
            options.forEachIndexed { i, (value, label) ->
                key(value) {
                    val selected = i == selectedIndex
                    val showSep = i > 0 && i != selectedIndex && i - 1 != selectedIndex
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxHeight()
                            .clickable(
                                interactionSource = remember { MutableInteractionSource() },
                                indication = null,
                            ) {
                                if (!selected) {
                                    playTouchHaptic(context, currentFeedbackPrefs.uiHaptic)
                                    currentOnSelect(value)
                                }
                            }
                            .padding(horizontal = 3.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        if (showSep) {
                            Box(
                                modifier = Modifier
                                    .align(Alignment.CenterStart)
                                    .width(0.5.dp)
                                    .height(14.dp)
                                    .background(CcHairline),
                            )
                        }
                        Text(
                            text = label,
                            color = if (selected) CcInkDark else CcText2,
                            fontSize = if (compactText) 11.sp else 11.5.sp,
                            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
            }
        }
    }
}

internal class SliderEdit(private val commit: (Float) -> Unit) {
    private var closed = false
    var pending by mutableStateOf<Float?>(null)
        private set

    fun preview(value: Float) {
        if (!closed) pending = value
    }

    fun close() {
        closed = true
        finish()
    }

    fun finish() {
        val value = pending ?: return
        pending = null
        commit(value)
    }
}

@Composable
internal fun rememberSliderEdit(owner: Any, onCommit: (Float) -> Unit): SliderEdit = key(owner) {
    val latestCommit by rememberUpdatedState(onCommit)
    val edit = remember { SliderEdit { latestCommit(it) } }
    DisposableEffect(edit) { onDispose { edit.close() } }
    edit
}

@Composable
internal fun P2GamepadSliderRow(
    label: String,
    valueText: String,
    fraction: Float,
    onFractionChange: (Float) -> Unit,
    onValueChangeFinished: () -> Unit = {},
) {
    val currentOnFinish by rememberUpdatedState(onValueChangeFinished)
    val currentOnChange by rememberUpdatedState(onFractionChange)
    var dragging by remember { mutableStateOf(false) }

    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 2.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            Text(
                text = label,
                color = CcText3,
                fontSize = 11.5.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = valueText,
                color = CcText1,
                fontSize = 11.5.sp,
                fontWeight = FontWeight.SemiBold,
                style = TextStyle(fontFeatureSettings = "tnum"),
                maxLines = 1,
            )
        }
        P2Slider(
            fraction = fraction,
            dragging = dragging,
            accentColor = CcWhiteActive,
            onDragStart = { frac ->
                dragging = true
                currentOnChange(frac)
            },
            onDragMove = { frac, _ ->
                currentOnChange(frac)
            },
            onDragEnd = { frac ->
                dragging = false
                currentOnChange(frac)
                currentOnFinish()
            },
            modifier = Modifier.fillMaxWidth(),
        )
    }
}

/**
 * Pill-bar slider for secondary pages: full pill track, rounded pill fill, NO circular knob.
 */
@Composable
internal fun P2Slider(
    fraction: Float,
    dragging: Boolean,
    accentColor: Color,
    onDragStart: (Float) -> Unit,
    onDragMove: (Float, Boolean) -> Unit,
    onDragEnd: (Float) -> Unit,
    modifier: Modifier = Modifier,
    trackColor: Color = CcTrackDark,
) {
    val currentOnStart by rememberUpdatedState(onDragStart)
    val currentOnMove by rememberUpdatedState(onDragMove)
    val currentOnEnd by rememberUpdatedState(onDragEnd)

    BoxWithConstraints(
        modifier = modifier
            .height(26.dp)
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
                    var lastPct = (lastFrac * 100f).roundToInt().coerceIn(0, 100)

                    while (true) {
                        val event = awaitPointerEvent()
                        val change = event.changes.firstOrNull { it.id == down.id } ?: break
                        if (change.isConsumed) return@awaitEachGesture
                        if (!change.pressed) {
                            change.consume()
                            lastFrac = xToFraction(change.position.x)
                            currentOnStart(lastFrac)
                            currentOnEnd(lastFrac)
                            return@awaitEachGesture
                        }
                        val delta = change.position - down.position
                        val absX = abs(delta.x)
                        val absY = abs(delta.y)
                        if (absX >= touchSlop || absY >= touchSlop) {
                            if (absX > absY * 1.2f) {
                                claimed = true
                                change.consume()
                                lastFrac = xToFraction(change.position.x)
                                lastPct = (lastFrac * 100f).roundToInt().coerceIn(0, 100)
                                currentOnStart(lastFrac)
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
                            if (change.positionChange() != androidx.compose.ui.geometry.Offset.Zero) {
                                change.consume()
                                lastFrac = xToFraction(change.position.x)
                                val pct = (lastFrac * 100f).roundToInt().coerceIn(0, 100)
                                val changed = pct != lastPct
                                lastPct = pct
                                currentOnMove(lastFrac, changed)
                            }
                        }
                    } finally {
                        currentOnEnd(lastFrac)
                    }
                }
            },
        contentAlignment = Alignment.CenterStart,
    ) {
        val clamped = fraction.coerceIn(0f, 1f)
        val barH = if (dragging) 12.dp else 10.dp

        Canvas(
            modifier = Modifier
                .fillMaxWidth()
                .height(barH)
                .clip(CircleShape)
                .border(0.5.dp, CcGlassCardRim, CircleShape)
                .align(Alignment.Center),
        ) {
            val r = size.height / 2f
            drawRoundRect(
                color = trackColor,
                cornerRadius = CornerRadius(r, r),
                size = size,
            )
            if (clamped > 0.001f) {
                val fillW = (size.width * clamped).coerceIn(size.height, size.width)
                drawRoundRect(
                    color = accentColor,
                    cornerRadius = CornerRadius(r, r),
                    size = Size(fillW, size.height),
                )
            }
        }
    }
}
