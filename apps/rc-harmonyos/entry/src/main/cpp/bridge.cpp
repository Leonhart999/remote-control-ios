#include <napi/native_api.h>
#include <rc_core.h>
#include "ohos_ext.h"
#include "media.h"
#include "microphone.h"
#include <algorithm>
#include <atomic>
#include <charconv>
#include <cstring>
#include <dlfcn.h>
#include <map>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <type_traits>
#include <utility>
#include <vector>

namespace {
struct StatsData { int fps = 0, kbps = 0, rttMs = 0; std::string pathKind; };
struct HintData { int code = 0; std::string message; };
struct StatusErr { int status = 0; std::string error; };
struct PrivacyData { bool on = false; std::string error; bool allowed = false; };
struct CursorShapeData {
    int id = 0, width = 0, height = 0, dispW = 0, dispH = 0, hotX = 0, hotY = 0;
    std::vector<uint8_t> rgba;
};
struct RumbleData { int slot = 0, largeMotor = 0, smallMotor = 0; };
struct ImeTarget { uint32_t seq, field; };
struct LockData { bool locked = false, canUnlock = false; };
struct UnlockData { bool ok = false; int reason = 0; };

// 管理线程只写入最新快照；所有 N-API 对象由 ArkTS 线程创建。
struct Session {
    std::optional<std::string> state, message, monitors, windows, audio, clipboard, notice;
    std::optional<std::string> encoder, vdisplayError, vdisplayPref;
    std::optional<std::vector<uint8_t>> clipboardImage;
    std::optional<StatsData> stats;
    std::optional<HintData> hint;
    std::optional<StatusErr> vdriverStatus, gamepadDriver;
    std::optional<PrivacyData> privacyScreen;
    std::optional<RumbleData> gamepadRumble;
    std::optional<bool> imeSupported;
    std::optional<ImeTarget> imeTarget;
    std::optional<LockData> lockState;
    std::optional<UnlockData> unlockResult;
    std::optional<bool> routeRelayOnly, hostMac, touchCapability, relativeMouse, cursorHidden;
    std::optional<int> cursorUse, cursorMeta;
    std::map<std::string, std::vector<uint8_t>> appIcons;
    std::map<uint64_t, std::vector<uint8_t>> windowThumbs;
    std::vector<CursorShapeData> cursorShapes;
    int width = 0, height = 0, streamFps = 0, maxKbps = 0, current = -1, x = -2, y = -2;
};

struct Updates {
    std::optional<std::string> devices, notice;
    // A transfer completion can carry a one-shot text body. Do not coalesce it
    // with the next job or a different peer's empty snapshot before the UI polls.
    std::vector<std::string> filePending, fileTransfers;
    Session session;
};

std::mutex updateLock;
Updates pending;
std::atomic<uint64_t> active{0};
std::atomic<bool> dirty{false};
std::atomic<bool> lastPolledPicture{false};
uint64_t generation = 0;
int lastCursorX = -2;
int lastCursorY = -2;
bool lastCursorVisible = false;
bool hasLastCursorPos = false;

void resetCursorCacheLocked() {
    lastCursorX = -2;
    lastCursorY = -2;
    lastCursorVisible = false;
    hasLastCursorPos = false;
}

template<class F> void update(uint64_t token, F write) {
    std::lock_guard<std::mutex> guard(updateLock);
    uint64_t cur = active.load(std::memory_order_relaxed);
    if (cur && token == cur) {
        write(pending.session);
        dirty.store(true, std::memory_order_release);
    }
}

RcCallbacks callbacks() {
    RcCallbacks c{};
    c.on_devices_updated = [](void*, const char *json) {
        std::string copy = json ? json : "";
        std::lock_guard<std::mutex> guard(updateLock);
        pending.devices = std::move(copy);
        dirty.store(true, std::memory_order_release);
    };
    c.on_session_state = [](void*, uint64_t t, const char *state, const char *msg) {
        if (!state || std::strcmp(state, "connected") != 0) microphone::invalidate(t);
        update(t, [&](Session &s) { s.state = state ? state : ""; s.message = msg ? msg : ""; });
    };
    c.on_stream_info = [](void*, uint64_t t, int w, int h, const char *enc, int fps, int maxKbps) {
        update(t, [&](Session &s) {
            s.width = w; s.height = h;
            s.encoder = enc ? enc : "";
            s.streamFps = fps;
            s.maxKbps = maxKbps;
        });
    };
    c.on_monitors = [](void*, uint64_t t, const char *json, int current) {
        update(t, [&](Session &s) { s.monitors = json ? json : "[]"; s.current = current; });
    };
    c.on_windows = [](void*, uint64_t t, const char *json) {
        update(t, [&](Session &s) { s.windows = json ? json : "[]"; });
    };
    c.on_app_icon = [](void*, uint64_t t, const char *appKey, const uint8_t *png, size_t len) {
        if (!appKey || !png || !len || len > 512 * 1024) return;
        std::string key(appKey);
        std::vector<uint8_t> buf(png, png + len);
        update(t, [&](Session &s) {
            if (s.appIcons.size() < 128 || s.appIcons.count(key)) {
                s.appIcons[std::move(key)] = std::move(buf);
            }
        });
    };
    c.on_window_thumb = [](void*, uint64_t t, uint64_t hwnd, const uint8_t *png, size_t len) {
        if (!hwnd || !png || !len || len > 2 * 1024 * 1024) return;
        std::vector<uint8_t> buf(png, png + len);
        update(t, [&](Session &s) {
            if (s.windowThumbs.size() < 48 || s.windowThumbs.count(hwnd)) {
                s.windowThumbs[hwnd] = std::move(buf);
            }
        });
    };
    c.on_stats = [](void*, uint64_t t, int fps, int kbps, int rttMs, const char *pathKind) {
        update(t, [&](Session &s) {
            s.stats = StatsData{fps, kbps, rttMs, pathKind ? pathKind : ""};
        });
    };
    c.on_hint = [](void*, uint64_t t, int code, const char *msg) {
        update(t, [&](Session &s) { s.hint = HintData{code, msg ? msg : ""}; });
    };
    c.on_notice = [](void*, uint64_t t, const char *msg) {
        std::string m = msg ? msg : "";
        std::lock_guard<std::mutex> guard(updateLock);
        if (!t) {
            pending.notice = std::move(m);
            dirty.store(true, std::memory_order_release);
        } else if (active.load(std::memory_order_relaxed) == t) {
            pending.session.notice = std::move(m);
            dirty.store(true, std::memory_order_release);
        }
    };
    c.on_cursor_shape = [](void*, uint64_t t, int id, int w, int h, int dispW, int dispH,
                           int hotX, int hotY, const uint8_t *rgba, size_t len) {
        if (!rgba || !len || w <= 0 || h <= 0 || len > 512 * 1024) return;
        CursorShapeData shape{id, w, h, dispW, dispH, hotX, hotY, std::vector<uint8_t>(rgba, rgba + len)};
        update(t, [&](Session &s) {
            if (s.cursorShapes.size() >= 16) s.cursorShapes.erase(s.cursorShapes.begin());
            s.cursorShapes.push_back(std::move(shape));
        });
    };
    c.on_cursor_use = [](void*, uint64_t t, int id) {
        update(t, [&](Session &s) { s.cursorUse = id; s.cursorHidden = false; });
    };
    c.on_cursor_hidden = [](void*, uint64_t t) {
        update(t, [](Session &s) {
            s.x = s.y = -1;
            s.cursorHidden = true;
            lastCursorX = -1;
            lastCursorY = -1;
            lastCursorVisible = false;
            hasLastCursorPos = true;
        });
    };
    c.on_cursor_meta = [](void*, uint64_t t, int kind) {
        update(t, [&](Session &s) { s.cursorMeta = kind; });
    };
    c.on_cursor_pos = [](void*, uint64_t t, bool visible, int x, int y) {
        const int nx = visible ? x : -1;
        const int ny = visible ? y : -1;
        std::lock_guard<std::mutex> guard(updateLock);
        uint64_t cur = active.load(std::memory_order_relaxed);
        if (!cur || t != cur) return;
        if (hasLastCursorPos && lastCursorVisible == visible && lastCursorX == nx && lastCursorY == ny) {
            return;
        }
        hasLastCursorPos = true;
        lastCursorVisible = visible;
        lastCursorX = nx;
        lastCursorY = ny;
        pending.session.x = nx;
        pending.session.y = ny;
        dirty.store(true, std::memory_order_release);
    };
    c.on_vdriver_status = [](void*, uint64_t t, int status, const char *err) {
        update(t, [&](Session &s) { s.vdriverStatus = StatusErr{status, err ? err : ""}; });
    };
    c.on_vdisplay_error = [](void*, uint64_t t, const char *msg) {
        update(t, [&](Session &s) { s.vdisplayError = msg ? msg : ""; });
    };
    c.on_privacy_screen_state = [](void*, uint64_t t, bool on, const char *err, bool allowed) {
        update(t, [&](Session &s) { s.privacyScreen = PrivacyData{on, err ? err : "", allowed}; });
    };
    c.on_vdisplay_pref = [](void*, uint64_t t, const char *json) {
        update(t, [&](Session &s) { s.vdisplayPref = json ? json : ""; });
    };
    c.on_audio_state = [](void*, uint64_t t, const char *json) {
        update(t, [&](Session &s) { s.audio = json ? json : ""; });
    };
    c.on_route_changed = [](void*, uint64_t t, bool relayOnly) {
        update(t, [&](Session &s) { s.routeRelayOnly = relayOnly; });
    };
    c.on_video_frame = media::video;
    c.on_audio_pcm = media::pcm;
    c.on_clipboard = [](void*, uint64_t t, uint8_t format, const uint8_t *data, size_t len) {
        if (!data || !len) return;
        if (format == 1 && len <= 1024 * 1024) {
            std::string text(reinterpret_cast<const char*>(data), len);
            update(t, [&](Session &s) { s.clipboard = std::move(text); });
        } else if (format == 2 && len <= 16 * 1024 * 1024) {
            std::vector<uint8_t> img(data, data + len);
            update(t, [&](Session &s) { s.clipboardImage = std::move(img); });
        }
    };
    c.on_host_mac = [](void*, uint64_t t, bool mac) {
        update(t, [&](Session &s) { s.hostMac = mac; });
    };
    c.on_file_pending = [](void*, const char *json) {
        std::string copy = json ? json : "";
        std::lock_guard<std::mutex> guard(updateLock);
        if (pending.filePending.size() >= 128) pending.filePending.erase(pending.filePending.begin());
        pending.filePending.push_back(std::move(copy));
        dirty.store(true, std::memory_order_release);
    };
    c.on_file_transfers_updated = [](void*, const char *json) {
        std::string copy = json ? json : "";
        std::lock_guard<std::mutex> guard(updateLock);
        if (pending.fileTransfers.size() >= 128) {
            pending.fileTransfers.erase(pending.fileTransfers.begin());
            pending.notice = "File transfer updates delayed; check pending files";
        }
        pending.fileTransfers.push_back(std::move(copy));
        dirty.store(true, std::memory_order_release);
    };
    return c;
}

OhosExtCallbacks extCallbacks() {
    OhosExtCallbacks e{};
    e.on_touch_capability = [](void*, uint64_t t, bool supported) {
        update(t, [&](Session &s) { s.touchCapability = supported; });
    };
    e.on_ime_capability = [](void*, uint64_t t, bool supported) {
        update(t, [&](Session &s) { s.imeSupported = supported; });
    };
    e.on_ime_target = [](void*, uint64_t t, uint32_t seq, uint32_t field) {
        update(t, [&](Session &s) { s.imeTarget = ImeTarget{seq, field}; });
    };
    e.on_relative_mouse = [](void*, uint64_t t, bool rel) {
        update(t, [&](Session &s) { s.relativeMouse = rel; });
    };
    e.on_gamepad_rumble = [](void*, uint64_t t, int slot, int large, int small) {
        update(t, [&](Session &s) { s.gamepadRumble = RumbleData{slot, large, small}; });
    };
    e.on_gamepad_driver_status = [](void*, uint64_t t, int status, const char *err) {
        update(t, [&](Session &s) { s.gamepadDriver = StatusErr{status, err ? err : ""}; });
    };
    e.on_lock_state = [](void*, uint64_t t, bool locked, bool canUnlock) {
        if (locked) microphone::invalidate(t);
        update(t, [&](Session &s) { s.lockState = LockData{locked, canUnlock}; });
    };
    e.on_unlock_result = [](void*, uint64_t t, bool ok, uint8_t reason) {
        update(t, [&](Session &s) { s.unlockResult = UnlockData{ok, static_cast<int>(reason)}; });
    };
    return e;
}

napi_value stringValue(napi_env env, const std::string &value) {
    napi_value result = nullptr;
    napi_create_string_utf8(env, value.data(), value.size(), &result);
    return result;
}

napi_value bufferValue(napi_env env, std::vector<uint8_t> &&bytes) {
    if (bytes.empty()) {
        void *dst = nullptr;
        napi_value ab = nullptr;
        napi_create_arraybuffer(env, 0, &dst, &ab);
        return ab;
    }
    auto *owned = new std::vector<uint8_t>(std::move(bytes));
    napi_value ab = nullptr;
    napi_status st = napi_create_external_arraybuffer(
        env,
        owned->data(),
        owned->size(),
        [](napi_env, void*, void *hint) { delete static_cast<std::vector<uint8_t>*>(hint); },
        owned,
        &ab);
    if (st != napi_ok) {
        delete owned;
        return nullptr;
    }
    return ab;
}

void setProp(napi_env env, napi_value obj, const char *name, napi_value val) {
    if (val) napi_set_named_property(env, obj, name, val);
}

void setInt(napi_env env, napi_value obj, const char *name, int value) {
    napi_value n = nullptr;
    napi_create_int32(env, value, &n);
    setProp(env, obj, name, n);
}

void setBool(napi_env env, napi_value obj, const char *name, bool value) {
    napi_value b = nullptr;
    napi_get_boolean(env, value, &b);
    setProp(env, obj, name, b);
}

void setStr(napi_env env, napi_value obj, const char *name, const std::string &value) {
    setProp(env, obj, name, stringValue(env, value));
}

void setEvents(napi_env env, napi_value out, const char *name, const std::vector<std::string> &items) {
    if (items.empty()) return;
    napi_value list = nullptr;
    napi_create_array_with_length(env, items.size(), &list);
    for (size_t i = 0; i < items.size(); ++i) napi_set_element(env, list, i, stringValue(env, items[i]));
    setProp(env, out, name, list);
}

// 后台只消费传输事件；会话终态仍留给前台恢复后处理。
napi_value pollActivity(napi_env env, napi_callback_info) {
    std::vector<std::string> transfers;
    bool ended = false;
    {
        std::lock_guard<std::mutex> guard(updateLock);
        transfers.swap(pending.fileTransfers);
        const auto &state = pending.session.state;
        ended = state && (*state == "disconnected" || *state == "error");
    }
    napi_value out = nullptr;
    napi_create_object(env, &out);
    setBool(env, out, "ended", ended);
    setEvents(env, out, "fileTransfers", transfers);
    return out;
}

napi_value poll(napi_env env, napi_callback_info) {
    if (const auto rate = media::takeRateCorrection(); rate > 0) rc_set_audio_device_rate(rate);
    bool pic = media::hasPicture();
    if (!dirty.load(std::memory_order_acquire) && pic == lastPolledPicture.load(std::memory_order_relaxed)) {
        napi_value undef = nullptr;
        napi_get_undefined(env, &undef);
        return undef;
    }
    Updates u;
    {
        std::lock_guard<std::mutex> guard(updateLock);
        std::swap(u, pending);
        if (u.session.notice && u.notice) {
            pending.notice = std::move(u.notice);
            u.notice.reset();
            dirty.store(true, std::memory_order_release);
        } else {
            dirty.store(false, std::memory_order_release);
        }
    }
    lastPolledPicture.store(pic, std::memory_order_relaxed);
    napi_value out = nullptr;
    napi_create_object(env, &out);
    setBool(env, out, "hasPicture", pic);

    auto optText = [&](const char *name, const std::optional<std::string> &s) {
        if (s) setStr(env, out, name, *s);
    };
    auto optBool = [&](const char *name, const std::optional<bool> &b) {
        if (b) setBool(env, out, name, *b);
    };
    auto optInt = [&](const char *name, const std::optional<int> &v) {
        if (v) setInt(env, out, name, *v);
    };

    auto &s = u.session;
    optText("devices", u.devices);
    optText("notice", s.notice ? s.notice : u.notice);
    setEvents(env, out, "filePending", u.filePending);
    setEvents(env, out, "fileTransfers", u.fileTransfers);
    optText("state", s.state);
    optText("message", s.message);
    optText("monitors", s.monitors);
    optText("windows", s.windows);
    optText("audio", s.audio);
    optText("clipboard", s.clipboard);
    optText("encoder", s.encoder);
    optText("vdisplayError", s.vdisplayError);
    optText("vdisplayPref", s.vdisplayPref);
    optBool("routeRelayOnly", s.routeRelayOnly);
    optBool("hostMac", s.hostMac);
    optBool("touchCapability", s.touchCapability);
    optBool("imeSupported", s.imeSupported);
    if (s.imeTarget) {
        napi_value obj = nullptr, seq = nullptr, field = nullptr;
        napi_create_object(env, &obj);
        napi_create_uint32(env, s.imeTarget->seq, &seq);
        napi_create_uint32(env, s.imeTarget->field, &field);
        setProp(env, obj, "seq", seq);
        setProp(env, obj, "field", field);
        setProp(env, out, "imeTarget", obj);
    }
    optBool("relativeMouse", s.relativeMouse);
    optBool("cursorHidden", s.cursorHidden);
    optInt("cursorUse", s.cursorUse);
    optInt("cursorMeta", s.cursorMeta);

    if (s.monitors) setInt(env, out, "current", s.current);
    if (s.width > 0 && s.height > 0) {
        setInt(env, out, "width", s.width);
        setInt(env, out, "height", s.height);
        setInt(env, out, "streamFps", s.streamFps);
        setInt(env, out, "maxKbps", s.maxKbps);
    }
    if (s.x != -2) {
        setInt(env, out, "cursorX", s.x);
        setInt(env, out, "cursorY", s.y);
    }
    if (s.clipboardImage) {
        setProp(env, out, "clipboardImage", bufferValue(env, std::move(*s.clipboardImage)));
    }
    if (s.stats) {
        napi_value obj = nullptr;
        napi_create_object(env, &obj);
        setInt(env, obj, "fps", s.stats->fps);
        setInt(env, obj, "kbps", s.stats->kbps);
        setInt(env, obj, "rttMs", s.stats->rttMs);
        setStr(env, obj, "pathKind", s.stats->pathKind);
        setProp(env, out, "stats", obj);
    }
    if (s.hint) {
        napi_value obj = nullptr;
        napi_create_object(env, &obj);
        setInt(env, obj, "code", s.hint->code);
        setStr(env, obj, "message", s.hint->message);
        setProp(env, out, "hint", obj);
    }
    if (s.vdriverStatus) {
        napi_value obj = nullptr;
        napi_create_object(env, &obj);
        setInt(env, obj, "status", s.vdriverStatus->status);
        setStr(env, obj, "error", s.vdriverStatus->error);
        setProp(env, out, "vdriverStatus", obj);
    }
    if (s.gamepadDriver) {
        napi_value obj = nullptr;
        napi_create_object(env, &obj);
        setInt(env, obj, "status", s.gamepadDriver->status);
        setStr(env, obj, "error", s.gamepadDriver->error);
        setProp(env, out, "gamepadDriver", obj);
    }
    if (s.privacyScreen) {
        napi_value obj = nullptr;
        napi_create_object(env, &obj);
        setBool(env, obj, "on", s.privacyScreen->on);
        setStr(env, obj, "error", s.privacyScreen->error);
        setBool(env, obj, "allowed", s.privacyScreen->allowed);
        setProp(env, out, "privacyScreen", obj);
    }
    if (s.gamepadRumble) {
        napi_value obj = nullptr;
        napi_create_object(env, &obj);
        setInt(env, obj, "slot", s.gamepadRumble->slot);
        setInt(env, obj, "largeMotor", s.gamepadRumble->largeMotor);
        setInt(env, obj, "smallMotor", s.gamepadRumble->smallMotor);
        setProp(env, out, "gamepadRumble", obj);
    }
    if (s.lockState) {
        napi_value obj = nullptr;
        napi_create_object(env, &obj);
        setBool(env, obj, "locked", s.lockState->locked);
        setBool(env, obj, "canUnlock", s.lockState->canUnlock);
        setProp(env, out, "lockState", obj);
    }
    if (s.unlockResult) {
        napi_value obj = nullptr;
        napi_create_object(env, &obj);
        setBool(env, obj, "ok", s.unlockResult->ok);
        setInt(env, obj, "reason", s.unlockResult->reason);
        setProp(env, out, "unlockResult", obj);
    }
    if (!s.appIcons.empty()) {
        napi_value arr = nullptr;
        napi_create_array_with_length(env, s.appIcons.size(), &arr);
        uint32_t i = 0;
        for (auto &kv : s.appIcons) {
            napi_value item = nullptr;
            napi_create_object(env, &item);
            setStr(env, item, "key", kv.first);
            setProp(env, item, "png", bufferValue(env, std::move(kv.second)));
            napi_set_element(env, arr, i++, item);
        }
        setProp(env, out, "appIcons", arr);
    }
    if (!s.windowThumbs.empty()) {
        napi_value arr = nullptr;
        napi_create_array_with_length(env, s.windowThumbs.size(), &arr);
        uint32_t i = 0;
        for (auto &kv : s.windowThumbs) {
            napi_value item = nullptr;
            napi_create_object(env, &item);
            setStr(env, item, "hwnd", std::to_string(kv.first));
            setProp(env, item, "png", bufferValue(env, std::move(kv.second)));
            napi_set_element(env, arr, i++, item);
        }
        setProp(env, out, "windowThumbs", arr);
    }
    if (!s.cursorShapes.empty()) {
        napi_value arr = nullptr;
        napi_create_array_with_length(env, s.cursorShapes.size(), &arr);
        for (uint32_t i = 0; i < s.cursorShapes.size(); ++i) {
            auto &cs = s.cursorShapes[i];
            napi_value item = nullptr;
            napi_create_object(env, &item);
            setInt(env, item, "id", cs.id);
            setInt(env, item, "width", cs.width);
            setInt(env, item, "height", cs.height);
            setInt(env, item, "dispW", cs.dispW);
            setInt(env, item, "dispH", cs.dispH);
            setInt(env, item, "hotX", cs.hotX);
            setInt(env, item, "hotY", cs.hotY);
            setProp(env, item, "rgba", bufferValue(env, std::move(cs.rgba)));
            napi_set_element(env, arr, i, item);
        }
        setProp(env, out, "cursorShapes", arr);
    }
    return out;
}

struct Args {
    napi_env env;
    size_t argc = 10;
    napi_value argv[10]{};
    Args(napi_env e, napi_callback_info info) : env(e) {
        napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);
    }
    bool has(size_t i) const {
        if (i >= argc || !argv[i]) return false;
        napi_valuetype t = napi_undefined;
        return napi_typeof(env, argv[i], &t) == napi_ok && t != napi_undefined && t != napi_null;
    }
    int number(size_t i, int fallback = 0) const {
        if (!has(i)) return fallback;
        int32_t v = fallback;
        napi_get_value_int32(env, argv[i], &v);
        return v;
    }
    bool flag(size_t i, bool fallback = false) const {
        if (!has(i)) return fallback;
        bool v = fallback;
        napi_get_value_bool(env, argv[i], &v);
        return v;
    }
    std::string text(size_t i = 0) const {
        if (!has(i)) return {};
        size_t size = 0;
        if (napi_get_value_string_utf8(env, argv[i], nullptr, 0, &size) != napi_ok || size > 4 * 1024 * 1024) return {};
        std::string s(size, '\0');
        if (napi_get_value_string_utf8(env, argv[i], s.data(), size + 1, &size) != napi_ok ||
            s.find('\0') != std::string::npos) return {};
        return s;
    }
    uint64_t u64(size_t i = 0) const {
        auto s = text(i);
        uint64_t id = 0;
        auto res = std::from_chars(s.data(), s.data() + s.size(), id);
        return res.ec == std::errc() && res.ptr == s.data() + s.size() ? id : 0;
    }
};

uint64_t currentToken() {
    return active.load(std::memory_order_acquire);
}

std::string take(char *raw) {
    if (!raw) return "Engine error";
    std::string result(raw);
    rc_string_free(raw);
    return result;
}

enum class AsyncOp { Init, InitSecure, Paste, Diagnose };

// The JS view cannot be borrowed by a worker. Wipe the native copy on every
// exit, including failure to queue the job and cancellation before execute().
struct IdentitySeed {
    uint8_t bytes[32]{};
    ~IdentitySeed() {
        volatile uint8_t *p = bytes;
        for (size_t i = 0; i < sizeof(bytes); ++i) p[i] = 0;
    }
};

struct Job {
    std::unique_ptr<IdentitySeed> identity;
    napi_async_work work = nullptr;
    napi_deferred deferred = nullptr;
    AsyncOp op = AsyncOp::Init;
    bool tablet = false;
    std::string input, extra, result;
};

void execute(napi_env, void *data) {
    auto &job = *static_cast<Job*>(data);
    if (job.op == AsyncOp::Init) {
        job.result = "Protected device identity required";
    } else if (job.op == AsyncOp::InitSecure) {
        ohos_set_ext_callbacks(extCallbacks());
        job.result = job.input.empty() ? "Missing application directory" :
            take(ohos_init_with_identity(job.input.c_str(), job.tablet ? "HarmonyOS tablet" : "HarmonyOS phone",
                                         callbacks(), job.identity->bytes, sizeof(job.identity->bytes)));
        job.identity.reset();
        if (job.result.empty()) {
            rc_set_self_form(job.tablet ? 4 : 3);
            rc_set_audio_enabled(true);
        }
    } else if (job.op == AsyncOp::Paste) {
        job.result = take(rc_paste_code(job.input.c_str()));
    } else {
        job.result = take(rc_diagnose_network(job.input.c_str(), job.extra.c_str()));
    }
}

void complete(napi_env env, napi_status status, void *data) {
    std::unique_ptr<Job> job(static_cast<Job*>(data));
    if (status == napi_ok) napi_resolve_deferred(env, job->deferred, stringValue(env, job->result));
    else napi_reject_deferred(env, job->deferred, stringValue(env, "Operation cancelled"));
    napi_delete_async_work(env, job->work);
}

template<AsyncOp Op> napi_value asyncCall(napi_env env, napi_callback_info info) {
    Args args(env, info);
    auto job = std::make_unique<Job>();
    job->op = Op;
    if constexpr (Op == AsyncOp::InitSecure) {
        job->tablet = args.flag(1);
        napi_typedarray_type type;
        size_t len = 0;
        void *bytes = nullptr;
        if (!args.has(2) || napi_get_typedarray_info(env, args.argv[2], &type, &len, &bytes, nullptr, nullptr) != napi_ok ||
            type != napi_uint8_array || !bytes || len != sizeof(IdentitySeed::bytes)) {
            napi_throw_type_error(env, nullptr, "initSecure requires a 32-byte Uint8Array");
            return nullptr;
        }
        job->identity = std::make_unique<IdentitySeed>();
        std::memcpy(job->identity->bytes, bytes, len);
    }
    job->input = args.text();
    if constexpr (Op == AsyncOp::Diagnose) job->extra = args.text(1);
    napi_value promise = nullptr;
    if (napi_create_promise(env, &job->deferred, &promise) != napi_ok) return nullptr;
    const char *label = Op == AsyncOp::Diagnose ? "rc.diagnose" : (Op == AsyncOp::Paste ? "rc.paste" : "rc.init");
    auto name = stringValue(env, label);
    if (napi_create_async_work(env, nullptr, name, execute, complete, job.get(), &job->work) != napi_ok ||
        napi_queue_async_work(env, job->work) != napi_ok) {
        if (job->work) napi_delete_async_work(env, job->work);
        napi_reject_deferred(env, job->deferred, stringValue(env, "Cannot schedule operation"));
    } else job.release();
    return promise;
}

void disconnect() {
    microphone::stop();
    {
        std::lock_guard<std::mutex> guard(updateLock);
        active.store(0, std::memory_order_release);
        pending.session = {};
        resetCursorCacheLocked();
    }
    rc_release_all();
    rc_disconnect();
    media::end();
}

napi_value connect(napi_env env, napi_callback_info info) {
    Args a(env, info);
    const auto id = a.text(0);
    microphone::stop();
    const auto token = ++generation;
    {
        std::lock_guard<std::mutex> guard(updateLock);
        active.store(token, std::memory_order_release);
        pending.session = {};
        resetCursorCacheLocked();
    }
    media::begin(token);
    int w = std::clamp(a.number(1, 1280), 320, 4096);
    int h = std::clamp(a.number(2, 720), 240, 4096);
    bool relayOnly = a.flag(3, false);
    int fps = std::clamp(a.number(4, 60), 0, 120);
    int screenHz = std::clamp(a.number(5, 60), 30, 240);
    uint8_t watchWindows = static_cast<uint8_t>(std::clamp(a.number(6, 2), 0, 2));
    std::string displayOverride = a.text(7);
    const char *dispPtr = displayOverride.empty() ? nullptr : displayOverride.c_str();
    auto error = take(rc_connect(id.c_str(), w, h, fps, relayOnly, w, h, screenHz, watchWindows, token, dispPtr));
    if (!error.empty()) disconnect();
    return stringValue(env, error);
}

template<auto Fn> napi_value command(napi_env env, napi_callback_info info) {
    Args a(env, info);
    if constexpr (std::is_invocable_v<decltype(Fn), const Args&>) Fn(a);
    else if constexpr (std::is_invocable_v<decltype(Fn), const char*, const char*>) {
        auto first = a.text(0);
        auto second = a.text(1);
        Fn(first.c_str(), second.c_str());
    }
    else if constexpr (std::is_invocable_v<decltype(Fn), const char*>) Fn(a.text().c_str());
    else if constexpr (std::is_invocable_v<decltype(Fn), int, bool>) Fn(a.number(0), a.flag(1));
    else if constexpr (std::is_same_v<decltype(Fn), void(*)(bool)>) Fn(a.flag(0));
    else if constexpr (std::is_invocable_v<decltype(Fn), int>) Fn(a.number(0));
    else Fn();
    napi_value v = nullptr;
    napi_get_undefined(env, &v);
    return v;
}

template<auto Fn> napi_value boolCommand(napi_env env, napi_callback_info info) {
    Args a(env, info);
    bool ok = false;
    if constexpr (std::is_invocable_v<decltype(Fn), const Args&>) ok = Fn(a);
    else if constexpr (std::is_invocable_v<decltype(Fn), const char*>) ok = Fn(a.text().c_str());
    else ok = Fn();
    napi_value b = nullptr;
    napi_get_boolean(env, ok, &b);
    return b;
}

void imeTapUp(const Args &a) {
    uint32_t seq = 0;
    if (a.has(0)) napi_get_value_uint32(a.env, a.argv[0], &seq);
    ohos_ime_tap_up(currentToken(), seq);
}
void move(const Args &a) { rc_send_mouse_move(a.number(0), a.number(1)); }
// Resolve the API 22 pair lazily so API 12 devices can still load libentry.
bool setCursorLocked(const Args &a) {
    using Lock = int32_t (*)(int32_t, bool);
    using Unlock = int32_t (*)(int32_t);
    static void *const library = dlopen("libnative_window_manager.so", RTLD_NOW | RTLD_LOCAL);
    static const auto lock = library ? reinterpret_cast<Lock>(dlsym(library, "OH_WindowManager_LockCursor")) : nullptr;
    static const auto unlock = library ? reinterpret_cast<Unlock>(dlsym(library, "OH_WindowManager_UnlockCursor")) : nullptr;
    const int32_t window = a.number(0, -1);
    if (window < 0 || !lock || !unlock) return false;
    return (a.flag(1) ? lock(window, false) : unlock(window)) == 0;
}
void mouseDelta(const Args &a) { rc_send_mouse_delta(a.number(0), a.number(1)); }
void clipboard(const Args &a) {
    auto s = a.text();
    if (!s.empty()) rc_send_clipboard(1, reinterpret_cast<const uint8_t*>(s.data()), s.size());
}
void clipboardImage(const Args &a) {
    if (!a.has(0)) return;
    bool isAb = false;
    if (napi_is_arraybuffer(a.env, a.argv[0], &isAb) != napi_ok || !isAb) return;
    void *data = nullptr;
    size_t len = 0;
    if (napi_get_arraybuffer_info(a.env, a.argv[0], &data, &len) == napi_ok && data && len > 0) {
        rc_send_clipboard(2, static_cast<const uint8_t*>(data), len);
    }
}
void foreground(const Args &a) {
    if (a.flag(0)) { media::pause(false); rc_on_foreground(); }
    else { microphone::stop(); rc_release_all(); media::pause(true); rc_on_background(); }
}
napi_value microphoneStatus(napi_env env, napi_callback_info) {
    napi_value value = nullptr;
    napi_create_int32(env, microphone::status(currentToken()), &value);
    return value;
}
bool requestMicrophone(const Args&) { return microphone::request(currentToken()); }
void surface(const Args &a) { media::surface(a.u64(0)); }
void detachSurface(const Args &a) { media::detachSurface(a.u64(0)); }
bool confirmInitialDisplay(const Args&) { return rc_confirm_initial_display(currentToken()); }
void setWatchWindows(const Args &a) { rc_set_watch_windows(static_cast<uint8_t>(std::clamp(a.number(0), 0, 2))); }
void setAudioOptions(const Args &a) { rc_set_audio_options(a.flag(0), a.number(1, 2)); }
void focusWindow(const Args &a) { rc_focus_window(a.u64(0)); }
void focusWindowForPreview(const Args &a) { rc_focus_window_for_preview(currentToken(), a.u64(0)); }
void finishLivePreviewFocus(const Args&) { rc_finish_live_preview_focus(currentToken()); }
void moveWindowToMonitor(const Args &a) { ohos_move_window_to_monitor(a.u64(0), a.number(1)); }
void createVirtualDisplay(const Args &a) {
    auto id = a.text(0);
    rc_create_virtual_display(id.c_str(), a.flag(1), a.number(2), a.number(3), a.number(4), a.flag(5), a.flag(6));
}
void setAutoPrivacy(const Args &a) {
    auto id = a.text(0);
    ohos_set_auto_privacy_session(id.c_str(), currentToken(), a.flag(1));
}
void setLockOnDisconnect(const Args &a) {
    auto id = a.text(0);
    ohos_set_lock_on_disconnect(id.c_str(), currentToken(), a.flag(1));
}
void sendLockOnDisconnect(const Args &a) {
    auto id = a.text(0);
    ohos_send_lock_on_disconnect(id.c_str(), currentToken(), a.flag(1));
}
void setMonitorDpi(const Args &a) {
    auto id = a.text(0);
    ohos_set_monitor_dpi(id.c_str(), a.number(1));
}
void setRememberMonitorDpi(const Args &a) {
    auto id = a.text(0);
    ohos_set_remember_monitor_dpi(id.c_str(), currentToken(), a.flag(1));
}
void setQuality(const Args &a) {
    rc_set_quality(a.number(0), a.number(1), a.number(2), a.number(3), a.number(4), a.flag(5), a.flag(6));
}
void sendPen(const Args &a) {
    rc_send_pen(a.number(0), a.number(1), a.number(2), a.number(3), a.number(4), a.number(5), a.number(6));
}
void sendTouchFrame(const Args &a) {
    if (!a.has(0)) return;
    bool isTyped = false;
    if (napi_is_typedarray(a.env, a.argv[0], &isTyped) != napi_ok || !isTyped) return;
    napi_typedarray_type type;
    size_t len = 0;
    void *data = nullptr;
    if (napi_get_typedarray_info(a.env, a.argv[0], &type, &len, &data, nullptr, nullptr) == napi_ok &&
        type == napi_int32_array && data && len > 0) {
        ohos_send_touch_frame(static_cast<const int32_t*>(data), len);
    }
}
void sendGamepadState(const Args &a) {
    ohos_send_gamepad_state(a.number(0), a.number(1), a.number(2), a.number(3), a.number(4),
                            a.number(5), a.number(6), a.number(7), a.number(8));
}
void sendUnlock(const Args &a) {
    auto secret = a.text(0);
    ohos_send_unlock(secret.c_str(), a.flag(1), a.flag(2));
}
napi_value decodeRoom(napi_env env, napi_callback_info info) {
    Args a(env, info);
    return stringValue(env, take(ohos_decode_room(a.text().c_str())));
}

napi_value init(napi_env env, napi_value exports) {
    struct Method { const char *name; napi_callback fn; };
    const Method methods[] = {
        {"initSecure", asyncCall<AsyncOp::InitSecure>},
        {"init", asyncCall<AsyncOp::Init>}, {"paste", asyncCall<AsyncOp::Paste>},
        {"diagnose", asyncCall<AsyncOp::Diagnose>}, {"poll", poll}, {"pollActivity", pollActivity},
        {"scan", command<rc_trigger_scan>}, {"foreground", command<foreground>},
        {"setLanguage", command<rc_set_language>}, {"setDeviceName", command<rc_set_device_name>},
        {"rename", command<rc_rename_device>}, {"setRelayOnly", command<rc_set_relay_only>},
        {"remember", command<rc_remember_device>}, {"agree", command<rc_agree_remember>},
        {"refuse", command<rc_refuse_remember>}, {"cancel", command<rc_cancel_remember>},
        {"forget", command<rc_forget_device>}, {"retry", command<rc_retry_device>},
        {"primaryRelay", command<rc_set_primary_relay>}, {"removeRelay", command<rc_remove_own_relay>},
        {"connect", connect}, {"disconnect", command<disconnect>}, {"monitor", command<rc_select_monitor>},
        {"surface", command<surface>}, {"detachSurface", command<detachSurface>}, {"move", command<move>},
        {"imeTapUp", command<imeTapUp>},
        {"button", command<rc_send_mouse_button>}, {"wheel", command<rc_send_wheel>},
        {"key", command<rc_send_key>}, {"text", command<rc_send_text>},
        {"release", command<rc_release_all>}, {"toggleAudio", command<rc_toggle_audio_enabled>},
        {"clipboard", command<clipboard>}, {"clipboardImage", command<clipboardImage>},
        {"setBroadcasts", command<rc_set_broadcasts>}, {"setLocalSubnets", command<rc_set_local_subnets>},
        {"networkChanged", command<rc_network_changed>}, {"confirmInitialDisplay", boolCommand<confirmInitialDisplay>},
        {"microphoneStatus", microphoneStatus}, {"requestMicrophone", boolCommand<requestMicrophone>},
        {"stopMicrophone", command<microphone::stop>},
        {"setAudioDeviceRate", command<rc_set_audio_device_rate>},
        {"setWatchWindows", command<setWatchWindows>}, {"setAudioEnabled", command<rc_set_audio_enabled>},
        {"setAudioVolume", command<rc_set_audio_volume>}, {"setHostAudioVolume", command<rc_set_host_audio_volume>},
        {"toggleHostAudioMute", command<rc_toggle_host_audio_mute>}, {"setAudioOptions", command<setAudioOptions>},
        {"focusWindow", command<focusWindow>}, {"focusWindowForPreview", command<focusWindowForPreview>},
        {"finishLivePreviewFocus", command<finishLivePreviewFocus>}, {"moveWindowToMonitor", command<moveWindowToMonitor>},
        {"createVirtualDisplay", command<createVirtualDisplay>}, {"closeVirtualDisplay", command<rc_close_virtual_display>},
        {"installVirtualDisplayDriver", command<rc_install_virtual_display_driver>},
        {"setPrivacyScreen", command<rc_set_privacy_screen>}, {"setAutoPrivacy", command<setAutoPrivacy>},
        {"setLockOnDisconnect", command<setLockOnDisconnect>}, {"sendLockOnDisconnect", command<sendLockOnDisconnect>},
        {"setMonitorDpi", command<setMonitorDpi>}, {"setRememberMonitorDpi", command<setRememberMonitorDpi>},
        {"requestKeyframe", command<rc_request_keyframe>}, {"setQuality", command<setQuality>},
        {"setCursorLocked", boolCommand<setCursorLocked>},
        {"mouseDelta", command<mouseDelta>}, {"sendPen", command<sendPen>},
        {"sendTouchFrame", command<sendTouchFrame>}, {"sendGamepadState", command<sendGamepadState>},
        {"installGamepadDriver", command<ohos_install_gamepad_driver>}, {"sendUnlock", command<sendUnlock>},
        {"acceptFiles", boolCommand<rc_accept_files>}, {"declineFiles", boolCommand<rc_decline_files>},
        {"sendFiles", boolCommand<rc_send_files>}, {"sendFileText", boolCommand<rc_engine_send_text>},
        {"pullFiles", boolCommand<rc_pull_files>},
        {"decodeRoom", decodeRoom}, {"setEasyTier", boolCommand<ohos_set_easytier>},
        {"easyTierAvailable", boolCommand<ohos_easytier_available>}
    };
    for (const auto &method : methods) {
        napi_value fn = nullptr;
        napi_create_function(env, method.name, NAPI_AUTO_LENGTH, method.fn, nullptr, &fn);
        napi_set_named_property(env, exports, method.name, fn);
    }
    return exports;
}
} // namespace

void media::notify(uint64_t token, const std::string &message) {
    update(token, [&](Session &s) { s.notice = message; });
}

static napi_module module = {1, 0, nullptr, init, "entry", nullptr, {0}};
extern "C" __attribute__((constructor)) void RegisterEntry() { napi_module_register(&module); }
