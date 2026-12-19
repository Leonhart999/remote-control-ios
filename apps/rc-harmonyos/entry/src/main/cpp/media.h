#pragma once
#include <cstdint>
#include <cstddef>
#include <string>

extern "C" void ohos_set_hevc_supported(bool supported);
extern "C" bool ohos_fallback_to_h264(uint64_t token);

namespace media {
void begin(uint64_t token);
void end();
void surface(uint64_t id);
void detachSurface(uint64_t id);
void video(void *, uint64_t, int32_t, bool, int32_t, int32_t, int64_t, const uint8_t *, size_t);
void pcm(void *, uint64_t, uint32_t, uint8_t, const int16_t *, size_t);
bool hasPicture();
void pause(bool paused);
void notify(uint64_t token, const std::string &message);
}
