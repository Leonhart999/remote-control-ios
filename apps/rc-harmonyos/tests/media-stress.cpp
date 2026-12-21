// 在宿主机链接真实 media.cpp；仅替代设备端 AVCodec、OHAudio、窗口和网络接口。
// 校验所有权、会话隔离及缓冲区行为，不声称在宿主机完成了视频解码。
#include "media.h"
#include <rc_core.h>
#include <multimedia/player_framework/native_avcodec_videodecoder.h>
#include <multimedia/player_framework/native_avcapability.h>
#include <multimedia/player_framework/native_avbuffer.h>
#include <native_window/external_window.h>
#include <ohaudio/native_audiostreambuilder.h>
#include <ohaudio/native_audiorenderer.h>
#include <array>
#include <atomic>
#include <chrono>
#include <cassert>
#include <cstdio>
#include <cstring>
#include <thread>
#include <vector>

namespace {
int handle;
template<class T> T *opaque() { return reinterpret_cast<T*>(&handle); }
OH_AVCodecCallback cb{};
std::atomic<OH_AudioRenderer_OnWriteDataCallback> readAudio{nullptr};
OH_AudioRenderer_Callbacks audioLifecycle{};
std::atomic<void*> codecCtx{nullptr}, audioCtx{nullptr}, audioLifecycleCtx{nullptr};
std::atomic<int> windows{0}, codecs{0}, renderers{0}, rendererStarts{0}, fallbacks{0}, keyRequests{0};
std::atomic<int> rendered{0};
bool delayFirstSlot = false;
std::atomic<int64_t> pts{-1};
uint8_t buffer[32]{};
bool supported = false;

template<class Pred>
bool waitUntil(Pred pred, std::chrono::milliseconds timeout = std::chrono::milliseconds(500)) {
    const auto deadline = std::chrono::steady_clock::now() + timeout;
    while (!pred()) {
        if (std::chrono::steady_clock::now() >= deadline) return false;
        std::this_thread::yield();
    }
    return true;
}
}

void media::notify(uint64_t, const std::string&) {}
extern "C" {
void rc_request_keyframe() { ++keyRequests; }
void ohos_set_hevc_supported(bool value) { supported = value; }
bool ohos_fallback_to_h264(uint64_t) { ++fallbacks; return true; }
int32_t OH_NativeWindow_CreateNativeWindowFromSurfaceId(uint64_t id, OHNativeWindow **w) {
    assert(id && windows.load() == 0); ++windows; *w = opaque<OHNativeWindow>(); return 0;
}
void OH_NativeWindow_DestroyNativeWindow(OHNativeWindow*) { assert(codecs.load() == 0); --windows; }
const char *OH_AVCODEC_MIMETYPE_VIDEO_HEVC = "video/hevc";
const char *OH_AVCODEC_MIMETYPE_VIDEO_AVC = "video/avc";
const char *OH_MD_KEY_MAX_INPUT_SIZE = "max_input_size";
const char *OH_MD_KEY_VIDEO_ENABLE_LOW_LATENCY = "video_enable_low_latency";
OH_AVCapability *OH_AVCodec_GetCapability(const char*, bool) { return opaque<OH_AVCapability>(); }
OH_AVCapability *OH_AVCodec_GetCapabilityByCategory(const char*, bool, OH_AVCodecCategory) {
    return opaque<OH_AVCapability>();
}
const char *OH_AVCapability_GetName(OH_AVCapability*) { return "mock.hw.decoder"; }
bool OH_AVCapability_IsFeatureSupported(OH_AVCapability*, OH_AVCapabilityFeature) { return true; }
OH_AVCodec *OH_VideoDecoder_CreateByName(const char*) {
    assert(windows.load() == 1 && codecs.load() == 0); ++codecs; pts = -1; return opaque<OH_AVCodec>();
}
OH_AVCodec *OH_VideoDecoder_CreateByMime(const char*) {
    assert(windows.load() == 1 && codecs.load() == 0); ++codecs; pts = -1; return opaque<OH_AVCodec>();
}
OH_AVErrCode OH_VideoDecoder_RegisterCallback(OH_AVCodec*, OH_AVCodecCallback c, void *ctx) {
    cb = c; codecCtx.store(ctx); return AV_ERR_OK;
}
OH_AVFormat *OH_AVFormat_CreateVideoFormat(const char*, int32_t, int32_t) { return opaque<OH_AVFormat>(); }
bool OH_AVFormat_SetIntValue(OH_AVFormat*, const char*, int32_t) { return true; }
void OH_AVFormat_Destroy(OH_AVFormat*) {}
OH_AVErrCode OH_VideoDecoder_SetSurface(OH_AVCodec*, OHNativeWindow*) { return AV_ERR_OK; }
OH_AVErrCode OH_VideoDecoder_Configure(OH_AVCodec*, OH_AVFormat*) { return AV_ERR_OK; }
OH_AVErrCode OH_VideoDecoder_Prepare(OH_AVCodec*) { return AV_ERR_OK; }
OH_AVErrCode OH_VideoDecoder_Start(OH_AVCodec *codec) {
    if (!delayFirstSlot) cb.onNeedInputBuffer(codec, 1, opaque<OH_AVBuffer>(), codecCtx.load());
    return AV_ERR_OK;
}
OH_AVErrCode OH_VideoDecoder_Stop(OH_AVCodec*) { return AV_ERR_OK; }
OH_AVErrCode OH_VideoDecoder_Destroy(OH_AVCodec*) { --codecs; codecCtx.store(nullptr); return AV_ERR_OK; }
uint8_t *OH_AVBuffer_GetAddr(OH_AVBuffer*) { return buffer; }
int32_t OH_AVBuffer_GetCapacity(OH_AVBuffer*) { return sizeof(buffer); }
OH_AVErrCode OH_AVBuffer_SetBufferAttr(OH_AVBuffer*, const OH_AVCodecBufferAttr *attr) {
    assert(attr->pts > pts.load() && attr->size == 4 && attr->offset == 0);
    assert(buffer[3] == 1); pts.store(attr->pts); return AV_ERR_OK;
}
OH_AVErrCode OH_VideoDecoder_PushInputBuffer(OH_AVCodec *codec, uint32_t index) {
    void *ctx = codecCtx.load();
    cb.onNewOutputBuffer(codec, index, opaque<OH_AVBuffer>(), ctx);
    cb.onNeedInputBuffer(codec, index, opaque<OH_AVBuffer>(), ctx);
    return AV_ERR_OK;
}
OH_AVErrCode OH_VideoDecoder_RenderOutputBuffer(OH_AVCodec*, uint32_t) { ++rendered; return AV_ERR_OK; }
OH_AVErrCode OH_VideoDecoder_FreeOutputBuffer(OH_AVCodec*, uint32_t) { return AV_ERR_OK; }
OH_AudioStream_Result OH_AudioStreamBuilder_Create(OH_AudioStreamBuilder **b, OH_AudioStream_Type) {
    *b = opaque<OH_AudioStreamBuilder>(); return AUDIOSTREAM_SUCCESS;
}
OH_AudioStream_Result OH_AudioStreamBuilder_Destroy(OH_AudioStreamBuilder*) { return AUDIOSTREAM_SUCCESS; }
OH_AudioStream_Result OH_AudioStreamBuilder_SetSamplingRate(OH_AudioStreamBuilder*, int32_t) { return AUDIOSTREAM_SUCCESS; }
OH_AudioStream_Result OH_AudioStreamBuilder_SetChannelCount(OH_AudioStreamBuilder*, int32_t) { return AUDIOSTREAM_SUCCESS; }
OH_AudioStream_Result OH_AudioStreamBuilder_SetSampleFormat(OH_AudioStreamBuilder*, OH_AudioStream_SampleFormat) { return AUDIOSTREAM_SUCCESS; }
OH_AudioStream_Result OH_AudioStreamBuilder_SetRendererInfo(OH_AudioStreamBuilder*, OH_AudioStream_Usage) { return AUDIOSTREAM_SUCCESS; }
OH_AudioStream_Result OH_AudioStreamBuilder_SetLatencyMode(OH_AudioStreamBuilder*, OH_AudioStream_LatencyMode) { return AUDIOSTREAM_SUCCESS; }
OH_AudioStream_Result OH_AudioStreamBuilder_SetRendererCallback(OH_AudioStreamBuilder*,
        OH_AudioRenderer_Callbacks c, void *ctx) {
    audioLifecycle = c; audioLifecycleCtx.store(ctx); return AUDIOSTREAM_SUCCESS;
}
OH_AudioStream_Result OH_AudioStreamBuilder_SetRendererWriteDataCallback(OH_AudioStreamBuilder*,
        OH_AudioRenderer_OnWriteDataCallback fn, void *ctx) {
    readAudio.store(fn); audioCtx.store(ctx); return AUDIOSTREAM_SUCCESS;
}
OH_AudioStream_Result OH_AudioStreamBuilder_GenerateRenderer(OH_AudioStreamBuilder*, OH_AudioRenderer **r) {
    assert(renderers.load() == 0); ++renderers; *r = opaque<OH_AudioRenderer>(); return AUDIOSTREAM_SUCCESS;
}
OH_AudioStream_Result OH_AudioRenderer_Start(OH_AudioRenderer*) { ++rendererStarts; return AUDIOSTREAM_SUCCESS; }
OH_AudioStream_Result OH_AudioRenderer_Stop(OH_AudioRenderer*) { return AUDIOSTREAM_SUCCESS; }
static int32_t reportedRate = 48000;
static bool firstMismatch = false;
OH_AudioStream_Result OH_AudioRenderer_GetSamplingRate(OH_AudioRenderer*, int32_t *r) {
    *r = firstMismatch ? 44100 : reportedRate;
    firstMismatch = false;
    return AUDIOSTREAM_SUCCESS;
}
OH_AudioStream_Result OH_AudioRenderer_GetCurrentState(OH_AudioRenderer*, OH_AudioStream_State *s) {
    *s = AUDIOSTREAM_STATE_RUNNING; return AUDIOSTREAM_SUCCESS;
}
OH_AudioStream_Result OH_AudioRenderer_Release(OH_AudioRenderer*) {
    --renderers; audioCtx.store(nullptr); readAudio.store(nullptr); audioLifecycleCtx.store(nullptr); return AUDIOSTREAM_SUCCESS;
}
}

int main() {
    const uint8_t frame[33] = {0, 0, 0, 1};
    std::vector<int16_t> samples(10000);
    for (int i = 0; i < 10000; ++i) samples[i] = i + 1;
    for (uint64_t token = 1; token <= 1000; ++token) {
        media::begin(token);
        assert(supported && !media::hasPicture());
        media::surface(token);
        int before = rendered;
        media::video(nullptr, token-1, 0, true, 1280, 720, 1, frame, 4);
        media::video(nullptr, token, 0, false, 1280, 720, 1, frame, 4);
        assert(rendered == before && !media::hasPicture());
        media::video(nullptr, token, 1, true, 1280, 720, 2, frame, sizeof(frame));
        media::video(nullptr, token, 1, true, 1280, 720, 3, frame, 4);
        assert(fallbacks == static_cast<int>(token) && !media::hasPicture());
        media::video(nullptr, token, 0, true, 1280, 720, 4, frame, 4);
        media::video(nullptr, token, 0, false, 1280, 720, 4, frame, 4);
        assert(rendered == before + 2 && media::hasPicture());
        media::video(nullptr, token, 0, false, 720, 1280, 5, frame, 4);
        assert(!media::hasPicture());
        media::video(nullptr, token, 0, true, 720, 1280, 6, frame, 4);
        assert(media::hasPicture());
        media::pcm(nullptr, token-1, 48000, 2, samples.data(), 5000);
        assert(!audioCtx.load());
        media::pcm(nullptr, token, 48000, 2, samples.data(), 5000);
        int16_t out[9604]{};
        readAudio.load()(nullptr, audioCtx.load(), out, sizeof(out));
        assert(out[0] == 401 && out[9599] == 10000 && out[9600] == 0);
        media::pcm(nullptr, token, 48000, 1, samples.data(), 320);
        assert(renderers.load() == 1);
        if (token == 1) {
            int startsBefore = rendererStarts.load();
            audioLifecycle.OH_AudioRenderer_OnInterruptEvent(nullptr, audioLifecycleCtx.load(),
                AUDIOSTREAM_INTERRUPT_FORCE, AUDIOSTREAM_INTERRUPT_HINT_RESUME);
            media::pcm(nullptr, token, 48000, 1, samples.data(), 320);
            assert(rendererStarts.load() == startsBefore + 1);
            audioLifecycle.OH_AudioRenderer_OnError(nullptr, audioLifecycleCtx.load(), AUDIOSTREAM_ERROR_SYSTEM);
            media::pcm(nullptr, token, 48000, 1, samples.data(), 320);
            assert(renderers.load() == 1 && rendererStarts.load() == startsBefore + 2);
        }
        media::pause(true);
        assert(!media::hasPicture());
        assert(waitUntil([] { return !renderers.load() && !codecs.load(); }));
        const int keysBeforeResume = keyRequests.load();
        media::pause(false);
        assert(keyRequests.load() == keysBeforeResume + 1);
        // Stale surface destroy from a prior surface must not tear down the active window.
        media::detachSurface(token + 99999);
        assert(windows.load() == 1);
        media::detachSurface(token);
        assert(waitUntil([] { return windows.load() == 0; }));
        media::end();
        assert(waitUntil([] { return !windows.load() && !renderers.load() && !codecs.load(); }));
        assert(!media::hasPicture());
    }
    assert(keyRequests.load() >= 1000);
    media::begin(1999);
    reportedRate = 44100;
    media::pcm(nullptr, 1999, 48000, 2, samples.data(), 320);
    assert(waitUntil([] { return !renderers.load(); }));
    assert(media::takeRateCorrection() == 44100);
    assert(media::takeRateCorrection() == 0);
    media::pcm(nullptr, 1999, 44100, 2, samples.data(), 320);
    assert(renderers.load() == 1);
    media::end();
    assert(waitUntil([] { return !windows.load() && !renderers.load() && !codecs.load(); }));
    reportedRate = 48000;
    firstMismatch = true;
    media::begin(1998);
    media::pcm(nullptr, 1998, 48000, 2, samples.data(), 320);
    assert(renderers.load() == 1 && media::takeRateCorrection() == 0);
    media::end();
    assert(waitUntil([] { return !windows.load() && !renderers.load() && !codecs.load(); }));
    reportedRate = 192000;
    media::begin(1997);
    media::pcm(nullptr, 1997, 48000, 2, samples.data(), 320);
    assert(waitUntil([] { return !renderers.load(); }));
    assert(media::takeRateCorrection() == 0);
    media::end();
    assert(waitUntil([] { return !windows.load() && !renderers.load() && !codecs.load(); }));
    reportedRate = 48000;
    // 人为延后首个可用槽位。突发 10 帧可完整排队，第 11 帧触发一次恢复。
    delayFirstSlot = true;
    media::begin(2000);
    media::surface(2000);
    const int base = rendered.load(), requests = keyRequests.load();
    auto send = [&](int i, bool key) { media::video(nullptr, 2000, 0, key, 1280, 720, i, frame, 4); };
    for (int i = 0; i < 10; ++i) send(i, i == 0);
    assert(keyRequests.load() == requests && rendered == base);
    send(10, false);
    assert(keyRequests.load() == requests + 1);
    cb.onNeedInputBuffer(opaque<OH_AVCodec>(), 1, opaque<OH_AVBuffer>(), codecCtx.load());
    const auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(2);
    while (rendered < base + 10 && std::chrono::steady_clock::now() < deadline) std::this_thread::yield();
    assert(rendered == base + 10);
    // 队列排空不能解除关键帧门控，否则损坏的 P 帧会进入解码器。
    send(11, false);
    send(12, true);
    send(13, false);
    while (rendered < base + 12 && std::chrono::steady_clock::now() < deadline) std::this_thread::yield();
    media::end();
    assert(waitUntil([] { return !windows.load() && !renderers.load() && !codecs.load(); }));
    assert(rendered == base + 12);
    delayFirstSlot = false;
    media::begin(1001);
    media::surface(1001);
    std::thread worker([&] {
        for (int i = 0; i < 10000; ++i) {
            media::video(nullptr, 1001, 0, true, 1280, 720, i, frame, 4);
            media::pcm(nullptr, 1001, 48000, 2, samples.data(), 480);
        }
    });
    for (int i = 0; i < 100; ++i) { media::pause(true); media::pause(false); }
    media::end();
    worker.join();
    assert(waitUntil([] { return !windows.load() && !renderers.load() && !codecs.load(); }));
    assert(!media::hasPicture());
    std::puts("PASS: 1000 session cycles, 10000 concurrent submissions, 100 pause/resume cycles (host doubles)");
}
