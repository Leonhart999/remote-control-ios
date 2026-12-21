#include "microphone.h"
#include "ohos_ext.h"
#include <ohaudio/native_audiostreambuilder.h>
#include <ohaudio/native_audiocapturer.h>
#include <atomic>
#include <cassert>
#include <chrono>
#include <cstdio>
#include <mutex>
#include <thread>

namespace {
std::atomic<uint8_t> state{0};
std::atomic<uint64_t> token{73};
std::atomic<int> starts{0}, live{0}, sent{0};
std::atomic<int32_t> actualHz{48000};
std::mutex cbLock;
OH_AudioCapturer_Callbacks callbacks{};
void *context = nullptr;
int handle;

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
extern "C" {
uint8_t ohos_microphone_state(uint64_t t) { return t == token.load() ? state.load() : 0; }
bool ohos_set_microphone(uint64_t t, bool enable) {
    if (t != token.load()) return false;
    state.store(enable ? 2 : 1);
    return true;
}
bool ohos_push_microphone_pcm(uint64_t t, const int16_t*, size_t n) {
    assert(t == token.load() && n == 960 && state.load() == 3);
    ++sent;
    return false; // Backpressure must drop this frame, not retry or block.
}
OH_AudioStream_Result OH_AudioStreamBuilder_Create(OH_AudioStreamBuilder **b, OH_AudioStream_Type type) {
    assert(type == AUDIOSTREAM_TYPE_CAPTURER);
    *b = reinterpret_cast<OH_AudioStreamBuilder*>(&handle);
    return AUDIOSTREAM_SUCCESS;
}
OH_AudioStream_Result OH_AudioStreamBuilder_Destroy(OH_AudioStreamBuilder*) { return AUDIOSTREAM_SUCCESS; }
OH_AudioStream_Result OH_AudioStreamBuilder_SetSamplingRate(OH_AudioStreamBuilder*, int32_t rate) {
    assert(rate == 48000); return AUDIOSTREAM_SUCCESS;
}
OH_AudioStream_Result OH_AudioStreamBuilder_SetChannelCount(OH_AudioStreamBuilder*, int32_t n) {
    assert(n == 1); return AUDIOSTREAM_SUCCESS;
}
OH_AudioStream_Result OH_AudioStreamBuilder_SetSampleFormat(OH_AudioStreamBuilder*, OH_AudioStream_SampleFormat format) {
    assert(format == AUDIOSTREAM_SAMPLE_S16LE); return AUDIOSTREAM_SUCCESS;
}
OH_AudioStream_Result OH_AudioStreamBuilder_SetCapturerInfo(OH_AudioStreamBuilder*, OH_AudioStream_SourceType) {
    return AUDIOSTREAM_SUCCESS;
}
OH_AudioStream_Result OH_AudioStreamBuilder_SetCapturerCallback(OH_AudioStreamBuilder*, OH_AudioCapturer_Callbacks cb, void *ctx) {
    std::lock_guard<std::mutex> guard(cbLock);
    callbacks = cb; context = ctx; return AUDIOSTREAM_SUCCESS;
}
OH_AudioStream_Result OH_AudioStreamBuilder_GenerateCapturer(OH_AudioStreamBuilder*, OH_AudioCapturer **s) {
    ++live; *s = reinterpret_cast<OH_AudioCapturer*>(&handle); return AUDIOSTREAM_SUCCESS;
}
OH_AudioStream_Result OH_AudioCapturer_GetSamplingRate(OH_AudioCapturer*, int32_t *rate) {
    *rate = actualHz.load(); return AUDIOSTREAM_SUCCESS;
}
OH_AudioStream_Result OH_AudioCapturer_Start(OH_AudioCapturer*) { ++starts; return AUDIOSTREAM_SUCCESS; }
OH_AudioStream_Result OH_AudioCapturer_Stop(OH_AudioCapturer*) { return AUDIOSTREAM_SUCCESS; }
OH_AudioStream_Result OH_AudioCapturer_Release(OH_AudioCapturer*) { --live; return AUDIOSTREAM_SUCCESS; }
}

int main() {
    assert(!microphone::request(token.load()));
    state.store(3);
    assert(!microphone::status(token.load()) && starts.load() == 0); // Unsolicited host ACK.
    state.store(1);
    assert(microphone::request(token.load()) && !microphone::request(token.load()));
    assert(microphone::status(token.load()) == 2 && live.load() == 0);
    state.store(3);
    assert(microphone::status(token.load()) == 3);
    assert(waitUntil([] { return live.load() == 1 && starts.load() == 1; }));
    int16_t frame[960]{};
    auto read = [&] {
        OH_AudioCapturer_Callbacks cb{};
        void *ctx = nullptr;
        {
            std::lock_guard<std::mutex> guard(cbLock);
            cb = callbacks;
            ctx = context;
        }
        cb.OH_AudioCapturer_OnReadData(nullptr, ctx, frame, sizeof(frame));
    };
    auto emitError = [&] {
        OH_AudioCapturer_Callbacks cb{};
        void *ctx = nullptr;
        {
            std::lock_guard<std::mutex> guard(cbLock);
            cb = callbacks;
            ctx = context;
        }
        cb.OH_AudioCapturer_OnError(nullptr, ctx, AUDIOSTREAM_ERROR_SYSTEM);
    };
    microphone::invalidate(token.load() - 1);
    read();
    assert(sent.load() == 1);
    emitError();
    read();
    assert(sent.load() == 1 && microphone::status(token.load()) < 0);
    assert(waitUntil([] { return live.load() == 0; }));
    assert(microphone::request(token.load()));
    state.store(3);
    actualHz.store(44100);
    assert(waitUntil([] { return microphone::status(token.load()) < 0; }));
    assert(waitUntil([] { return live.load() == 0; }));
    assert(starts.load() == 1);
    actualHz.store(48000);
    assert(microphone::request(token.load()));
    state.store(3);
    assert(microphone::status(token.load()) == 3);
    assert(waitUntil([] { return live.load() == 1 && starts.load() == 2; }));
    microphone::invalidate(token.load());
    read();
    const uint64_t nextToken = token.fetch_add(1) + 1;
    assert(sent.load() == 1 && microphone::status(nextToken) < 0);
    assert(waitUntil([] { return live.load() == 0; }));
    microphone::stop();
    assert(waitUntil([] { return live.load() == 0; }));
    std::puts("PASS: microphone consent, ACK, stale sessions, interrupts, route mismatch and backpressure");
}
