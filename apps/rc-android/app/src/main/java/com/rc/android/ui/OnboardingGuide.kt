package com.rc.android.ui

import com.rc.android.nativebridge.RcNative
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.DesktopWindows
import androidx.compose.material.icons.rounded.Keyboard
import androidx.compose.material.icons.rounded.Mouse
import androidx.compose.material.icons.rounded.PlayArrow
import androidx.compose.material.icons.rounded.SportsEsports
import androidx.compose.material.icons.rounded.TouchApp
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.PlatformTextStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.LineHeightStyle
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.rc.android.model.TouchMode

internal enum class OnboardingModule(val key: String) {
    HubFling("hub_fling"), FullscreenTouch("fullscreen_touch"),
    MorphKeyboard("morph_keyboard"), VirtualGamepad("virtual_gamepad"),
}

internal data class GuideRowItem(
    val action: String,
    val detail: String,
)

internal data class GuideSection(
    val title: String,
    val icon: ImageVector,
    val badge: String? = null,
    val items: List<GuideRowItem>,
)

/**
 * Single source of truth for all Android onboarding & guide copy (ZH + EN).
 * Synchronized with the unified Direct touch gestures and Trackpad gestures, free of raw thresholds.
 */
internal object GuideCatalog {
    fun guideSections(activeMode: TouchMode, isEn: Boolean): List<GuideSection> {
        fun row(en: String, enDetail: String, zh: String, zhDetail: String) =
            if (isEn) GuideRowItem(en, enDetail) else GuideRowItem(zh, zhDetail)
        val activeBadge = MobileUiStrings.displayFsCurrentBadge(!isEn)
        val scroll = if (isEn) {
            GuideRowItem("Swipe two fingers together", "Scroll the remote page, or use the wheel at the bottom right")
        } else {
            GuideRowItem("双指同向滑", "滚动远端页面，也可用右下角轮盘")
        }
        val zoom = if (isEn) {
            GuideRowItem("Pinch or spread", "Zoom the local view. Keep both fingers down and drag to pan")
        } else {
            GuideRowItem("双指张合", "缩放本地画面，捏住不松手可平移")
        }
        val threeFinger = if (isEn) {
            GuideRowItem("3 or 4-finger tap", "Open keyboard bar and system keyboard")
        } else {
            GuideRowItem("三指 / 四指轻点", "展开键盘工具栏并弹出系统键盘")
        }
        val directSection = GuideSection(
            title = if (isEn) "Direct Touch" else "直触模式",
            icon = Icons.Rounded.TouchApp,
            badge = if (activeMode == TouchMode.Direct) activeBadge else null,
            items = listOf(
                row("Single tap", "Instant left-click; tap twice to double-click",
                    "单指轻点", "即时左键单击，连点即原生双击"),
                row("One-finger swipe", "After zooming in, drag to pan without moving files",
                    "单指滑动", "放大后可拖动画布，不会误拖文件"),
                row("Hold 0.3s", "Release in place for right-click, or drag out for left-drag & text selection",
                    "按住 0.3 秒", "震动后原地松手右键，拖走切蓝环左键划选或拖拽"),
                row("Two-finger tap", "Right-click",
                    "双指轻点", "点击右键"),
                scroll,
                zoom,
                threeFinger,
            ),
        )
        val trackpadSection = GuideSection(
            title = if (isEn) "Trackpad Mode" else "触控板模式",
            icon = Icons.Rounded.TouchApp,
            badge = if (activeMode == TouchMode.Trackpad) activeBadge else null,
            items = listOf(
                row("Move & tap", "Slide to move cursor; single tap for left-click",
                    "单指滑动 / 轻点", "移动远程光标，轻点即左键单击"),
                row("Double-tap & drag", "Double-tap and hold to lock left button for dragging or text selection",
                    "双击并拖拽", "双击按住不放锁定左键，拖动窗口、文件或划选文字"),
                row("2-finger tap / hold", "2-finger tap or hold-and-release for right-click",
                    "双指轻点 / 长按松手", "呼出右键菜单"),
                scroll,
                zoom,
                threeFinger,
            ),
        )
        val hubAndKeyboardSection = GuideSection(
            title = if (isEn) "Hub, Capsule & Keyboard" else "导播台、悬浮胶囊与键盘",
            icon = Icons.Rounded.Keyboard,
            items = listOf(
                row("Fling window to display", "In Hub, long-press any window card and drag it into a top display to move it",
                    "甩卡片投屏", "导播台首页长按窗口卡片，直接拖进顶部显示器即可把窗口移过去"),
                row("Floating capsule", "Switches Touch/Trackpad, Keyboard, Rotate & Control Center (⋯); drag to snap edges",
                    "悬浮胶囊", "切触控模式、开键盘、旋转与进控制中心（⋯）；长按拖动可贴边停靠"),
                row("Control Center · Native multi-touch", "In Direct mode, this sends touches to Windows and locks the local view at 1:1",
                    "控制中心 · 原生多点触控", "仅直触模式可用。开启后手势直传 Windows，本地画面锁定 1:1"),
                row("Dual input & 6-dot grip", "Draft edits multiline text; Aa streams live; drag right 6-dot grip to move bar",
                    "双输入与 6 点把手", "草稿框多行编辑再发；Aa 实时直输；拖最右侧 6 点把手移动键盘条"),
                row("Modifier keys", "Tap once to arm, double-tap to lock, or hold with another key for a live combo",
                    "修饰键（Ctrl/Alt/Shift）", "单击待命一次，双击锁定连发，或按住搭配其他键实时组合"),
                row("Custom keys & width", "Landscape bar defaults to 80% width; reorder keys & live-preview width in Control Center",
                    "自定义键位与宽度", "横屏默认 80% 宽度，在控制中心可排快捷键并 1:1 实时预览宽度"),
            ),
        )
        val gamepadSection = GuideSection(
            title = if (isEn) "Virtual Gamepad" else "虚拟手柄",
            icon = Icons.Rounded.SportsEsports,
            items = listOf(
                row("Open & exit", "Open via ⋯ → Gamepad (once enabled, a shortcut appears on the capsule); tap capsule or Back anytime to exit",
                    "开启与退出", "在 ⋯ → 虚拟手柄 中开启（开启后胶囊会显示快捷按钮），点胶囊或系统返回键随时退出纯手柄模式"),
                row("Layout & Test mode", "Edit button positions, sizes & haptics in Control Center; tap Test to feel before saving",
                    "自定义与试用", "在控制中心可调每个按键位置、大小与震动，编辑模式可先点「试用」测手感"),
            ),
        )
        val externalMouseSection = GuideSection(
            title = if (isEn) "External Mouse & Game Mode" else "外接键鼠与游戏鼠标",
            icon = Icons.Rounded.Mouse,
            items = listOf(
                row("Auto by default", "Most 3D games switch automatically; menus restore the cursor",
                    "默认全自动", "大部分 3D 游戏自动切视角，按 M / Esc 开菜单自动恢复指针"),
                row("Camera won't turn", "Enable Game mouse in Control Center (⋯) or press Ctrl+Alt+Shift+G",
                    "视角转不动", "在控制中心（⋯）点「游戏鼠标」或按 Ctrl+Alt+Shift+G 手动开启"),
                row("Esc & force release", "Tap Esc to send to the game; hold Esc 1s to release the mouse",
                    "短按 / 长按 Esc", "短按 Esc 直接发给电脑游戏；长按 Esc 1 秒强制释放鼠标"),
            ),
        )
        return if (activeMode == TouchMode.Direct) {
            listOf(directSection, trackpadSection, hubAndKeyboardSection, externalMouseSection, gamepadSection)
        } else {
            listOf(trackpadSection, directSection, hubAndKeyboardSection, externalMouseSection, gamepadSection)
        }
    }
}

internal object OnboardingStore {
    fun shouldShow(module: OnboardingModule): Boolean =
        RcNative.dispatch("guide_decision") { put("guide", module.key); put("legacy_settings", false) }
            .optString("decision") == "show"
    fun markSeen(module: OnboardingModule) { RcNative.dispatch("guide_seen") { put("guide", module.key) } }
    fun resetAll() { RcNative.dispatch("guide_replay") }
}

private val GuideTightTextStyle = TextStyle(
    platformStyle = PlatformTextStyle(includeFontPadding = false),
    lineHeightStyle = LineHeightStyle(
        alignment = LineHeightStyle.Alignment.Center,
        trim = LineHeightStyle.Trim.Both,
    ),
)

/**
 * Module 1 (Hub): Animated card-fling-to-display tutorial overlay.
 */
@Composable
internal fun HubFlingTutorialOverlay(
    isEn: Boolean,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val inf = rememberInfiniteTransition(label = "hubFlingDemo")
    val phase by inf.animateFloat(
        initialValue = 0f,
        targetValue = 1f,
        animationSpec = infiniteRepeatable(
            animation = tween(2200, easing = FastOutSlowInEasing),
            repeatMode = RepeatMode.Restart,
        ),
        label = "hubFlingPhase",
    )

    Box(
        modifier = modifier
            .fillMaxSize()
            .background(Color(0xA6000000))
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                onClick = onDismiss,
            )
            .padding(20.dp),
        contentAlignment = Alignment.Center,
    ) {
        val shape = RoundedCornerShape(24.dp)
        Column(
            modifier = Modifier
                .widthIn(max = 360.dp)
                .fillMaxWidth()
                .shadow(24.dp, shape)
                .clip(shape)
                .background(Color(0xF217181E))
                .border(0.75.dp, Color(0x3DFFFFFF), shape)
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                ) {}
                .padding(18.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Icon(
                    imageVector = Icons.Rounded.DesktopWindows,
                    contentDescription = null,
                    tint = Color(0xFFF5F5F7),
                    modifier = Modifier.size(18.dp),
                )
                Text(
                    text = if (isEn) "Fling Window to Any Display" else "甩卡片，秒分屏",
                    color = Color.White,
                    fontSize = 15.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    style = GuideTightTextStyle,
                )
            }

            // Vivid animated canvas: window card lifted by glowing finger into Monitor 2
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(126.dp)
                    .clip(RoundedCornerShape(16.dp))
                    .background(Color(0x990B0C10))
                    .border(0.5.dp, Color(0x26FFFFFF), RoundedCornerShape(16.dp)),
            ) {
                Row(Modifier.fillMaxWidth().padding(12.dp), horizontalArrangement = Arrangement.SpaceEvenly) {
                    repeat(2) { Icon(Icons.Rounded.DesktopWindows, null, Modifier.size(38.dp), tint = Color.White) }
                }
                Icon(Icons.Rounded.DesktopWindows, null, modifier = Modifier.align(Alignment.Center).size(32.dp)
                    .graphicsLayer {
                        val drag = ((phase - .18f) / .56f).coerceIn(0f, 1f)
                        translationX = (-48 + 102 * drag).dp.toPx()
                        translationY = (34 - 66 * drag).dp.toPx()
                        scaleX = 1 - .35f * drag; scaleY = scaleX
                    }, tint = Color.White)
            }

            Text(
                text = if (isEn) {
                    "Long-press any running window card below and drag it onto a top display pill or preview to move it there instantly."
                } else {
                    "长按下方任意运行中的窗口卡片，直接拖进顶部显示器或画面预览框，就能把窗口秒移过去。"
                },
                color = Color(0xCCEBEBF5),
                fontSize = 12.5.sp,
                lineHeight = 18.sp,
            )

            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(40.dp)
                    .clip(RoundedCornerShape(999.dp))
                    .background(Color(0xFFF5F5F7))
                    .clickable(onClick = onDismiss),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = if (isEn) "Got it" else "知道了",
                    color = Color(0xFF141519),
                    fontSize = 13.sp,
                    fontWeight = FontWeight.SemiBold,
                    style = GuideTightTextStyle,
                )
            }
        }
    }
}

private enum class GestureAnimKind {
    Tap,
    Pan,
    HoldRightOrSelect,
    TwoFinger,
    TrackpadMoveTap,
    DoubleTapDrag,
    TwoFingerRight,
}

private data class GestureDemoTile(
    val title: String,
    val desc: String,
    val anim: GestureAnimKind,
)

/**
 * Module 2 (Fullscreen): Vivid full-screen dimmed gesture tutorial with live finger/ring animations.
 * Defaults to the user's current TouchMode and allows switching between Direct & Trackpad.
 */
@Composable
internal fun FullscreenGestureTutorialOverlay(
    initialMode: TouchMode,
    isEn: Boolean,
    isLandscape: Boolean,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
) {
    var previewMode by remember(initialMode) { mutableStateOf(initialMode) }
    val inf = rememberInfiniteTransition(label = "gestureTutorialAnim")
    val tick = inf.animateFloat(
        initialValue = 0f,
        targetValue = 1f,
        animationSpec = infiniteRepeatable(
            animation = tween(2400, easing = LinearEasing),
            repeatMode = RepeatMode.Restart,
        ),
        label = "gestureTick",
    )

    val tiles = remember(previewMode, isEn) {
        val twoFinger = GestureDemoTile(
            if (isEn) "Two Fingers" else "双指手势",
            if (isEn) "Swipe together or use the wheel to scroll remotely. Pinch to zoom locally; drag while pinching to pan."
            else "同向滑或用右下轮盘滚动远端页面。张合缩放本地画面，捏住可平移。",
            GestureAnimKind.TwoFinger,
        )
        if (previewMode == TouchMode.Direct) {
            if (isEn) {
                listOf(
                    GestureDemoTile("Tap", "Tap to click, double-tap to double-click. Two-finger tap: right-click.", GestureAnimKind.Tap),
                    GestureDemoTile("1-Finger Swipe", "Zoom in, then drag to pan the view", GestureAnimKind.Pan),
                    GestureDemoTile("Hold 0.3s", "Release for right-click; drag out for left-drag", GestureAnimKind.HoldRightOrSelect),
                    twoFinger,
                )
            } else {
                listOf(
                    GestureDemoTile("轻点", "单指轻点左键，连点双击；双指轻点右键", GestureAnimKind.Tap),
                    GestureDemoTile("单指滑动", "放大后可拖动画布", GestureAnimKind.Pan),
                    GestureDemoTile("按住 0.3 秒", "松手右键；拖走切蓝环划选或拖拽", GestureAnimKind.HoldRightOrSelect),
                    twoFinger,
                )
            }
        } else {
            if (isEn) {
                listOf(
                    GestureDemoTile("Move & Tap", "Slide to move cursor; tap for left-click", GestureAnimKind.TrackpadMoveTap),
                    GestureDemoTile("Double-Tap Drag", "Double-tap & hold to lock left button & drag", GestureAnimKind.DoubleTapDrag),
                    GestureDemoTile("Right-Click", "2-finger tap or hold-and-release", GestureAnimKind.TwoFingerRight),
                    twoFinger,
                )
            } else {
                listOf(
                    GestureDemoTile("单指移光标", "滑动控指针，轻点左键单击", GestureAnimKind.TrackpadMoveTap),
                    GestureDemoTile("双击并拖拽", "双击按住锁定左键，拖拽或框选", GestureAnimKind.DoubleTapDrag),
                    GestureDemoTile("呼出右键", "双指轻点或长按后松手", GestureAnimKind.TwoFingerRight),
                    twoFinger,
                )
            }
        }
    }

    Box(
        modifier = modifier
            .fillMaxSize()
            .background(Color(0xB3000000))
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                onClick = onDismiss,
            )
            .statusBarsPadding()
            .navigationBarsPadding()
            .padding(horizontal = 16.dp, vertical = 14.dp),
        contentAlignment = Alignment.Center,
    ) {
        val shape = RoundedCornerShape(24.dp)
        Column(
            modifier = Modifier
                .widthIn(max = if (isLandscape) 600.dp else 390.dp)
                .fillMaxWidth()
                .shadow(24.dp, shape)
                .clip(shape)
                .background(Color(0xF215161C))
                .border(0.75.dp, Color(0x3DFFFFFF), shape)
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                ) {}
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 16.dp, vertical = 14.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            // Header row: title + Direct/Trackpad segmented pill + Skip
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = if (isEn) "Touch Guide" else "触控手势教学",
                    color = Color.White,
                    fontSize = 15.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    style = GuideTightTextStyle,
                )
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Row(
                        modifier = Modifier
                            .clip(RoundedCornerShape(999.dp))
                            .background(Color(0x1CFFFFFF))
                            .padding(2.dp),
                    ) {
                        listOf(
                            TouchMode.Direct to (MobileUiStrings.sessionDirectModeShort(!isEn)),
                            TouchMode.Trackpad to (MobileUiStrings.sessionFsTrackpad(!isEn)),
                        ).forEach { (mode, label) ->
                            val sel = previewMode == mode
                            Box(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(999.dp))
                                    .background(if (sel) Color(0xFFF5F5F7) else Color.Transparent)
                                    .clickable { previewMode = mode }
                                    .padding(horizontal = 9.dp, vertical = 4.dp),
                                contentAlignment = Alignment.Center,
                            ) {
                                Text(
                                    text = label,
                                    color = if (sel) Color(0xFF141519) else Color(0xB8EBEBF5),
                                    fontSize = 11.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    style = GuideTightTextStyle,
                                )
                            }
                        }
                    }
                    Text(
                        text = if (isEn) "Skip" else "跳过",
                        color = Color(0x99EBEBF5),
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Medium,
                        modifier = Modifier
                            .clip(RoundedCornerShape(999.dp))
                            .clickable(onClick = onDismiss)
                            .padding(horizontal = 6.dp, vertical = 4.dp),
                        style = GuideTightTextStyle,
                    )
                }
            }

            // 2x2 animated gesture grid
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                for (rowIdx in 0 until 2) {
                    Row(
                        modifier = Modifier.fillMaxWidth().height(IntrinsicSize.Max),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        for (colIdx in 0 until 2) {
                            val tile = tiles[rowIdx * 2 + colIdx]
                            GestureDemoCard(
                                tile = tile,
                                tickState = tick,
                                compact = isLandscape,
                                modifier = Modifier.weight(1f).fillMaxHeight(),
                            )
                        }
                    }
                }
            }

            // Capsule quick callout + Primary CTA
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(14.dp))
                    .background(Color(0x12FFFFFF))
                    .border(0.5.dp, Color(0x24FFFFFF), RoundedCornerShape(14.dp))
                    .padding(horizontal = 10.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Icon(
                    imageVector = Icons.Rounded.Tune,
                    contentDescription = null,
                    tint = Color(0xD9FFFFFF),
                    modifier = Modifier.size(15.dp),
                )
                Text(
                    text = if (isEn) {
                        "Top floating capsule switches Touch / Keyboard / Rotate & Control Center (⋯); drag to snap edges."
                    } else {
                        "顶部悬浮胶囊可随时切触控模式、开键盘、旋转与进控制中心（⋯）（长按拖动可贴边）。"
                    },
                    color = Color(0xCCEBEBF5),
                    fontSize = 11.sp,
                    lineHeight = 15.sp,
                    modifier = Modifier.weight(1f),
                )
                Box(
                    modifier = Modifier
                        .height(34.dp)
                        .clip(RoundedCornerShape(999.dp))
                        .background(Color(0xFFF5F5F7))
                        .clickable(onClick = onDismiss)
                        .padding(horizontal = 16.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = if (isEn) "Start" else "开始使用",
                        color = Color(0xFF141519),
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold,
                        style = GuideTightTextStyle,
                    )
                }
            }
        }
    }
}

@Composable
private fun GestureDemoCard(
    tile: GestureDemoTile,
    tickState: State<Float>,
    compact: Boolean,
    modifier: Modifier = Modifier,
) {
    val cardShape = RoundedCornerShape(14.dp)
    Column(
        modifier = modifier
            .clip(cardShape)
            .background(Color(0x12FFFFFF))
            .border(0.5.dp, Color(0x26FFFFFF), cardShape)
            .padding(horizontal = 10.dp, vertical = if (compact) 7.dp else 9.dp),
        verticalArrangement = Arrangement.spacedBy(if (compact) 4.dp else 6.dp),
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(if (compact) 44.dp else 54.dp)
                .clip(RoundedCornerShape(10.dp))
                .background(Color(0x8A0B0C10)),
        ) {
            val two = tile.anim == GestureAnimKind.TwoFinger || tile.anim == GestureAnimKind.TwoFingerRight
            repeat(if (two) 2 else 1) { finger ->
                Box(Modifier.align(Alignment.Center).size(12.dp).graphicsLayer {
                    val t = tickState.value
                    val side = if (finger == 0) -1 else 1
                    val travel = when (tile.anim) {
                        GestureAnimKind.Tap -> 0f
                        GestureAnimKind.Pan -> -22 + 44 * t
                        GestureAnimKind.HoldRightOrSelect -> -18 + 36 * ((t - .42f) / .48f).coerceIn(0f, 1f)
                        GestureAnimKind.TwoFinger -> side * (7 + 14 * kotlin.math.sin(t * Math.PI).toFloat())
                        GestureAnimKind.TrackpadMoveTap -> -20 + 40 * kotlin.math.sin(t * Math.PI).toFloat()
                        GestureAnimKind.DoubleTapDrag -> -20 + 40 * ((t - .35f) / .55f).coerceIn(0f, 1f)
                        GestureAnimKind.TwoFingerRight -> side * 10f
                    }
                    translationX = travel.dp.toPx()
                    val pulse = when (tile.anim) {
                        GestureAnimKind.Tap, GestureAnimKind.TwoFingerRight -> (t * 2) % 1
                        GestureAnimKind.DoubleTapDrag -> if (t < .35f) (t / .175f) % 1 else 0f
                        GestureAnimKind.HoldRightOrSelect -> (1 - t / .42f).coerceAtLeast(0f)
                        else -> 0f
                    }
                    scaleX = 1 + pulse * .55f; scaleY = scaleX; alpha = 1 - pulse * .5f
                }.background(Color.White, CircleShape))
            }
        }
        Text(
            text = tile.title,
            color = Color.White,
            fontSize = 12.sp,
            fontWeight = FontWeight.SemiBold,
            maxLines = 1,
            style = GuideTightTextStyle,
        )
        Text(
            text = tile.desc,
            color = Color(0xADEBEBF5),
            fontSize = 10.5.sp,
            lineHeight = 14.sp,
        )
    }
}

/**
 * Module 3 (MorphKeyboardBar): Spotlight tutorial positioned right below the lit real keyboard bar.
 */
@Composable
internal fun MorphKeyboardTutorialOverlay(
    isEn: Boolean,
    barBottomDp: Dp,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
) {
    TutorialSheet(modifier, if (isEn) "Floating Keyboard Bar" else "变形键盘条玩法", if (isEn) "Got it" else "知道了",
        Icons.Rounded.Keyboard, barBottomDp, onDismiss) {
        TutorialBullet(if (isEn) "Draft · Aa · Full PC Keyboard" else "草稿框 · Aa 直输 · PC 全键盘",
            if (isEn) "Tap the input box for multiline drafts; Aa streams keystrokes live; keyboard icon opens the full PC layout." else "点输入框可写多行草稿再发；点 Aa 实时直输上屏；右侧键盘图标呼出完整 PC 键盘。")
        TutorialBullet(if (isEn) "Right 6-Dot Grip" else "最右侧 6 点把手",
            if (isEn) "Hold & drag the 6-dot handle on the right edge to place the bar anywhere." else "按住最右侧 6 个点可直接拖到屏幕任意位置。")
        TutorialBullet(if (isEn) "Modifier Keys" else "修饰键用法",
            if (isEn) "Tap once to arm for the next key, double-tap to lock, or hold with another key for a live combo." else "单击待命一次，双击锁定连发，或按住搭配其他键实时组合。")
        TutorialBullet(if (isEn) "Custom Shortcuts & Width" else "自定义键位与横屏宽度",
            if (isEn) "Landscape width defaults to 80%. Reorder shortcuts or live-preview width in Control Center → Keyboard Shortcuts." else "横屏默认已加宽至 80%；想增删排序或微调宽度，进控制中心 → 自定义键盘快捷键即可 1:1 实时预览。")
    }
}

/**
 * Module 4 (Virtual Gamepad): First-open teaching overlay explaining exit, layout edit & Test mode.
 */
@Composable
internal fun VirtualGamepadTutorialOverlay(
    isEn: Boolean,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
) {
    TutorialSheet(modifier, if (isEn) "Virtual Gamepad Tips" else "虚拟手柄上手", if (isEn) "Start Playing" else "开始使用",
        Icons.Rounded.SportsEsports, null, onDismiss) {
        TutorialBullet(if (isEn) "Exit Anytime" else "随时退出不卡死",
            if (isEn) "Tap the top floating capsule or press system Back anytime to leave pure gamepad mode." else "点顶部悬浮胶囊或按系统返回键，随时可以退出纯手柄模式。")
        TutorialBullet(if (isEn) "Customize Layout & Haptics" else "自定义键位与震动",
            if (isEn) "Open Control Center → Gamepad to adjust every button's position, size, opacity and vibration." else "进控制中心 → 虚拟手柄，可以逐个拖动按键位置、调大小、透明度和震动强度。")
        TutorialBullet(if (isEn) "Try Before Saving" else "先「试用」再保存",
            if (isEn) "Inside the layout editor, tap Test to try sticks & buttons locally before saving." else "编辑布局时点「试用」，可以先在本地直接测摇杆和按键手感，满意再保存。")
    }
}

@Composable
private fun TutorialSheet(modifier: Modifier, title: String, button: String, icon: ImageVector,
                          barBottom: Dp?, onDismiss: () -> Unit, content: @Composable () -> Unit) {
    val keyboard = barBottom != null
    val shape = RoundedCornerShape(if (keyboard) 20.dp else 22.dp)
    val padding = if (barBottom != null) Modifier.padding(start = 16.dp, end = 16.dp,
        top = barBottom.coerceIn(56.dp, 130.dp), bottom = 16.dp) else Modifier.padding(20.dp)
    Box(modifier.fillMaxSize().background(if (keyboard) Color(0x9E000000) else Color(0xA6000000))
        .clickable(remember { MutableInteractionSource() }, indication = null, onClick = onDismiss).then(padding),
        contentAlignment = if (keyboard) Alignment.TopCenter else Alignment.Center) {
        Column(Modifier.widthIn(max = if (keyboard) 420.dp else 380.dp).fillMaxWidth()
            .shadow(if (keyboard) 20.dp else 22.dp, shape).clip(shape).background(Color(0xF217181E))
            .border(.75.dp, Color(0x3DFFFFFF), shape)
            .clickable(remember { MutableInteractionSource() }, indication = null) {}
            .padding(if (keyboard) 15.dp else 16.dp),
            verticalArrangement = Arrangement.spacedBy(if (keyboard) 9.dp else 10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Icon(icon, null, Modifier.size(if (keyboard) 17.dp else 18.dp), Color(0xFFF5F5F7))
                Text(title, color = Color.White, fontSize = if (keyboard) 14.5.sp else 15.sp,
                    fontWeight = FontWeight.SemiBold, style = GuideTightTextStyle)
            }
            content()
            Box(Modifier.fillMaxWidth().height(if (keyboard) 36.dp else 38.dp).clip(CircleShape)
                .background(Color(0xFFF5F5F7)).clickable(onClick = onDismiss), contentAlignment = Alignment.Center) {
                Text(button, color = Color(0xFF141519), fontSize = 12.5.sp,
                    fontWeight = FontWeight.SemiBold, style = GuideTightTextStyle)
            }
        }
    }
}

@Composable
private fun TutorialBullet(
    title: String,
    body: String,
) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .background(Color(0x10FFFFFF))
            .padding(horizontal = 10.dp, vertical = 7.dp),
        verticalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        Text(
            text = title,
            color = Color(0xFFF5F5F7),
            fontSize = 11.5.sp,
            fontWeight = FontWeight.SemiBold,
            style = GuideTightTextStyle,
        )
        Text(
            text = body,
            color = Color(0xB3EBEBF5),
            fontSize = 11.sp,
            lineHeight = 15.sp,
        )
    }
}

/**
 * Control Center "操作指南" cheat-sheet page with on-demand animated gesture demo button & reset.
 */
@Composable
internal fun ControlCenterGuidePage(
    activeMode: TouchMode,
    isEn: Boolean,
    onBack: () -> Unit,
    onReplayTouchDemo: () -> Unit,
    onResetGuide: () -> Unit,
    macHost: Boolean = false,
) {
    val sections = remember(activeMode, isEn, macHost) {
        if (macHost) macGuideSections(activeMode, isEn) else GuideCatalog.guideSections(activeMode, isEn)
    }
    val modeLabel = when (activeMode) {
        TouchMode.Direct -> if (isEn) "Direct" else "直触模式"
        TouchMode.Trackpad -> if (isEn) "Trackpad" else "触控板模式"
    }

    val leftCard: @Composable (Modifier) -> Unit = { cardMod ->
        L2GlassCard(modifier = cardMod, contentSpacing = 10.dp) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = if (isEn) "Tutorials & Tips" else "教学与提示",
                    color = L2Text1,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.SemiBold,
                    style = L2TightTextStyle,
                )
                Box(
                    modifier = Modifier
                        .clip(CircleShape)
                        .background(Color(0x1DFFFFFF))
                        .padding(horizontal = 8.dp, vertical = 3.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = modeLabel,
                        color = L2Text2,
                        fontSize = 10.sp,
                        fontWeight = FontWeight.Medium,
                        style = L2TightTextStyle,
                    )
                }
            }

            Text(
                text = if (isEn) {
                    "Replay the interactive touch animation anytime, or reset onboarding tips to show first-use guides again."
                } else {
                    "随时重看触控手势动画演示，或重置全部引导提示以便下次进入各模块时重新显示。"
                },
                color = L2Text3,
                fontSize = 10.5.sp,
                lineHeight = 15.sp,
            )

            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(32.dp)
                    .clip(CircleShape)
                    .background(Color.White)
                    .liquidPress(pressedScale = 0.97f, onClick = onReplayTouchDemo)
                    .padding(horizontal = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.Center,
            ) {
                Icon(
                    imageVector = Icons.Rounded.PlayArrow,
                    contentDescription = null,
                    tint = L2InkDark,
                    modifier = Modifier.size(15.dp),
                )
                Spacer(modifier = Modifier.size(4.dp))
                Text(
                    text = if (isEn) "Play Animated Touch Tutorial" else "观看触控动画教学",
                    color = L2InkDark,
                    fontSize = 11.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    style = L2TightTextStyle,
                )
            }

            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(32.dp)
                    .clip(CircleShape)
                    .background(Color(0x18FFFFFF))
                    .border(0.5.dp, Color(0x26FFFFFF), CircleShape)
                    .liquidPress(pressedScale = 0.97f, onClick = onResetGuide)
                    .padding(horizontal = 12.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = if (isEn) "Reset All Tutorials" else "重置全部教学提示",
                    color = L2Text1,
                    fontSize = 11.5.sp,
                    fontWeight = FontWeight.Medium,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    style = L2TightTextStyle,
                )
            }
        }
    }

    val rightCard: @Composable (Modifier, Boolean) -> Unit = { cardMod, wide ->
        L2GlassCard(modifier = cardMod, contentSpacing = 8.dp) {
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
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                sections.forEach { sec ->
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(14.dp))
                            .background(Color(0x11FFFFFF))
                            .padding(horizontal = 11.dp, vertical = 9.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                        ) {
                            Icon(
                                imageVector = sec.icon,
                                contentDescription = null,
                                tint = L2Text1,
                                modifier = Modifier.size(13.5.dp),
                            )
                            Text(
                                text = sec.title,
                                color = L2Text1,
                                fontSize = 12.sp,
                                fontWeight = FontWeight.SemiBold,
                                style = L2TightTextStyle,
                            )
                            if (sec.badge != null) {
                                Box(
                                    modifier = Modifier
                                        .clip(CircleShape)
                                        .background(Color.White)
                                        .padding(horizontal = 6.dp, vertical = 2.dp),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Text(
                                        text = sec.badge,
                                        color = L2InkDark,
                                        fontSize = 9.5.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        style = L2TightTextStyle,
                                    )
                                }
                            }
                        }
                        sec.items.forEach { item ->
                            Column(verticalArrangement = Arrangement.spacedBy(1.5.dp)) {
                                Text(
                                    text = item.action,
                                    color = L2Text1,
                                    fontSize = 11.sp,
                                    fontWeight = FontWeight.Medium,
                                    style = L2TightTextStyle,
                                )
                                Text(
                                    text = item.detail,
                                    color = L2Text3,
                                    fontSize = 10.5.sp,
                                    lineHeight = 14.sp,
                                )
                            }
                        }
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
            title = MobileUiStrings.sessionGuideTitle(!isEn),
            backLabel = MobileUiStrings.commonBack(!isEn),
            onBack = onBack,
        )
        BoxWithConstraints(modifier = Modifier.fillMaxWidth()) {
            val wide = maxWidth >= L2WideBreakpoint
            if (wide) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                    verticalAlignment = Alignment.Top,
                ) {
                    leftCard(Modifier.weight(0.36f))
                    rightCard(Modifier.weight(0.64f), true)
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
