#include "microphone.h"
#include "mic_frames.h"
#include "ohos_ext.h"
#include <ohaudio/native_audiocapturer.h>
#include <ohaudio/native_audiostreambuilder.h>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <memory>
#include <mutex>
#include <thread>

namespace microphone {
namespace {
using Clock = std::chrono::steady_clock;

// Only this atomic gate is touched from OHAudio callbacks and invalidate().
// Never call Stop/Release or acquire stateLock inside an OHAudio callback.
std::atomic<uint64_t> gate{0};

struct Input {
    const uint64_t token;
    const uint64_t gen;
    OH_AudioCapturer *stream = nullptr;
    MicFrames frames;
    Input(uint64_t t, uint64_t g) : token(t), gen(g) {}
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
            if (gate.load(std::memory_order_acquire) == input.token) {
                input.frames.append(buf, len, [&](const int16_t *pcm, size_t n) {
                    if (gate.load(std::memory_order_acquire) == input.token) {
                        ohos_push_microphone_pcm(input.token, pcm, n);
                    }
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
        return created && stream && gate.load(std::memory_order_acquire) == token &&
            OH_AudioCapturer_GetSamplingRate(stream, &rate) == AUDIOSTREAM_SUCCESS && rate == 48000 &&
            OH_AudioCapturer_Start(stream) == AUDIOSTREAM_SUCCESS;
    }
};

// Dedicated background worker owning OH_AudioCapturer create/start/stop/release so
// ArkTS main-thread 40ms polling and lifecycle calls never block on OHAudio IPC.
class Controller {
public:
    Controller() : worker_(&Controller::run, this) {}
    ~Controller() {
        gate.store(0, std::memory_order_release);
        {
            std::lock_guard<std::mutex> guard(lock_);
            shuttingDown_ = true;
            requested_ = 0;
            captureRequested_ = false;
            captureStarted_ = false;
            workerFailed_ = false;
            ++generation_;
        }
        cv_.notify_all();
        if (worker_.joinable()) worker_.join();
    }

    uint64_t beginStop() {
        gate.store(0, std::memory_order_release);
        uint64_t prev = 0;
        {
            std::lock_guard<std::mutex> guard(lock_);
            prev = requested_;
            requested_ = 0;
            captureRequested_ = false;
            captureStarted_ = false;
            workerFailed_ = false;
            ++generation_;
        }
        cv_.notify_one();
        return prev;
    }

    bool request(uint64_t token) {
        if (!token) return false;
        {
            std::lock_guard<std::mutex> guard(lock_);
            if (shuttingDown_ || requested_ != 0) return false;
        }
        if (ohos_microphone_state(token) != 1) return false;
        uint64_t myGen = 0;
        {
            std::lock_guard<std::mutex> guard(lock_);
            if (shuttingDown_ || requested_ != 0) return false;
            requested_ = token;
            captureRequested_ = false;
            captureStarted_ = false;
            workerFailed_ = false;
            myGen = ++generation_;
            deadline_ = Clock::now() + std::chrono::seconds(10);
            gate.store(token, std::memory_order_release);
        }
        if (!ohos_set_microphone(token, true)) {
            {
                std::lock_guard<std::mutex> guard(lock_);
                if (requested_ == token && generation_ == myGen) {
                    requested_ = 0;
                    captureRequested_ = false;
                    captureStarted_ = false;
                    workerFailed_ = false;
                    ++generation_;
                    uint64_t expected = token;
                    gate.compare_exchange_strong(expected, 0, std::memory_order_acq_rel);
                }
            }
            cv_.notify_one();
            return false;
        }
        return true;
    }

    int status(uint64_t token) {
        const auto state = token ? ohos_microphone_state(token) : 0;
        bool needStop = false;
        bool notifyWorker = false;
        uint64_t stopToken = 0;
        {
            std::lock_guard<std::mutex> guard(lock_);
            if (!requested_) return state == 1 ? 1 : 0;
            const bool activeCapture = captureRequested_ || captureStarted_;
            if (token != requested_ ||
                gate.load(std::memory_order_acquire) != token ||
                workerFailed_ ||
                state < 2 ||
                (state == 2 && (activeCapture || Clock::now() >= deadline_))) {
                stopToken = requested_;
                requested_ = 0;
                captureRequested_ = false;
                captureStarted_ = false;
                workerFailed_ = false;
                ++generation_;
                gate.store(0, std::memory_order_release);
                needStop = true;
                notifyWorker = true;
            } else if (state == 3 && !captureRequested_) {
                captureRequested_ = true;
                notifyWorker = true;
            }
        }
        if (notifyWorker) cv_.notify_one();
        if (needStop) {
            if (stopToken) ohos_set_microphone(stopToken, false);
            return -1;
        }
        return state;
    }

private:
    void run() {
        std::unique_ptr<Input> live;
        for (;;) {
            uint64_t targetToken = 0;
            uint64_t targetGen = 0;
            bool shouldRun = false;
            {
                std::unique_lock<std::mutex> lock(lock_);
                cv_.wait(lock, [&] {
                    if (shuttingDown_) return true;
                    const bool want = requested_ != 0 && captureRequested_ && !workerFailed_ &&
                                      gate.load(std::memory_order_acquire) == requested_;
                    if (live) {
                        return !want || live->token != requested_ || live->gen != generation_;
                    }
                    return want;
                });
                const bool want = !shuttingDown_ && requested_ != 0 && captureRequested_ && !workerFailed_ &&
                                  gate.load(std::memory_order_acquire) == requested_;
                if (live && (!want || live->token != requested_ || live->gen != generation_)) {
                    lock.unlock();
                    live.reset();
                    continue;
                }
                if (shuttingDown_) {
                    lock.unlock();
                    live.reset();
                    return;
                }
                if (!live && want) {
                    shouldRun = true;
                    targetToken = requested_;
                    targetGen = generation_;
                }
            }
            if (!shouldRun) continue;
            auto candidate = std::make_unique<Input>(targetToken, targetGen);
            const bool ok = candidate->start();
            std::unique_ptr<Input> discard;
            {
                std::lock_guard<std::mutex> guard(lock_);
                const bool stillValid = !shuttingDown_ &&
                                        requested_ == targetToken &&
                                        generation_ == targetGen &&
                                        captureRequested_ &&
                                        gate.load(std::memory_order_acquire) == targetToken;
                if (ok && stillValid) {
                    live = std::move(candidate);
                    captureStarted_ = true;
                } else {
                    if (!ok && requested_ == targetToken && generation_ == targetGen) {
                        workerFailed_ = true;
                        uint64_t expected = targetToken;
                        gate.compare_exchange_strong(expected, 0, std::memory_order_acq_rel);
                    }
                    discard = std::move(candidate);
                }
            }
            discard.reset();
        }
    }

    std::mutex lock_;
    std::condition_variable cv_;
    uint64_t requested_ = 0;
    uint64_t generation_ = 0;
    bool captureRequested_ = false;
    bool captureStarted_ = false;
    bool workerFailed_ = false;
    bool shuttingDown_ = false;
    Clock::time_point deadline_{};
    std::thread worker_;
};

Controller &controller() {
    static Controller instance;
    return instance;
}
} // namespace

void invalidate(uint64_t token) {
    gate.compare_exchange_strong(token, 0, std::memory_order_acq_rel);
}

void stop() {
    const uint64_t prev = controller().beginStop();
    if (prev) ohos_set_microphone(prev, false);
}

bool request(uint64_t token) {
    return controller().request(token);
}

int status(uint64_t token) {
    return controller().status(token);
}
} // namespace microphone
