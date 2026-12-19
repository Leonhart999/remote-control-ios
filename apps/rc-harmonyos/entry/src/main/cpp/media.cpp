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

namespace media {
namespace {
using namespace std::chrono_literals;
using Clock = std::chrono::steady_clock;
std::atomic<uint64_t> active{0};
std::atomic<bool> paused{false};
std::atomic<bool> picture{false};

// 解码器回调仅使用队列锁，不反向获取视频生命周期锁。
struct Decoder {
    struct Slot { uint32_t index; OH_AVBuffer *buffer; };
    std::mutex queueLock;
    std::condition_variable ready;
    std::deque<Slot> available;
    std::atomic<bool> failed{false};
    std::atomic<bool> stopping{false};
    OH_AVCodec *codec = nullptr;
    int kind, width, height;
    bool started = false;
    bool needKey = true;
    int64_t lastPts = -1;

    Decoder(int k, int w, int h) : kind(k), width(w), height(h) {}
    ~Decoder() {
        wake();
        if (started) OH_VideoDecoder_Stop(codec);
        if (codec) OH_VideoDecoder_Destroy(codec);
        picture = false;
    }
    void wake() {
        stopping = true;
        std::lock_guard<std::mutex> guard(queueLock);
        ready.notify_all();
    }
    bool start(OHNativeWindow *window) {
        const char *mime = kind == 1 ? OH_AVCODEC_MIMETYPE_VIDEO_HEVC : OH_AVCODEC_MIMETYPE_VIDEO_AVC;
        codec = OH_VideoDecoder_CreateByMime(mime);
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
            self.ready.notify_one();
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
        OH_AVFormat_SetIntValue(format, OH_MD_KEY_MAX_INPUT_SIZE, 4 * 1024 * 1024);
        auto status = OH_VideoDecoder_Configure(codec, format);
        OH_AVFormat_Destroy(format);
        if (status != AV_ERR_OK || OH_VideoDecoder_SetSurface(codec, window) != AV_ERR_OK ||
            OH_VideoDecoder_Prepare(codec) != AV_ERR_OK) return false;
        started = OH_VideoDecoder_Start(codec) == AV_ERR_OK;
        return started;
    }
    void submit(bool key, int64_t pts, const uint8_t *data, size_t len) {
        std::unique_lock<std::mutex> lock(queueLock);
        if (!ready.wait_for(lock, key ? 75ms : 10ms,
                            [&] { return failed || stopping || paused || !active || !available.empty(); })) {
            needKey = true;
            return;
        }
        if (failed || stopping || paused || !active) return;
        auto slot = available.front();
        available.pop_front();
        lock.unlock();
        auto *dst = OH_AVBuffer_GetAddr(slot.buffer);
        auto capacity = OH_AVBuffer_GetCapacity(slot.buffer);
        if (!dst || capacity <= 0 || len > static_cast<size_t>(capacity)) {
            failed = true;
            return;
        }
        std::memcpy(dst, data, len);
        lastPts = std::max(lastPts + 1, pts);
        OH_AVCodecBufferAttr attr{lastPts, static_cast<int32_t>(len), 0,
            key ? AVCODEC_BUFFER_FLAGS_SYNC_FRAME : AVCODEC_BUFFER_FLAGS_NONE};
        if (OH_AVBuffer_SetBufferAttr(slot.buffer, &attr) != AV_ERR_OK ||
            OH_VideoDecoder_PushInputBuffer(codec, slot.index) != AV_ERR_OK) failed = true;
        else needKey = false;
    }
};

std::mutex videoLock;
std::mutex wakeLock;
Decoder *wakingDecoder = nullptr;
std::unique_ptr<Decoder> decoder;
OHNativeWindow *window = nullptr;
uint64_t currentSurfaceId = 0;
Clock::time_point lastRequest;
bool rejectedHevc = false;

void wakeDecoder() {
    std::lock_guard<std::mutex> guard(wakeLock);
    if (wakingDecoder) wakingDecoder->wake();
}

void clearWindow() {
    decoder.reset();
    if (window) OH_NativeWindow_DestroyNativeWindow(window);
    window = nullptr;
    currentSurfaceId = 0;
}

// OHAudio 的实时回调不访问 Rust、不分配内存。最多缓冲约 100 ms。
struct Audio {
    OH_AudioRenderer *renderer = nullptr;
    uint32_t rate;
    uint8_t channels;
    std::mutex lock;
    std::array<uint8_t, 38400> bytes{};
    size_t head = 0, count = 0, capacity;
    std::atomic<bool> needsRestart{false};
    std::atomic<bool> needsRecreate{false};
    Audio(uint32_t r, uint8_t ch) : rate(r), channels(ch), capacity(r * ch * 2 / 10) {}
    ~Audio() {
        if (renderer) {
            OH_AudioRenderer_Stop(renderer);
            OH_AudioRenderer_Release(renderer);
        }
    }
    void write(const uint8_t *data, size_t size) {
        std::lock_guard<std::mutex> guard(lock);
        if (size > capacity) { data += size - capacity; size = capacity; }
        size_t tail = (head + count) % capacity;
        size_t first = std::min(size, capacity - tail);
        std::memcpy(bytes.data() + tail, data, first);
        std::memcpy(bytes.data(), data + first, size - first);
        if (count + size > capacity) head = (tail + size) % capacity;
        count = std::min(capacity, count + size);
    }
    void read(uint8_t *out, size_t size) {
        std::memset(out, 0, size);
        std::unique_lock<std::mutex> guard(lock, std::try_to_lock);
        if (!guard || paused || !active) return;
        size = std::min(size, count);
        size_t first = std::min(size, capacity - head);
        std::memcpy(out, bytes.data() + head, first);
        std::memcpy(out + first, bytes.data(), size - first);
        head = (head + size) % capacity;
        count -= size;
    }
    bool start() {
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
            OH_AudioStreamBuilder_SetRendererCallback(b, lifecycle, this) == AUDIOSTREAM_SUCCESS &&
            OH_AudioStreamBuilder_SetRendererWriteDataCallback(b, callback, this) == AUDIOSTREAM_SUCCESS &&
            OH_AudioStreamBuilder_GenerateRenderer(b, &renderer) == AUDIOSTREAM_SUCCESS;
        OH_AudioStreamBuilder_Destroy(b);
        return ok && OH_AudioRenderer_Start(renderer) == AUDIOSTREAM_SUCCESS;
    }
};
std::mutex audioLock;
std::unique_ptr<Audio> audio;
Clock::time_point audioRetry;
}

void begin(uint64_t token) {
    end();
    ohos_set_hevc_supported(OH_AVCodec_GetCapability(OH_AVCODEC_MIMETYPE_VIDEO_HEVC, false) != nullptr);
    paused = false;
    active = token;
}
void end() {
    active = 0;
    wakeDecoder();
    {
        std::lock_guard<std::mutex> guard(videoLock);
        clearWindow();
        rejectedHevc = false;
        lastRequest = {};
    }
    std::lock_guard<std::mutex> guard(audioLock);
    audio.reset();
    audioRetry = {};
}
bool hasPicture() { return active && !paused && picture; }
void pause(bool away) {
    paused = away;
    if (away) {
        wakeDecoder();
        {
            std::lock_guard<std::mutex> guard(videoLock);
            decoder.reset();
        }
        std::lock_guard<std::mutex> guard(audioLock);
        audio.reset();
    }
}
void surface(uint64_t id) {
    wakeDecoder();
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
    wakeDecoder();
    std::lock_guard<std::mutex> guard(videoLock);
    if (!id || id == currentSurfaceId) clearWindow();
}
void video(void*, uint64_t token, int32_t kind, bool key, int32_t w, int32_t h, int64_t pts,
           const uint8_t *data, size_t len) {
    std::unique_lock<std::mutex> guard(videoLock);
    if (!active || token != active || paused || !window || !len || w <= 0 || h <= 0 ||
        w > 16384 || h > 16384 || (kind == 1 && rejectedHevc)) return;
    if (decoder && (decoder->kind != kind || decoder->width != w || decoder->height != h)) decoder.reset();
    if (!decoder && key) {
        decoder = std::make_unique<Decoder>(kind, w, h);
        if (!decoder->start(window)) decoder->failed = true;
    }
    if (decoder && !decoder->failed && (!decoder->needKey || key)) {
        {
            std::lock_guard<std::mutex> wg(wakeLock);
            wakingDecoder = decoder.get();
        }
        decoder->submit(key, pts, data, len);
        {
            std::lock_guard<std::mutex> wg(wakeLock);
            wakingDecoder = nullptr;
        }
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
        channels < 1 || channels > 2 || Clock::now() < audioRetry) return;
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
            audioRetry = Clock::now() + 5s;
            notify(token, "Audio playback unavailable");
            return;
        }
    }
    audio->write(reinterpret_cast<const uint8_t*>(data), frames * channels * 2);
}
} // namespace media
