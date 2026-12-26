package com.rc.android.ui

import androidx.compose.ui.unit.dp
import com.rc.android.model.AppLanguage
import com.rc.android.model.MonitorInfo
import com.rc.android.model.ThemeMode
import java.util.Locale
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AppPrefsL10nTest {
    @Test
    fun themeModeRoundTripsPrefs() {
        assertEquals(ThemeMode.System, ThemeMode.fromPref(null))
        assertEquals(ThemeMode.System, ThemeMode.fromPref("unknown"))
        assertEquals(ThemeMode.Light, ThemeMode.fromPref(ThemeMode.Light.prefValue))
        assertEquals(ThemeMode.Dark, ThemeMode.fromPref(ThemeMode.Dark.prefValue))
    }

    @Test
    fun systemLanguageUsesTheSameLocaleForUnlockAsTheRestOfTheApp() {
        val saved = Locale.getDefault()
        try {
            Locale.setDefault(Locale.US)
            assertEquals(MobileUiStrings.securityUnlock(false), MobileUiStrings.securityUnlock(AppLanguage.System.usesChinese()))
            Locale.setDefault(Locale.SIMPLIFIED_CHINESE)
            assertEquals(MobileUiStrings.securityUnlock(true), MobileUiStrings.securityUnlock(AppLanguage.System.usesChinese()))
        } finally {
            Locale.setDefault(saved)
        }
    }

    @Test
    fun appLanguageRoundTripsPrefsAndResolves() {
        assertEquals(AppLanguage.System, AppLanguage.fromPref(null))
        assertEquals(AppLanguage.Zh, AppLanguage.fromPref(AppLanguage.Zh.prefValue))
        assertEquals(AppLanguage.En, AppLanguage.fromPref(AppLanguage.En.prefValue))

        assertTrue(AppLanguage.Zh.usesChinese())
        assertFalse(AppLanguage.En.usesChinese())
    }

    private fun mon(
        index: Int,
        primary: Boolean = false,
        isVirtual: Boolean = false,
        slot: Int = 0,
    ) = MonitorInfo(
        index = index,
        name = "m$index",
        x = 0,
        y = 0,
        width = 1920,
        height = 1080,
        primary = primary,
        rotation = 0,
        isVirtual = isVirtual,
        slot = slot,
    )

    @Test
    fun localizedFormatHelpersProduceExpectedCopy() {
        val mixed = listOf(
            mon(0, primary = true),
            mon(1, primary = false),
            mon(2, isVirtual = true, slot = 1),
        )
        assertEquals("主屏 1", monitorTitle(true, mixed, 0))
        assertEquals("屏幕 2", monitorTitle(true, mixed, 1))
        assertEquals("虚拟屏 1", monitorTitle(true, mixed, 2))
        assertEquals("Main 1", monitorTitle(false, mixed, 0))
        assertEquals("Display 2", monitorTitle(false, mixed, 1))
        assertEquals("Virtual 1", monitorTitle(false, mixed, 2))

        assertEquals("2 台", MobileUiStrings.devicesDeviceCount(true, "2"))
        assertEquals("2", MobileUiStrings.devicesDeviceCount(false, "2"))
    }

    @Test
    fun glassTranslucencyScalesAlphaAndPreservesBaseline() {
        val base = 0.72f
        assertEquals(base, scaleGlassOverlayAlpha(base, 50), 0.0001f)
        val opaque = scaleGlassOverlayAlpha(base, 0)
        val clear = scaleGlassOverlayAlpha(base, 100)
        assertEquals(1.0f, opaque, 0.0001f)
        assertEquals(base * 0.28f, clear, 0.0001f)
        assertEquals(1.0f, scaleGlassOverlayAlpha(0.36f, 0), 0.0001f)
        assertEquals(0.22f, scaleGlassOverlayAlpha(0.08f, 0, maxAlpha = 0.22f), 0.0001f)
        assertEquals(opaque, scaleGlassOverlayAlpha(base, -25), 0.0001f)
        assertEquals(clear, scaleGlassOverlayAlpha(base, 150), 0.0001f)

        assertEquals("背景通透度", MobileUiStrings.settingsGlassTranslucencyTitle(true))
        assertEquals("Background Translucency", MobileUiStrings.settingsGlassTranslucencyTitle(false))
    }

    @Test
    fun glassBlurScalesRadiusAndPreservesBaseline() {
        val base = 16.dp
        assertEquals(base, scaleGlassBlurRadius(base, 50))
        assertEquals(0.dp, scaleGlassBlurRadius(base, 0))
        assertEquals(32.dp, scaleGlassBlurRadius(base, 100))
        assertEquals(0.dp, scaleGlassBlurRadius(base, -25))
        assertEquals(32.dp, scaleGlassBlurRadius(base, 150))

        assertEquals("背景磨砂", MobileUiStrings.settingsGlassBlurTitle(true))
        assertEquals("Glass Blur", MobileUiStrings.settingsGlassBlurTitle(false))
    }

    @Test
    fun virtualDisplayNumberingIsSequentialRegardlessOfSlot() {
        val afterDelete = listOf(
            mon(0, isVirtual = true, slot = 2),
            mon(1, isVirtual = true, slot = 3),
        )
        assertEquals("虚拟屏 1", monitorTitle(true, afterDelete, 0))
        assertEquals("虚拟屏 2", monitorTitle(true, afterDelete, 1))
        assertEquals("Virtual 1", monitorTitle(false, afterDelete, 0))
        assertEquals("Virtual 2", monitorTitle(false, afterDelete, 1))

        val privacyAuto = listOf(
            mon(0, primary = true),
            mon(1, isVirtual = true, slot = 0),
        )
        assertEquals("主屏 1", monitorTitle(true, privacyAuto, 0))
        assertEquals("虚拟屏 1", monitorTitle(true, privacyAuto, 1))
        assertEquals("Virtual 1", monitorTitle(false, privacyAuto, 1))

        val singleVirtual = listOf(mon(0, isVirtual = true, slot = 3))
        assertEquals("虚拟屏 1", monitorTitle(true, singleVirtual, 0))
    }
}
