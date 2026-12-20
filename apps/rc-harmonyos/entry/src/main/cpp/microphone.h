#pragma once
#include <cstdint>

// Control calls run on the UI thread. A failed/closed session cannot start recording.
namespace microphone {
bool request(uint64_t token);
int status(uint64_t token);
void stop();
void invalidate(uint64_t token);
}
