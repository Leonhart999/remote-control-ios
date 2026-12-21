#include "media.h"
#include <rc_core.h>
#include <multimedia/player_framework/native_avcodec_videodecoder.h>
#include <multimedia/player_framework/native_avcapability.h>
#include <multimedia/player_framework/native_avbuffer.h>
#include <native_window/external_window.h>
#include <ohaudio/native_audiostreambuilder.h>
#include <ohaudio/native_audiorenderer.h>
#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstring>
#include <deque>
#include <memory>
#include <mutex>
#include <thread>
#include <vector>

namespace media {
namespace {
using namespace std::chrono_literals;
using Clock = std::chrono::steady_clock;
std::atomic<uint64_t> active{0};
std::atomic<bool> paused{false};
std::atomic<bool> picture{false};

// 解码器回调仅使用队列锁，不反向获取视频生命周期锁。
struct Decoder {
    // 常态仍按 4 帧限流；仅给同一批到达的重排/重传帧留出额外槽位。
    static constexpr size_t kNormalPending = 4;
    static constexpr size_t kMaxPending = 10;
    static constexpr auto kBurstWindow = 85ms;
    static constexpr size_t kBurstFrameLimit = 512 * 1024;
    struct Slot { uint32_t index; OH_AVBuffer *buffer; };
    struct PendingFrame {
        bool key = false;
        int64_t pts = 0;
        Clock::time_point queuedAt;
        std::vector<uint8_t> data;
    };
    std::mutex queueLock;
    std::condition_variable ready;
    std::deque<Slot> available;
    std::array<PendingFrame, kMaxPending> pendingRing;
    size_t pendingHead = 0;
    size_t pendingCount = 0;
    bool feederBusy = false;
    std::thread feeder;
    std::atomic<bool> failed{false};
    std::atomic<bool> stopping{false};
    // 仅接收线程在 videoLock 下修改。旧帧提交成功不能解除丢帧后的关键帧门控。
    bool needKey = true;
    OH_AVCodec *codec = nullptr;
    int kind, width, height;
    bool started = false;
    int64_t lastPts = -1;

    Decoder(int k, int w, int h) : kind(k), width(w), height(h) {}
    ~Decoder() {
        wake();
        if (feeder.joinable()) feeder.join();
        if (started) OH_VideoDecoder_Stop(codec);
        if (codec) OH_VideoDecoder_Destroy(codec);
        picture = false;
    }
    void wake() {
        std::lock_guard<std::mutex> guard(queueLock);
        stopping = true;
        ready.notify_all();
    }
    bool start(OHNativeWindow *window) {
        const char *mime = kind == 1 ? OH_AVCODEC_MIMETYPE_VIDEO_HEVC : OH_AVCODEC_MIMETYPE_VIDEO_AVC;
        bool usingHw = false;
        OH_AVCapability *cap = OH_AVCodec_GetCapabilityByCategory(mime, false, HARDWARE);
        if (cap) {
            if (const char *name = OH_AVCapability_GetName(cap)) {
                codec = OH_VideoDecoder_CreateByName(name);
                usingHw = codec != nullptr;
            }
        }
        if (!codec) codec = OH_VideoDecoder_CreateByMime(mime);
        if (!codec) return false;
        OH_AVCodecCallback callbacks{};
        callbacks.onError = [](OH_AVCodec*, int32_t, void *ctx) {
            auto &self = *static_cast<Decoder*>(ctx);
            std::lock_guard<std::mutex> guard(self.queueLock);
            self.failed = true;
            self.ready.notify_all();
        };
        callbacks.onStreamChanged = [](OH_AVCodec*, OH_AVFormat*, void*) {};
        callbacks.onNeedInputBuffer = [](OH_AVCodec*, uint32_t index, OH_AVBuffer *buffer, void *ctx) {
            auto &self = *static_cast<Decoder*>(ctx);
            std::lock_guard<std::mutex> guard(self.queueLock);
            self.available.push_back({index, buffer});
            if (self.pendingCount && !self.feederBusy) self.ready.notify_one();
        };
        callbacks.onNewOutputBuffer = [](OH_AVCodec *codec, uint32_t index, OH_AVBuffer*, void *ctx) {
            auto &self = *static_cast<Decoder*>(ctx);
            if (paused || !active) OH_VideoDecoder_FreeOutputBuffer(codec, index);
            else if (OH_VideoDecoder_RenderOutputBuffer(codec, index) != AV_ERR_OK) {
                std::lock_guard<std::mutex> guard(self.queueLock);
                self.failed = true;
                self.ready.notify_all();
            }
            else picture = true;
        };
        if (OH_VideoDecoder_RegisterCallback(codec, callbacks, this) != AV_ERR_OK) return false;
        auto *format = OH_AVFormat_CreateVideoFormat(mime, width, height);
        if (!format) return false;
        int32_t maxInputSize = static_cast<int32_t>(
            std::clamp<int64_t>(static_cast<int64_t>(width) * height, 512 * 1024, 2 * 1024 * 1024));
        OH_AVFormat_SetIntValue(format, OH_MD_KEY_MAX_INPUT_SIZE, maxInputSize);
        if (usingHw && cap && OH_AVCapability_IsFeatureSupported(cap, VIDEO_LOW_LATENCY)) {
            OH_AVFormat_SetIntValue(format, OH_MD_KEY_VIDEO_ENABLE_LOW_LATENCY, 1);
        }
        auto status = OH_VideoDecoder_Configure(codec, format);
        OH_AVFormat_Destroy(format);
        if (status != AV_ERR_OK || OH_VideoDecoder_SetSurface(codec, window) != AV_ERR_OK ||
            OH_VideoDecoder_Prepare(codec) != AV_ERR_OK) return false;
        started = OH_VideoDecoder_Start(codec) == AV_ERR_OK;
        if (started) feeder = std::thread(&Decoder::feederLoop, this);
        return started;
    }
    void pushSlot(const Slot &slot, bool key, int64_t pts, const uint8_t *data, size_t len) {
        auto *dst = OH_AVBuffer_GetAddr(slot.buffer);
        auto capacity = OH_AVBuffer_GetCapacity(slot.buffer);
        if (!dst || capacity <= 0 || len > static_cast<size_t>(capacity)) {
            std::lock_guard<std::mutex> guard(queueLock);
            failed = true;
            ready.notify_all();
            return;
        }
        std::memcpy(dst, data, len);
        lastPts = std::max(lastPts + 1, pts);
        OH_AVCodecBufferAttr attr{lastPts, static_cast<int32_t>(len), 0,
            key ? AVCODEC_BUFFER_FLAGS_SYNC_FRAME : AVCODEC_BUFFER_FLAGS_NONE};
        if (OH_AVBuffer_SetBufferAttr(slot.buffer, &attr) != AV_ERR_OK ||
            OH_VideoDecoder_PushInputBuffer(codec, slot.index) != AV_ERR_OK) {
            std::lock_guard<std::mutex> guard(queueLock);
            failed = true;
            ready.notify_all();
        }
    }
    void feederLoop() {
        PendingFrame frame;
        for (;;) {
            Slot slot{};
            {
                std::unique_lock<std::mutex> lock(queueLock);
                ready.wait(lock, [&] {
                    return stopping || failed || (!available.empty() && pendingCount > 0);
                });
                if (stopping || failed) return;
                if (paused || !active) {
                    pendingHead = 0;
                    pendingCount = 0;
                    continue;
                }
                slot = available.front();
                available.pop_front();
                auto &front = pendingRing[pendingHead];
                frame.key = front.key;
                frame.pts = front.pts;
                frame.data.swap(front.data);
                pendingHead = (pendingHead + 1) % kMaxPending;
                --pendingCount;
                feederBusy = true;
            }
            pushSlot(slot, frame.key, frame.pts, frame.data.data(), frame.data.size());
            {
                std::lock_guard<std::mutex> lock(queueLock);
                feederBusy = false;
            }
        }
    }
    void submit(bool key, int64_t pts, const uint8_t *data, size_t len) {
        std::unique_lock<std::mutex> lock(queueLock);
        if (failed || stopping || paused || !active) return;
        const auto now = Clock::now();
        const bool overloaded = pendingCount == kMaxPending || (pendingCount >= kNormalPending &&
            (len > kBurstFrameLimit || now - pendingRing[pendingHead].queuedAt >= kBurstWindow));
        if (key) {
            // 仅在断链或积压时用 IDR 追帧，正常 GOP 切换不丢弃有效帧。
            if (needKey || overloaded) pendingHead = pendingCount = 0;
            needKey = false;
        } else if (overloaded) {
            needKey = true;
            return;
        }
        if (pendingCount == 0 && !feederBusy && !available.empty()) {
            auto slot = available.front();
            available.pop_front();
            lock.unlock();
            pushSlot(slot, key, pts, data, len);
            return;
        }
        size_t idx = (pendingHead + pendingCount) % kMaxPending;
        auto &pf = pendingRing[idx];
        pf.key = key;
        pf.pts = pts;
        pf.queuedAt = now;
        pf.data.assign(data, data + len);
        ++pendingCount;
        if (!feederBusy && !available.empty()) ready.notify_one();
    }
};

std::mutex videoLock;
std::unique_ptr<Decoder> decoder;
OHNativeWindow *window = nullptr;
uint64_t currentSurfaceId = 0;
Clock::time_point lastRequest;
bool rejectedHevc = false;

void clearWindow() {
    decoder.reset();
    if (window) OH_NativeWindow_DestroyNativeWindow(window);
    window = nullptr;
    currentSurfaceId = 0;
}

// OHAudio 的实时回调无锁读取、不访问 Rust、不分配内存。最多缓冲约 100 ms。
std::atomic<int32_t> rateCorrection{0};
struct Audio {
    static constexpr size_t kRingSize = 131072;
    static constexpr size_t kRingMask = kRingSize - 1;
    OH_AudioRenderer *renderer = nullptr;
    uint32_t rate;
    uint8_t channels;
    size_t capacity;
    std::array<uint8_t, kRingSize> bytes{};
    std::atomic<uint64_t> writePos{0};
    std::atomic<uint64_t> readPos{0};
    std::atomic<bool> needsRestart{false};
    std::atomic<bool> needsRecreate{false};
    Audio(uint32_t r, uint8_t ch)
        : rate(r), channels(ch), capacity(std::min<size_t>(static_cast<size_t>(r) * ch * 2 / 10, kRingSize)) {}
    ~Audio() {
        if (renderer) {
            OH_AudioRenderer_Stop(renderer);
            OH_AudioRenderer_Release(renderer);
        }
    }
    void write(const uint8_t *data, size_t size) {
        if (!data || !size) return;
        if (size > capacity) {
            data += size - capacity;
            size = capacity;
        }
        uint64_t w = writePos.load(std::memory_order_relaxed);
        uint64_t r = readPos.load(std::memory_order_acquire);
        uint64_t used = w - r;
        if (used >= kRingSize || size > kRingSize - static_cast<size_t>(used)) {
            // Consumer is stalled or behind by a full ring; drop new PCM instead of
            // overwriting unread bytes concurrently read by the audio callback.
            return;
        }
        size_t offset = static_cast<size_t>(w & kRingMask);
        size_t first = std::min(size, kRingSize - offset);
        std::memcpy(bytes.data() + offset, data, first);
        if (size > first) {
            std::memcpy(bytes.data(), data + first, size - first);
        }
        writePos.store(w + size, std::memory_order_release);
    }
    void read(uint8_t *out, size_t size) {
        if (paused.load(std::memory_order_relaxed) || !active.load(std::memory_order_relaxed)) {
            std::memset(out, 0, size);
            return;
        }
        uint64_t w = writePos.load(std::memory_order_acquire);
        uint64_t r = readPos.load(std::memory_order_relaxed);
        uint64_t unread = w - r;
        if (unread > capacity) {
            const uint64_t frameBytes = static_cast<uint64_t>(channels) * 2;
            uint64_t drop = unread - capacity;
            if (frameBytes > 0) drop -= drop % frameBytes;
            r += drop;
            unread = w - r;
        }
        size_t avail = static_cast<size_t>(std::min<uint64_t>(size, unread));
        if (avail > 0) {
            size_t offset = static_cast<size_t>(r & kRingMask);
            size_t first = std::min(avail, kRingSize - offset);
            std::memcpy(out, bytes.data() + offset, first);
            if (avail > first) {
                std::memcpy(out + first, bytes.data(), avail - first);
            }
            readPos.store(r + avail, std::memory_order_release);
        }
        if (avail < size) {
            std::memset(out + avail, 0, size - avail);
        }
    }
    bool start() {
        int32_t correction = 0;
        auto createRenderer = [&](OH_AudioStream_LatencyMode mode) {
            OH_AudioStreamBuilder *b = nullptr;
            if (OH_AudioStreamBuilder_Create(&b, AUDIOSTREAM_TYPE_RENDERER) != AUDIOSTREAM_SUCCESS) return false;
            OH_AudioRenderer_Callbacks lifecycle{};
            lifecycle.OH_AudioRenderer_OnInterruptEvent = [](OH_AudioRenderer*, void *ctx,
                                                             OH_AudioInterrupt_ForceType, OH_AudioInterrupt_Hint hint) {
                auto &self = *static_cast<Audio*>(ctx);
                if (hint == AUDIOSTREAM_INTERRUPT_HINT_RESUME) self.needsRestart = true;
                else if (hint == AUDIOSTREAM_INTERRUPT_HINT_STOP) self.needsRecreate = true;
                return 0;
            };
            lifecycle.OH_AudioRenderer_OnError = [](OH_AudioRenderer*, void *ctx, OH_AudioStream_Result) {
                static_cast<Audio*>(ctx)->needsRecreate = true;
                return 0;
            };
            auto callback = [](OH_AudioRenderer*, void *ctx, void *out, int32_t len) {
                if (out && len > 0) static_cast<Audio*>(ctx)->read(static_cast<uint8_t*>(out), len);
                return AUDIO_DATA_CALLBACK_RESULT_VALID;
            };
            bool ok = OH_AudioStreamBuilder_SetSamplingRate(b, rate) == AUDIOSTREAM_SUCCESS &&
                OH_AudioStreamBuilder_SetChannelCount(b, channels) == AUDIOSTREAM_SUCCESS &&
                OH_AudioStreamBuilder_SetSampleFormat(b, AUDIOSTREAM_SAMPLE_S16LE) == AUDIOSTREAM_SUCCESS &&
                OH_AudioStreamBuilder_SetRendererInfo(b, AUDIOSTREAM_USAGE_GAME) == AUDIOSTREAM_SUCCESS &&
                OH_AudioStreamBuilder_SetLatencyMode(b, mode) == AUDIOSTREAM_SUCCESS &&
                OH_AudioStreamBuilder_SetRendererCallback(b, lifecycle, this) == AUDIOSTREAM_SUCCESS &&
                OH_AudioStreamBuilder_SetRendererWriteDataCallback(b, callback, this) == AUDIOSTREAM_SUCCESS &&
                OH_AudioStreamBuilder_GenerateRenderer(b, &renderer) == AUDIOSTREAM_SUCCESS;
            OH_AudioStreamBuilder_Destroy(b);
            if (ok && renderer) {
                int32_t actual = 0;
                if (OH_AudioRenderer_GetSamplingRate(renderer, &actual) == AUDIOSTREAM_SUCCESS &&
                    actual > 0 && static_cast<uint32_t>(actual) != rate) {
                    // Never play PCM at the wrong speed. Signal Rust outside the audio lock.
                    if (actual == 44100 || actual == 48000 || actual == 88200 || actual == 96000) {
                        correction = actual;
                    }
                    ok = false;
                }
            }
            if (!ok && renderer) {
                OH_AudioRenderer_Release(renderer);
                renderer = nullptr;
            }
            return ok;
        };
        bool ok = createRenderer(AUDIOSTREAM_LATENCY_MODE_FAST) ||
                  createRenderer(AUDIOSTREAM_LATENCY_MODE_NORMAL);
        // 两种模式均失败后才上报，避免正常回退时发出过期的采样率纠正。
        rateCorrection.store(ok ? 0 : correction);
        return ok && OH_AudioRenderer_Start(renderer) == AUDIOSTREAM_SUCCESS;
    }
};
std::mutex audioLock;
std::unique_ptr<Audio> audio;
Clock::time_point audioRetry;
uint32_t failedRate = 0;
}

int32_t takeRateCorrection() { return rateCorrection.exchange(0); }
void begin(uint64_t token) {
    end();
    ohos_set_hevc_supported(
        OH_AVCodec_GetCapabilityByCategory(OH_AVCODEC_MIMETYPE_VIDEO_HEVC, false, HARDWARE) != nullptr);
    paused = false;
    active = token;
}
void end() {
    active = 0;
    {
        std::lock_guard<std::mutex> guard(videoLock);
        clearWindow();
        rejectedHevc = false;
        lastRequest = {};
    }
    std::lock_guard<std::mutex> guard(audioLock);
    audio.reset();
    rateCorrection.store(0);
    failedRate = 0;
    audioRetry = {};
}
bool hasPicture() { return active && !paused && picture; }
void pause(bool away) {
    paused = away;
    if (away) {
        {
            std::lock_guard<std::mutex> guard(videoLock);
            decoder.reset();
        }
        std::lock_guard<std::mutex> guard(audioLock);
        audio.reset();
    }
}
void surface(uint64_t id) {
    std::unique_lock<std::mutex> guard(videoLock);
    if (!id || !active) {
        clearWindow();
        return;
    }
    if (id == currentSurfaceId && window) return;
    clearWindow();
    if (OH_NativeWindow_CreateNativeWindowFromSurfaceId(id, &window) != 0 || !window) {
        notify(active, "Video surface unavailable");
        return;
    }
    currentSurfaceId = id;
    guard.unlock();
    rc_request_keyframe();
}
void detachSurface(uint64_t id) {
    std::lock_guard<std::mutex> guard(videoLock);
    if (!id || id == currentSurfaceId) clearWindow();
}
void video(void*, uint64_t token, int32_t kind, bool key, int32_t w, int32_t h, int64_t pts,
           const uint8_t *data, size_t len) {
    std::unique_lock<std::mutex> guard(videoLock);
    if (!active || token != active || paused || !window || !len || w <= 0 || h <= 0 ||
        w > 16384 || h > 16384 || (kind == 1 && rejectedHevc)) return;
    if (decoder && decoder->failed) {
        decoder.reset();
        if (kind == 1) {
            rejectedHevc = true;
            guard.unlock();
            if (ohos_fallback_to_h264(token)) notify(token, "Switching to H.264");
            return;
        }
        if (!key) notify(token, "Video decoder failed. Requesting a new keyframe.");
    }
    if (decoder && (decoder->kind != kind || decoder->width != w || decoder->height != h)) decoder.reset();
    if (!decoder && key) {
        decoder = std::make_unique<Decoder>(kind, w, h);
        if (!decoder->start(window)) decoder->failed = true;
    }
    if (decoder && !decoder->failed && (!decoder->needKey || key)) {
        decoder->submit(key, pts, data, len);
    }
    if (decoder && decoder->failed) {
        decoder.reset();
        if (kind == 1) {
            rejectedHevc = true;
            guard.unlock();
            if (ohos_fallback_to_h264(token)) notify(token, "Switching to H.264");
            return;
        }
        notify(token, "Video decoder failed. Requesting a new keyframe.");
    }
    if ((!decoder || decoder->needKey) && Clock::now() - lastRequest > 500ms) {
        lastRequest = Clock::now();
        guard.unlock();
        if (token == active && !paused) rc_request_keyframe();
    }
}
void pcm(void*, uint64_t token, uint32_t rate, uint8_t channels, const int16_t *data, size_t frames) {
    std::lock_guard<std::mutex> guard(audioLock);
    if (!active || token != active || paused || rate < 8000 || rate > 96000 ||
        channels < 1 || channels > 2 || (rate == failedRate && Clock::now() < audioRetry)) return;
    if (audio && audio->needsRecreate) {
        audio.reset();
    } else if (audio && audio->needsRestart.exchange(false)) {
        if (OH_AudioRenderer_Start(audio->renderer) != AUDIOSTREAM_SUCCESS) audio.reset();
    } else if (audio) {
        OH_AudioStream_State state = AUDIOSTREAM_STATE_RUNNING;
        if (OH_AudioRenderer_GetCurrentState(audio->renderer, &state) == AUDIOSTREAM_SUCCESS &&
            (state == AUDIOSTREAM_STATE_STOPPED || state == AUDIOSTREAM_STATE_RELEASED ||
             state == AUDIOSTREAM_STATE_INVALID)) {
            audio.reset();
        }
    }
    if (!audio || audio->rate != rate || audio->channels != channels) {
        audio.reset();
        audio = std::make_unique<Audio>(rate, channels);
        if (!audio->start()) {
            audio.reset();
            failedRate = rate;
            audioRetry = Clock::now() + 5s;
            notify(token, "Audio playback unavailable");
            return;
        }
        failedRate = 0;
    }
    audio->write(reinterpret_cast<const uint8_t*>(data), frames * channels * 2);
}
} // namespace media
