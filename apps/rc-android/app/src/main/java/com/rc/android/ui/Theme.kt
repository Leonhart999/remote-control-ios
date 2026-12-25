package com.rc.android.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import com.rc.android.model.DEFAULT_GLASS_BLUR
import com.rc.android.model.DEFAULT_GLASS_TRANSLUCENCY
import com.rc.android.model.GLASS_SCALE_BASELINE
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp

@Immutable
data class RcColorPalette(
    val isDark: Boolean,
    val bg: Color,
    val bgGrouped: Color,
    val bgGroupedMuted: Color,
    val bgCard: Color,
    val bgField: Color,
    val separator: Color,
    val label: Color,
    val label2: Color,
    val label3: Color,
    val accent: Color,
    val onPrimary: Color,
    val primaryTop: Color,
    val primaryBottom: Color,
    val accentTint: Color,
    val green: Color,
    val greenText: Color,
    val warn: Color,
    val warnText: Color,
    val red: Color,
    val redText: Color,
    val redTint: Color,
    val rimHi: Color,
    val rimMid: Color,
    val rimLo: Color,
    val navBtnBg: Color,
    val navStuck: Color,
    val iconTileTop: Color,
    val iconTileBottom: Color,
    val iconTileOff: Color,
    val iconTileRim: Color,
    val iconTileRing: Color,
    val trustBg: Color,
    val trustFg: Color,
    val trustCut: Color,
    val askGradA: Color,
    val askGradB: Color,
    val askGradC: Color,
    val dockBg: Color,
    val dockBorder: Color,
    val dockSpecularTop: Color,
    val dockSep: Color,
    val dockDot: Color,
    val segTrack: Color,
    val segThumb: Color,
    val segThumbBorder: Color,
    val segThumbShadow: Color,
    val chipBorder: Color,
    val sheetBg: Color,
    val sheetBorder: Color,
    val sheetBackdrop: Color,
    val popBg: Color,
    val popBorder: Color,
)

val DarkRcPalette = RcColorPalette(
    isDark = true,
    bg = MobileUiTokens.Colors.Dark.bg,
    bgGrouped = MobileUiTokens.Colors.Dark.surface,
    bgGroupedMuted = Color(0x0AFFFFFF),
    bgCard = MobileUiTokens.Colors.Dark.card,
    bgField = MobileUiTokens.Colors.Dark.field,
    separator = MobileUiTokens.Colors.Dark.border,
    label = MobileUiTokens.Colors.Dark.textPrimary,
    label2 = MobileUiTokens.Colors.Dark.textSecondary,
    label3 = MobileUiTokens.Colors.Dark.textTertiary,
    accent = MobileUiTokens.Colors.Dark.accent,
    onPrimary = MobileUiTokens.Colors.Dark.onPrimary,
    primaryTop = Color(0xFFFFFFFF),
    primaryBottom = Color(0xFFE6E7EC),
    accentTint = Color(0x1FFFFFFF),
    green = MobileUiTokens.Colors.Dark.success,
    greenText = MobileUiTokens.Colors.Dark.successText,
    warn = MobileUiTokens.Colors.Dark.warning,
    warnText = MobileUiTokens.Colors.Dark.warningText,
    red = MobileUiTokens.Colors.Dark.danger,
    redText = MobileUiTokens.Colors.Dark.dangerText,
    redTint = MobileUiTokens.Colors.Dark.dangerTint,
    rimHi = Color(0x3DFFFFFF),
    rimMid = Color(0x0DFFFFFF),
    rimLo = Color(0x17FFFFFF),
    navBtnBg = Color(0x1AFFFFFF),
    navStuck = Color(0xC20E1018),
    iconTileTop = Color(0x26FFFFFF),
    iconTileBottom = Color(0x14FFFFFF),
    iconTileOff = Color(0x0DFFFFFF),
    iconTileRim = Color(0x38FFFFFF),
    iconTileRing = Color(0x10FFFFFF),
    trustBg = Color(0xFFF5F5F7),
    trustFg = Color(0xFF141519),
    trustCut = Color(0xFF181A22),
    askGradA = Color(0x3DFFBA40),
    askGradB = Color(0x1CFFAA32),
    askGradC = Color(0x08FFA028),
    dockBg = MobileUiTokens.Colors.Dark.dockBg,
    dockBorder = MobileUiTokens.Colors.Dark.dockBorder,
    dockSpecularTop = Color(0x42FFFFFF),
    dockSep = MobileUiTokens.Colors.Dark.dockSep,
    dockDot = MobileUiTokens.Colors.Dark.dockDot,
    segTrack = Color(0x17FFFFFF),
    segThumb = Color(0x30FFFFFF),
    segThumbBorder = Color(0x2EFFFFFF),
    segThumbShadow = Color(0x47000000),
    chipBorder = Color(0x26FFFFFF),
    sheetBg = MobileUiTokens.Colors.Dark.sheetBg,
    sheetBorder = MobileUiTokens.Colors.Dark.sheetBorder,
    sheetBackdrop = MobileUiTokens.Colors.Dark.sheetBackdrop,
    popBg = MobileUiTokens.Colors.Dark.popBg,
    popBorder = MobileUiTokens.Colors.Dark.popBorder,
)

val LightRcPalette = RcColorPalette(
    isDark = false,
    bg = MobileUiTokens.Colors.Light.bg,
    bgGrouped = MobileUiTokens.Colors.Light.surface,
    bgGroupedMuted = Color(0x7AFFFFFF),
    bgCard = MobileUiTokens.Colors.Light.card,
    bgField = MobileUiTokens.Colors.Light.field,
    separator = MobileUiTokens.Colors.Light.border,
    label = MobileUiTokens.Colors.Light.textPrimary,
    label2 = MobileUiTokens.Colors.Light.textSecondary,
    label3 = MobileUiTokens.Colors.Light.textTertiary,
    accent = MobileUiTokens.Colors.Light.accent,
    onPrimary = MobileUiTokens.Colors.Light.onPrimary,
    primaryTop = Color(0xFF2D2E34),
    primaryBottom = Color(0xFF18191D),
    accentTint = Color(0x12000000),
    green = MobileUiTokens.Colors.Light.success,
    greenText = MobileUiTokens.Colors.Light.successText,
    warn = MobileUiTokens.Colors.Light.warning,
    warnText = MobileUiTokens.Colors.Light.warningText,
    red = MobileUiTokens.Colors.Light.danger,
    redText = MobileUiTokens.Colors.Light.dangerText,
    redTint = MobileUiTokens.Colors.Light.dangerTint,
    rimHi = Color(0xFAFFFFFF),
    rimMid = Color(0x52FFFFFF),
    rimLo = Color(0xB8FFFFFF),
    navBtnBg = Color(0xB8FFFFFF),
    navStuck = Color(0xC7F6F8FC),
    iconTileTop = Color(0xF2ECEFF5),
    iconTileBottom = Color(0xE6E2E6EE),
    iconTileOff = Color(0x14767680),
    iconTileRim = Color(0xF2FFFFFF),
    iconTileRing = Color(0x0E000000),
    trustBg = Color(0xFF1D1D1F),
    trustFg = Color(0xFFFFFFFF),
    trustCut = Color(0xFFF6F7FA),
    askGradA = Color(0x3DFFB020),
    askGradB = Color(0x1AFFB028),
    askGradC = Color(0x08FFB028),
    dockBg = MobileUiTokens.Colors.Light.dockBg,
    dockBorder = MobileUiTokens.Colors.Light.dockBorder,
    dockSpecularTop = Color(0xFFFFFFFF),
    dockSep = MobileUiTokens.Colors.Light.dockSep,
    dockDot = MobileUiTokens.Colors.Light.dockDot,
    segTrack = Color(0x1C767680),
    segThumb = Color(0xFFFFFFFF),
    segThumbBorder = Color(0x59FFFFFF),
    segThumbShadow = Color(0x28000000),
    chipBorder = Color(0x1A000000),
    sheetBg = MobileUiTokens.Colors.Light.sheetBg,
    sheetBorder = MobileUiTokens.Colors.Light.sheetBorder,
    sheetBackdrop = MobileUiTokens.Colors.Light.sheetBackdrop,
    popBg = MobileUiTokens.Colors.Light.popBg,
    popBorder = MobileUiTokens.Colors.Light.popBorder,
)

val LocalRcColors = staticCompositionLocalOf { DarkRcPalette }

object RcThemeColors {
    val current: RcColorPalette
        @Composable get() = LocalRcColors.current
}

/**
 * Ambient atmospheric wallpaper matching `android-v2.html`:
 * - Light: desaturated morning sky-blue & warm sunrise mist (zero candy clutter).
 * - Dark: deep obsidian with subtle aurora wisps so frosted Liquid Glass cards separate crisply.
 */
@Composable
fun AmbientWallpaperBackground(modifier: Modifier = Modifier) {
    val isDark = RcThemeColors.current.isDark
    Box(
        modifier = modifier
            .fillMaxSize()
            .drawWithCache {
                val w = size.width
                val h = size.height
                if (w <= 0f || h <= 0f) {
                    onDrawBehind {}
                } else {
                    val diag = maxOf(w, h)
                    val brushes = if (isDark) {
                        listOf(
                            Brush.verticalGradient(
                                0.0f to Color(0xFF040711),
                                0.5f to Color(0xFF060A16),
                                1.0f to Color(0xFF05060C),
                            ),
                            Brush.radialGradient(
                                0.0f to Color(0x3018C996),
                                0.55f to Color(0x120B7BB5),
                                1.0f to Color.Transparent,
                                center = Offset(w * 0.20f, h * 0.24f),
                                radius = diag * 0.65f,
                            ),
                            Brush.radialGradient(
                                0.0f to Color(0x28009CE6),
                                0.6f to Color(0x1055359E),
                                1.0f to Color.Transparent,
                                center = Offset(w * 0.84f, h * 0.20f),
                                radius = diag * 0.62f,
                            ),
                            Brush.radialGradient(
                                0.0f to Color(0x2932155A),
                                0.7f to Color.Transparent,
                                center = Offset(w * 0.55f, h * 0.92f),
                                radius = diag * 0.60f,
                            ),
                        )
                    } else {
                        listOf(
                            Brush.verticalGradient(
                                0.0f to Color(0xFFE7EDF5),
                                0.52f to Color(0xFFF0F2F6),
                                1.0f to Color(0xFFF3EEE9),
                            ),
                            Brush.radialGradient(
                                0.0f to Color(0x5CA9C6E8),
                                0.65f to Color(0x1CA9C6E8),
                                1.0f to Color.Transparent,
                                center = Offset(w * 0.82f, h * 0.16f),
                                radius = diag * 0.68f,
                            ),
                            Brush.radialGradient(
                                0.0f to Color(0x47CDDBEA),
                                0.65f to Color.Transparent,
                                center = Offset(w * 0.16f, h * 0.22f),
                                radius = diag * 0.54f,
                            ),
                            Brush.radialGradient(
                                0.0f to Color(0x4AF1C9A3),
                                0.68f to Color.Transparent,
                                center = Offset(w * 0.22f, h * 0.86f),
                                radius = diag * 0.66f,
                            ),
                            Brush.radialGradient(
                                0.0f to Color(0x3CF4DCC2),
                                0.7f to Color.Transparent,
                                center = Offset(w * 0.84f, h * 0.88f),
                                radius = diag * 0.52f,
                            ),
                        )
                    }
                    onDrawBehind {
                        for (brush in brushes) {
                            drawRect(brush = brush)
                        }
                    }
                }
            },
    )
}

private val RcTypography = Typography(
    headlineMedium = TextStyle(
        fontWeight = FontWeight.SemiBold,
        fontSize = 22.sp,
        letterSpacing = (-0.4).sp,
    ),
    titleMedium = TextStyle(
        fontWeight = FontWeight.SemiBold,
        fontSize = 17.sp,
        letterSpacing = (-0.25).sp,
    ),
    bodyMedium = TextStyle(
        fontWeight = FontWeight.Normal,
        fontSize = 14.sp,
    ),
    labelSmall = TextStyle(
        fontFamily = FontFamily.Monospace,
        fontWeight = FontWeight.Normal,
        fontSize = 11.sp,
    ),
)

private fun RcColorPalette.withGlassTranslucency(translucency: Int): RcColorPalette {
    val t = translucency.coerceIn(0, 100)
    if (t == GLASS_SCALE_BASELINE) return this
    return if (isDark) {
        copy(
            // White-tint surfaces on obsidian stay subtle so light text keeps high contrast.
            bgGrouped = bgGrouped.withGlassTranslucency(t, maxAlpha = 0.22f, minFactor = 0.45f, maxFactor = 1.65f),
            bgGroupedMuted = bgGroupedMuted.withGlassTranslucency(t, maxAlpha = 0.12f, minFactor = 0.45f, maxFactor = 1.65f),
            navBtnBg = navBtnBg.withGlassTranslucency(t, maxAlpha = 0.24f, minFactor = 0.45f, maxFactor = 1.65f),
            navStuck = navStuck.withGlassTranslucency(t),
            dockBg = dockBg.withGlassTranslucency(t),
            sheetBg = sheetBg.withGlassTranslucency(t),
            popBg = popBg.withGlassTranslucency(t),
        )
    } else {
        copy(
            bgGrouped = bgGrouped.withGlassTranslucency(t, maxAlpha = 0.96f, minFactor = 0.36f, maxFactor = 1.25f),
            bgGroupedMuted = bgGroupedMuted.withGlassTranslucency(t, maxAlpha = 0.72f, minFactor = 0.36f, maxFactor = 1.30f),
            navBtnBg = navBtnBg.withGlassTranslucency(t, maxAlpha = 0.96f, minFactor = 0.36f, maxFactor = 1.25f),
            navStuck = navStuck.withGlassTranslucency(t, maxAlpha = 0.96f, minFactor = 0.36f, maxFactor = 1.25f),
            dockBg = dockBg.withGlassTranslucency(t, maxAlpha = 1.0f, minFactor = 0.34f, maxFactor = 1.25f),
            sheetBg = sheetBg.withGlassTranslucency(t, maxAlpha = 1.0f, minFactor = 0.42f, maxFactor = 1.15f),
            popBg = popBg.withGlassTranslucency(t, maxAlpha = 1.0f, minFactor = 0.42f, maxFactor = 1.15f),
        )
    }
}

@Composable
fun RcTheme(
    darkTheme: Boolean = isSystemInDarkTheme(),
    glassTranslucency: Int = DEFAULT_GLASS_TRANSLUCENCY,
    glassBlur: Int = DEFAULT_GLASS_BLUR,
    strings: RcStrings = ZhRcStrings,
    content: @Composable () -> Unit,
) {
    val clampedTranslucency = glassTranslucency.coerceIn(0, 100)
    val clampedBlur = glassBlur.coerceIn(0, 100)
    val basePalette = if (darkTheme) DarkRcPalette else LightRcPalette
    val palette = remember(basePalette, clampedTranslucency) {
        basePalette.withGlassTranslucency(clampedTranslucency)
    }
    val colorScheme = remember(palette) {
        if (palette.isDark) {
            darkColorScheme(
                primary = palette.accent,
                onPrimary = palette.onPrimary,
                background = palette.bg,
                onBackground = palette.label,
                surface = palette.bgGrouped,
                onSurface = palette.label,
                surfaceVariant = palette.bgCard,
                onSurfaceVariant = palette.label2,
                outline = palette.separator,
                error = palette.red,
            )
        } else {
            lightColorScheme(
                primary = palette.accent,
                onPrimary = palette.onPrimary,
                background = palette.bg,
                onBackground = palette.label,
                surface = palette.bgGrouped,
                onSurface = palette.label,
                surfaceVariant = palette.bgCard,
                onSurfaceVariant = palette.label2,
                outline = palette.separator,
                error = palette.red,
            )
        }
    }

    CompositionLocalProvider(
        LocalRcColors provides palette,
        LocalGlassTranslucency provides clampedTranslucency,
        LocalGlassBlur provides clampedBlur,
        LocalRcStrings provides strings,
    ) {
        MaterialTheme(
            colorScheme = colorScheme,
            typography = RcTypography,
            content = content,
        )
    }
}
