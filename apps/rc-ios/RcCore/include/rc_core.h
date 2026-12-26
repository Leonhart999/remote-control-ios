#ifndef RC_MOBILE_H
#define RC_MOBILE_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Status codes */
#define RC_OK 0
#define RC_ERR_INVALID_ARG -1
#define RC_ERR_NOT_INIT -2
#define RC_ERR_STALE_TOKEN -3
#define RC_ERR_REJECTED -4
#define RC_ERR_PANIC -5

/* State patch domains (on_state_patch) */
#define RC_DOMAIN_DEVICES 1
#define RC_DOMAIN_SESSION 2
#define RC_DOMAIN_STREAM_INFO 3
#define RC_DOMAIN_MONITORS 4
#define RC_DOMAIN_WINDOWS 5
#define RC_DOMAIN_STATS 6
#define RC_DOMAIN_HINT 7
#define RC_DOMAIN_NOTICE 8
#define RC_DOMAIN_CURSOR 9
#define RC_DOMAIN_AUDIO 10
#define RC_DOMAIN_VDISPLAY 11
#define RC_DOMAIN_SECURITY 12
#define RC_DOMAIN_FILES 13
#define RC_DOMAIN_INPUT 14

/* Binary callback kinds (on_binary) */
#define RC_BIN_APP_ICON 1
#define RC_BIN_WINDOW_THUMB 2
#define RC_BIN_CURSOR_SHAPE 3
#define RC_BIN_CLIPBOARD 4

/* Hot-path input/media kinds */
/* Set on each phase only for a bound local input_surface. Finger x/y then span the
 * measured whole surface, not the remote stream; pen x/y remain stream-normalized.
 * Untagged contacts preserve native direct touch. Send tagged CANCEL on interruption. */
#define RC_LOCAL_SURFACE_PHASE 0x80
#define RC_MOUSE_MOVE 0
#define RC_MOUSE_BUTTON_DOWN 1
#define RC_MOUSE_BUTTON_UP 2
#define RC_MOUSE_WHEEL_V 3
#define RC_MOUSE_WHEEL_H 4
#define RC_MOUSE_DELTA 5

#define RC_IME_TAP_UP 0
#define RC_IME_PROBE 1
#define RC_IME_COMMIT_TEXT 2
/* Reducer edit events: eight-byte LE editor generation, then finalized/preedit UTF-8 when applicable. */
#define RC_IME_PREEDIT 3
#define RC_IME_CANCEL_COMPOSITION 4
#define RC_IME_FINALIZE 5
#define RC_IME_BACKSPACE 6
#define RC_IME_ENTER 7
#define RC_IME_SEND_DRAFT 8
#define RC_IME_SEND_DRAFT_ENTER 9

#define RC_MEDIA_KEYFRAME_REQUEST 0
#define RC_MEDIA_FALLBACK_H264 1
#define RC_MEDIA_HEVC_SUPPORT 2
/* Sink reports: pts_or_rate is a unique positive native sink generation. Open before
 * opting in; never report submission as presentation or as PCM consumption.
 * VIDEO_{PRESENTED,DISCARDED}: w/h = epoch/frame bits. AUDIO_OPEN: w/h = rate/channels.
 * AUDIO_CONSUMED: w = actual sample frames played. VIDEO_POLL requests recovery if due. */
#define RC_MEDIA_VIDEO_OPEN 3
#define RC_MEDIA_VIDEO_PRESENTED 4
#define RC_MEDIA_VIDEO_DISCARDED 5
#define RC_MEDIA_VIDEO_CLOSE 6
#define RC_MEDIA_VIDEO_POLL 7
#define RC_MEDIA_AUDIO_OPEN 8
#define RC_MEDIA_AUDIO_CONSUMED 9
#define RC_MEDIA_AUDIO_CLOSE 10

typedef struct RcTouchContact {
    uint8_t id;
    uint8_t phase;
    uint16_t x;
    uint16_t y;
} RcTouchContact;

typedef struct RcVideoFrameMeta {
    int32_t codec;
    uint8_t key;
    uint8_t _pad[3];
    int32_t width;
    int32_t height;
    int64_t host_us;
    uint32_t epoch;
    uint32_t frame;
} RcVideoFrameMeta;

typedef struct RcFrameEffects {
    float viewport_scale;
    float viewport_pan_x;
    float viewport_pan_y;
    uint8_t haptics_cue;
    uint8_t wants_vsync;
    uint8_t _pad[2];
    int64_t next_deadline_ms;
} RcFrameEffects;

/* 5-slot unified callback table */
typedef struct RcCallbacksV2 {
    void *ctx;
    void (*on_state_patch)(void *ctx, uint32_t domain_id, const char *json_ptr, size_t len);
    void (*on_binary)(void *ctx, uint64_t token, uint32_t kind, const char *meta_json, const uint8_t *ptr, size_t len);
    void (*on_cursor_pos)(void *ctx, uint64_t token, float x_norm, float y_norm, uint8_t visible);
    void (*on_video_frame)(void *ctx, uint64_t token, const RcVideoFrameMeta *meta, const uint8_t *data, size_t len);
    void (*on_audio_pcm)(void *ctx, uint64_t token, uint32_t rate, uint8_t channels, const uint8_t *pcm_le, size_t len);
} RcCallbacksV2;

/* Control plane (3 entries) */
int32_t rc_init(const char *config_json, RcCallbacksV2 callbacks);
char *rc_dispatch_json(const char *req_json);
void rc_string_free(char *ptr);

/* Zero-JSON hot paths (11 entries) */
int32_t rc_feed_touch(uint64_t token, const RcTouchContact *contacts, size_t count, int64_t now_ms);
int32_t rc_feed_stylus(uint64_t token, uint8_t phase, uint16_t x, uint16_t y, uint16_t pressure, int8_t tilt_x, int8_t tilt_y, uint8_t flags, int64_t now_ms);
int32_t rc_feed_mouse(uint64_t token, uint8_t kind, uint16_t x, uint16_t y, uint8_t buttons, int16_t dx, int16_t dy, int64_t now_ms);
int32_t rc_feed_key(uint64_t token, uint16_t scan, uint8_t down);
int32_t rc_feed_text(uint64_t token, const uint8_t *utf8_ptr, size_t len);
/* active_mask is the complete 4-slot plug bitmap. The two legacy platform callers
 * which lack this field use UNAVAILABLE, never a guessed unplug or a gyro baseline. */
#define RC_GAMEPAD_MASK_UNAVAILABLE UINT8_MAX
int32_t rc_feed_gamepad(uint64_t token, uint8_t slot, uint8_t active_mask, uint16_t xinput_mask, uint8_t lt, uint8_t rt, int16_t lx, int16_t ly, int16_t rx, int16_t ry);
int32_t rc_feed_gyro(uint64_t token, float gx, float gy, float gz, float dt_sec, uint8_t rot);
int32_t rc_tick_frame(uint64_t token, int64_t now_ms, RcFrameEffects *out_effects);
int32_t rc_ime_event(uint64_t token, uint8_t kind, const uint8_t *utf8_ptr, size_t len);
int32_t rc_send_clipboard(uint64_t token, uint8_t mime_kind, const uint8_t *ptr, size_t len, uint8_t manual);
int32_t rc_report_media(uint64_t token, uint8_t kind, int64_t pts_or_rate, int32_t w, int32_t h);

#ifdef __cplusplus
}
#endif

#endif /* RC_MOBILE_H */
