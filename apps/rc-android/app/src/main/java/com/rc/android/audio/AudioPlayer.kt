package com.rc.android.audio

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.os.Build
import android.os.SystemClock
import android.util.Log
import java.nio.ByteBuffer
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicLong
import com.rc.android.nativebridge.RcNative

/**
 * Low-latency streaming PCM16 audio playback backed by Android [AudioTrack].
 *
 * Thread-safe: [writePcm] may be called from native worker threads while
 * [stopAndRelease] is invoked from UI/lifecycle threads.
 */
class AudioPlayer {
    private val lock = Any()
    private val generation = AtomicLong()
    private var trackGeneration = 0L
    private var nextBuildWarningMs = 0L
    private var nextShortWriteWarningMs = 0L
    private var track: AudioTrack? = null
    private var currentSampleRate: Int = 0
    private var currentChannels: Int = 0
    /** Frames written into [track]; wraps like its playback head. */
    private var framesWritten: Int = 0
    private var sink = 0L
    private var sinkToken = 0L
    private var accountedHead = 0
    private var reportsPlayback = false

    fun currentGeneration(): Long = generation.get()

    fun writePcm(token: Long, sampleRate: Int, channels: Int, pcm16: ByteBuffer, expectedGeneration: Long, audible: Boolean) {
        if (sampleRate <= 0 || channels !in 1..2) return
        val bytes = pcm16.remaining()
        val frameBytes = channels * 2
        val validBytes = bytes - bytes % frameBytes
        if (validBytes <= 0) return

        synchronized(lock) {
            if (expectedGeneration != generation.get()) return
            if (trackGeneration != expectedGeneration || (sinkToken != 0L && sinkToken != token)) {
                retireTrackLocked()
                trackGeneration = expectedGeneration
            }
            if (!audible) {
                retireTrackLocked()
                return
            }
            val activeTrack = ensureTrackLocked(sampleRate, channels, validBytes) ?: return
            try {
                if (activeTrack.playState != AudioTrack.PLAYSTATE_PLAYING) {
                    activeTrack.play()
                }
                // Stop may have overtaken a slow build/play. Only an already in-flight
                // nonblocking write can still finish on the retired track.
                if (expectedGeneration != generation.get()) return
                val written = activeTrack.write(pcm16, validBytes, AudioTrack.WRITE_NON_BLOCKING)
                val accepted = written.coerceAtLeast(0) / frameBytes
                framesWritten += accepted
                if (sinkToken == 0L) {
                    // The first callback (also after a format change) was not charged by Rust.
                    accountedHead = framesWritten
                    if (reportsPlayback && written >= 0 &&
                        RcNative.nativeReportMedia(token, RcNative.MEDIA_AUDIO_OPEN, ++sink, sampleRate, channels) == RcNative.RC_OK) sinkToken = token
                } else {
                    val discarded = validBytes / frameBytes - accepted
                    if (discarded != 0) RcNative.nativeReportMedia(token, RcNative.MEDIA_AUDIO_DISCARDED, sink, discarded, 0)
                    if (accepted != 0) {
                        activeTrack.notificationMarkerPosition = framesWritten
                        reportPlayback(activeTrack)
                    }
                }
                if (written < 0) {
                    Log.w(TAG, "AudioTrack.write failed with code $written; resetting track")
                    retireTrackLocked()
                } else if (written < validBytes) {
                    val now = SystemClock.elapsedRealtime()
                    if (now >= nextShortWriteWarningMs) {
                        nextShortWriteWarningMs = now + WARN_INTERVAL_MS
                        Log.w(TAG, "AudioTrack buffer full: wrote $written of $validBytes bytes")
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
            if (old != null) releaseTrack(old)
        }
    }

    private fun ensureTrackLocked(sampleRate: Int, channels: Int, packetBytes: Int): AudioTrack? {
        val existing = track
        if (existing != null &&
            existing.state == AudioTrack.STATE_INITIALIZED &&
            currentSampleRate == sampleRate &&
            currentChannels == channels
        ) {
            return existing
        }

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
        val fallbackBuf = (sampleRate / 10) * frameBytes
        val baseMin = if (minBuf > 0) minBuf else fallbackBuf
        val cappedPacket = packetBytes.coerceAtMost(fallbackBuf)
        // At least 100 ms: the native worker queues up to 80 ms plus one packet,
        // and a non-blocking write into a smaller buffer drops the tail (a click).
        val rawBuf = maxOf(baseMin * 2, fallbackBuf, cappedPacket * 4, frameBytes * 4)
        val bufferSize = ((rawBuf + frameBytes - 1) / frameBytes) * frameBytes

        val built = buildTrack(sampleRate, channelMask, bufferSize, lowLatency = true)
            ?: buildTrack(sampleRate, channelMask, bufferSize, lowLatency = false)
            ?: return null

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // Outputs without a fast path (Bluetooth, many USB DACs) wait for a full buffer
            // by default (~100 ms) before they play: start after one packet instead.
            runCatching { built.setStartThresholdInFrames((cappedPacket / frameBytes).coerceAtLeast(1)) }
                .onFailure { Log.w(TAG, "setStartThresholdInFrames failed: ${it.message}") }
        }

        try {
            built.setPlaybackPositionUpdateListener(playback)
            // Power-of-two frame interval also reaches the exact 32-bit playback-head wrap.
            reportsPlayback = built.setPositionNotificationPeriod(Integer.highestOneBit((sampleRate / 100).coerceAtLeast(1))) == AudioTrack.SUCCESS
            built.play()
        } catch (e: Throwable) {
            warnBuild { "AudioTrack.play failed: ${e.message}" }
            cleanup.execute { releaseTrack(built) }
            return null
        }

        track = built
        framesWritten = 0
        accountedHead = 0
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
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE)
                .build()
            val format = AudioFormat.Builder()
                .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                .setSampleRate(sampleRate)
                .setChannelMask(channelMask)
                .build()
            val builder = AudioTrack.Builder()
                .setAudioAttributes(attrs)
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

    private fun detachTrackLocked(): AudioTrack? = track.also {
        track = null
        if (sinkToken != 0L) {
            RcNative.nativeReportMedia(sinkToken, RcNative.MEDIA_AUDIO_CLOSE, sink, 0, 0)
            sinkToken = 0L
        }
        it?.setPlaybackPositionUpdateListener(null)
    }

    // Native playback notifications keep draining the budget even when no new PCM is admitted.
    private fun reportPlayback(source: AudioTrack) = synchronized(lock) {
        if (track !== source || sinkToken == 0L) return@synchronized
        val head = source.playbackHeadPosition
        val played = head - accountedHead // both wrap as unsigned 32-bit frame counts
        if (played > 0) {
            RcNative.nativeReportMedia(sinkToken, RcNative.MEDIA_AUDIO_CONSUMED, sink, played, 0)
            accountedHead = head
        }
    }

    private val playback = object : AudioTrack.OnPlaybackPositionUpdateListener {
        override fun onPeriodicNotification(track: AudioTrack) = reportPlayback(track)
        override fun onMarkerReached(track: AudioTrack) = reportPlayback(track)
    }

    private fun retireTrackLocked() {
        val old = detachTrackLocked() ?: return
        cleanup.execute { releaseTrack(old) }
    }

    companion object {
        private val cleanup = Executors.newSingleThreadExecutor { Thread(it, "rc-audio-release").apply { isDaemon = true } }
        private const val WARN_INTERVAL_MS = 5_000L

        private fun releaseTrack(old: AudioTrack) {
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
    }
}
