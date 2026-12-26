package com.rc.android.ui

import android.content.ClipData
import android.content.ClipboardManager
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.rc.android.input.KBM_BUILTIN_FPS_ID
import com.rc.android.input.KBM_BUILTIN_MMO_ID
import com.rc.android.input.KBM_MAX_GYRO_SENSITIVITY
import com.rc.android.input.KBM_MAX_OPACITY
import com.rc.android.input.KBM_MAX_PROFILE_NAME_LEN
import com.rc.android.input.KBM_MAX_SENSITIVITY
import com.rc.android.input.KBM_MIN_GYRO_SENSITIVITY
import com.rc.android.input.KBM_MIN_OPACITY
import com.rc.android.input.KBM_MIN_SENSITIVITY
import com.rc.android.input.KbmBlankTapMode
import com.rc.android.input.KbmCameraMode
import com.rc.android.input.KbmControlType
import com.rc.android.input.KbmGyroMode
import com.rc.android.input.KbmImportErrorCode
import com.rc.android.input.KbmImportResult
import com.rc.android.input.KbmProfile
import kotlinx.coroutines.delay
import java.util.Locale
import kotlin.math.roundToInt

private fun KbmProfile.displayName(zh: Boolean) = when (id) {
    KBM_BUILTIN_FPS_ID -> MobileUiStrings.kbmTemplateFpsName(zh)
    KBM_BUILTIN_MMO_ID -> MobileUiStrings.kbmTemplateMmoName(zh)
    else -> name
}

internal fun KbmProfile.canAdjustLookSensitivity() = cameraMode != KbmCameraMode.PASSTHROUGH ||
    layouts.landscape.any { it.type == KbmControlType.LOOK_ORB } ||
    layouts.portrait.any { it.type == KbmControlType.LOOK_ORB }

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun ControlCenterKbmPage(
    enabled: Boolean,
    activeProfile: KbmProfile,
    profiles: List<KbmProfile>,
    zh: Boolean,
    onBack: () -> Unit,
    onToggleEnabled: (Boolean) -> Unit,
    onSelectProfile: (String) -> Unit,
    onOpenManageProfiles: () -> Unit,
    onSetCameraMode: (KbmCameraMode) -> Unit,
    onSetBlankTapMode: (KbmBlankTapMode) -> Unit,
    onSetSensitivity: (Float) -> Unit,
    onSetOpacity: (Float) -> Unit,
    onPreviewOpacity: (Float?) -> Unit = {},
    onOpenEditLayout: () -> Unit,
    hasGyroscope: Boolean = true,
    onSetGyroMode: (KbmGyroMode) -> Unit = {},
    onSetGyroSensitivity: (Float) -> Unit = {},
) = key(activeProfile.id) {
    val lookEdit = rememberSliderEdit(activeProfile.id, onSetSensitivity)
    val opacityEdit = rememberSliderEdit(activeProfile.id) {
        onPreviewOpacity(null)
        onSetOpacity(it)
    }
    DisposableEffect(activeProfile.id) {
        onDispose { onPreviewOpacity(null) }
    }
    val gyroEdit = rememberSliderEdit(activeProfile.id, onSetGyroSensitivity)
    val look = lookEdit.pending ?: activeProfile.sensitivity
    val opacity = opacityEdit.pending ?: activeProfile.opacity
    val gyro = gyroEdit.pending ?: activeProfile.gyroSensitivity
    val sortedProfiles = remember(profiles) { profiles.sortedBy { it.builtin } }

    fun finishEdits() {
        lookEdit.finish()
        opacityEdit.finish()
        gyroEdit.finish()
    }

    val leftCard: @Composable (Modifier) -> Unit = { cardMod ->
        L2GlassCard(modifier = cardMod, contentSpacing = 10.dp) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Column(
                    modifier = Modifier.weight(1f),
                    verticalArrangement = Arrangement.spacedBy(2.dp),
                ) {
                    Text(
                        text = MobileUiStrings.kbmShowToggleTitle(zh),
                        color = L2Text1,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        style = L2TightTextStyle,
                    )
                    Text(
                        text = MobileUiStrings.kbmShowToggleSub(zh),
                        color = L2Text3,
                        fontSize = 10.sp,
                        lineHeight = 13.sp,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                L2GlassSwitch(
                    checked = enabled,
                    onCheckedChange = onToggleEnabled,
                )
            }

            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(0.5.dp)
                    .background(L2Hairline),
            )

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = MobileUiStrings.kbmCurrentProfile(zh),
                    color = L2Text2,
                    fontSize = 11.5.sp,
                    fontWeight = FontWeight.Medium,
                    style = L2TightTextStyle,
                )
                Text(
                    text = "${MobileUiStrings.kbmManageProfiles(zh)} ›",
                    color = L2Text2,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Medium,
                    style = L2TightTextStyle,
                    modifier = Modifier
                        .clip(CircleShape)
                        .clickable(
                            interactionSource = remember { MutableInteractionSource() },
                            indication = null,
                        ) {
                            finishEdits()
                            onOpenManageProfiles()
                        }
                        .padding(horizontal = 6.dp, vertical = 2.dp),
                )
            }

            FlowRow(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                for (p in sortedProfiles) {
                    L2GlassChip(
                        label = p.displayName(zh),
                        selected = p.id == activeProfile.id,
                        onClick = {
                            if (p.id != activeProfile.id) {
                                lookEdit.close()
                                opacityEdit.close()
                                gyroEdit.close()
                            }
                            onSelectProfile(p.id)
                        },
                    )
                }
            }

            val opacityRange = KBM_MAX_OPACITY - KBM_MIN_OPACITY
            L2SlimSlider(
                label = MobileUiStrings.kbmOpacityLabel(zh),
                valueText = "${(opacity * 100).roundToInt()}%",
                fraction = ((opacity - KBM_MIN_OPACITY) / opacityRange).coerceIn(0f, 1f),
                onFractionChange = {
                    val next = KBM_MIN_OPACITY + it * opacityRange
                    opacityEdit.preview(next)
                    onPreviewOpacity(next)
                },
                onValueChangeFinished = opacityEdit::finish,
            )

            L2ActionRow(
                title = MobileUiStrings.kbmEditLayoutTitle(zh),
                trailingText = MobileUiStrings.kbmEditLayoutHint(zh),
                onClick = {
                    finishEdits()
                    onOpenEditLayout()
                },
            )
        }
    }

    val rightCard: @Composable (Modifier, Boolean) -> Unit = { cardMod, wide ->
        L2GlassCard(modifier = cardMod, contentSpacing = 9.dp) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .then(
                        if (wide) {
                            Modifier
                                .heightIn(max = 310.dp)
                                .verticalScroll(rememberScrollState())
                        } else {
                            Modifier
                        },
                    ),
                verticalArrangement = Arrangement.spacedBy(9.dp),
            ) {
                Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
                    Text(
                        text = MobileUiStrings.kbmCameraModeLabel(zh),
                        color = L2Text2,
                        fontSize = 11.5.sp,
                        fontWeight = FontWeight.Medium,
                        style = L2TightTextStyle,
                    )
                    L2SegBar(
                        options = listOf(
                            KbmCameraMode.FPS_LOOK.ordinal to MobileUiStrings.kbmCameraFps(zh),
                            KbmCameraMode.MMO_BLANK_RMB.ordinal to MobileUiStrings.kbmCameraMmoRmb(zh),
                            KbmCameraMode.PASSTHROUGH.ordinal to MobileUiStrings.kbmCameraPassthrough(zh),
                        ),
                        selectedValue = activeProfile.cameraMode.ordinal,
                        onSelect = { onSetCameraMode(KbmCameraMode.entries[it]) },
                    )
                }

                if (activeProfile.cameraMode == KbmCameraMode.FPS_LOOK) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        Column(
                            modifier = Modifier.weight(1f),
                            verticalArrangement = Arrangement.spacedBy(1.5.dp),
                        ) {
                            Text(
                                text = MobileUiStrings.kbmBlankTapTitle(zh),
                                color = L2Text1,
                                fontSize = 12.sp,
                                fontWeight = FontWeight.Medium,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                style = L2TightTextStyle,
                            )
                            Text(
                                text = MobileUiStrings.kbmBlankTapSubtitle(zh),
                                color = L2Text3,
                                fontSize = 10.sp,
                                lineHeight = 13.sp,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                        L2GlassSwitch(
                            checked = activeProfile.blankTapMode == KbmBlankTapMode.LEFT,
                            onCheckedChange = {
                                onSetBlankTapMode(if (it) KbmBlankTapMode.LEFT else KbmBlankTapMode.OFF)
                            },
                        )
                    }
                }

                val canLook = activeProfile.canAdjustLookSensitivity()
                val sensitivityRange = KBM_MAX_SENSITIVITY - KBM_MIN_SENSITIVITY
                L2SlimSlider(
                    label = MobileUiStrings.kbmSensitivityLabel(zh),
                    valueText = String.format(Locale.ROOT, "%.1f×", look),
                    fraction = ((look - KBM_MIN_SENSITIVITY) / sensitivityRange).coerceIn(0f, 1f),
                    enabled = canLook,
                    onFractionChange = { if (canLook) lookEdit.preview(KBM_MIN_SENSITIVITY + it * sensitivityRange) },
                    onValueChangeFinished = lookEdit::finish,
                )

                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(0.5.dp)
                        .background(L2Hairline),
                )

                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(
                        text = MobileUiStrings.kbmGyroModeLabel(zh),
                        color = L2Text2,
                        fontSize = 11.5.sp,
                        fontWeight = FontWeight.Medium,
                        style = L2TightTextStyle,
                    )
                    if (hasGyroscope) {
                        L2SegBar(
                            options = listOf(
                                KbmGyroMode.OFF.ordinal to MobileUiStrings.kbmGyroOff(zh),
                                KbmGyroMode.AIM_OR_FIRE.ordinal to MobileUiStrings.kbmGyroAimOrFire(zh),
                                KbmGyroMode.ALWAYS.ordinal to MobileUiStrings.kbmGyroAlways(zh),
                            ),
                            selectedValue = activeProfile.gyroMode.ordinal,
                            onSelect = { onSetGyroMode(KbmGyroMode.entries[it]) },
                        )
                        if (activeProfile.gyroMode != KbmGyroMode.OFF) {
                            val gyroRange = KBM_MAX_GYRO_SENSITIVITY - KBM_MIN_GYRO_SENSITIVITY
                            L2SlimSlider(
                                label = MobileUiStrings.kbmGyroSensitivityLabel(zh),
                                valueText = String.format(Locale.ROOT, "%.1f×", gyro),
                                fraction = ((gyro - KBM_MIN_GYRO_SENSITIVITY) / gyroRange).coerceIn(0f, 1f),
                                onFractionChange = { gyroEdit.preview(KBM_MIN_GYRO_SENSITIVITY + it * gyroRange) },
                                onValueChangeFinished = gyroEdit::finish,
                            )
                        }
                    } else {
                        Text(
                            text = MobileUiStrings.kbmGyroUnavailableHint(zh),
                            color = L2Text3,
                            fontSize = 11.sp,
                            lineHeight = 14.sp,
                        )
                    }
                }
            }
        }
    }

    Column(
        modifier = Modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        L2SubHeader(
            title = MobileUiStrings.kbmTitle(zh),
            backLabel = MobileUiStrings.commonBack(zh),
            onBack = { finishEdits(); onBack() },
        )
        BoxWithConstraints(modifier = Modifier.fillMaxWidth()) {
            val wide = maxWidth >= L2WideBreakpoint
            if (wide) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                    verticalAlignment = Alignment.Top,
                ) {
                    leftCard(Modifier.weight(0.48f))
                    rightCard(Modifier.weight(0.52f), true)
                }
            } else {
                Column(
                    modifier = Modifier.fillMaxWidth(),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    leftCard(Modifier.fillMaxWidth())
                    rightCard(Modifier.fillMaxWidth(), false)
                }
            }
        }
    }
}

@Composable
internal fun ControlCenterKbmProfilesPage(
    activeProfileId: String,
    profiles: List<KbmProfile>,
    isPortrait: Boolean,
    zh: Boolean,
    onBack: () -> Unit,
    onSelectProfile: (String) -> Unit,
    onCreateProfile: () -> Unit,
    onRenameProfile: (String, String) -> Unit,
    onDuplicateProfile: (String) -> Unit,
    onDeleteProfile: (String) -> Unit,
    deletedProfileName: String?,
    onUndoDelete: () -> Unit,
    onExportShareCode: (KbmProfile) -> String,
    onImportShareCode: (String) -> KbmImportResult,
) {
    val context = LocalContext.current
    var renaming by remember { mutableStateOf<String?>(null) }
    var importCode by remember { mutableStateOf("") }
    var importError by remember { mutableStateOf<KbmImportErrorCode?>(null) }
    var notice by remember { mutableStateOf<String?>(null) }
    var deleteToken by remember { mutableLongStateOf(0L) }
    var undoVisible by remember(deleteToken, deletedProfileName) { mutableStateOf(deletedProfileName != null) }

    val customProfiles = remember(profiles) { profiles.filterNot { it.builtin } }
    val builtinProfiles = remember(profiles) { profiles.filter { it.builtin } }
    val active = remember(profiles, activeProfileId) { profiles.find { it.id == activeProfileId } }

    LaunchedEffect(deleteToken, deletedProfileName) {
        if (deletedProfileName != null) {
            delay(3000)
            undoVisible = false
        }
    }
    LaunchedEffect(notice) {
        if (notice != null) {
            delay(2200)
            notice = null
        }
    }

    val leftCard: @Composable (Modifier, Boolean) -> Unit = { cardMod, wide ->
        L2GlassCard(modifier = cardMod, contentSpacing = 8.dp) {
            if (undoVisible && deletedProfileName != null) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(12.dp))
                        .background(Color(0x1CFFFFFF))
                        .padding(horizontal = 10.dp, vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Text(
                        text = "${MobileUiStrings.kbmDeletedToast(zh)} · $deletedProfileName",
                        color = L2Text2,
                        fontSize = 11.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        style = L2TightTextStyle,
                        modifier = Modifier.weight(1f),
                    )
                    KbmSmallPill(
                        label = MobileUiStrings.kbmUndo(zh),
                        white = true,
                        onClick = {
                            undoVisible = false
                            onUndoDelete()
                        },
                    )
                }
            }

            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .then(
                        if (wide) {
                            Modifier
                                .heightIn(max = 310.dp)
                                .verticalScroll(rememberScrollState())
                        } else {
                            Modifier
                        },
                    ),
                verticalArrangement = Arrangement.spacedBy(7.dp),
            ) {
                Text(
                    text = MobileUiStrings.kbmCustomSection(zh),
                    color = L2Text3,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.SemiBold,
                    style = L2TightTextStyle,
                )

                if (customProfiles.isEmpty()) {
                    Text(
                        text = MobileUiStrings.kbmEmptyCustomHint(zh),
                        color = L2Text3,
                        fontSize = 11.sp,
                        lineHeight = 14.sp,
                    )
                }

                for (p in customProfiles) key(p.id) {
                    val isActive = p.id == activeProfileId
                    if (renaming == p.id) {
                        var name by remember(p.id) { mutableStateOf(p.name) }
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(13.dp))
                                .background(Color(0x16FFFFFF))
                                .padding(9.dp),
                            verticalArrangement = Arrangement.spacedBy(7.dp),
                        ) {
                            Box(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(30.dp)
                                    .clip(RoundedCornerShape(10.dp))
                                    .background(Color(0x4D000000))
                                    .border(0.5.dp, Color(0x2EFFFFFF), RoundedCornerShape(10.dp))
                                    .padding(horizontal = 9.dp),
                                contentAlignment = Alignment.CenterStart,
                            ) {
                                BasicTextField(
                                    value = name,
                                    onValueChange = { name = it.take(KBM_MAX_PROFILE_NAME_LEN) },
                                    singleLine = true,
                                    cursorBrush = SolidColor(Color.White),
                                    textStyle = TextStyle(
                                        color = Color.White,
                                        fontSize = 12.sp,
                                        fontWeight = FontWeight.Medium,
                                    ),
                                    modifier = Modifier.fillMaxWidth(),
                                )
                            }
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.End),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                KbmSmallPill(label = MobileUiStrings.commonCancel(zh), onClick = { renaming = null })
                                if (name.isNotBlank()) {
                                    KbmSmallPill(
                                        label = MobileUiStrings.commonConfirm(zh),
                                        white = true,
                                        onClick = {
                                            onRenameProfile(p.id, name.trim())
                                            renaming = null
                                        },
                                    )
                                }
                            }
                        }
                    } else {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(13.dp))
                                .background(if (isActive) Color(0x1CFFFFFF) else Color(0x11FFFFFF))
                                .padding(horizontal = 10.dp, vertical = 8.dp),
                            verticalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clickable(
                                        interactionSource = remember { MutableInteractionSource() },
                                        indication = null,
                                    ) { onSelectProfile(p.id) },
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                            ) {
                                Text(
                                    text = (if (isActive) "✓ " else "") + p.name,
                                    color = L2Text1,
                                    fontSize = 12.sp,
                                    fontWeight = if (isActive) FontWeight.SemiBold else FontWeight.Medium,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    style = L2TightTextStyle,
                                    modifier = Modifier.weight(1f),
                                )
                                Box(
                                    modifier = Modifier
                                        .clip(CircleShape)
                                        .background(if (isActive) Color.White else Color(0x1AFFFFFF))
                                        .padding(horizontal = 7.dp, vertical = 2.dp),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Text(
                                        text = "${p.layouts.forOrientation(isPortrait).size}",
                                        color = if (isActive) L2InkDark else L2Text2,
                                        fontSize = 10.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        style = L2TnumTextStyle,
                                    )
                                }
                            }
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                KbmSmallPill(label = MobileUiStrings.devicesActionRename(zh), onClick = { renaming = p.id })
                                KbmSmallPill(label = MobileUiStrings.kbmDuplicate(zh), onClick = { onDuplicateProfile(p.id) })
                                KbmSmallPill(
                                    label = MobileUiStrings.kbmDelete(zh),
                                    danger = true,
                                    onClick = {
                                        onDeleteProfile(p.id)
                                        deleteToken++
                                    },
                                )
                            }
                        }
                    }
                }

                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(vertical = 2.dp)
                        .height(0.5.dp)
                        .background(L2Hairline),
                )

                Text(
                    text = MobileUiStrings.kbmTemplatesSection(zh),
                    color = L2Text3,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.SemiBold,
                    style = L2TightTextStyle,
                )

                for (p in builtinProfiles) key(p.id) {
                    val isActive = p.id == activeProfileId
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(13.dp))
                            .background(if (isActive) Color(0x1CFFFFFF) else Color(0x11FFFFFF))
                            .clickable(
                                interactionSource = remember { MutableInteractionSource() },
                                indication = null,
                            ) { onSelectProfile(p.id) }
                            .padding(horizontal = 10.dp, vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        Text(
                            text = (if (isActive) "✓ " else "") + p.displayName(zh),
                            color = L2Text1,
                            fontSize = 12.sp,
                            fontWeight = if (isActive) FontWeight.SemiBold else FontWeight.Medium,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            style = L2TightTextStyle,
                            modifier = Modifier.weight(1f),
                        )
                        KbmSmallPill(
                            label = MobileUiStrings.kbmDuplicate(zh),
                            onClick = { onDuplicateProfile(p.id) },
                        )
                    }
                }
            }
        }
    }

    val rightCard: @Composable (Modifier) -> Unit = { cardMod ->
        L2GlassCard(modifier = cardMod, contentSpacing = 9.dp) {
            Text(
                text = if (!zh) "Share Code" else "方案分享码",
                color = L2Text1,
                fontSize = 12.sp,
                fontWeight = FontWeight.SemiBold,
                style = L2TightTextStyle,
            )

            if (active != null) {
                L2ActionRow(
                    title = MobileUiStrings.kbmCopyShareCode(zh),
                    onClick = {
                        notice = runCatching {
                            val code = onExportShareCode(active)
                            val clipboard = checkNotNull(context.getSystemService(ClipboardManager::class.java))
                            clipboard.setPrimaryClip(ClipData.newPlainText(MobileUiStrings.kbmTitle(zh), code))
                            MobileUiStrings.kbmShareCopied(zh)
                        }.getOrElse { error ->
                            if (error !is Exception || error is kotlinx.coroutines.CancellationException) throw error
                            shareError(zh, KbmImportErrorCode.entries.firstOrNull { it.name == error.message })
                        }
                    },
                )
            }

            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(0.5.dp)
                    .background(L2Hairline),
            )

            Text(
                text = MobileUiStrings.kbmImportShareCode(zh),
                color = L2Text2,
                fontSize = 11.sp,
                fontWeight = FontWeight.Medium,
                style = L2TightTextStyle,
            )

            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = 66.dp, max = 108.dp)
                    .clip(RoundedCornerShape(10.dp))
                    .background(Color(0x4D000000))
                    .border(
                        width = 0.5.dp,
                        color = if (importError != null) L2DangerText else Color(0x26FFFFFF),
                        shape = RoundedCornerShape(10.dp),
                    )
                    .padding(horizontal = 10.dp, vertical = 8.dp),
                contentAlignment = Alignment.TopStart,
            ) {
                if (importCode.isEmpty()) {
                    Text(
                        text = MobileUiStrings.kbmImportDialogPlaceholder(zh),
                        color = L2Text3,
                        fontSize = 11.sp,
                        lineHeight = 15.sp,
                    )
                }
                BasicTextField(
                    value = importCode,
                    onValueChange = {
                        importCode = it
                        importError = null
                    },
                    maxLines = 5,
                    cursorBrush = SolidColor(Color.White),
                    textStyle = TextStyle(
                        color = Color.White,
                        fontSize = 11.sp,
                        lineHeight = 15.sp,
                        fontFamily = FontFamily.Monospace,
                    ),
                    modifier = Modifier.fillMaxWidth(),
                )
            }

            importError?.let { err ->
                Text(
                    text = "${MobileUiStrings.kbmImportFailed(zh)} · ${shareError(zh, err)}",
                    color = L2DangerText,
                    fontSize = 10.5.sp,
                    lineHeight = 14.sp,
                )
            }

            val canImport = importCode.isNotBlank()
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(32.dp)
                    .alpha(if (canImport) 1f else 0.42f)
                    .clip(CircleShape)
                    .background(Color.White)
                    .clickable(
                        enabled = canImport,
                        interactionSource = remember { MutableInteractionSource() },
                        indication = null,
                    ) {
                        when (val result = onImportShareCode(importCode)) {
                            is KbmImportResult.Success -> {
                                importCode = ""
                                importError = null
                                notice = MobileUiStrings.kbmImportSuccess(zh)
                            }
                            is KbmImportResult.Error -> importError = result.code
                        }
                    },
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = MobileUiStrings.kbmImportShareCode(zh),
                    color = L2InkDark,
                    fontSize = 11.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    style = L2TightTextStyle,
                )
            }

            notice?.let { msg ->
                Text(
                    text = msg,
                    color = L2Text2,
                    fontSize = 10.5.sp,
                    lineHeight = 14.sp,
                )
            }
        }
    }

    Column(
        modifier = Modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        L2SubHeader(
            title = MobileUiStrings.kbmProfilesTitle(zh),
            backLabel = MobileUiStrings.commonBack(zh),
            onBack = onBack,
            trailing = {
                L2HeaderPill(
                    label = "＋ ${MobileUiStrings.kbmNewProfile(zh)}",
                    white = true,
                    onClick = onCreateProfile,
                )
            },
        )

        BoxWithConstraints(modifier = Modifier.fillMaxWidth()) {
            val wide = maxWidth >= L2WideBreakpoint
            if (wide) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                    verticalAlignment = Alignment.Top,
                ) {
                    leftCard(Modifier.weight(0.56f), true)
                    rightCard(Modifier.weight(0.44f))
                }
            } else {
                Column(
                    modifier = Modifier.fillMaxWidth(),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    leftCard(Modifier.fillMaxWidth(), false)
                    rightCard(Modifier.fillMaxWidth())
                }
            }
        }
    }
}

@Composable
private fun KbmSmallPill(
    label: String,
    white: Boolean = false,
    danger: Boolean = false,
    onClick: () -> Unit,
) {
    val bg = when {
        white -> Color.White
        danger -> L2DangerBg
        else -> Color(0x18FFFFFF)
    }
    val fg = when {
        white -> L2InkDark
        danger -> L2DangerText
        else -> Color(0xE0FFFFFF)
    }
    Box(
        modifier = Modifier
            .height(24.dp)
            .clip(CircleShape)
            .background(bg)
            .then(
                if (white || danger) Modifier else Modifier.border(0.5.dp, Color(0x24FFFFFF), CircleShape),
            )
            .liquidPress(pressedScale = 0.94f, onClick = onClick)
            .padding(horizontal = 9.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = label,
            color = fg,
            fontSize = 10.5.sp,
            fontWeight = if (white) FontWeight.SemiBold else FontWeight.Medium,
            maxLines = 1,
            style = L2TightTextStyle,
        )
    }
}
