// 模拟器原生测试：使用实际 media.cpp、系统 AVCodec 和离屏 Surface，不连接远程设备。
#include "media.h"
#include <native_image/native_image.h>
#include <algorithm>
#include <atomic>
#include <chrono>
#include <cstdio>
#include <hilog/log.h>
#include <napi/native_api.h>
#include <thread>
#include <vector>

using namespace std::chrono_literals;
using Clock = std::chrono::steady_clock;
static std::atomic<int> requests{0}, errors{0};
void media::notify(uint64_t, const std::string &message) {
    ++errors;
    OH_LOG_Print(LOG_APP, LOG_ERROR, 0, "RCBench", "%{public}s", message.c_str());
}
extern "C" void rc_request_keyframe() { ++requests; }
extern "C" void ohos_set_hevc_supported(bool) {}
extern "C" bool ohos_fallback_to_h264(uint64_t) { return false; }

// 输入为带 AUD 的 Annex B，首帧及每 60 帧一个带参数集的 IDR。
extern "C" const uint8_t clip_start[], clip_end[];
static int benchmark(int burst, int seconds) {
    errors = 0;
    std::vector<uint8_t> bytes(clip_start, clip_end);
    std::vector<size_t> offsets;
    for (size_t i = 0; i + 4 < bytes.size(); ++i) {
        if (!bytes[i] && !bytes[i+1] && !bytes[i+2] && bytes[i+3] == 1 && (bytes[i+4] & 31) == 9)
            offsets.push_back(i);
    }
    if (offsets.empty() || offsets.size() % 60 != 0) return 2;
    const auto frames = offsets.size();
    offsets.push_back(bytes.size());
    auto *surface = OH_ConsumerSurface_Create();
    uint64_t id = 0;
    if (!surface) return 3;
    if (OH_NativeImage_GetSurfaceId(surface, &id) != 0) {
        OH_NativeImage_Destroy(&surface);
        return 3;
    }
    media::begin(1);
    media::surface(id);
    requests = 0;
    const int total = seconds * 60;
    std::atomic<int> received{0};
    std::atomic<bool> stop{false};
    std::vector<double> gaps, submit;
    std::thread consumer([&] {
        auto last = Clock::now();
        while (!stop) {
            OHNativeWindowBuffer *buf = nullptr;
            int fence = -1;
            if (OH_NativeImage_AcquireNativeWindowBuffer(surface, &buf, &fence) != 0) {
                std::this_thread::sleep_for(1ms);
                continue;
            }
            const auto now = Clock::now();
            if (received) gaps.push_back(std::chrono::duration<double, std::milli>(now - last).count());
            last = now;
            if (OH_NativeImage_ReleaseNativeWindowBuffer(surface, buf, fence) != 0) ++errors;
            ++received;
        }
    });
    const auto start = Clock::now();
    for (int i = 0; i < total && !errors; ++i) {
        if (i % burst == 0) std::this_thread::sleep_until(start + std::chrono::microseconds(i * 1000000LL / 60));
        const auto j = i % frames;
        const auto t = Clock::now();
        media::video(nullptr, 1, 0, j % 60 == 0, 1920, 1080, i * 1000000LL / 60,
                     bytes.data() + offsets[j], offsets[j+1] - offsets[j]);
        submit.push_back(std::chrono::duration<double, std::micro>(Clock::now() - t).count());
    }
    const auto end = start + std::chrono::seconds(seconds) + 300ms;
    while (!errors && received < total && Clock::now() < end) std::this_thread::sleep_for(2ms);
    stop = true;
    consumer.join();
    media::end();
    OH_NativeImage_Destroy(&surface);
    if (!received || gaps.empty()) return 4;
    std::sort(gaps.begin(), gaps.end());
    std::sort(submit.begin(), submit.end());
    char line[256];
    std::snprintf(line, sizeof(line), "burst=%d sent=%zu output=%d requests=%d errors=%d gap_p99_ms=%.2f max_gap_ms=%.2f submit_p99_us=%.1f",
                burst, submit.size(), received.load(), requests.load(), errors.load(), gaps[gaps.size()*99/100],
                gaps.back(), submit[submit.size()*99/100]);
    OH_LOG_Print(LOG_APP, LOG_INFO, 0, "RCBench", "%{public}s", line);
    return errors || received != total ? 1 : 0;
}

static napi_value init(napi_env env, napi_value exports) {
    napi_value fn;
    napi_create_function(env, "run", NAPI_AUTO_LENGTH, [](napi_env env, napi_callback_info) -> napi_value {
        static std::atomic<bool> running{false};
        if (!running.exchange(true)) {
            std::thread([] {
                for (int burst : {1, 4, 8, 10}) {
                    int result = benchmark(burst, 8);
                    OH_LOG_Print(LOG_APP, LOG_INFO, 0, "RCBench", "group=%{public}d result=%{public}d", burst, result);
                }
                running = false;
            }).detach();
        }
        napi_value value;
        napi_get_undefined(env, &value);
        return value;
    }, nullptr, &fn);
    napi_set_named_property(env, exports, "run", fn);
    return exports;
}
static napi_module module = {1, 0, nullptr, init, "entry", nullptr, {0}};
extern "C" __attribute__((constructor)) void RegisterEntry() { napi_module_register(&module); }
