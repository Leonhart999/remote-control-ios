package com.rc.android.ui

import android.app.Activity
import android.app.DownloadManager
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.net.Uri
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.Settings
import java.io.File
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.InsertDriveFile
import androidx.compose.material.icons.automirrored.rounded.KeyboardArrowRight
import androidx.compose.material.icons.rounded.Close
import androidx.compose.material.icons.rounded.Link
import androidx.compose.material.icons.rounded.TextFields
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import kotlinx.coroutines.flow.StateFlow
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.viewmodel.compose.viewModel
import com.rc.android.model.DeviceItem
import com.rc.android.state.FileTransferSnapshot
import com.rc.android.state.RcViewModel
import com.rc.android.state.ReceivedText
import com.rc.android.state.fileMime
import com.rc.android.state.validTransferText
import kotlinx.coroutines.delay

@Composable
internal fun BoxScope.SendTextDialog(
    targetName: String?,
    backdrop: GlassBackdrop? = null,
    onSend: (String) -> Boolean,
    onDismiss: () -> Unit,
) {
    val c = RcThemeColors.current
    val zh = LocalUiChinese.current
    val open = targetName != null
    var displayName by remember { mutableStateOf("") }
    if (targetName != null) {
        displayName = targetName
    }
    var draft by remember { mutableStateOf("") }
    var fieldFocused by remember { mutableStateOf(false) }
    val valid = remember(draft) { validTransferText(draft) }
    val invalid = draft.isNotBlank() && !valid
    val focus = remember { FocusRequester() }
    val windowInfo = LocalWindowInfo.current
    val keyboard = LocalSoftwareKeyboardController.current
    var focusRequestedForTarget by remember(targetName) { mutableStateOf(false) }

    LaunchedEffect(targetName) {
        if (targetName != null) {
            draft = ""
            fieldFocused = false
        }
    }

    LaunchedEffect(targetName, windowInfo.isWindowFocused) {
        if (targetName != null && !focusRequestedForTarget && windowInfo.isWindowFocused) {
            focusRequestedForTarget = true
            withFrameNanos { }
            runCatching { focus.requestFocus() }
            keyboard?.show()
        }
    }

    val closeSheet = {
        keyboard?.hide()
        onDismiss()
    }

    AnimatedVisibility(
        visible = open,
        enter = fadeIn(tween(180)),
        exit = fadeOut(tween(160)),
        modifier = Modifier.fillMaxSize(),
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(c.sheetBackdrop)
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClick = closeSheet,
                ),
        )
    }

    AnimatedVisibility(
        visible = open,
        enter = slideInVertically(
            initialOffsetY = { it / 2 },
            animationSpec = spring(
                dampingRatio = Spring.DampingRatioNoBouncy,
                stiffness = Spring.StiffnessMediumLow,
            ),
        ) + fadeIn(tween(180)),
        exit = slideOutVertically(
            targetOffsetY = { it / 2 },
            animationSpec = tween(160),
        ) + fadeOut(tween(140)),
        modifier = Modifier
            .align(Alignment.BottomCenter)
            .navigationBarsPadding()
            .imePadding()
            .padding(horizontal = 12.dp, vertical = 14.dp),
    ) {
        LiquidGlassSheetContent(
            title = MobileUiStrings.filesTextSendTo(zh, displayName),
            onDismiss = closeSheet,
            backdrop = backdrop,
        ) {
            val fieldShape = RoundedCornerShape(14.dp)
            val borderWidth = if (invalid || fieldFocused) 1.5.dp else 0.8.dp
            val borderColor = when {
                invalid -> c.red
                fieldFocused -> c.accent
                else -> c.separator
            }
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(fieldShape)
                    .background(c.bgField)
                    .border(borderWidth, borderColor, fieldShape)
                    .clickable(
                        interactionSource = remember { MutableInteractionSource() },
                        indication = null,
                    ) {
                        runCatching { focus.requestFocus() }
                        keyboard?.show()
                    }
                    .padding(horizontal = 14.dp, vertical = 12.dp),
            ) {
                if (draft.isEmpty()) {
                    Text(
                        text = MobileUiStrings.filesTextInputPlaceholder(zh),
                        color = c.label3,
                        fontSize = 15.sp,
                        lineHeight = 21.sp,
                    )
                }
                BasicTextField(
                    value = draft,
                    onValueChange = { draft = it },
                    minLines = 3,
                    maxLines = 6,
                    textStyle = TextStyle(
                        color = c.label,
                        fontSize = 15.sp,
                        lineHeight = 21.sp,
                    ),
                    cursorBrush = SolidColor(c.accent),
                    modifier = Modifier
                        .fillMaxWidth()
                        .focusRequester(focus)
                        .onFocusChanged { fieldFocused = it.isFocused },
                )
            }

            if (invalid) {
                Text(
                    text = MobileUiStrings.filesTextInvalid(zh),
                    color = c.redText,
                    fontSize = 12.5.sp,
                    modifier = Modifier.padding(horizontal = 4.dp),
                )
            }

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                LiquidSheetButton(
                    text = MobileUiStrings.commonCancel(zh),
                    onClick = closeSheet,
                    primary = false,
                    modifier = Modifier.weight(1f),
                )
                LiquidSheetButton(
                    text = MobileUiStrings.filesTextSend(zh),
                    onClick = {
                        if (onSend(draft)) {
                            keyboard?.hide()
                            onDismiss()
                        }
                    },
                    primary = true,
                    enabled = valid,
                    modifier = Modifier.weight(1f),
                )
            }
        }
    }
}

@Composable
internal fun BoxScope.TextPreviewSheet(
    item: ReceivedText?,
    devices: StateFlow<List<DeviceItem>>,
    darkOverlay: Boolean = false,
    onCopy: (ReceivedText) -> Unit,
    onOpenLink: (ReceivedText) -> Unit,
    onDismiss: () -> Unit,
) {
    val c = RcThemeColors.current
    val zh = LocalUiChinese.current
    val palette = if (darkOverlay) DarkRcPalette else c
    val open = item != null
    var lastItem by remember { mutableStateOf<ReceivedText?>(null) }
    if (item != null) {
        lastItem = item
    }

    BackHandler(enabled = open, onBack = onDismiss)

    AnimatedVisibility(
        visible = open,
        enter = fadeIn(tween(180)),
        exit = fadeOut(tween(150)),
        modifier = Modifier.fillMaxSize(),
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(if (darkOverlay) Color(0x8F000000) else c.sheetBackdrop)
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClick = onDismiss,
                ),
        )
    }

    AnimatedVisibility(
        visible = open,
        enter = fadeIn(tween(180)) + scaleIn(
            initialScale = 0.94f,
            animationSpec = spring(
                dampingRatio = Spring.DampingRatioNoBouncy,
                stiffness = Spring.StiffnessMediumLow,
            ),
        ),
        exit = fadeOut(tween(140)) + scaleOut(targetScale = 0.96f, animationSpec = tween(140)),
        modifier = Modifier
            .align(Alignment.Center)
            .statusBarsPadding()
            .navigationBarsPadding()
            .padding(horizontal = 18.dp, vertical = 16.dp),
    ) {
        val current = lastItem ?: return@AnimatedVisibility
        val name = devices.collectAsState().value.firstOrNull { it.id == current.peer }?.name ?: current.peer.take(8)
        CompositionLocalProvider(LocalRcColors provides palette) {
            GlassModalSurface(
                cornerRadius = 24.dp,
                darkOverlay = darkOverlay,
                elevation = 24.dp,
                modifier = Modifier
                    .widthIn(max = 460.dp)
                    .fillMaxWidth()
                    .clickable(
                        interactionSource = remember { MutableInteractionSource() },
                        indication = null,
                    ) {},
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 18.dp, vertical = 18.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp),
                ) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        LiquidIconTile(
                            icon = if (current.isLink) Icons.Rounded.Link else Icons.Rounded.TextFields,
                            tint = palette.label,
                            size = 38.dp,
                            cornerRadius = 11.dp,
                        )
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = MobileUiStrings.filesTextFrom(zh, name),
                                color = palette.label,
                                fontSize = 16.5.sp,
                                fontWeight = FontWeight.Bold,
                                letterSpacing = (-0.2).sp,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                            Text(
                                text = MobileUiStrings.filesTextPreviewTitle(zh),
                                color = palette.label2,
                                fontSize = 12.sp,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                        Box(
                            modifier = Modifier
                                .size(30.dp)
                                .clip(CircleShape)
                                .background(palette.bgField)
                                .liquidPress(pressedScale = 0.9f, onClick = onDismiss),
                            contentAlignment = Alignment.Center,
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.Close,
                                contentDescription = MobileUiStrings.commonClose(zh),
                                tint = palette.label2,
                                modifier = Modifier.size(15.dp),
                            )
                        }
                    }

                    val wellShape = RoundedCornerShape(14.dp)
                    val wellBg = if (darkOverlay) Color(0x22FFFFFF) else palette.bgField
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(min = 64.dp, max = 220.dp)
                            .clip(wellShape)
                            .background(wellBg)
                            .border(0.6.dp, palette.separator, wellShape)
                            .verticalScroll(rememberScrollState())
                            .padding(14.dp),
                    ) {
                        SelectionContainer {
                            Text(
                                text = current.text,
                                color = palette.label,
                                fontSize = 14.5.sp,
                                lineHeight = 21.sp,
                            )
                        }
                    }

                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        if (current.isLink) {
                            LiquidSheetButton(
                                text = MobileUiStrings.settingsCopyBtn(zh),
                                onClick = { onCopy(current) },
                                primary = false,
                                darkOverlay = darkOverlay,
                                modifier = Modifier.weight(1f),
                            )
                            LiquidSheetButton(
                                text = MobileUiStrings.filesTextOpenLink(zh),
                                onClick = { onOpenLink(current) },
                                primary = true,
                                darkOverlay = darkOverlay,
                                modifier = Modifier.weight(1f),
                            )
                        } else {
                            LiquidSheetButton(
                                text = MobileUiStrings.commonClose(zh),
                                onClick = onDismiss,
                                primary = false,
                                darkOverlay = darkOverlay,
                                modifier = Modifier.weight(1f),
                            )
                            LiquidSheetButton(
                                text = MobileUiStrings.settingsCopyBtn(zh),
                                onClick = { onCopy(current) },
                                primary = true,
                                darkOverlay = darkOverlay,
                                modifier = Modifier.weight(1f),
                            )
                        }
                    }
                }
            }
        }
    }
}

internal fun openTransferDirectory(
    ctx: Context,
    zh: Boolean,
    onError: (String) -> Unit,
) {
    runCatching {
        File(
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
            "RemoteControl",
        ).mkdirs()
    }
    val newTaskFlag = if (ctx is Activity) 0 else Intent.FLAG_ACTIVITY_NEW_TASK
    val candidates = listOf(
        Intent(Intent.ACTION_VIEW).apply {
            val uri = DocumentsContract.buildDocumentUri(
                "com.android.externalstorage.documents",
                "primary:Download/RemoteControl",
            )
            setDataAndType(uri, DocumentsContract.Document.MIME_TYPE_DIR)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or newTaskFlag)
        },
        Intent(Intent.ACTION_VIEW).apply {
            val uri = DocumentsContract.buildDocumentUri(
                "com.android.externalstorage.documents",
                "primary:Download",
            )
            setDataAndType(uri, DocumentsContract.Document.MIME_TYPE_DIR)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or newTaskFlag)
        },
        Intent(DownloadManager.ACTION_VIEW_DOWNLOADS).apply {
            if (newTaskFlag != 0) addFlags(newTaskFlag)
        },
    )
    for (intent in candidates) {
        try {
            ctx.startActivity(intent)
            return
        } catch (_: ActivityNotFoundException) {
            // Try next fallback.
        } catch (_: SecurityException) {
            // Try next fallback.
        }
    }
    onError(MobileUiStrings.filesFileOpenDirFailed(zh))
}

@Composable
internal fun HubFileTransferStrip(
    transfers: List<FileTransferSnapshot>,
    onCancel: (String) -> Unit,
    onRetry: (String) -> Unit,
    onDismiss: (String) -> Unit,
    onClearFinished: () -> Unit,
    onOpenDir: (() -> Unit)? = null,
    modifier: Modifier = Modifier,
) {
    if (transfers.isEmpty()) return
    val c = RcThemeColors.current
    val zh = LocalUiChinese.current
    val shape = RoundedCornerShape(13.dp)
    val bgColor = if (c.isDark) Color(0x0DFFFFFF) else Color(0x6BFFFFFF)
    val borderColor = if (c.isDark) Color(0x1AFFFFFF) else Color(0x14000000)
    val dividerColor = if (c.isDark) Color(0x12FFFFFF) else Color(0x10000000)
    val primaryInk = if (c.isDark) Color(0xCCFFFFFF) else Color(0xCC1D1D1F)
    val secondaryInk = if (c.isDark) Color(0x88FFFFFF) else Color(0x883C3C43)
    val finishedCount = remember(transfers) { transfers.count { it.isTerminal } }

    Column(
        modifier = modifier
            .fillMaxWidth()
            .clip(shape)
            .background(bgColor)
            .border(width = 0.5.dp, color = borderColor, shape = shape),
    ) {
        if (finishedCount >= 2) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 12.dp, vertical = 5.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Text(
                    text = if (!zh) "${transfers.size} transfers" else "${transfers.size} 项传输",
                    color = secondaryInk,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Medium,
                    maxLines = 1,
                )
                Text(
                    text = MobileUiStrings.kbmPickerClear(zh),
                    color = primaryInk,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Medium,
                    maxLines = 1,
                    modifier = Modifier
                        .clip(RoundedCornerShape(6.dp))
                        .liquidPress(pressedScale = 0.92f, onClick = onClearFinished)
                        .padding(horizontal = 6.dp, vertical = 2.dp),
                )
            }
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(0.5.dp)
                    .background(dividerColor),
            )
        }

        transfers.forEachIndexed { idx, job ->
            if (idx > 0) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 12.dp)
                        .height(0.5.dp)
                        .background(dividerColor),
                )
            }
            CompactFileTransferRow(
                job = job,
                isDark = c.isDark,
                primaryInk = primaryInk,
                secondaryInk = secondaryInk,
                onCancel = { onCancel(job.jobId) },
                onRetry = { onRetry(job.jobId) },
                onDismiss = { onDismiss(job.jobId) },
                onOpenDir = onOpenDir,
            )
        }
    }
}

@Composable
private fun CompactFileTransferRow(
    job: FileTransferSnapshot,
    isDark: Boolean,
    primaryInk: Color,
    secondaryInk: Color,
    onCancel: () -> Unit,
    onRetry: () -> Unit,
    onDismiss: () -> Unit,
    onOpenDir: (() -> Unit)? = null,
) {
    val zh = LocalUiChinese.current
    val pct = (job.progressFraction * 100f).toInt().coerceIn(0, 100)
    val statusText = when (job.phase) {
        "Preparing" -> MobileUiStrings.filesFilePreparing(zh)
        "Transferring" -> if (job.bytesTotal > 0L) "$pct%" else MobileUiStrings.filesFileRunning(zh)
        "Reconnecting" -> MobileUiStrings.filesFileReconnecting(zh)
        "Received" -> if (zh) "已接收" else "Received"
        "Completed" -> when {
            job.isReceive && !zh -> "Received"
            job.isReceive -> "已接收"
            !zh -> "Sent"
            else -> "已发送"
        }
        "Cancelled" -> MobileUiStrings.filesFileCancelled(zh)
        "Failed" -> MobileUiStrings.filesFailed(zh)
        else -> job.phase
    }
    val greenDot = if (isDark) Color(0xBF30D158) else Color(0xBF248A3D)
    val redTint = if (isDark) Color(0xCCFF6961) else Color(0xCCD70015)
    val warnTint = if (isDark) Color(0xCCFF9F0A) else Color(0xCCB86800)
    val dotColor = when (job.phase) {
        "Completed" -> greenDot
        "Failed" -> redTint
        "Reconnecting" -> warnTint
        else -> secondaryInk
    }
    val statusColor = when (job.phase) {
        "Failed" -> redTint
        "Reconnecting" -> warnTint
        else -> secondaryInk
    }

    val showProgressLine = job.isActive && job.progressLine.isNotBlank()

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 12.dp, vertical = 7.dp),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Box(
                modifier = Modifier
                    .size(5.dp)
                    .clip(CircleShape)
                    .background(dotColor),
            )
            Text(
                text = job.title.ifBlank { MobileUiStrings.sessionCcFiles(zh) },
                color = primaryInk,
                fontSize = 12.sp,
                fontWeight = FontWeight.Medium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f),
            )
            if (!(showProgressLine && job.phase == "Transferring")) {
                Text(
                    text = statusText,
                    color = statusColor,
                    style = TextStyle(
                        fontSize = 11.sp,
                        fontWeight = FontWeight.Normal,
                        fontFeatureSettings = "tnum",
                    ),
                    maxLines = 1,
                )
            }
            if (job.isReceive && job.phase == "Completed" && onOpenDir != null) {
                Text(
                    text = MobileUiStrings.filesFileOpenDir(zh),
                    color = primaryInk,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Medium,
                    maxLines = 1,
                    modifier = Modifier
                        .clip(RoundedCornerShape(6.dp))
                        .liquidPress(pressedScale = 0.9f, onClick = onOpenDir)
                        .padding(horizontal = 4.dp, vertical = 2.dp),
                )
            }
            if (job.canRetry) {
                Text(
                    text = MobileUiStrings.commonRetry(zh),
                    color = primaryInk,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Medium,
                    maxLines = 1,
                    modifier = Modifier
                        .clip(RoundedCornerShape(6.dp))
                        .liquidPress(pressedScale = 0.9f, onClick = onRetry)
                        .padding(horizontal = 4.dp, vertical = 2.dp),
                )
            }
            if (job.isTerminal || job.canCancel) {
                Box(
                    modifier = Modifier
                        .size(24.dp)
                        .clip(CircleShape)
                        .liquidPress(
                            pressedScale = 0.86f,
                            onClick = if (job.isTerminal) onDismiss else onCancel,
                        ),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(
                        imageVector = Icons.Rounded.Close,
                        contentDescription = if (job.isTerminal) MobileUiStrings.commonClose(zh) else MobileUiStrings.commonCancel(zh),
                        tint = secondaryInk,
                        modifier = Modifier.size(13.dp),
                    )
                }
            }
        }
        if (job.isActive) {
            if (showProgressLine) {
                Spacer(Modifier.height(2.dp))
                Text(
                    text = job.progressLine,
                    color = secondaryInk,
                    style = TextStyle(
                        fontSize = 10.5.sp,
                        fontWeight = FontWeight.Normal,
                        fontFeatureSettings = "tnum",
                    ),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            Spacer(Modifier.height(5.dp))
            val trackColor = if (isDark) Color(0x1AFFFFFF) else Color(0x14000000)
            val barColor = if (job.phase == "Reconnecting") {
                warnTint
            } else if (isDark) {
                Color(0x99FFFFFF)
            } else {
                Color(0x881D1D1F)
            }
            if (job.bytesTotal <= 0L) {
                LinearProgressIndicator(
                    color = barColor,
                    trackColor = trackColor,
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(2.dp)
                        .clip(CircleShape),
                )
            } else {
                LinearProgressIndicator(
                    progress = { job.progressFraction },
                    color = barColor,
                    trackColor = trackColor,
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(2.dp)
                        .clip(CircleShape),
                )
            }
        }
    }
}

@Composable
internal fun BoxScope.FileShareTarget(
    vm: RcViewModel,
    darkOverlay: Boolean = false,
    backdrop: GlassBackdrop? = null,
) {
    val c = RcThemeColors.current
    val zh = LocalUiChinese.current
    val ctx = LocalContext.current
    val palette = if (darkOverlay) DarkRcPalette else c
    val shared = vm.sharedItems.collectAsState().value
    var scanning by remember(shared) { mutableStateOf(true) }
    val open = shared != null
    val dismiss = { vm.sharedItems.value = null }

    BackHandler(enabled = open, onBack = dismiss)

    val isLandscape = LocalConfiguration.current.orientation == Configuration.ORIENTATION_LANDSCAPE
    val centeredModal = isLandscape || darkOverlay

    AnimatedVisibility(
        visible = open,
        enter = fadeIn(tween(180)),
        exit = fadeOut(tween(150)),
        modifier = Modifier.fillMaxSize(),
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(if (darkOverlay) Color(0x8F000000) else c.sheetBackdrop)
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClick = dismiss,
                ),
        )
    }

    val shareBody: @Composable () -> Unit = {
        val current = shared
        if (current != null) {
            val ui by vm.ui.collectAsState()
            val devices by vm.devices.collectAsState()
            val computers = remember(devices) {
                devices.filter { it.isOnline && it.form !in listOf("phone", "tablet") }
            }
            val ready = ui.localDeviceId.isNotEmpty()
            // Startup and foreground already request a scan. Empty scans don't emit a devices callback.
            LaunchedEffect(current, ready, scanning) {
                if (ready && scanning) {
                    delay(1500)
                    scanning = false
                }
            }
            CompositionLocalProvider(LocalRcColors provides palette) {
                Column(
                    modifier = Modifier.fillMaxWidth(),
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    current.text?.takeIf { it.isNotBlank() }?.let { sharedText ->
                        val wellShape = RoundedCornerShape(14.dp)
                        val wellBg = if (darkOverlay) Color(0x22FFFFFF) else palette.bgField
                        Box(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(wellShape)
                                .background(wellBg)
                                .border(0.6.dp, palette.separator, wellShape)
                                .padding(horizontal = 14.dp, vertical = 10.dp),
                        ) {
                            Text(
                                text = sharedText,
                                color = palette.label,
                                fontSize = 13.5.sp,
                                lineHeight = 19.sp,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }

                    if (computers.isNotEmpty()) {
                        Text(
                            text = MobileUiStrings.filesFileChooseDeviceHint(zh),
                            color = palette.label2,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Medium,
                            modifier = Modifier.padding(horizontal = 4.dp),
                        )
                    }

                    LiquidGlassGroup(cornerRadius = 18.dp) {
                        if (computers.isEmpty()) {
                            Box(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(horizontal = 16.dp, vertical = 20.dp),
                                contentAlignment = Alignment.Center,
                            ) {
                                when {
                                    ui.initError != null -> Text(
                                        text = MobileUiStrings.devicesInitFailedPrefix(zh) + ui.initError,
                                        color = palette.redText,
                                        fontSize = 13.sp,
                                    )
                                    scanning -> Row(
                                        horizontalArrangement = Arrangement.Center,
                                        verticalAlignment = Alignment.CenterVertically,
                                    ) {
                                        StatusDot(color = palette.label2, breathing = true, size = 7.dp)
                                        Spacer(Modifier.width(10.dp))
                                        Text(
                                            text = MobileUiStrings.devicesScanningLanEmpty(zh),
                                            color = palette.label2,
                                            fontSize = 13.5.sp,
                                        )
                                    }
                                    else -> Text(
                                        text = MobileUiStrings.filesFileOffline(zh),
                                        color = palette.label2,
                                        fontSize = 13.5.sp,
                                    )
                                }
                            }
                        } else {
                            Column(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .heightIn(max = if (isLandscape) 180.dp else 280.dp)
                                    .verticalScroll(rememberScrollState()),
                            ) {
                                computers.forEachIndexed { idx, device ->
                                    Row(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .liquidPress(pressedScale = 0.985f) {
                                                if (current.text != null) {
                                                    vm.sendText(device.id, current.text)
                                                } else {
                                                    vm.sendFiles(device.id, current.files)
                                                }
                                                dismiss()
                                            }
                                            .padding(horizontal = 14.dp, vertical = 11.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                                    ) {
                                        DeviceFormIcon(
                                            form = device.form,
                                            offline = false,
                                            asking = false,
                                            remembered = device.remembered,
                                        )
                                        Column(modifier = Modifier.weight(1f)) {
                                            Text(
                                                text = device.name,
                                                color = palette.label,
                                                fontSize = 15.sp,
                                                fontWeight = FontWeight.SemiBold,
                                                maxLines = 1,
                                                overflow = TextOverflow.Ellipsis,
                                            )
                                            Text(
                                                text = device.shortId,
                                                color = palette.label2,
                                                fontSize = 12.sp,
                                                fontFamily = FontFamily.Monospace,
                                                maxLines = 1,
                                                overflow = TextOverflow.Ellipsis,
                                            )
                                        }
                                        Icon(
                                            imageVector = Icons.AutoMirrored.Rounded.KeyboardArrowRight,
                                            contentDescription = null,
                                            tint = palette.label3,
                                            modifier = Modifier.size(18.dp),
                                        )
                                    }
                                    if (idx < computers.lastIndex) {
                                        HairlineDivider(modifier = Modifier.padding(start = 66.dp))
                                    }
                                }
                            }
                        }
                    }

                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        LiquidSheetButton(
                            text = MobileUiStrings.commonCancel(zh),
                            onClick = dismiss,
                            primary = false,
                            darkOverlay = darkOverlay,
                            modifier = Modifier.weight(1f),
                        )
                        LiquidSheetButton(
                            text = MobileUiStrings.filesFileRefresh(zh),
                            onClick = {
                                scanning = true
                                vm.triggerScan(ctx)
                            },
                            primary = true,
                            enabled = ready && !scanning,
                            busy = ready && scanning && computers.isEmpty(),
                            darkOverlay = darkOverlay,
                            modifier = Modifier.weight(1f),
                        )
                    }
                }
            }
        }
    }

    if (centeredModal) {
        AnimatedVisibility(
            visible = open,
            enter = fadeIn(tween(180)) + scaleIn(
                initialScale = 0.94f,
                animationSpec = spring(
                    dampingRatio = Spring.DampingRatioNoBouncy,
                    stiffness = Spring.StiffnessMediumLow,
                ),
            ),
            exit = fadeOut(tween(140)) + scaleOut(targetScale = 0.96f, animationSpec = tween(140)),
            modifier = Modifier
                .align(Alignment.Center)
                .statusBarsPadding()
                .navigationBarsPadding()
                .padding(horizontal = 18.dp, vertical = 14.dp),
        ) {
            val current = shared ?: return@AnimatedVisibility
            val title = if (current.text != null) MobileUiStrings.filesTextChooseTarget(zh) else MobileUiStrings.filesFileSendTo(zh, current.files.size.toString())
            GlassModalSurface(
                cornerRadius = 24.dp,
                darkOverlay = darkOverlay,
                elevation = 24.dp,
                modifier = Modifier
                    .widthIn(max = 460.dp)
                    .fillMaxWidth()
                    .clickable(
                        interactionSource = remember { MutableInteractionSource() },
                        indication = null,
                    ) {},
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 18.dp, vertical = 18.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        Text(
                            text = title,
                            color = palette.label,
                            fontSize = 18.sp,
                            fontWeight = FontWeight.Bold,
                            letterSpacing = (-0.2).sp,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f),
                        )
                        Box(
                            modifier = Modifier
                                .size(30.dp)
                                .clip(CircleShape)
                                .background(palette.bgField)
                                .liquidPress(pressedScale = 0.9f, onClick = dismiss),
                            contentAlignment = Alignment.Center,
                        ) {
                            Icon(
                                imageVector = Icons.Rounded.Close,
                                contentDescription = MobileUiStrings.commonClose(zh),
                                tint = palette.label2,
                                modifier = Modifier.size(15.dp),
                            )
                        }
                    }
                    shareBody()
                }
            }
        }
    } else {
        AnimatedVisibility(
            visible = open,
            enter = slideInVertically(
                initialOffsetY = { it / 2 },
                animationSpec = spring(
                    dampingRatio = Spring.DampingRatioNoBouncy,
                    stiffness = Spring.StiffnessMediumLow,
                ),
            ) + fadeIn(tween(180)),
            exit = slideOutVertically(
                targetOffsetY = { it / 2 },
                animationSpec = tween(160),
            ) + fadeOut(tween(140)),
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .navigationBarsPadding()
                .imePadding()
                .padding(horizontal = 12.dp, vertical = 14.dp),
        ) {
            val current = shared ?: return@AnimatedVisibility
            val title = if (current.text != null) MobileUiStrings.filesTextChooseTarget(zh) else MobileUiStrings.filesFileSendTo(zh, current.files.size.toString())
            LiquidGlassSheetContent(
                title = title,
                onDismiss = dismiss,
                darkOverlay = false,
                backdrop = backdrop,
            ) {
                shareBody()
            }
        }
    }
}

@Composable
internal fun FilePendingRows(devices: List<DeviceItem>) {
    val vm = viewModel<RcViewModel>()
    val visibleTransfers by RcViewModel.visibleFileTransfers.collectAsState()
    val recent by vm.lastReceivedFile.collectAsState()
    val texts by RcViewModel.visibleFileTexts.collectAsState()
    val ctx = LocalContext.current
    val c = RcThemeColors.current
    val zh = LocalUiChinese.current

    val hasTextsOrRecent = texts.isNotEmpty() || recent != null
    if (!hasTextsOrRecent && visibleTransfers.isEmpty()) return

    Column(
        modifier = Modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        if (visibleTransfers.isNotEmpty()) {
            HubFileTransferStrip(
                transfers = visibleTransfers,
                onCancel = { vm.cancelFileTransfer(it) },
                onRetry = { vm.retryFileTransfer(it) },
                onDismiss = { vm.dismissFileTransfer(it) },
                onClearFinished = { vm.clearFinishedFileTransfers() },
                onOpenDir = { openTransferDirectory(ctx, zh) { vm.showToast(it) } },
            )
        }

        if (hasTextsOrRecent) {
            var rendered = 0
            Column(
                modifier = Modifier.fillMaxWidth(),
                verticalArrangement = Arrangement.spacedBy(7.dp),
            ) {
                Text(
                    text = MobileUiStrings.filesFileIncomingSection(zh),
                    color = c.label2,
                    fontSize = 12.5.sp,
                    fontWeight = FontWeight.Medium,
                    letterSpacing = 0.1.sp,
                    modifier = Modifier.padding(horizontal = 14.dp),
                )
                LiquidGlassGroup(cornerRadius = 22.dp) {
                    for (item in texts) {
                        if (rendered > 0) {
                            HairlineDivider(modifier = Modifier.padding(start = 66.dp))
                        }
                        rendered += 1
                        val name = devices.firstOrNull { it.id == item.peer }?.name ?: item.peer.take(8)
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(start = 14.dp, end = 12.dp, top = 12.dp, bottom = 12.dp),
                            verticalArrangement = Arrangement.spacedBy(10.dp),
                        ) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.Top,
                                horizontalArrangement = Arrangement.spacedBy(12.dp),
                            ) {
                                LiquidIconTile(
                                    icon = if (item.isLink) Icons.Rounded.Link else Icons.Rounded.TextFields,
                                    tint = c.label,
                                    size = 40.dp,
                                    cornerRadius = 11.dp,
                                    modifier = Modifier.clickable(
                                        interactionSource = remember { MutableInteractionSource() },
                                        indication = null,
                                    ) { vm.textPreview.value = item },
                                )
                                Column(
                                    modifier = Modifier
                                        .weight(1f)
                                        .clickable(
                                            interactionSource = remember { MutableInteractionSource() },
                                            indication = null,
                                        ) { vm.textPreview.value = item },
                                    verticalArrangement = Arrangement.spacedBy(2.dp),
                                ) {
                                    Text(
                                        text = MobileUiStrings.filesTextFrom(zh, name),
                                        color = c.label,
                                        fontSize = 14.5.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                    Text(
                                        text = item.text,
                                        color = c.label2,
                                        fontSize = 13.5.sp,
                                        lineHeight = 18.5.sp,
                                        maxLines = 2,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                    Text(
                                        text = MobileUiStrings.filesTextTapToPreview(zh),
                                        color = c.label3,
                                        fontSize = 11.5.sp,
                                    )
                                }
                                SmallDismissButton(
                                    contentDescription = MobileUiStrings.commonClose(zh),
                                    onClick = { vm.dismissText(ctx, item) },
                                )
                            }
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(start = 52.dp),
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                if (item.isLink) {
                                    LiquidRowPillButton(
                                        text = MobileUiStrings.filesTextOpenLink(zh),
                                        onClick = { vm.useText(ctx, item, open = true) },
                                        primary = true,
                                    )
                                    LiquidRowPillButton(
                                        text = MobileUiStrings.settingsCopyBtn(zh),
                                        onClick = { vm.useText(ctx, item, open = false) },
                                        primary = false,
                                    )
                                } else {
                                    LiquidRowPillButton(
                                        text = MobileUiStrings.settingsCopyBtn(zh),
                                        onClick = { vm.useText(ctx, item, open = false) },
                                        primary = true,
                                    )
                                }
                            }
                        }
                    }

                    recent?.let { file ->
                        if (rendered > 0) {
                            HairlineDivider(modifier = Modifier.padding(start = 66.dp))
                        }
                        val isApk = file.name.endsWith(".apk", ignoreCase = true)
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(start = 14.dp, end = 12.dp, top = 12.dp, bottom = 12.dp),
                            verticalArrangement = Arrangement.spacedBy(10.dp),
                        ) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.Top,
                                horizontalArrangement = Arrangement.spacedBy(12.dp),
                            ) {
                                LiquidIconTile(
                                    icon = Icons.AutoMirrored.Rounded.InsertDriveFile,
                                    tint = c.label,
                                    size = 40.dp,
                                    cornerRadius = 11.dp,
                                )
                                Column(
                                    modifier = Modifier.weight(1f),
                                    verticalArrangement = Arrangement.spacedBy(2.dp),
                                ) {
                                    Text(
                                        text = MobileUiStrings.filesFileComplete(zh),
                                        color = c.label2,
                                        fontSize = 12.sp,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                    Text(
                                        text = MobileUiStrings.filesFileReceived(zh, file.name),
                                        color = c.label,
                                        fontSize = 14.5.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        maxLines = 2,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                }
                                SmallDismissButton(
                                    contentDescription = MobileUiStrings.commonClose(zh),
                                    onClick = { vm.lastReceivedFile.value = null },
                                )
                            }
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(start = 52.dp),
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                LiquidRowPillButton(
                                    text = if (isApk) MobileUiStrings.settingsUpdInstallBtn(zh) else MobileUiStrings.filesFileOpen(zh),
                                    onClick = {
                                        try {
                                            if (isApk && !ctx.packageManager.canRequestPackageInstalls()) {
                                                ctx.startActivity(
                                                    Intent(
                                                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                                        Uri.parse("package:${ctx.packageName}"),
                                                    ),
                                                )
                                            } else {
                                                val mime = if (isApk) {
                                                    fileMime(file.name)
                                                } else {
                                                    ctx.contentResolver.getType(file.uri) ?: fileMime(file.name)
                                                }
                                                ctx.startActivity(
                                                    Intent(Intent.ACTION_VIEW)
                                                        .setDataAndType(file.uri, mime)
                                                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION),
                                                )
                                            }
                                        } catch (_: ActivityNotFoundException) {
                                            vm.showToast(MobileUiStrings.filesFileNoViewer(zh))
                                        } catch (e: SecurityException) {
                                            vm.showToast(MobileUiStrings.filesFileOpenFailed(zh, e.message.toString()))
                                        }
                                    },
                                    primary = true,
                                )
                                LiquidRowPillButton(
                                    text = MobileUiStrings.filesFileOpenDir(zh),
                                    onClick = { openTransferDirectory(ctx, zh) { vm.showToast(it) } },
                                    primary = false,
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
internal fun IncomingTextBanner(
    item: ReceivedText?,
    devices: StateFlow<List<DeviceItem>>,
    darkOverlay: Boolean,
    onPreview: (ReceivedText) -> Unit,
    onAction: (ReceivedText) -> Unit,
    onDismiss: (ReceivedText) -> Unit,
    modifier: Modifier = Modifier,
) {
    val c = RcThemeColors.current
    val zh = LocalUiChinese.current
    val palette = if (darkOverlay) DarkRcPalette else c
    var lastItem by remember { mutableStateOf<ReceivedText?>(null) }
    if (item != null) {
        lastItem = item
    }

    AnimatedVisibility(
        visible = item != null,
        enter = fadeIn(tween(180)) + slideInVertically(initialOffsetY = { -it / 2 }),
        exit = fadeOut(tween(150)) + slideOutVertically(targetOffsetY = { -it / 2 }),
        modifier = modifier,
    ) {
        val current = lastItem ?: return@AnimatedVisibility
        val name = devices.collectAsState().value.firstOrNull { it.id == current.peer }?.name ?: current.peer.take(8)
        CompositionLocalProvider(LocalRcColors provides palette) {
            GlassModalSurface(
                cornerRadius = 22.dp,
                darkOverlay = darkOverlay,
                elevation = 14.dp,
                modifier = Modifier.widthIn(max = 440.dp),
            ) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable(
                            interactionSource = remember { MutableInteractionSource() },
                            indication = null,
                        ) { onPreview(current) }
                        .padding(start = 12.dp, end = 10.dp, top = 10.dp, bottom = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    LiquidIconTile(
                        icon = if (current.isLink) Icons.Rounded.Link else Icons.Rounded.TextFields,
                        tint = palette.label,
                        size = 34.dp,
                        cornerRadius = 10.dp,
                    )
                    Column(
                        modifier = Modifier.weight(1f),
                        verticalArrangement = Arrangement.spacedBy(1.dp),
                    ) {
                        Text(
                            text = MobileUiStrings.filesTextFrom(zh, name),
                            color = palette.label,
                            fontSize = 13.sp,
                            fontWeight = FontWeight.SemiBold,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        Text(
                            text = current.text,
                            color = palette.label2,
                            fontSize = 12.sp,
                            lineHeight = 16.sp,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                    LiquidRowPillButton(
                        text = if (current.isLink) MobileUiStrings.filesTextOpenLink(zh) else MobileUiStrings.settingsCopyBtn(zh),
                        onClick = { onAction(current) },
                        primary = true,
                        darkOverlay = darkOverlay,
                    )
                    SmallDismissButton(
                        contentDescription = MobileUiStrings.commonClose(zh),
                        onClick = { onDismiss(current) },
                    )
                }
            }
        }
    }
}

@Composable
private fun GlassModalSurface(
    cornerRadius: Dp,
    darkOverlay: Boolean,
    elevation: Dp,
    modifier: Modifier = Modifier,
    content: @Composable BoxScope.() -> Unit,
) {
    val palette = if (darkOverlay) DarkRcPalette else RcThemeColors.current
    val shape = RoundedCornerShape(cornerRadius)
    val rim = Brush.linearGradient(
        0.0f to palette.rimHi,
        0.35f to palette.rimMid,
        0.65f to Color.Transparent,
        1.0f to palette.rimLo,
    )
    val shadowColor = if (palette.isDark) Color(0x9E000000) else Color(0x3D19243E)
    val modalBg = if (palette.isDark) Color(0xF51C1D24) else Color(0xFAFFFFFF)
    Box(
        modifier = modifier
            .shadow(
                elevation = elevation,
                shape = shape,
                ambientColor = shadowColor,
                spotColor = shadowColor,
            )
            .clip(shape)
            .background(modalBg)
            .border(width = 1.dp, brush = rim, shape = shape),
        content = content,
    )
}

@Composable
private fun SmallDismissButton(
    contentDescription: String,
    onClick: () -> Unit,
) {
    val c = RcThemeColors.current
    Box(
        modifier = Modifier
            .size(26.dp)
            .clip(CircleShape)
            .background(c.bgField)
            .liquidPress(pressedScale = 0.88f, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Icon(
            imageVector = Icons.Rounded.Close,
            contentDescription = contentDescription,
            tint = c.label2,
            modifier = Modifier.size(13.dp),
        )
    }
}
