package com.rc.android.state

import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class SavedBatchFilesTest {
    @get:Rule val dir = TemporaryFolder()
    @Test fun onlyManifestPathsCanBePublished() {
        val root = dir.newFolder("RemoteControl").canonicalFile
        root.resolve("unrelated.jpg").writeText("old")
        val second = root.resolve("photo (1).jpg").apply { writeText("new") }
        assertEquals(listOf(second), savedBatchFiles(root, listOf(second.path)))
        assertTrue(savedBatchFiles(root, emptyList()).isEmpty())
        val outside = dir.newFile("other").canonicalFile
        assertThrows(IllegalArgumentException::class.java) { savedBatchFiles(root, listOf(outside.path)) }
        assertThrows(IllegalArgumentException::class.java) { savedBatchFiles(root, listOf(root.path)) }
    }
}
