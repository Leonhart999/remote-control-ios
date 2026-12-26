package com.rc.android.input


const val KBM_SCHEMA_VERSION = 2
const val KBM_MAX_CONTROLS = 24
const val KBM_MAX_SHARE_BYTES = 32 * 1024
const val KBM_WHEEL_STEP = 120

const val KBM_MIN_X = 4f
const val KBM_MAX_X = 96f
const val KBM_MIN_Y = 6f
const val KBM_MAX_Y = 94f
const val KBM_MIN_SCALE = 0.65f
const val KBM_MAX_SCALE = 1.50f
const val KBM_MIN_SENSITIVITY = 0.3f
const val KBM_MAX_SENSITIVITY = 3.0f
const val KBM_MIN_GYRO_SENSITIVITY = 0.2f
const val KBM_MAX_GYRO_SENSITIVITY = 3.0f
const val KBM_DEFAULT_GYRO_SENSITIVITY = 1.0f
const val KBM_MIN_OPACITY = 0.2f
const val KBM_MAX_OPACITY = 1.0f
const val KBM_MAX_PROFILE_NAME_LEN = 32
const val KBM_MAX_LABEL_LEN = 12
const val KBM_MAX_COMBO_KEYS = 4
const val KBM_MIN_TURBO_RATE_HZ = 4
const val KBM_MAX_TURBO_RATE_HZ = 12
const val KBM_DEFAULT_TURBO_RATE_HZ = 8

const val KBM_BUILTIN_FPS_ID = "fps"
const val KBM_BUILTIN_MMO_ID = "mmo"
const val KBM_DEFAULT_PROFILE_ID = KBM_BUILTIN_FPS_ID

val KBM_BUILTIN_IDS: Set<String> = setOf(
    KBM_BUILTIN_FPS_ID,
    KBM_BUILTIN_MMO_ID,
)

enum class KbmCameraMode(val wire: String) {
    FPS_LOOK("fps_look"),
    MMO_BLANK_RMB("mmo_blank_rmb"),
    PASSTHROUGH("passthrough");

    companion object {
        fun fromWire(value: String?): KbmCameraMode? = entries.firstOrNull { it.wire == value }
    }
}

enum class KbmBlankTapMode(val wire: String) {
    OFF("off"),
    LEFT("left");

    companion object {
        fun fromWire(value: String?): KbmBlankTapMode? = entries.firstOrNull { it.wire == value }
    }
}

enum class KbmGyroMode(val wire: String) {
    OFF("off"),
    ALWAYS("always"),
    AIM_OR_FIRE("aim_or_fire");

    companion object {
        fun fromWire(value: String?): KbmGyroMode? = entries.firstOrNull { it.wire == value }
    }
}

enum class KbmControlHaptic(val wire: String) {
    OFF("off"),
    LIGHT("light"),
    MEDIUM("medium"),
    STRONG("strong");

    companion object {
        fun fromWire(value: String?): KbmControlHaptic? = when (value) {
            "follow" -> MEDIUM
            else -> entries.firstOrNull { it.wire == value }
        }
    }
}

enum class KbmControlType(val wire: String) {
    KEY("key"),
    FIRE_AIM("fire_aim"),
    LOOK_ORB("look_orb"),
    STICK("stick"),
    WHEEL("wheel");

    companion object {
        fun fromWire(value: String?): KbmControlType? = entries.firstOrNull { it.wire == value }
    }
}

enum class KbmTriggerMode(val wire: String) {
    TAP("tap"),
    HOLD("hold"),
    TOGGLE("toggle"),
    TURBO("turbo");

    companion object {
        fun fromWire(value: String?): KbmTriggerMode? = entries.firstOrNull { it.wire == value }
    }
}

enum class KbmStickMode(val wire: String) {
    FIXED("fixed"),
    FREE("free");

    companion object {
        fun fromWire(value: String?): KbmStickMode? = entries.firstOrNull { it.wire == value }
    }
}

enum class KbmMouseAction(
    val wire: String,
    val wireButton: Int?,
    val wheelDelta: Int?,
    val shortLabel: String,
) {
    LMB("LMB", ExternalMouseButtons.HOST_LEFT, null, "LMB"),
    RMB("RMB", ExternalMouseButtons.HOST_RIGHT, null, "RMB"),
    MMB("MMB", ExternalMouseButtons.HOST_MIDDLE, null, "MMB"),
    WHEEL_UP("WheelUp", null, KBM_WHEEL_STEP, "Whl+"),
    WHEEL_DOWN("WheelDown", null, -KBM_WHEEL_STEP, "Whl-");

    companion object {
        fun fromWire(value: String?): KbmMouseAction? = entries.firstOrNull { it.wire == value }
    }
}

data class KbmBinding(
    val keyIds: List<String> = emptyList(),
    val mouseAction: KbmMouseAction? = null,
    val label: String = "",
) {
    fun isEmpty(): Boolean = keyIds.isEmpty() && mouseAction == null

    fun displayText(): String {
        val trimmed = label.trim()
        if (trimmed.isNotEmpty()) return trimmed
        val segments = KbmKeyCatalog.normalizeComboKeyIds(keyIds, mouseAction != null)
            .map(KbmKeyCatalog::shortLabel) + listOfNotNull(mouseAction?.shortLabel)
        return segments.joinToString("+")
    }

    fun compactDisplayText(maxLen: Int = 8): String {
        val trimmed = label.trim()
        if (trimmed.isNotEmpty()) return trimmed
        val full = displayText()
        if (full.length <= maxLen) return full
        val segments = KbmKeyCatalog.normalizeComboKeyIds(keyIds, mouseAction != null)
            .map(KbmKeyCatalog::compactModifierLabel) + listOfNotNull(mouseAction?.shortLabel)
        return segments.joinToString("+")
    }
}

data class KbmWheelSector(
    val index: Int,
    val binding: KbmBinding? = null,
)

data class KbmControl(
    val id: String,
    val type: KbmControlType,
    val x: Float,
    val y: Float,
    val scale: Float = 1f,
    val binding: KbmBinding? = null,
    val triggerMode: KbmTriggerMode = KbmTriggerMode.HOLD,
    val stickMode: KbmStickMode = KbmStickMode.FIXED,
    val sectors: List<KbmWheelSector> = emptyList(),
    val turboRateHz: Int = KBM_DEFAULT_TURBO_RATE_HZ,
    val haptic: KbmControlHaptic = KbmControlHaptic.MEDIUM,
) {
    fun clamped(): KbmControl = copy(
        x = (if (x.isFinite()) x else 50f).coerceIn(KBM_MIN_X, KBM_MAX_X),
        y = (if (y.isFinite()) y else 50f).coerceIn(KBM_MIN_Y, KBM_MAX_Y),
        scale = (if (scale.isFinite()) scale else 1f).coerceIn(KBM_MIN_SCALE, KBM_MAX_SCALE),
        turboRateHz = turboRateHz.coerceIn(KBM_MIN_TURBO_RATE_HZ, KBM_MAX_TURBO_RATE_HZ),
    )

    fun normalizedSectors(): List<KbmWheelSector> {
        val byIdx = sectors.associateBy { it.index }
        return (0 until 6).map { idx -> byIdx[idx] ?: KbmWheelSector(idx, null) }
    }
}

fun KbmControl.baseDiameterDp(): Float = when (type) {
    KbmControlType.STICK -> 118f
    KbmControlType.FIRE_AIM, KbmControlType.LOOK_ORB -> 64f
    KbmControlType.KEY, KbmControlType.WHEEL -> 48f
}

fun clampControlPercent(
    xPct: Float,
    yPct: Float,
    radiusPx: Float,
    widthPx: Float,
    heightPx: Float,
): Pair<Float, Float> {
    val safeRadius = if (radiusPx.isFinite()) radiusPx.coerceAtLeast(0f) else 0f
    val clampedX = if (!widthPx.isFinite() || widthPx <= 2f * safeRadius) {
        50f
    } else {
        val cx = ((if (xPct.isFinite()) xPct else 50f) / 100f * widthPx)
            .coerceIn(safeRadius, widthPx - safeRadius)
        (cx / widthPx * 100f).coerceIn(0f, 100f)
    }
    val clampedY = if (!heightPx.isFinite() || heightPx <= 2f * safeRadius) {
        50f
    } else {
        val cy = ((if (yPct.isFinite()) yPct else 50f) / 100f * heightPx)
            .coerceIn(safeRadius, heightPx - safeRadius)
        (cy / heightPx * 100f).coerceIn(0f, 100f)
    }
    return clampedX to clampedY
}

data class KbmLayouts(
    val landscape: List<KbmControl> = emptyList(),
    val portrait: List<KbmControl> = emptyList(),
) {
    fun forOrientation(isPortrait: Boolean): List<KbmControl> = if (isPortrait) portrait else landscape

    fun withOrientation(isPortrait: Boolean, controls: List<KbmControl>): KbmLayouts =
        if (isPortrait) copy(portrait = controls) else copy(landscape = controls)
}

data class KbmPillPos(
    val x: Float,
    val y: Float,
)

data class KbmPillPositions(
    val landscape: KbmPillPos? = null,
    val portrait: KbmPillPos? = null,
) {
    fun forOrientation(isPortrait: Boolean): KbmPillPos? = if (isPortrait) portrait else landscape

    fun withOrientation(isPortrait: Boolean, pos: KbmPillPos?): KbmPillPositions =
        if (isPortrait) copy(portrait = pos) else copy(landscape = pos)
}

data class KbmProfile(
    val id: String,
    val name: String,
    val builtin: Boolean,
    val cameraMode: KbmCameraMode,
    val sensitivity: Float = 1.0f,
    val opacity: Float = 0.75f,
    val layouts: KbmLayouts = KbmLayouts(),
    val blankTapMode: KbmBlankTapMode = KbmBlankTapMode.OFF,
    val gyroMode: KbmGyroMode = KbmGyroMode.OFF,
    val gyroSensitivity: Float = KBM_DEFAULT_GYRO_SENSITIVITY,
) {
    fun clamped(): KbmProfile = withClampedSettings(KbmLayouts(
        landscape = layouts.landscape.take(KBM_MAX_CONTROLS).map { it.clamped() },
        portrait = layouts.portrait.take(KBM_MAX_CONTROLS).map { it.clamped() },
    ))

    internal fun withClampedSettings(layouts: KbmLayouts = this.layouts): KbmProfile = copy(
        sensitivity = (if (sensitivity.isFinite()) sensitivity else 1.0f)
            .coerceIn(KBM_MIN_SENSITIVITY, KBM_MAX_SENSITIVITY),
        opacity = (if (opacity.isFinite()) opacity else 0.75f)
            .coerceIn(KBM_MIN_OPACITY, KBM_MAX_OPACITY),
        layouts = layouts,
        gyroSensitivity = (if (gyroSensitivity.isFinite()) gyroSensitivity else KBM_DEFAULT_GYRO_SENSITIVITY)
            .coerceIn(KBM_MIN_GYRO_SENSITIVITY, KBM_MAX_GYRO_SENSITIVITY),
    )
}

data class KbmKeySpec(
    val id: String,
    val scan: Int,
    val shortLabel: String,
    val isModifier: Boolean = false,
)

data class KbmComboPreset(
    val label: String,
    val keyIds: List<String>,
)

/**
 * Single source of truth for Windows Set-1 scan codes and 2-Tab Visual Key Picker groups.
 * Lives in com.rc.android.input with zero dependency on com.rc.android.ui.
 */
object KbmKeyCatalog {
    const val SCAN_W = 0x11
    const val SCAN_A = 0x1E
    const val SCAN_S = 0x1F
    const val SCAN_D = 0x20

    val allKeys: List<KbmKeySpec> = listOf(
        // Modifiers
        KbmKeySpec("Ctrl", 0x1D, "Ctrl", isModifier = true),
        KbmKeySpec("Shift", 0x2A, "Shift", isModifier = true),
        KbmKeySpec("Alt", 0x38, "Alt", isModifier = true),
        KbmKeySpec("Win", 0xE05B, "Win", isModifier = true),
        // Core control & whitespace
        KbmKeySpec("Esc", 0x01, "Esc"),
        KbmKeySpec("Tab", 0x0F, "Tab"),
        KbmKeySpec("Caps", 0x3A, "Caps"),
        KbmKeySpec("Space", 0x39, "Space"),
        KbmKeySpec("Enter", 0x1C, "Enter"),
        KbmKeySpec("Bksp", 0x0E, "Bksp"),
        // Digits
        KbmKeySpec("1", 0x02, "1"),
        KbmKeySpec("2", 0x03, "2"),
        KbmKeySpec("3", 0x04, "3"),
        KbmKeySpec("4", 0x05, "4"),
        KbmKeySpec("5", 0x06, "5"),
        KbmKeySpec("6", 0x07, "6"),
        KbmKeySpec("7", 0x08, "7"),
        KbmKeySpec("8", 0x09, "8"),
        KbmKeySpec("9", 0x0A, "9"),
        KbmKeySpec("0", 0x0B, "0"),
        // Letters (QWERTY scan order)
        KbmKeySpec("Q", 0x10, "Q"),
        KbmKeySpec("W", 0x11, "W"),
        KbmKeySpec("E", 0x12, "E"),
        KbmKeySpec("R", 0x13, "R"),
        KbmKeySpec("T", 0x14, "T"),
        KbmKeySpec("Y", 0x15, "Y"),
        KbmKeySpec("U", 0x16, "U"),
        KbmKeySpec("I", 0x17, "I"),
        KbmKeySpec("O", 0x18, "O"),
        KbmKeySpec("P", 0x19, "P"),
        KbmKeySpec("A", 0x1E, "A"),
        KbmKeySpec("S", 0x1F, "S"),
        KbmKeySpec("D", 0x20, "D"),
        KbmKeySpec("F", 0x21, "F"),
        KbmKeySpec("G", 0x22, "G"),
        KbmKeySpec("H", 0x23, "H"),
        KbmKeySpec("J", 0x24, "J"),
        KbmKeySpec("K", 0x25, "K"),
        KbmKeySpec("L", 0x26, "L"),
        KbmKeySpec("Z", 0x2C, "Z"),
        KbmKeySpec("X", 0x2D, "X"),
        KbmKeySpec("C", 0x2E, "C"),
        KbmKeySpec("V", 0x2F, "V"),
        KbmKeySpec("B", 0x30, "B"),
        KbmKeySpec("N", 0x31, "N"),
        KbmKeySpec("M", 0x32, "M"),
        // Punctuation / symbols
        KbmKeySpec("Grave", 0x29, "`"),
        KbmKeySpec("Minus", 0x0C, "-"),
        KbmKeySpec("Equal", 0x0D, "="),
        KbmKeySpec("LBracket", 0x1A, "["),
        KbmKeySpec("RBracket", 0x1B, "]"),
        KbmKeySpec("Backslash", 0x2B, "\\"),
        KbmKeySpec("Semicolon", 0x27, ";"),
        KbmKeySpec("Quote", 0x28, "'"),
        KbmKeySpec("Comma", 0x33, ","),
        KbmKeySpec("Period", 0x34, "."),
        KbmKeySpec("Slash", 0x35, "/"),
        // Function keys
        KbmKeySpec("F1", 0x3B, "F1"),
        KbmKeySpec("F2", 0x3C, "F2"),
        KbmKeySpec("F3", 0x3D, "F3"),
        KbmKeySpec("F4", 0x3E, "F4"),
        KbmKeySpec("F5", 0x3F, "F5"),
        KbmKeySpec("F6", 0x40, "F6"),
        KbmKeySpec("F7", 0x41, "F7"),
        KbmKeySpec("F8", 0x42, "F8"),
        KbmKeySpec("F9", 0x43, "F9"),
        KbmKeySpec("F10", 0x44, "F10"),
        KbmKeySpec("F11", 0x57, "F11"),
        KbmKeySpec("F12", 0x58, "F12"),
        // Navigation & editing
        KbmKeySpec("Ins", 0xE052, "Ins"),
        KbmKeySpec("Del", 0xE053, "Del"),
        KbmKeySpec("Home", 0xE047, "Home"),
        KbmKeySpec("End", 0xE04F, "End"),
        KbmKeySpec("PgUp", 0xE049, "PgUp"),
        KbmKeySpec("PgDn", 0xE051, "PgDn"),
        KbmKeySpec("Up", 0xE048, "↑"),
        KbmKeySpec("Down", 0xE050, "↓"),
        KbmKeySpec("Left", 0xE04B, "←"),
        KbmKeySpec("Right", 0xE04D, "→"),
    )

    private val byId: Map<String, KbmKeySpec> = allKeys.associateBy { it.id }
    private val byScan: Map<Int, KbmKeySpec> = allKeys.associateBy { it.scan }

    val modifierIds: List<String> = listOf("Ctrl", "Shift", "Alt", "Win")

    val commonGameKeyIds: List<String> = listOf(
        "W", "A", "S", "D", "Space", "Shift", "Ctrl", "Alt",
        "E", "F", "R", "Q", "Z", "C", "V", "G", "Tab", "Esc",
        "1", "2", "3", "4", "5", "6",
    )

    val commonCombos: List<KbmComboPreset> = listOf(
        KbmComboPreset("Ctrl+C", listOf("Ctrl", "C")),
        KbmComboPreset("Ctrl+V", listOf("Ctrl", "V")),
        KbmComboPreset("Ctrl+Z", listOf("Ctrl", "Z")),
        KbmComboPreset("Ctrl+F", listOf("Ctrl", "F")),
        KbmComboPreset("Alt+Tab", listOf("Alt", "Tab")),
    )

    val fullKeyboardRows: List<List<String>> = listOf(
        listOf("Esc", "F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9", "F10", "F11", "F12"),
        listOf("1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "Minus", "Equal", "Bksp"),
        listOf("Tab", "Q", "W", "E", "R", "T", "Y", "U", "I", "O", "P", "LBracket", "RBracket"),
        listOf("Caps", "A", "S", "D", "F", "G", "H", "J", "K", "L", "Semicolon", "Quote", "Enter"),
        listOf("Shift", "Z", "X", "C", "V", "B", "N", "M", "Comma", "Period", "Slash", "Up"),
        listOf("Ctrl", "Win", "Alt", "Space", "Ins", "Del", "Home", "End", "PgUp", "PgDn", "Left", "Down", "Right"),
    )

    fun idToScan(id: String): Int? = byId[id]?.scan

    fun scanToId(scan: Int): String? = byScan[scan]?.id

    fun shortLabel(id: String): String = byId[id]?.shortLabel ?: id

    fun compactModifierLabel(id: String): String = when (id) {
        "Ctrl" -> "C"
        "Shift" -> "S"
        "Alt" -> "A"
        "Win" -> "W"
        else -> shortLabel(id)
    }

    fun isValidKeyId(id: String): Boolean = byId.containsKey(id)

    fun isModifierId(id: String): Boolean = byId[id]?.isModifier == true

    fun normalizeComboKeyIds(keyIds: List<String>, hasMouseAction: Boolean = false): List<String> {
        val validUnique = keyIds.filter(::isValidKeyId).distinct()
        val mods = modifierIds.filter { it in validUnique }
        if (hasMouseAction) return mods.take(KBM_MAX_COMBO_KEYS - 1)
        val nonMods = validUnique.filterNot(::isModifierId)
        return (mods + nonMods).take(KBM_MAX_COMBO_KEYS)
    }
}

data class KbmOverlaySnapshot(
    val pressedControlIds: Set<String> = emptySet(),
    val activeToggleIds: Set<String> = emptySet(),
    val stickActive: Boolean = false,
    val stickCenterPx: Pair<Float, Float>? = null,
    val stickKnobOffsetPx: Pair<Float, Float> = 0f to 0f,
    val expandedWheelControlId: String? = null,
    val wheelCenterPx: Pair<Float, Float>? = null,
    val wheelHighlightSector: Int? = null,
    val wheelTapLocked: Boolean = false,
    val effectiveCursorUnlocked: Boolean = false,
    val autoUnlocked: Boolean = false,
    val isAimingOrFiring: Boolean = false,
    val holdDp: Pair<Float, Float>? = null,
    val directDragDp: Pair<Float, Float>? = null,
)

enum class KbmImportErrorCode {
    TOO_LARGE,
    INVALID_JSON,
    UNSUPPORTED_VERSION,
    INVALID_SCHEMA,
    TOO_MANY_CONTROLS,
    INVALID_KEY_BINDING,
    INVALID_NUMBER,
}

sealed interface KbmImportResult {
    data class Success(val profile: KbmProfile) : KbmImportResult
    data class Error(val code: KbmImportErrorCode) : KbmImportResult
}
