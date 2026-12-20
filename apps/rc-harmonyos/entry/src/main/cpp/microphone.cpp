#include "microphone.h"
#include "mic_frames.h"
#include "ohos_ext.h"
#include <ohaudio/native_audiocapturer.h>
#include <ohaudio/native_audiostreambuilder.h>
#include <atomic>
#include <chrono>
#include <memory>

namespace microphone {
namespace {
using Clock = std::chrono::steady_clock;
// Only this gate is touched outside the UI thread. Never call Stop/Release in
// an OHAudio callback or hold a Rust session lock while waiting for it to drain.
std::atomic<uint64_t> gate{0};
uint64_t requested = 0;
Clock::time_point deadline;
struct Input {
    uint64_t token;
    OH_AudioCapturer *stream = nullptr;
    MicFrames frames;
    explicit Input(uint64_t t) : token(t) {}
    ~Input() {
        if (stream) {
            OH_AudioCapturer_Stop(stream);
            OH_AudioCapturer_Release(stream);
        }
    }
    bool start() {
        OH_AudioStreamBuilder *builder = nullptr;
        if (OH_AudioStreamBuilder_Create(&builder, AUDIOSTREAM_TYPE_CAPTURER) != AUDIOSTREAM_SUCCESS) return false;
        OH_AudioCapturer_Callbacks cb{};
        cb.OH_AudioCapturer_OnReadData = [](OH_AudioCapturer*, void *ctx, void *buf, int32_t len) {
            auto &input = *static_cast<Input*>(ctx);
            if (gate.load() == input.token) {
                input.frames.append(buf, len, [&](const int16_t *pcm, size_t n) {
                    if (gate.load() == input.token) ohos_push_microphone_pcm(input.token, pcm, n);
                });
            }
            return 0;
        };
        cb.OH_AudioCapturer_OnInterruptEvent = [](OH_AudioCapturer*, void *ctx, OH_AudioInterrupt_ForceType,
                                                  OH_AudioInterrupt_Hint hint) {
            if (hint != AUDIOSTREAM_INTERRUPT_HINT_RESUME) invalidate(static_cast<Input*>(ctx)->token);
            return 0;
        };
        cb.OH_AudioCapturer_OnError = [](OH_AudioCapturer*, void *ctx, OH_AudioStream_Result) {
            invalidate(static_cast<Input*>(ctx)->token);
            return 0;
        };
        const bool created = OH_AudioStreamBuilder_SetSamplingRate(builder, 48000) == AUDIOSTREAM_SUCCESS &&
            OH_AudioStreamBuilder_SetChannelCount(builder, 1) == AUDIOSTREAM_SUCCESS &&
            OH_AudioStreamBuilder_SetSampleFormat(builder, AUDIOSTREAM_SAMPLE_S16LE) == AUDIOSTREAM_SUCCESS &&
            OH_AudioStreamBuilder_SetCapturerInfo(builder, AUDIOSTREAM_SOURCE_TYPE_VOICE_COMMUNICATION) == AUDIOSTREAM_SUCCESS &&
            OH_AudioStreamBuilder_SetCapturerCallback(builder, cb, this) == AUDIOSTREAM_SUCCESS &&
            OH_AudioStreamBuilder_GenerateCapturer(builder, &stream) == AUDIOSTREAM_SUCCESS;
        OH_AudioStreamBuilder_Destroy(builder);
        int32_t rate = 0;
        return created && stream && gate.load() == token &&
            OH_AudioCapturer_GetSamplingRate(stream, &rate) == AUDIOSTREAM_SUCCESS && rate == 48000 &&
            OH_AudioCapturer_Start(stream) == AUDIOSTREAM_SUCCESS;
    }
};
std::unique_ptr<Input> input;
}

void invalidate(uint64_t token) { gate.compare_exchange_strong(token, 0); }

void stop() {
    gate.store(0);
    if (requested) ohos_set_microphone(requested, false);
    requested = 0;
    input.reset();
}

bool request(uint64_t token) {
    if (!token || requested || ohos_microphone_state(token) != 1) return false;
    gate.store(token);
    if (!ohos_set_microphone(token, true)) { gate.store(0); return false; }
    requested = token;
    deadline = Clock::now() + std::chrono::seconds(10);
    return true;
}

int status(uint64_t token) {
    const auto state = token ? ohos_microphone_state(token) : 0;
    if (!requested) return state == 1 ? 1 : 0;
    if (token != requested || gate.load() != token || state < 2 ||
        (state == 2 && (input || Clock::now() >= deadline))) {
        stop();
        return -1;
    }
    if (state == 3 && !input) {
        input = std::make_unique<Input>(token);
        if (!input->start()) { stop(); return -1; }
    }
    return state;
}
} // namespace microphone
