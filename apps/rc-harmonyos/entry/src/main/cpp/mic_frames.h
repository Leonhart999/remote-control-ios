#pragma once
#include <algorithm>
#include <array>
#include <cstdint>
#include <cstring>

// One producer (OHAudio), arbitrary byte boundaries, no allocations or backlog.
class MicFrames {
public:
    static constexpr size_t samples = 960;
    template<class Sink> void append(const void *data, int32_t length, Sink emit) {
        if (!data || length <= 0 || length > 48000) return;
        auto *src = static_cast<const uint8_t*>(data);
        size_t remaining = static_cast<size_t>(length);
        while (remaining) {
            const auto n = std::min(remaining, sizeof(pcm) - used);
            std::memcpy(reinterpret_cast<uint8_t*>(pcm.data()) + used, src, n);
            src += n;
            used += n;
            remaining -= n;
            if (used == sizeof(pcm)) {
                emit(pcm.data(), samples);
                used = 0;
            }
        }
    }
private:
    std::array<int16_t, samples> pcm{};
    size_t used = 0;
};
