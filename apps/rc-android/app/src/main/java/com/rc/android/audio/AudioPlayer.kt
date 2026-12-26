package com.rc.android.audio

import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRouting
import android.media.AudioTrack
import android.os.Build
import android.os.SystemClock
import android.util.Log
import java.nio.ByteBuffer
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicLong

/**
 * Low-latency streaming PCM16 audio playback backed by Android [AudioTrack].
 *
 * Thread-safe: [writePcm] may be called from native worker threads while
 * [stopAndRelease] is invoked from UI/lifecycle threads.
 */
class AudioPlayer(audioManager: AudioManager? = null) {
    private val lock = Any()
    private val generation = AtomicLong()
    @Volatile
    private var audioManager: AudioManager? = audioManager
    private val mediaAttributes: AudioAttributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_MEDIA)
        .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE)
        .build()
    private var trackGeneration = 0L
    private var nextBuildWarningMs = 0L
    private var nextShortWriteWarningMs = 0L
    private var track: AudioTrack? = null
    private var routingListener: AudioRouting.OnRoutingChangedListener? = null
    private var currentSampleRate: Int = 0
    private var currentChannels: Int = 0
    private var trackIsBluetooth = false
    private var trackRoutedDeviceId = 0
    private var routeRebuildPending = false
    private var pendingRouteIsBluetooth: Boolean? = null
    /** Frames written into [track]; wraps like its playback head. */
    private var framesWritten: Int = 0
    private var lastHead: Int = 0
    private var lastHeadAdvanceMs: Long = 0L
    /** Dropping packets until the queue is down to the low watermark; how many so far. */
    private var draining = false
    private var dropped = 0
    /** Bounded frame-aligned tail bytes left over from short non-blocking writes. */
    private var pendingBytes = ByteArray(0)
    private var pendingOffset = 0
    private var pendingSize = 0

    fun setAudioManager(manager: AudioManager?) {
        audioManager = manager
    }

    fun currentGeneration(): Long = generation.get()

    fun writePcm(sampleRate: Int, channels: Int, pcm16: ByteBuffer, expectedGeneration: Long) {
        if (sampleRate <= 0 || channels !in 1..2) return
        val bytes = pcm16.remaining()
        val frameBytes = channels * 2
        val validBytes = bytes - bytes % frameBytes
        if (validBytes <= 0) return

        synchronized(lock) {
            if (expectedGeneration != generation.get()) return
            if (trackGeneration != expectedGeneration) {
                retireTrackLocked()
                trackGeneration = expectedGeneration
            }
            val activeTrack = ensureTrackLocked(sampleRate, channels, validBytes) ?: return
            try {
                if (activeTrack.playState != AudioTrack.PLAYSTATE_PLAYING) {
                    activeTrack.play()
                }
                val nowMs = SystemClock.elapsedRealtime()
                val head = activeTrack.playbackHeadPosition
                val headDelta = head - lastHead
                val queuedMs = (framesWritten - head).toLong() * 1000L / sampleRate
                if ((lastHead != 0 && (head == 0 || headDelta < 0)) || queuedMs < 0L) {
                    Log.w(
                        TAG,
                        "AudioTrack playback head reset/regressed (head=$head, lastHead=$lastHead, queuedMs=$queuedMs); resetting track",
                    )
                    retireTrackLocked()
                    return
                }
                if (head != lastHead) {
                    lastHead = head
                    lastHeadAdvanceMs = nowMs
                } else if (framesWritten > 0) {
                    if (lastHeadAdvanceMs == 0L) {
                        lastHeadAdvanceMs = nowMs
                    } else if (
                        (draining && nowMs - lastHeadAdvanceMs >= HEAD_STALL_RESET_MS) ||
                        (head == 0 && framesWritten > sampleRate && nowMs - lastHeadAdvanceMs >= START_STALL_RESET_MS)
                    ) {
                        Log.w(TAG, "AudioTrack playback head stalled (head=$head, draining=$draining); resetting track")
                        retireTrackLocked()
                        return
                    }
                }
                // The native side keeps at most 80 ms queued, but it counts from the first write:
                // an output that starts late (a speaker wakes up in 70-160 ms, BT A2DP longer)
                // leaves what came meanwhile in the track as lasting delay. Over the high watermark,
                // drop packets down to the low watermark to avoid oscillating on the limit.
                val maxQueuedMs = if (trackIsBluetooth) MAX_QUEUED_MS_BT else MAX_QUEUED_MS
                val lowQueuedMs = if (trackIsBluetooth) LOW_QUEUED_MS_BT else LOW_QUEUED_MS
                if (head != 0) {
                    if (queuedMs > maxQueuedMs) draining = true
                    if (draining) {
                        if (queuedMs > lowQueuedMs) {
                            dropped++
                            pendingOffset = 0
                            pendingSize = 0
                            return
                        }
                        Log.i(TAG, "dropped $dropped packet(s) to bring the queue down to $queuedMs ms")
                        draining = false
                        dropped = 0
                    }
                }
                // Stop may have overtaken a slow build/play. Only an already in-flight
                // nonblocking write can still finish on the retired track.
                if (expectedGeneration != generation.get()) return
                val maxPendingBytes = ((sampleRate.toLong() * MAX_PENDING_MS / 1000L).toInt() * frameBytes)
                    .coerceAtLeast(frameBytes)
                if (pendingSize > 0) {
                    val flushed = activeTrack.write(
                        pendingBytes,
                        pendingOffset,
                        pendingSize,
                        AudioTrack.WRITE_NON_BLOCKING,
                    )
                    if (flushed < 0) {
                        Log.w(TAG, "AudioTrack.write failed with code $flushed; resetting track")
                        retireTrackLocked()
                        return
                    }
                    if (flushed > 0) {
                        framesWritten += flushed / frameBytes
                        pendingOffset += flushed
                        pendingSize -= flushed
                        if (pendingSize == 0) pendingOffset = 0
                    }
                    if (pendingSize > 0) {
                        queuePendingLocked(pcm16, validBytes, frameBytes, maxPendingBytes)
                        return
                    }
                }
                val written = activeTrack.write(pcm16, validBytes, AudioTrack.WRITE_NON_BLOCKING)
                if (written < 0) {
                    Log.w(TAG, "AudioTrack.write failed with code $written; resetting track")
                    retireTrackLocked()
                } else {
                    if (written > 0) framesWritten += written / frameBytes
                    val remaining = validBytes - written
                    if (remaining > 0) {
                        queuePendingLocked(pcm16, remaining, frameBytes, maxPendingBytes)
                        if (nowMs >= nextShortWriteWarningMs) {
                            nextShortWriteWarningMs = nowMs + WARN_INTERVAL_MS
                            Log.w(
                                TAG,
                                "AudioTrack buffer full: wrote $written of $validBytes bytes (pending=$pendingSize)",
                            )
                        }
                    }
                }
            } catch (e: IllegalStateException) {
                Log.w(TAG, "AudioTrack write illegal state: ${e.message}")
                retireTrackLocked()
            } catch (e: Throwable) {
                Log.w(TAG, "AudioTrack write error: ${e.message}")
                retireTrackLocked()
            }
        }
    }

    fun stopAndRelease() {
        val retired = generation.getAndIncrement()
        cleanup.execute {
            val old = synchronized(lock) {
                if (trackGeneration == retired) detachTrackLocked() else null
            }
            if (old != null) releaseTrack(old.first, old.second)
        }
    }

    private fun queuePendingLocked(
        src: ByteBuffer,
        count: Int,
        frameBytes: Int,
        maxPendingBytes: Int,
    ) {
        val misalign = count % frameBytes
        if (misalign > 0) {
            src.position(src.position() + misalign)
        }
        val alignedCount = count - misalign
        if (alignedCount <= 0) return

        if (alignedCount >= maxPendingBytes) {
            src.position(src.position() + (alignedCount - maxPendingBytes))
            if (pendingBytes.size < maxPendingBytes) {
                pendingBytes = ByteArray(maxPendingBytes)
            }
            src.get(pendingBytes, 0, maxPendingBytes)
            pendingOffset = 0
            pendingSize = maxPendingBytes
            return
        }

        val keepPending = (maxPendingBytes - alignedCount).coerceAtMost(pendingSize)
        val dropPending = pendingSize - keepPending
        if (dropPending > 0) {
            pendingOffset += dropPending
            pendingSize = keepPending
        }
        if (pendingBytes.size < maxPendingBytes) {
            val resized = ByteArray(maxPendingBytes)
            if (pendingSize > 0) {
                System.arraycopy(pendingBytes, pendingOffset, resized, 0, pendingSize)
            }
            pendingBytes = resized
            pendingOffset = 0
        } else if (pendingOffset + pendingSize + alignedCount > pendingBytes.size) {
            if (pendingSize > 0) {
                System.arraycopy(pendingBytes, pendingOffset, pendingBytes, 0, pendingSize)
            }
            pendingOffset = 0
        }
        src.get(pendingBytes, pendingOffset + pendingSize, alignedCount)
        pendingSize += alignedCount
    }

    private fun isBluetoothOutputType(type: Int): Boolean {
        if (type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP || type == AudioDeviceInfo.TYPE_HEARING_AID) {
            return true
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            (type == AudioDeviceInfo.TYPE_BLE_HEADSET || type == AudioDeviceInfo.TYPE_BLE_SPEAKER)
        ) {
            return true
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            type == AudioDeviceInfo.TYPE_BLE_BROADCAST
        ) {
            return true
        }
        return false
    }

    private fun isBluetoothOutputActive(): Boolean {
        val am = audioManager ?: return false
        return runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                am.getAudioDevicesForAttributes(mediaAttributes).any { isBluetoothOutputType(it.type) }
            } else {
                am.getDevices(AudioManager.GET_DEVICES_OUTPUTS).any { isBluetoothOutputType(it.type) }
            }
        }.getOrDefault(false)
    }

    private fun ensureTrackLocked(sampleRate: Int, channels: Int, packetBytes: Int): AudioTrack? {
        val existing = track
        if (existing != null &&
            existing.state == AudioTrack.STATE_INITIALIZED &&
            currentSampleRate == sampleRate &&
            currentChannels == channels &&
            !routeRebuildPending
        ) {
            return existing
        }

        val routeOverride = if (routeRebuildPending) pendingRouteIsBluetooth else null
        val useBluetooth = routeOverride ?: isBluetoothOutputActive()
        retireTrackLocked()

        val channelMask = if (channels == 1) {
            AudioFormat.CHANNEL_OUT_MONO
        } else {
            AudioFormat.CHANNEL_OUT_STEREO
        }
        val frameBytes = channels * 2
        val minBuf = AudioTrack.getMinBufferSize(
            sampleRate,
            channelMask,
            AudioFormat.ENCODING_PCM_16BIT,
        )
        val targetBufMs = if (useBluetooth) BT_BUFFER_MS else LOW_LATENCY_BUFFER_MS
        val targetBuf = ((sampleRate.toLong() * targetBufMs) / 1000L).toInt() * frameBytes
        val baseMin = if (minBuf > 0) minBuf else targetBuf
        val cappedPacket = packetBytes.coerceAtMost(targetBuf)
        // At least 100 ms for speaker/wired (240 ms for BT A2DP): the native worker queues
        // up to 80 ms plus one packet, and BT A2DP needs extra headroom to avoid underruns.
        val rawBuf = maxOf(baseMin * 2, targetBuf, cappedPacket * 4, frameBytes * 4)
        val bufferSize = ((rawBuf + frameBytes - 1) / frameBytes) * frameBytes

        val built = if (useBluetooth) {
            buildTrack(sampleRate, channelMask, bufferSize, lowLatency = false)
        } else {
            buildTrack(sampleRate, channelMask, bufferSize, lowLatency = true)
                ?: buildTrack(sampleRate, channelMask, bufferSize, lowLatency = false)
        } ?: return null

        if (!useBluetooth && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // Non-BT outputs without a fast path (e.g. some USB DACs) wait for a full buffer
            // by default (~100 ms) before they play: start after one packet instead.
            runCatching { built.setStartThresholdInFrames((cappedPacket / frameBytes).coerceAtLeast(1)) }
                .onFailure { Log.w(TAG, "setStartThresholdInFrames failed: ${it.message}") }
        }

        val listener = AudioRouting.OnRoutingChangedListener { routing ->
            val routed = routing.routedDevice ?: return@OnRoutingChangedListener
            val routedIsBt = isBluetoothOutputType(routed.type)
            synchronized(lock) {
                if (track !== routing) return@synchronized
                val prevDeviceId = trackRoutedDeviceId
                if (prevDeviceId == 0) {
                    trackRoutedDeviceId = routed.id
                    if (routedIsBt != trackIsBluetooth) {
                        pendingRouteIsBluetooth = routedIsBt
                        routeRebuildPending = true
                    }
                } else if (routed.id != prevDeviceId) {
                    pendingRouteIsBluetooth = routedIsBt
                    routeRebuildPending = true
                }
            }
        }
        runCatching { built.addOnRoutingChangedListener(listener, null) }
            .onFailure { Log.w(TAG, "addOnRoutingChangedListener failed: ${it.message}") }

        try {
            built.play()
        } catch (e: Throwable) {
            warnBuild { "AudioTrack.play failed: ${e.message}" }
            cleanup.execute { releaseTrack(built, listener) }
            return null
        }

        track = built
        routingListener = listener
        trackIsBluetooth = useBluetooth
        val initialRouted = runCatching { built.routedDevice }.getOrNull()
        trackRoutedDeviceId = initialRouted?.id ?: 0
        if (initialRouted != null && isBluetoothOutputType(initialRouted.type) != useBluetooth) {
            pendingRouteIsBluetooth = isBluetoothOutputType(initialRouted.type)
            routeRebuildPending = true
        }
        framesWritten = 0
        lastHead = 0
        lastHeadAdvanceMs = 0L
        draining = false
        dropped = 0
        pendingOffset = 0
        pendingSize = 0
        currentSampleRate = sampleRate
        currentChannels = channels
        return built
    }

    private fun buildTrack(
        sampleRate: Int,
        channelMask: Int,
        bufferSize: Int,
        lowLatency: Boolean,
    ): AudioTrack? {
        return try {
            val format = AudioFormat.Builder()
                .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                .setSampleRate(sampleRate)
                .setChannelMask(channelMask)
                .build()
            val builder = AudioTrack.Builder()
                .setAudioAttributes(mediaAttributes)
                .setAudioFormat(format)
                .setBufferSizeInBytes(bufferSize)
                .setTransferMode(AudioTrack.MODE_STREAM)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                builder.setPerformanceMode(
                    if (lowLatency) {
                        AudioTrack.PERFORMANCE_MODE_LOW_LATENCY
                    } else {
                        AudioTrack.PERFORMANCE_MODE_NONE
                    },
                )
            }
            val candidate = builder.build()
            if (candidate.state == AudioTrack.STATE_INITIALIZED) {
                candidate
            } else {
                warnBuild { "AudioTrack not initialized (rate=$sampleRate, lowLatency=$lowLatency)" }
                cleanup.execute { releaseTrack(candidate) }
                null
            }
        } catch (e: Throwable) {
            warnBuild { "AudioTrack build failed (rate=$sampleRate, lowLatency=$lowLatency): ${e.message}" }
            null
        }
    }

    private inline fun warnBuild(message: () -> String) {
        val now = SystemClock.elapsedRealtime()
        if (now >= nextBuildWarningMs) {
            nextBuildWarningMs = now + WARN_INTERVAL_MS
            Log.w(TAG, message())
        }
    }

    private fun detachTrackLocked(): Pair<AudioTrack, AudioRouting.OnRoutingChangedListener?>? {
        val oldTrack = track
        val oldListener = routingListener
        track = null
        routingListener = null
        trackIsBluetooth = false
        trackRoutedDeviceId = 0
        routeRebuildPending = false
        pendingRouteIsBluetooth = null
        framesWritten = 0
        lastHead = 0
        lastHeadAdvanceMs = 0L
        draining = false
        dropped = 0
        pendingOffset = 0
        pendingSize = 0
        return oldTrack?.let { it to oldListener }
    }

    private fun retireTrackLocked() {
        val old = detachTrackLocked() ?: return
        cleanup.execute { releaseTrack(old.first, old.second) }
    }

    companion object {
        private val cleanup = Executors.newSingleThreadExecutor { Thread(it, "rc-audio-release").apply { isDaemon = true } }
        private const val WARN_INTERVAL_MS = 5_000L

        private fun releaseTrack(
            old: AudioTrack,
            listener: AudioRouting.OnRoutingChangedListener? = null,
        ) {
            if (listener != null) {
                runCatching { old.removeOnRoutingChangedListener(listener) }
            }
            try {
                if (old.playState == AudioTrack.PLAYSTATE_PLAYING) {
                    old.pause()
                    old.flush()
                }
                if (old.state == AudioTrack.STATE_INITIALIZED) old.stop()
            } catch (e: IllegalStateException) {
                Log.w(TAG, "AudioTrack stop failed", e)
            } finally {
                try {
                    old.release()
                } catch (e: IllegalStateException) {
                    Log.w(TAG, "AudioTrack release failed", e)
                }
            }
        }

        private const val TAG = "AudioPlayer"
        private const val LOW_LATENCY_BUFFER_MS = 100
        private const val BT_BUFFER_MS = 240
        private const val MAX_QUEUED_MS = 100
        private const val LOW_QUEUED_MS = 60
        private const val MAX_QUEUED_MS_BT = 220
        private const val LOW_QUEUED_MS_BT = 140
        private const val MAX_PENDING_MS = 40
        private const val HEAD_STALL_RESET_MS = 600L
        private const val START_STALL_RESET_MS = 1_500L
    }
}
