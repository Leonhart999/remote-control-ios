#include "mic_frames.h"
#include <array>
#include <cassert>
#include <cstdio>

int main() {
    std::array<int16_t, 960 * 3> samples{};
    for (size_t i = 0; i < samples.size(); ++i) samples[i] = static_cast<int16_t>(i);
    auto *bytes = reinterpret_cast<const uint8_t*>(samples.data());
    for (const auto block : {1u, 13u, 320u, 960u, 1920u, 4096u}) {
        MicFrames input;
        size_t offset = 0;
        auto check = [&](const int16_t *frame, size_t n) {
            assert(n == 960 && offset + n <= samples.size());
            assert(std::equal(frame, frame + n, samples.begin() + offset));
            offset += n;
        };
        input.append(nullptr, 100, check);
        input.append(bytes, -1, check);
        input.append(bytes, 50000, check);
        for (size_t i = 0; i < sizeof(samples); i += block) {
            input.append(bytes+i, std::min<size_t>(block, sizeof(samples)-i), check);
        }
        assert(offset == samples.size());
    }
    std::puts("PASS: bounded microphone framing and arbitrary callback sizes");
}
