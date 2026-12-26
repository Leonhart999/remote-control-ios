package com.rc.android.audio

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioRouting
import android.media.AudioTrack
import android.os.Handler
import android.os.HandlerThread
import android.os.SystemClock
import android.util.Log
import java.nio.ByteBuffer
import java.util.concurrent.atomic.AtomicLong

/**
 * Streaming PCM16 audio playback backed by Android [AudioTrack].
 *
 * Thread-safe: [writePcm] may be called from native worker threads while
 * [stopAndRelease] is invoked from UI/lifecycle threads.
 */
class AudioPlayer(private val onRouteChanged: () -> Unit) {
    private val lock = Any()
    private val generation = AtomicLong()
    private var trackGeneration = 0L
    private var nextBuildWarningMs = 0L
    private var nextShortWriteWarningMs = 0L
    private var track: AudioTrack? = null
    private var currentSampleRate: Int = 0
    private var currentChannels: Int = 0
    private var routedDeviceId: Int? = null
    private val routing = AudioRouting.OnRoutingChangedListener(::handleRoute)

    fun currentGeneration(): Long = generation.get()

    fun writePcm(sampleRate: Int, channels: Int, pcm16: ByteBuffer, expectedGeneration: Long, audible: Boolean) {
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
        control.post {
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
        // Keep at least 100 ms of capacity without overriding the route's startup threshold.
        val rawBuf = maxOf(baseMin * 2, fallbackBuf, cappedPacket * 4, frameBytes * 4)
        val bufferSize = ((rawBuf + frameBytes - 1) / frameBytes) * frameBytes

        val built = buildTrack(sampleRate, channelMask, bufferSize) ?: return null
        try {
            built.play()
            built.addOnRoutingChangedListener(routing, control)
        } catch (e: Throwable) {
            warnBuild { "AudioTrack.play failed: ${e.message}" }
            control.post { releaseTrack(built) }
            return null
        }

        track = built
        // A route may already be active before the listener was registered.
        control.post { handleRoute(built) }
        currentSampleRate = sampleRate
        currentChannels = channels
        return built
    }

    private fun buildTrack(
        sampleRate: Int,
        channelMask: Int,
        bufferSize: Int,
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
            val candidate = AudioTrack.Builder()
                .setAudioAttributes(attrs)
                .setAudioFormat(format)
                .setBufferSizeInBytes(bufferSize)
                .setTransferMode(AudioTrack.MODE_STREAM)
                .setPerformanceMode(AudioTrack.PERFORMANCE_MODE_NONE)
                .build()
            if (candidate.state == AudioTrack.STATE_INITIALIZED) {
                candidate
            } else {
                warnBuild { "AudioTrack not initialized (rate=$sampleRate)" }
                control.post { releaseTrack(candidate) }
                null
            }
        } catch (e: Throwable) {
            warnBuild { "AudioTrack build failed (rate=$sampleRate): ${e.message}" }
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
        routedDeviceId = null
        it?.removeOnRoutingChangedListener(routing)
    }

    private fun handleRoute(source: AudioRouting) {
        synchronized(lock) {
            if (track !== source || trackGeneration != generation.get()) return
            val id = source.routedDevice?.id ?: return
            if (routedDeviceId == id) return
            if (routedDeviceId == null) {
                routedDeviceId = id
                return
            }
            retireTrackLocked()
        }
        onRouteChanged()
    }

    private fun retireTrackLocked() {
        val old = detachTrackLocked() ?: return
        control.post { releaseTrack(old) }
    }

    companion object {
        private val control = Handler(HandlerThread("rc-audio-route").apply {
            isDaemon = true
            start()
        }.looper)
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
