#include <napi/native_api.h>
#include <rc_core.h>
#include "media.h"
#include <algorithm>
#include <type_traits>
#include <charconv>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <utility>

namespace {
// 管理线程只写入最新快照；所有 N-API 对象由 ArkTS 线程创建。
struct Session {
    std::optional<std::string> state, message, monitors, audio, clipboard, notice;
    int width = 0, height = 0, current = -1, x = -2, y = -2;
};
struct Updates {
    std::optional<std::string> devices, notice;
    Session session;
};
std::mutex updateLock;
Updates pending;
uint64_t active = 0;
uint64_t generation = 0;

template<class F> void update(uint64_t token, F write) {
    std::lock_guard<std::mutex> guard(updateLock);
    if (active && token == active) write(pending.session);
}

RcCallbacks callbacks() {
    RcCallbacks c{};
    c.on_devices_updated = [](void*, const char *json) {
        std::lock_guard<std::mutex> guard(updateLock);
        pending.devices = json;
    };
    c.on_session_state = [](void*, uint64_t t, const char *state, const char *msg) {
        update(t, [&](Session &s) { s.state = state; s.message = msg; });
    };
    c.on_stream_info = [](void*, uint64_t t, int w, int h, const char*, int, int) {
        update(t, [&](Session &s) { s.width = w; s.height = h; });
    };
    c.on_monitors = [](void*, uint64_t t, const char *json, int current) {
        update(t, [&](Session &s) { s.monitors = json; s.current = current; });
    };
    c.on_audio_state = [](void*, uint64_t t, const char *json) {
        update(t, [&](Session &s) { s.audio = json; });
    };
    c.on_cursor_pos = [](void*, uint64_t t, bool visible, int x, int y) {
        update(t, [&](Session &s) { s.x = visible ? x : -1; s.y = visible ? y : -1; });
    };
    c.on_cursor_hidden = [](void*, uint64_t t) {
        update(t, [](Session &s) { s.x = s.y = -1; });
    };
    c.on_clipboard = [](void*, uint64_t t, uint8_t format, const uint8_t *data, size_t len) {
        if (format == 1 && len && len <= 1024 * 1024) {
            update(t, [&](Session &s) { s.clipboard.emplace(reinterpret_cast<const char*>(data), len); });
        }
    };
    c.on_notice = [](void*, uint64_t t, const char *msg) {
        std::lock_guard<std::mutex> guard(updateLock);
        if (!t) pending.notice = msg;
        else if (active == t) pending.session.notice = msg;
    };
    c.on_hint = [](void*, uint64_t t, int, const char *msg) { media::notify(t, msg); };
    c.on_audio_pcm = media::pcm;
    c.on_video_frame = media::video;
    // 即使未开启窗口预览等功能，Rust 的非可选函数指针也必须有效。
    c.on_windows = [](void*, uint64_t, const char*) {};
    c.on_app_icon = [](void*, uint64_t, const char*, const uint8_t*, size_t) {};
    c.on_window_thumb = [](void*, uint64_t, uint64_t, const uint8_t*, size_t) {};
    c.on_stats = [](void*, uint64_t, int, int, int, const char*) {};
    c.on_cursor_shape = [](void*, uint64_t, int, int, int, int, int, int, int, const uint8_t*, size_t) {};
    c.on_cursor_use = [](void*, uint64_t, int) {};
    c.on_cursor_meta = [](void*, uint64_t, int) {};
    c.on_vdriver_status = [](void*, uint64_t, int, const char*) {};
    c.on_vdisplay_error = [](void*, uint64_t t, const char *msg) { media::notify(t, msg); };
    c.on_privacy_screen_state = [](void*, uint64_t, bool, const char*, bool) {};
    c.on_vdisplay_pref = [](void*, uint64_t, const char*) {};
    c.on_route_changed = [](void*, uint64_t, bool) {};
    return c;
}

napi_value stringValue(napi_env env, const std::string &value) {
    napi_value result = nullptr;
    napi_create_string_utf8(env, value.data(), value.size(), &result);
    return result;
}

napi_value poll(napi_env env, napi_callback_info) {
    Updates u;
    {
        std::lock_guard<std::mutex> guard(updateLock);
        std::swap(u, pending);
    }
    napi_value out;
    napi_create_object(env, &out);
    napi_value picture;
    napi_get_boolean(env, media::hasPicture(), &picture);
    napi_set_named_property(env, out, "hasPicture", picture);
    auto text = [&](const char *name, const std::optional<std::string> &s) {
        if (s) napi_set_named_property(env, out, name, stringValue(env, *s));
    };
    auto number = [&](const char *name, int value) {
        napi_value n;
        napi_create_int32(env, value, &n);
        napi_set_named_property(env, out, name, n);
    };
    auto &s = u.session;
    text("devices", u.devices);
    text("notice", s.notice ? s.notice : u.notice);
    text("state", s.state);
    text("message", s.message);
    text("monitors", s.monitors);
    text("audio", s.audio);
    text("clipboard", s.clipboard);
    if (s.monitors) number("current", s.current);
    if (s.width > 0 && s.height > 0) { number("width", s.width); number("height", s.height); }
    if (s.x != -2) { number("cursorX", s.x); number("cursorY", s.y); }
    return out;
}

struct Args {
    napi_env env;
    napi_value argv[4]{};
    Args(napi_env e, napi_callback_info info) : env(e) {
        size_t n = 4;
        napi_get_cb_info(env, info, &n, argv, nullptr, nullptr);
    }
    int number(int i) const {
        int32_t v = 0;
        napi_get_value_int32(env, argv[i], &v);
        return v;
    }
    bool flag(int i) const {
        bool v = false;
        napi_get_value_bool(env, argv[i], &v);
        return v;
    }
    std::string text(int i = 0) const {
        size_t size = 0;
        if (napi_get_value_string_utf8(env, argv[i], nullptr, 0, &size) != napi_ok || size > 1024 * 1024) return {};
        std::string s(size, '\0');
        if (napi_get_value_string_utf8(env, argv[i], s.data(), size + 1, &size) != napi_ok ||
            s.find('\0') != std::string::npos) return {};
        return s;
    }
};

std::string take(char *raw) {
    if (!raw) return "Engine error";
    std::string result(raw);
    rc_string_free(raw);
    return result;
}

enum class AsyncOp { Init, Paste, Diagnose };

struct Job {
    napi_async_work work = nullptr;
    napi_deferred deferred = nullptr;
    AsyncOp op = AsyncOp::Init;
    bool tablet = false;
    std::string input, extra, result;
};
void execute(napi_env, void *data) {
    auto &job = *static_cast<Job*>(data);
    if (job.op == AsyncOp::Init) {
        job.result = job.input.empty() ? "Missing application directory" :
            take(rc_init(job.input.c_str(), job.tablet ? "HarmonyOS tablet" : "HarmonyOS phone", callbacks()));
        if (job.result.empty()) {
            rc_set_self_form(job.tablet ? 4 : 3);
            rc_set_audio_device_rate(48000);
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
    job->tablet = (Op == AsyncOp::Init) && args.flag(1);
    job->input = args.text();
    if constexpr (Op == AsyncOp::Diagnose) job->extra = args.text(1);
    napi_value promise;
    if (napi_create_promise(env, &job->deferred, &promise) != napi_ok) return nullptr;
    const char *label = Op == AsyncOp::Init ? "rc.init" : (Op == AsyncOp::Paste ? "rc.paste" : "rc.diagnose");
    auto name = stringValue(env, label);
    if (napi_create_async_work(env, nullptr, name, execute, complete, job.get(), &job->work) != napi_ok ||
        napi_queue_async_work(env, job->work) != napi_ok) {
        if (job->work) napi_delete_async_work(env, job->work);
        napi_reject_deferred(env, job->deferred, stringValue(env, "Cannot schedule operation"));
    } else job.release();
    return promise;
}

void disconnect() {
    {
        std::lock_guard<std::mutex> guard(updateLock);
        active = 0;
        pending.session = {};
    }
    rc_release_all();
    rc_disconnect();
    media::end();
}
napi_value connect(napi_env env, napi_callback_info info) {
    Args a(env, info);
    const auto id = a.text();
    const auto token = ++generation;
    {
        std::lock_guard<std::mutex> guard(updateLock);
        active = token;
        pending.session = {};
    }
    media::begin(token);
    int w = std::clamp(a.number(1), 320, 4096), h = std::clamp(a.number(2), 240, 4096);
    auto error = take(rc_connect(id.c_str(), w, h, 60, a.flag(3), w, h, 60, 0, token, nullptr));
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
    napi_value v;
    napi_get_undefined(env, &v);
    return v;
}
void move(const Args &a) { rc_send_mouse_move(a.number(0), a.number(1)); }
void clipboard(const Args &a) {
    auto s = a.text();
    if (!s.empty()) rc_send_clipboard(1, reinterpret_cast<const uint8_t*>(s.data()), s.size());
}
void foreground(const Args &a) {
    if (a.flag(0)) { media::pause(false); rc_on_foreground(); }
    else { rc_release_all(); media::pause(true); rc_on_background(); }
}
uint64_t parseSurfaceId(const Args &a) {
    auto s = a.text();
    uint64_t id = 0;
    auto result = std::from_chars(s.data(), s.data()+s.size(), id);
    return result.ec == std::errc() && result.ptr == s.data()+s.size() ? id : 0;
}
void surface(const Args &a) { media::surface(parseSurfaceId(a)); }
void detachSurface(const Args &a) { media::detachSurface(parseSurfaceId(a)); }

napi_value init(napi_env env, napi_value exports) {
    struct Method { const char *name; napi_callback fn; };
    const Method methods[] = {
        {"init", asyncCall<AsyncOp::Init>}, {"paste", asyncCall<AsyncOp::Paste>},
        {"diagnose", asyncCall<AsyncOp::Diagnose>}, {"poll", poll},
        {"scan", command<rc_trigger_scan>}, {"foreground", command<foreground>},
        {"setLanguage", command<rc_set_language>}, {"setDeviceName", command<rc_set_device_name>},
        {"rename", command<rc_rename_device>}, {"setRelayOnly", command<rc_set_relay_only>},
        {"remember", command<rc_remember_device>}, {"agree", command<rc_agree_remember>},
        {"refuse", command<rc_refuse_remember>}, {"cancel", command<rc_cancel_remember>},
        {"forget", command<rc_forget_device>}, {"retry", command<rc_retry_device>},
        {"primaryRelay", command<rc_set_primary_relay>}, {"removeRelay", command<rc_remove_own_relay>},
        {"connect", connect}, {"disconnect", command<disconnect>}, {"monitor", command<rc_select_monitor>},
        {"surface", command<surface>}, {"detachSurface", command<detachSurface>}, {"move", command<move>}, {"button", command<rc_send_mouse_button>},
        {"wheel", command<rc_send_wheel>}, {"key", command<rc_send_key>}, {"text", command<rc_send_text>},
        {"release", command<rc_release_all>}, {"toggleAudio", command<rc_toggle_audio_enabled>},
        {"clipboard", command<clipboard>}
    };
    for (const auto &method : methods) {
        napi_value fn;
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
