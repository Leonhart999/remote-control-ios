package com.rc.android.ui

import org.junit.Assert.assertArrayEquals
import org.junit.Test

class SurfaceContactsTest {
    @Test fun sparseReorderedIdsLiftAndInterruptStayInTheLocalChannel() {
        val frame = SurfaceContacts()
        frame.add(31, 1, .48f, .25f)
        assertArrayEquals(intArrayOf(0, 0x81, 31457, 16384), frame.finish())
        frame.add(19, 1, .5f, 1f)
        frame.add(31, 2, .5f, 0f)
        assertArrayEquals(intArrayOf(1, 0x81, 32768, 65535, 0, 0x82, 32768, 0), frame.finish())
        frame.add(31, 3, 1.1f, -.1f)
        frame.add(19, 2, .5f, .5f)
        assertArrayEquals(intArrayOf(0, 0x83, 65535, 0, 1, 0x82, 32768, 32768), frame.finish())
        assertArrayEquals(intArrayOf(0, 0x84, 0, 0), frame.cancel())
        frame.add(19, 2, .5f, .5f)
        assertArrayEquals(intArrayOf(), frame.finish())
    }

    @Test fun eleventhContactNeverAliasesAndOnlyNewDownCanTakeReleasedSlot() {
        val frame = SurfaceContacts()
        repeat(11) { frame.add(20 + it, 1, 0f, 0f) }
        assertArrayEquals(IntArray(40) { when (it % 4) { 0 -> it / 4; 1 -> 0x81; else -> 0 } }, frame.finish())
        frame.add(25, 3, 0f, 0f)
        frame.add(30, 2, 1f, 1f)
        assertArrayEquals(intArrayOf(5, 0x83, 0, 0), frame.finish())
        frame.add(77, 1, 0f, 0f)
        assertArrayEquals(intArrayOf(5, 0x81, 0, 0), frame.finish())
    }
}
