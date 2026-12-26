package com.rc.android.model

import com.rc.android.nativebridge.extractJsonU64
import org.junit.Assert.assertEquals
import org.junit.Test

class WindowCardOrderTest {
    @Test fun thumbnailMatchesUnsignedWindowHandleWithoutRounding() {
        val source = """{"hwnd":9223372036854775809}"""
        assertEquals(Long.MIN_VALUE + 1L, extractJsonU64(source, "hwnd")?.toLong())
        assertEquals(ULong.MAX_VALUE, extractJsonU64("""{"format":1,"fingerprint":18446744073709551615}""", "fingerprint"))
    }

    private fun win(hwnd: Long) = RunningWindowItem(hwnd = hwnd, id = hwnd.toString(), appKey = "a$hwnd", appName = "", title = "")

    private fun order(shown: List<Long>, pc: List<Long>) = keepCardOrder(shown, pc.map(::win)).map { it.hwnd }

    @Test fun firstListKeepsThePcOrder() {
        assertEquals(listOf(3L, 1L, 2L), order(emptyList(), listOf(3, 1, 2)))
    }

    @Test fun aTappedWindowStaysInPlace() {
        // The PC put window 2 in front after the tap.
        assertEquals(listOf(1L, 2L, 3L), order(listOf(1, 2, 3), listOf(2, 1, 3)))
    }

    @Test fun newWindowsGoFirstAndClosedOnesDropOut() {
        assertEquals(listOf(9L, 1L, 3L), order(listOf(1, 2, 3), listOf(3, 9, 1)))
    }
}
