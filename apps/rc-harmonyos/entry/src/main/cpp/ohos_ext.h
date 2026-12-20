#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct OhosExtCallbacks {
    void *ctx;
    void (*on_touch_capability)(void *ctx, uint64_t session_token, bool supported);
    void (*on_ime_capability)(void *ctx, uint64_t session_token, bool supported);
    void (*on_ime_target)(void *ctx, uint64_t session_token, uint32_t seq, uint32_t field);
    void (*on_relative_mouse)(void *ctx, uint64_t session_token, bool active);
    void (*on_gamepad_rumble)(void *ctx, uint64_t session_token, int32_t slot, int32_t large_motor, int32_t small_motor);
    void (*on_gamepad_driver_status)(void *ctx, uint64_t session_token, int32_t status, const char *error);
    void (*on_lock_state)(void *ctx, uint64_t session_token, bool locked, bool can_unlock);
    void (*on_unlock_result)(void *ctx, uint64_t session_token, bool ok, uint8_t reason);
} OhosExtCallbacks;

struct RcCallbacks;
char *ohos_init_with_identity(const char *files_dir, const char *device_name, struct RcCallbacks callbacks,
                              const uint8_t *seed, size_t len);
void ohos_set_ext_callbacks(OhosExtCallbacks callbacks);
void ohos_set_hevc_supported(bool supported);
bool ohos_fallback_to_h264(uint64_t token);
void ohos_set_monitor_dpi(const char *id, int32_t dpi);
void ohos_set_remember_monitor_dpi(const char *id_hex, uint64_t session_token, bool enabled);
void ohos_move_window_to_monitor(uint64_t hwnd, int32_t monitor);
void ohos_send_unlock(const char *secret, bool is_pin, bool auto_unlock);
void ohos_ime_tap_up(uint64_t session_token, uint32_t seq);
void ohos_send_touch_frame(const int32_t *words, size_t len);
void ohos_send_gamepad_state(int32_t slot, int32_t active_mask, int32_t buttons, int32_t lt, int32_t rt,
                             int32_t lx, int32_t ly, int32_t rx, int32_t ry);
uint8_t ohos_microphone_state(uint64_t token);
bool ohos_set_microphone(uint64_t token, bool enabled);
bool ohos_push_microphone_pcm(uint64_t token, const int16_t *samples, size_t count);
void ohos_install_gamepad_driver(void);
void ohos_set_auto_privacy_session(const char *id_hex, uint64_t session_token, bool on);
void ohos_set_lock_on_disconnect(const char *id_hex, uint64_t session_token, bool on);
void ohos_send_lock_on_disconnect(const char *id_hex, uint64_t session_token, bool on);
char *ohos_decode_room(const char *code);
bool ohos_set_easytier(const char *code);
bool ohos_easytier_available(void);

#ifdef __cplusplus
}
#endif
