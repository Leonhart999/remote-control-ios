#include "microphone.h"
#include "ohos_ext.h"
#include <ohaudio/native_audiostreambuilder.h>
#include <ohaudio/native_audiocapturer.h>
#include <cassert>
#include <cstdio>

namespace {
uint8_t state = 0;
uint64_t token = 73;
int starts = 0, live = 0, sent = 0;
int32_t actualHz = 48000;
OH_AudioCapturer_Callbacks callbacks{};
void *context;
int handle;
}
extern "C" {
uint8_t ohos_microphone_state(uint64_t t) { return t == token ? state : 0; }
bool ohos_set_microphone(uint64_t t, bool enable) {
    if (t != token) return false;
    state = enable ? 2 : 1;
    return true;
}
bool ohos_push_microphone_pcm(uint64_t t, const int16_t*, size_t n) {
    assert(t == token && n == 960 && state == 3);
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
    callbacks = cb; context = ctx; return AUDIOSTREAM_SUCCESS;
}
OH_AudioStream_Result OH_AudioStreamBuilder_GenerateCapturer(OH_AudioStreamBuilder*, OH_AudioCapturer **s) {
    ++live; *s = reinterpret_cast<OH_AudioCapturer*>(&handle); return AUDIOSTREAM_SUCCESS;
}
OH_AudioStream_Result OH_AudioCapturer_GetSamplingRate(OH_AudioCapturer*, int32_t *rate) { *rate = actualHz; return AUDIOSTREAM_SUCCESS; }
OH_AudioStream_Result OH_AudioCapturer_Start(OH_AudioCapturer*) { ++starts; return AUDIOSTREAM_SUCCESS; }
OH_AudioStream_Result OH_AudioCapturer_Stop(OH_AudioCapturer*) { return AUDIOSTREAM_SUCCESS; }
OH_AudioStream_Result OH_AudioCapturer_Release(OH_AudioCapturer*) { --live; return AUDIOSTREAM_SUCCESS; }
}

int main() {
    assert(!microphone::request(token));
    state = 3;
    assert(!microphone::status(token) && starts == 0); // Unsolicited host ACK.
    state = 1;
    assert(microphone::request(token) && !microphone::request(token));
    assert(microphone::status(token) == 2 && !live);
    state = 3;
    assert(microphone::status(token) == 3 && live == 1 && starts == 1);
    int16_t frame[960]{};
    auto read = [&] { callbacks.OH_AudioCapturer_OnReadData(nullptr, context, frame, sizeof(frame)); };
    microphone::invalidate(token - 1);
    read();
    assert(sent == 1);
    callbacks.OH_AudioCapturer_OnError(nullptr, context, AUDIOSTREAM_ERROR_SYSTEM);
    read();
    assert(sent == 1 && microphone::status(token) < 0 && !live);
    assert(microphone::request(token));
    state = 3;
    actualHz = 44100;
    assert(microphone::status(token) < 0 && !live && starts == 1);
    actualHz = 48000;
    assert(microphone::request(token));
    state = 3;
    assert(microphone::status(token) == 3);
    microphone::invalidate(token);
    read();
    assert(sent == 1 && microphone::status(++token) < 0 && !live);
    microphone::stop();
    assert(!live);
    std::puts("PASS: microphone consent, ACK, stale sessions, interrupts, route mismatch and backpressure");
}
