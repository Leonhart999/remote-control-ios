#include "rc_ohos.h"
#include "media.h"
#include <accesstoken/ability_access_control.h>
#include <hilog/log.h>
#include <multimodalinput/oh_input_manager.h>
#include <napi/native_api.h>
#include <atomic>
#include <cerrno>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <limits>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

namespace {
using Str = std::string;
struct BadArg {};
void check(napi_status s) { if (s != napi_ok) throw BadArg{}; }
napi_value str(napi_env e, const Str &s) { napi_value v; check(napi_create_string_utf8(e, s.data(), s.size(), &v)); return v; }
napi_value num(napi_env e, double n) { napi_value v; check(napi_create_double(e, n, &v)); return v; }
napi_value boolean(napi_env e, bool b) { napi_value v; check(napi_get_boolean(e, b, &v)); return v; }
napi_value none(napi_env e) { napi_value v; check(napi_get_undefined(e, &v)); return v; }

Str take(char *p) {
    std::unique_ptr<char, decltype(&rc_string_free)> owner(p, rc_string_free);
    if (!p) throw BadArg{};
    return p;
}

void dispatchControlLiteral(const char *json) {
    char *resp = rc_dispatch_json(json);
    if (resp) rc_string_free(resp);
}

struct Args {
    napi_env env;
    napi_value v[10]{};
    size_t n = 10;
    Args(napi_env e, napi_callback_info info) : env(e) {
        check(napi_get_cb_info(e, info, &n, v, nullptr, nullptr));
    }
    napi_value at(size_t i) const { if (i >= n) throw BadArg{}; return v[i]; }
    Str s(size_t i) const {
        size_t len; auto a = at(i); check(napi_get_value_string_utf8(env, a, nullptr, 0, &len));
        Str value(len + 1, 0); check(napi_get_value_string_utf8(env, a, value.data(), value.size(), &len));
        value.resize(len);
        if (value.find('\0') != Str::npos) throw BadArg{};
        return value;
    }
    bool b(size_t i) const { bool x; check(napi_get_value_bool(env, at(i), &x)); return x; }
    double d(size_t i) const {
        double x; check(napi_get_value_double(env, at(i), &x));
        if (!std::isfinite(x)) throw BadArg{};
        return x;
    }
    static double integral(double x, double lo, double hi) {
        if (std::trunc(x) != x || x < lo || x > hi) throw BadArg{};
        return x;
    }
    int8_t i8(size_t i) const { return static_cast<int8_t>(integral(d(i), INT8_MIN, INT8_MAX)); }
    uint8_t u8(size_t i) const { return static_cast<uint8_t>(integral(d(i), 0, UINT8_MAX)); }
    int16_t i16(size_t i) const { return static_cast<int16_t>(integral(d(i), INT16_MIN, INT16_MAX)); }
    uint16_t u16(size_t i) const { return static_cast<uint16_t>(integral(d(i), 0, UINT16_MAX)); }
    int32_t i32(size_t i) const { return static_cast<int32_t>(integral(d(i), INT32_MIN, INT32_MAX)); }
    uint32_t u32(size_t i) const { return static_cast<uint32_t>(integral(d(i), 0, UINT32_MAX)); }
    int64_t i64(size_t i) const { return static_cast<int64_t>(integral(d(i), -9007199254740991.0, 9007199254740991.0)); }
    uint64_t token(size_t i) const { return static_cast<uint64_t>(integral(d(i), 0, 9007199254740991.0)); }
    uint64_t id(size_t i) const {
        auto value = s(i);
        if (value.empty() || value.find_first_not_of("0123456789") != Str::npos) throw BadArg{};
        errno = 0;
        auto numVal = std::strtoull(value.c_str(), nullptr, 10);
        if (errno == ERANGE || numVal == 0) throw BadArg{};
        return numVal;
    }
};

struct PatchMsg { uint32_t domainId{}; Str json; };
struct BinaryMsg { uint32_t kind{}; uint64_t token{}; Str metaJson; std::vector<uint8_t> bytes; };
struct CursorSnapshot { uint64_t token{}; float xNorm{}; float yNorm{}; bool visible{}; };
struct SystemKeyMsg { int32_t keyCode{}; bool down{}; };

struct Channel {
    napi_env env;
    napi_threadsafe_function fn{};
    std::atomic<bool> live{true};
    std::atomic<bool> cursorQueued{};
    CursorSnapshot cursor{};
};

std::mutex channelLock;
Channel *patchCh{}, *binaryCh{}, *cursorCh{}, *sysKeyCh{}, *firstFrameCh{};

void callPatchJs(napi_env e, napi_value cb, void *context, void *data) {
    auto &c = *static_cast<Channel *>(context);
    std::unique_ptr<PatchMsg> m(static_cast<PatchMsg *>(data));
    if (!e || !cb || !c.live || !m) return;
    try {
        napi_value args[2] = { num(e, m->domainId), str(e, m->json) };
        napi_value result;
        napi_call_function(e, none(e), cb, 2, args, &result);
    } catch (BadArg &) { napi_throw_error(e, nullptr, "Failed to deliver state patch"); }
}

void callBinaryJs(napi_env e, napi_value cb, void *context, void *data) {
    auto &c = *static_cast<Channel *>(context);
    std::unique_ptr<BinaryMsg> m(static_cast<BinaryMsg *>(data));
    if (!e || !cb || !c.live || !m) return;
    try {
        napi_value args[4];
        args[0] = num(e, m->kind);
        args[1] = num(e, static_cast<double>(m->token));
        args[2] = str(e, m->metaJson);
        void *dst = nullptr;
        check(napi_create_arraybuffer(e, m->bytes.size(), &dst, &args[3]));
        if (!m->bytes.empty()) memcpy(dst, m->bytes.data(), m->bytes.size());
        napi_value result;
        napi_call_function(e, none(e), cb, 4, args, &result);
    } catch (BadArg &) { napi_throw_error(e, nullptr, "Failed to deliver binary event"); }
}

void callCursorJs(napi_env e, napi_value cb, void *context, void *) {
    auto &c = *static_cast<Channel *>(context);
    if (!e || !cb || !c.live) return;
    CursorSnapshot snap;
    {
        std::lock_guard<std::mutex> g(channelLock);
        snap = c.cursor;
        c.cursorQueued = false;
    }
    try {
        napi_value args[4] = {
            num(e, static_cast<double>(snap.token)),
            num(e, snap.xNorm),
            num(e, snap.yNorm),
            boolean(e, snap.visible),
        };
        napi_value result;
        napi_call_function(e, none(e), cb, 4, args, &result);
    } catch (BadArg &) { napi_throw_error(e, nullptr, "Failed to deliver cursor pos"); }
}

void callSysKeyJs(napi_env e, napi_value cb, void *context, void *data) {
    auto &c = *static_cast<Channel *>(context);
    std::unique_ptr<SystemKeyMsg> m(static_cast<SystemKeyMsg *>(data));
    if (!e || !cb || !c.live || !m) return;
    try {
        napi_value args[2] = { num(e, m->keyCode), boolean(e, m->down) };
        napi_value result;
        napi_call_function(e, none(e), cb, 2, args, &result);
    } catch (BadArg &) { napi_throw_error(e, nullptr, "Failed to deliver system key"); }
}

void clearSlot(Channel *&slot, napi_env e = nullptr) {
    if (!slot || (e && e != slot->env)) return;
    auto *old = slot;
    slot = nullptr;
    old->live = false;
    napi_release_threadsafe_function(old->fn, napi_tsfn_abort);
}

void clearAll(napi_env e) {
    std::lock_guard<std::mutex> g(channelLock);
    clearSlot(patchCh, e);
    clearSlot(binaryCh, e);
    clearSlot(cursorCh, e);
    clearSlot(sysKeyCh, e);
    clearSlot(firstFrameCh, e);
}

void install(napi_env e, napi_value cb, Channel *&slot, napi_threadsafe_function_call_js callJs, const char *name) {
    napi_valuetype type;
    check(napi_typeof(e, cb, &type));
    if (type != napi_function) throw BadArg{};
    auto c = std::make_unique<Channel>();
    c->env = e;
    auto finish = [](napi_env, void *p, void *) { delete static_cast<Channel *>(p); };
    check(napi_create_threadsafe_function(e, cb, nullptr, str(e, name), 0, 1, c.get(), finish, c.get(), callJs, &c->fn));
    napi_unref_threadsafe_function(e, c->fn);
    std::lock_guard<std::mutex> g(channelLock);
    clearSlot(slot);
    slot = c.release();
}

RcCallbacksV2 callbacks() {
    RcCallbacksV2 c{};
    c.on_state_patch = [](void *, uint32_t domain_id, const char *json_ptr, size_t len) {
        Str payload(json_ptr ? json_ptr : "", json_ptr ? len : 0);
        if (domain_id == RC_DOMAIN_NOTICE) {
            OH_LOG_Print(LOG_APP, LOG_INFO, 0x00FF, "RcBridge", "notice: %{public}s", payload.c_str());
        }
        std::lock_guard<std::mutex> g(channelLock);
        if (!patchCh) return;
        auto m = std::make_unique<PatchMsg>(PatchMsg{domain_id, std::move(payload)});
        if (napi_call_threadsafe_function(patchCh->fn, m.get(), napi_tsfn_nonblocking) == napi_ok) m.release();
    };
    c.on_binary = [](void *, uint64_t token, uint32_t kind, const char *meta_json, const uint8_t *ptr, size_t len) {
        std::lock_guard<std::mutex> g(channelLock);
        if (!binaryCh) return;
        auto m = std::make_unique<BinaryMsg>();
        m->kind = kind;
        m->token = token;
        if (meta_json) m->metaJson = meta_json;
        if (ptr && len) m->bytes.assign(ptr, ptr + len);
        if (napi_call_threadsafe_function(binaryCh->fn, m.get(), napi_tsfn_nonblocking) == napi_ok) m.release();
    };
    c.on_cursor_pos = [](void *, uint64_t token, float x_norm, float y_norm, uint8_t visible) {
        std::lock_guard<std::mutex> g(channelLock);
        if (!cursorCh) return;
        cursorCh->cursor = CursorSnapshot{token, x_norm, y_norm, visible != 0};
        if (!cursorCh->cursorQueued.exchange(true) &&
            napi_call_threadsafe_function(cursorCh->fn, nullptr, napi_tsfn_nonblocking) != napi_ok) {
            cursorCh->cursorQueued = false;
        }
    };
    c.on_video_frame = media::video;
    c.on_audio_pcm = media::pcm;
    return c;
}

int32_t init(const Args &a) {
    const int32_t status = rc_init(a.s(0).c_str(), callbacks());
    if (status != RC_OK) return status;
    return rc_report_media(0, RC_MEDIA_HEVC_SUPPORT, media::hasHevcHwDecoder(), 0, 0);
}

struct AsyncDispatchJob {
    Str req, result;
    napi_deferred promise{};
    napi_async_work work{};
    bool failed{};
};

napi_value dispatchJsonAsync(Args &a) {
    auto e = a.env;
    auto job = std::make_unique<AsyncDispatchJob>();
    job->req = a.s(0);
    napi_value promise;
    check(napi_create_promise(e, &job->promise, &promise));
    auto run = [](napi_env, void *data) {
        auto &j = *static_cast<AsyncDispatchJob *>(data);
        try { j.result = take(rc_dispatch_json(j.req.c_str())); }
        catch (...) { j.failed = true; }
    };
    auto done = [](napi_env e, napi_status status, void *data) {
        std::unique_ptr<AsyncDispatchJob> j(static_cast<AsyncDispatchJob *>(data));
        if (e) {
            napi_value value;
            if (status == napi_ok && !j->failed &&
                napi_create_string_utf8(e, j->result.data(), j->result.size(), &value) == napi_ok) {
                napi_resolve_deferred(e, j->promise, value);
            } else {
                napi_create_string_utf8(e, "Async dispatch failed", NAPI_AUTO_LENGTH, &value);
                napi_reject_deferred(e, j->promise, value);
            }
            napi_delete_async_work(e, j->work);
        }
    };
    check(napi_create_async_work(e, nullptr, str(e, "dispatchJsonAsync"), run, done, job.get(), &job->work));
    auto status = napi_queue_async_work(e, job->work);
    if (status != napi_ok) { napi_delete_async_work(e, job->work); check(status); }
    job.release();
    return promise;
}

void callFirstFrameJs(napi_env e, napi_value cb, void *context, void *data) {
    std::unique_ptr<uint64_t> epoch(static_cast<uint64_t *>(data));
    if (!e || !cb || !static_cast<Channel *>(context)->live) return;
    const auto token = media::sessionForPicture(*epoch);
    if (!token) return;
    try {
        napi_value arg = num(e, static_cast<double>(token)), result;
        napi_call_function(e, none(e), cb, 1, &arg, &result);
    } catch (BadArg &) { napi_throw_error(e, nullptr, "Failed to deliver first frame"); }
}

int32_t feedTouch(Args &a) {
    auto token = a.token(0);
    auto arr = a.at(1);
    auto nowMs = a.i64(2);
    bool isArray = false;
    check(napi_is_array(a.env, arr, &isArray));
    if (!isArray) throw BadArg{};
    uint32_t n = 0;
    check(napi_get_array_length(a.env, arr, &n));
    if (n > 10 * 4 || n % 4 != 0) throw BadArg{};
    RcTouchContact contacts[10];
    const size_t count = n / 4;
    for (size_t i = 0; i < count; ++i) {
        double vals[4];
        for (uint32_t j = 0; j < 4; ++j) {
            napi_value item;
            check(napi_get_element(a.env, arr, static_cast<uint32_t>(i * 4 + j), &item));
            check(napi_get_value_double(a.env, item, &vals[j]));
        }
        contacts[i] = RcTouchContact{
            static_cast<uint8_t>(Args::integral(vals[0], 0, UINT8_MAX)),
            static_cast<uint8_t>(Args::integral(vals[1], 0, UINT8_MAX)),
            static_cast<uint16_t>(Args::integral(vals[2], 0, UINT16_MAX)),
            static_cast<uint16_t>(Args::integral(vals[3], 0, UINT16_MAX)),
        };
    }
    return rc_feed_touch(token, count ? contacts : nullptr, count, nowMs);
}

int32_t feedText(Args &a) {
    auto token = a.token(0);
    auto text = a.s(1);
    return rc_feed_text(token, reinterpret_cast<const uint8_t *>(text.data()), text.size());
}

int32_t imeProbe(Args &a) {
    auto token = a.token(0);
    uint32_t seq = a.u32(1);
    float x = static_cast<float>(a.d(2));
    float y = static_cast<float>(a.d(3));
    uint8_t buf[12];
    memcpy(buf + 0, &seq, 4);
    memcpy(buf + 4, &x, 4);
    memcpy(buf + 8, &y, 4);
    return rc_ime_event(token, RC_IME_PROBE, buf, sizeof(buf));
}

int32_t imeEdit(Args &a) {
    auto token = a.token(0);
    uint8_t kind = a.u8(1);
    uint64_t gen = a.token(2);
    auto text = a.s(3);
    std::vector<uint8_t> buf(8 + text.size());
    memcpy(buf.data(), &gen, 8);
    if (!text.empty()) memcpy(buf.data() + 8, text.data(), text.size());
    return rc_ime_event(token, kind, buf.data(), buf.size());
}

napi_value tickFrame(Args &a) {
    RcFrameEffects fx{};
    const int32_t status = rc_tick_frame(a.token(0), a.i64(1), &fx);
    napi_value obj;
    check(napi_create_object(a.env, &obj));
    check(napi_set_named_property(a.env, obj, "status", num(a.env, status)));
    check(napi_set_named_property(a.env, obj, "viewportScale", num(a.env, fx.viewport_scale)));
    check(napi_set_named_property(a.env, obj, "viewportPanX", num(a.env, fx.viewport_pan_x)));
    check(napi_set_named_property(a.env, obj, "viewportPanY", num(a.env, fx.viewport_pan_y)));
    check(napi_set_named_property(a.env, obj, "hapticsCue", num(a.env, fx.haptics_cue)));
    check(napi_set_named_property(a.env, obj, "wantsVsync", boolean(a.env, fx.wants_vsync != 0)));
    check(napi_set_named_property(a.env, obj, "nextDeadlineMs", num(a.env, static_cast<double>(fx.next_deadline_ms))));
    return obj;
}

int32_t sendClipboardText(Args &a) {
    auto token = a.token(0);
    auto text = a.s(1);
    uint8_t manual = a.b(2) ? 1 : 0;
    return rc_send_clipboard(token, 1, reinterpret_cast<const uint8_t *>(text.data()), text.size(), manual);
}

int32_t sendClipboardImage(Args &a) {
    auto token = a.token(0);
    void *p = nullptr;
    size_t len = 0;
    check(napi_get_arraybuffer_info(a.env, a.at(1), &p, &len));
    uint8_t manual = a.b(2) ? 1 : 0;
    return rc_send_clipboard(token, 2, static_cast<const uint8_t *>(p), len, manual);
}

void interceptedKey(const Input_KeyEvent *event) {
    std::lock_guard<std::mutex> g(channelLock);
    if (!sysKeyCh) return;
    auto m = std::make_unique<SystemKeyMsg>(SystemKeyMsg{
        OH_Input_GetKeyEventKeyCode(event),
        OH_Input_GetKeyEventAction(event) == KEY_ACTION_DOWN,
    });
    if (napi_call_threadsafe_function(sysKeyCh->fn, m.get(), napi_tsfn_nonblocking) == napi_ok) m.release();
}

bool interceptKeys(bool on) {
    auto result = on ? OH_Input_AddKeyEventInterceptor(interceptedKey, nullptr) : OH_Input_RemoveKeyEventInterceptor();
    if (result != INPUT_SUCCESS) {
        OH_LOG_Print(LOG_APP, LOG_WARN, 0x5243, "RCKeys", "key interceptor %{public}d: %{public}d", on, result);
    }
    return result == INPUT_SUCCESS || (on && result == INPUT_REPEAT_INTERCEPTOR);
}

#define METHOD(name, expr) {#name, nullptr, [](napi_env e, napi_callback_info info) -> napi_value { \
    try { Args a(e, info); return expr; } \
    catch (BadArg &) { napi_throw_type_error(e, nullptr, "Invalid argument or N-API failure: " #name); } \
    catch (const std::exception &ex) { napi_throw_error(e, nullptr, ex.what()); } return nullptr; \
}, nullptr, nullptr, nullptr, napi_default, nullptr}

napi_value moduleInit(napi_env e, napi_value exports) {
    static const napi_property_descriptor entries[] = {
        // Control plane
        METHOD(init, num(e, init(a))),
        METHOD(dispatchJson, str(e, take(rc_dispatch_json(a.s(0).c_str())))),
        METHOD(dispatchJsonAsync, dispatchJsonAsync(a)),
        METHOD(disconnect, (media::end(0), dispatchControlLiteral("{\"op\":\"disconnect\"}"), none(e))),
        METHOD(onForeground, (dispatchControlLiteral("{\"op\":\"on_foreground\"}"), media::pause(false), none(e))),
        METHOD(onBackground, (media::pause(true), dispatchControlLiteral("{\"op\":\"on_background\"}"), none(e))),

        // Event handlers
        METHOD(setStatePatchHandler, (install(e, a.at(0), patchCh, callPatchJs, "rc state patch"), none(e))),
        METHOD(setBinaryHandler, (install(e, a.at(0), binaryCh, callBinaryJs, "rc binary"), none(e))),
        METHOD(setCursorPosHandler, (install(e, a.at(0), cursorCh, callCursorJs, "rc cursor"), none(e))),
        METHOD(setSystemKeyHandler, (install(e, a.at(0), sysKeyCh, callSysKeyJs, "rc syskey"), none(e))),
        METHOD(onFirstFrame, (install(e, a.at(0), firstFrameCh, callFirstFrameJs, "rc first frame"), none(e))),
        METHOD(clearEventHandlers, (clearAll(e), none(e))),

        // Surface & media lifecycle
        METHOD(attachSurface, boolean(e, media::attach(a.id(0)))),
        METHOD(detachSurface, (media::detach(a.id(0)), none(e))),
        METHOD(setSurfaceSize, (a.id(0), a.i32(1), a.i32(2), none(e))),
        METHOD(mediaBegin, (media::begin(a.token(0)), none(e))),
        METHOD(mediaEnd, (media::end(a.token(0)), none(e))),
        METHOD(mediaMarkStreamSwitch, (media::markStreamSwitch(a.token(0)), none(e))),
        METHOD(mediaInvalidatePicture, (media::invalidatePicture(a.token(0)), none(e))),

        // Zero-JSON hot paths
        METHOD(feedTouch, num(e, feedTouch(a))),
        METHOD(feedStylus, num(e, rc_feed_stylus(a.token(0), a.u8(1), a.u16(2), a.u16(3), a.u16(4), a.i8(5), a.i8(6), a.u8(7), a.i64(8)))),
        METHOD(feedMouse, num(e, rc_feed_mouse(a.token(0), a.u8(1), a.u16(2), a.u16(3), a.u8(4), a.i16(5), a.i16(6), a.i64(7)))),
        METHOD(feedKey, num(e, rc_feed_key(a.token(0), a.u16(1), a.b(2) ? 1 : 0))),
        METHOD(feedText, num(e, feedText(a))),
        METHOD(feedGamepad, num(e, rc_feed_gamepad(a.token(0), a.u8(1), a.u8(2), a.u16(3), a.u8(4), a.u8(5), a.i16(6), a.i16(7), a.i16(8), a.i16(9)))),
        METHOD(feedGyro, num(e, rc_feed_gyro(a.token(0), static_cast<float>(a.d(1)), static_cast<float>(a.d(2)), static_cast<float>(a.d(3)), static_cast<float>(a.d(4)), a.u8(5)))),
        METHOD(tickFrame, tickFrame(a)),
        METHOD(imeProbe, num(e, imeProbe(a))),
        METHOD(imeEdit, num(e, imeEdit(a))),
        METHOD(sendClipboardText, num(e, sendClipboardText(a))),
        METHOD(sendClipboardImage, num(e, sendClipboardImage(a))),
        METHOD(reportMedia, num(e, rc_report_media(a.token(0), a.u8(1), a.i64(2), a.i32(3), a.i32(4)))),

        // HarmonyOS key interception
        METHOD(canInterceptKeys, boolean(e, OH_AT_CheckSelfPermission("ohos.permission.INTERCEPT_INPUT_EVENT"))),
        METHOD(setKeyIntercept, boolean(e, interceptKeys(a.b(0)))),
    };
    if (napi_define_properties(e, exports, sizeof(entries) / sizeof(entries[0]), entries) != napi_ok ||
        napi_add_env_cleanup_hook(e, [](void *p) { clearAll(static_cast<napi_env>(p)); }, e) != napi_ok) {
        return nullptr;
    }
    return exports;
}
#undef METHOD

napi_module module = {1, 0, nullptr, moduleInit, "entry", nullptr, {}};
__attribute__((constructor)) void registerEntry() { napi_module_register(&module); }
} // namespace

void media::onFirstFrame(uint64_t epoch) {
    std::lock_guard<std::mutex> g(channelLock);
    if (!firstFrameCh) return;
    auto msg = std::make_unique<uint64_t>(epoch);
    if (napi_call_threadsafe_function(firstFrameCh->fn, msg.get(), napi_tsfn_nonblocking) == napi_ok) msg.release();
}
