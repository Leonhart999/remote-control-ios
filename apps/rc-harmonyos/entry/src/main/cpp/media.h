#pragma once
#include "rc_ohos.h"
#include <cstddef>
#include <cstdint>

namespace media {
void begin(uint64_t token);
void end(uint64_t token); // 0 ends the current session unconditionally
void pause(bool away);
void invalidatePicture(uint64_t token);
void markStreamSwitch(uint64_t token = 0);
bool attach(uint64_t surface);
void detach(uint64_t surface);
bool hasHevcHwDecoder();
void onFirstFrame(uint64_t epoch); // queued by the bridge for the ArkTS thread
uint64_t sessionForPicture(uint64_t epoch);
void video(void *, uint64_t token, const RcVideoFrameMeta *meta, const uint8_t *data, size_t len);
void pcm(void *, uint64_t token, uint32_t rate, uint8_t channels, const uint8_t *pcm_le, size_t len);
}
