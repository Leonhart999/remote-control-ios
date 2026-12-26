package com.rc.android.state

import android.content.Intent
import androidx.compose.runtime.mutableStateOf
import com.rc.android.model.AppLanguage
import com.rc.android.model.AppLayer
import com.rc.android.ui.MobileUiStrings
import com.rc.android.ui.usesChinese
import com.rc.android.ui.takeFileSendPeer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class FileTransferTest {
    @Test fun startupCleanupLeavesActiveTransfersAndOtherCachesAlone() {
        val cache = java.nio.file.Files.createTempDirectory("file-transfer").toFile()
        try {
            val other = cache.resolve("other").apply { writeText("keep") }
            val root = cache.resolve("transfer")
            val part = root.resolve("job/.partial.rcpart")
            assertTrue(part.parentFile!!.mkdirs())
            part.writeText("partial")
            root.resolve("leftover").writeText("old")
            clearTransferCache(root, idle = false)
            assertTrue(part.exists())
            clearTransferCache(root, idle = true)
            assertTrue(root.list()!!.isEmpty())
            assertEquals("keep", other.readText())
        } finally {
            cache.deleteRecursively()
        }
    }

    @Test fun onlyBackgroundAppPostsIncomingTextNotification() {
        for (layer in AppLayer.values()) {
            assertFalse(shouldNotifyText(true, layer))
            assertTrue(shouldNotifyText(false, layer))
        }
    }

    @Test fun notificationRequiresAnUnlockedDeviceAndALiveTokenWithoutConsumingText() {
        val first = ReceivedText("peer", "job", "1", "hello")
        val link = ReceivedText("peer", "job", "2", "https://example.org")
        val queue = listOf(first, link)
        assertNull(queue.notificationText(link.token, true))
        assertNull(queue.notificationText(link.token, null))
        assertNull(queue.notificationText(null, false))
        assertNull(queue.notificationText(link.notificationTag, false))
        assertEquals(link, queue.notificationText(link.token, false))
        assertEquals(listOf(first, link), queue)
        assertNull((queue - link).notificationText(link.token, false))
    }

    @Test fun transferTextUsesUtf8BytesAndRejectsInvalidInput() {
        assertTrue(validTransferText("🚀".repeat(16_384)))
        assertFalse(validTransferText("🚀".repeat(16_384) + "x"))
        assertFalse(validTransferText("\uD800"))
        assertFalse(validTransferText("a\u0000b"))
        assertFalse(validTransferText("  \n"))
    }

    @Test fun onlyCompleteWebLinksCanBeOpened() {
        for (link in listOf("https://example.com/a:b?q=中文", "HTTP://localhost:8080/", "https://[::1]/")) {
            assertTrue(link, isWebLink(link))
        }
        for (text in listOf("https://", "https:///path", "see https://example.com", "https://a\n",
            "https://a b", "https://a\\b", "https://user@host", "https://a:70000", "file:///tmp", "intent://host")) {
            assertFalse(text, isWebLink(text))
        }
    }

    @Test fun shareIntentPrefersStreamsAndPreservesTextOnce() {
        val clip = listOf("https://example.org")
        assertEquals("https://example.org", sharedText(Intent.ACTION_SEND, false, clip.first(), clip))
        assertEquals("https://example.org", sharedText(Intent.ACTION_SEND, false, null, clip))
        assertEquals("A\nB", sharedText(Intent.ACTION_SEND_MULTIPLE, false, listOf("A", "B"), emptyList()))
        assertNull(sharedText(Intent.ACTION_SEND, true, "photo caption", clip))
        assertNull(sharedText(Intent.ACTION_VIEW, false, "ignore", clip))
    }

    @Test fun sanitizesDisplayNameWithoutLosingTheExtension() {
        assertEquals("shot_23_59_.jpg", transferFileName("album/shot:23:59\u0000.jpg"))
        assertEquals("_notes.txt", transferFileName("folder\\\u007fnotes.txt"))
        for (name in listOf(null, "", ".", "..", "   ")) assertEquals("file", transferFileName(name))
        assertEquals("application/vnd.android.package-archive", fileMime("test.APK"))
    }

    @Test fun takeFileSendPeerConsumesPendingPeerOnce() {
        val pendingPeer = mutableStateOf<String?>("device-A")
        assertEquals("device-A", takeFileSendPeer(pendingPeer))
        assertNull(takeFileSendPeer(pendingPeer))
    }

    @Test fun transferSnapshotExposesRustPhaseAndProgressSemantics() {
        val sending = FileTransferSnapshot(
            jobId = "job-1",
            peerId = "peer-a",
            direction = "Send",
            phase = "Transferring",
            title = "archive.zip",
            filesDone = 1,
            filesTotal = 3,
            bytesDone = 84_000_000L,
            bytesTotal = 200_000_000L,
            speedBps = 8_200_000.0,
            etaSecs = 14L,
            primarySavedPath = null,
            savedDir = null,
            errorMessage = null,
            canRetry = false,
            canCancel = true,
            updatedAtMs = 1_700_000_000_000L,
            progressLine = "42% · 84 / 200 MB · 8.2 MB/s",
        )
        assertFalse(sending.isReceive)
        assertTrue(sending.isActive)
        assertFalse(sending.isTerminal)
        assertTrue(sending.canCancel)
        assertFalse(sending.canRetry)
        assertEquals(0.42f, sending.progressFraction, 0.001f)
        val sent = sending.copy(phase = "Completed", canCancel = false)
        assertTrue(sent.canOpenRemoteDirectory("peer-a"))
        assertFalse(sent.canOpenRemoteDirectory("peer-b"))
        assertFalse(sent.canOpenRemoteDirectory(null))
        assertFalse(sent.copy(direction = "Receive").canOpenRemoteDirectory("peer-a"))
        assertFalse(sending.canOpenRemoteDirectory("peer-a"))

        val reconnecting = sending.copy(phase = "Reconnecting", bytesTotal = 0L)
        assertTrue(reconnecting.isActive)
        assertFalse(reconnecting.isTerminal)
        assertEquals(0f, reconnecting.progressFraction, 0.001f)

        val failedReceive = sending.copy(
            jobId = "job-2",
            direction = "Receive",
            phase = "Failed",
            bytesDone = 0L,
            bytesTotal = 5_000L,
            savedDir = "/data/user/0/com.rc.android/files/RemoteControl",
            errorMessage = "network lost",
            canRetry = true,
            canCancel = false,
        )
        assertTrue(failedReceive.isReceive)
        assertTrue(failedReceive.isTerminal)
        assertFalse(failedReceive.isActive)
        assertTrue(failedReceive.canRetry)
        assertFalse(failedReceive.canCancel)

        val cancelled = sending.copy(phase = "Cancelled", canCancel = false)
        assertTrue(cancelled.isTerminal)
        assertFalse(cancelled.isActive)
    }

    @Test fun mediaStoreRelativePathPreservesNestedSubdirectories() {
        assertEquals("Download/RemoteControl/", mediaStoreRelativePath(null))
        assertEquals("Download/RemoteControl/", mediaStoreRelativePath(""))
        assertEquals("Download/RemoteControl/", mediaStoreRelativePath("///"))
        assertEquals("Download/RemoteControl/Photos/2026/", mediaStoreRelativePath("Photos/2026"))
        assertEquals("Download/RemoteControl/a/b/", mediaStoreRelativePath("\\a\\b\\"))
    }

    @Test fun transferNotificationReflectsActiveProgressAndThrottlesAtOneHz() {
        val zh = AppLanguage.En.usesChinese()
        val active = FileTransferSnapshot(
            jobId = "j1", peerId = "p1", direction = "Send", phase = "Transferring",
            title = "video.mp4", filesDone = 0, filesTotal = 1, bytesDone = 500, bytesTotal = 1000,
            speedBps = 100.0, etaSecs = 5, primarySavedPath = null, savedDir = null,
            errorMessage = null, canRetry = false, canCancel = true, updatedAtMs = 1L,
            progressLine = "50% · 500 / 1000 B · 100 B/s",
        )
        val notif1 = buildTransferNotificationState(listOf(active), zh)
        assertNotNull(notif1)
        assertEquals("video.mp4", notif1!!.title)
        assertEquals("50% · 500 / 1000 B · 100 B/s", notif1.text)
        assertEquals(500, notif1.progress)
        assertEquals(1000, notif1.max)
        assertFalse(notif1.indeterminate)

        val reconnecting = active.copy(phase = "Reconnecting")
        val notifReconnect = buildTransferNotificationState(listOf(reconnecting), zh)!!
        assertTrue(notifReconnect.text.startsWith(MobileUiStrings.filesFileReconnecting(zh)))

        assertTrue(shouldEmitTransferNotification(null, notif1, nowMs = 1000L, lastEmitMs = 0L))
        assertFalse(shouldEmitTransferNotification(notif1, notif1.copy(progress = 550), nowMs = 1500L, lastEmitMs = 1000L))
        assertTrue(shouldEmitTransferNotification(notif1, notif1.copy(progress = 600), nowMs = 2000L, lastEmitMs = 1000L))
        assertTrue(shouldEmitTransferNotification(notif1, null, nowMs = 1100L, lastEmitMs = 1000L))

        val completed = active.copy(phase = "Completed", bytesDone = 1000)
        assertNull(buildTransferNotificationState(listOf(completed), zh))
    }

    @Test fun staleClearedViewModelDoesNotNotifyWhenActiveOwnerIsForeground() {
        assertTrue(isUiForeground(ownerPresent = true, ownerInForeground = true, selfInForeground = false, selfCleared = true))
        assertFalse(isUiForeground(ownerPresent = true, ownerInForeground = false, selfInForeground = true, selfCleared = false))
        assertTrue(isUiForeground(ownerPresent = false, ownerInForeground = false, selfInForeground = true, selfCleared = false))
        assertFalse(isUiForeground(ownerPresent = false, ownerInForeground = false, selfInForeground = true, selfCleared = true))
    }

    @Test fun publishReceivedDefersWhileAnotherReceiveJobIsActive() {
        val base = FileTransferSnapshot(
            jobId = "r1", peerId = "p1", direction = "Receive", phase = "Completed",
            title = "a.txt", filesDone = 1, filesTotal = 1, bytesDone = 10, bytesTotal = 10,
            speedBps = 0.0, etaSecs = null, primarySavedPath = null, savedDir = "/tmp/recv",
            errorMessage = null, canRetry = false, canCancel = false, updatedAtMs = 1L,
            progressLine = "100%",
        )
        assertEquals("Received", base.publishedView(null, false).phase)
        val publishing = base.copy(phase = "Preparing")
        assertEquals(publishing, base.publishedView(publishing, false))
        assertEquals("Completed", base.publishedView(base, false).phase)
        assertEquals("Completed", base.copy(direction = "Send").publishedView(null, false).phase)
        val activeRecv = base.copy(jobId = "r2", phase = "Transferring")
        val activeSend = base.copy(jobId = "s1", direction = "Send", phase = "Transferring")

        assertFalse(shouldPublishReceived(null, listOf(base)))
        assertFalse(shouldPublishReceived("/tmp/recv", listOf(base, activeRecv)))
        assertTrue(shouldPublishReceived("/tmp/recv", listOf(base, activeSend)))
        assertTrue(shouldPublishReceived("/tmp/recv", listOf(base, activeRecv.copy(phase = "Failed"))))
    }
}
