#include <napi/native_api.h>
#include <dlfcn.h>
#include <unistd.h>
#include <cstdint>
#include <string>
#include <mutex>

struct Host {
    void* context;
    bool (*protect)(void*, int);
    void (*release)(void*);
};

static napi_value error(napi_env env, const char* text) {
    napi_throw_error(env, nullptr, text);
    return nullptr;
}

static std::string readString(napi_env env, napi_value value) {
    size_t n = 0;
    if (napi_get_value_string_utf8(env, value, nullptr, 0, &n) != napi_ok || !n || n > 256) return {};
    std::string s(n, '\0');
    if (napi_get_value_string_utf8(env, value, s.data(), n+1, &n) != napi_ok) return {};
    return s;
}

static napi_value attach(napi_env env, napi_callback_info info) {
    size_t argc = 3;
    napi_value args[3];
    int32_t fd = -1;
    if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok || argc != 3 ||
        napi_get_value_int32(env, args[0], &fd) != napi_ok || fd < 0) return error(env, "Invalid VPN descriptor");
    auto path = readString(env, args[1]);
    auto token = readString(env, args[2]);
    static std::mutex mutex;
    static std::string activeToken;
    std::lock_guard<std::mutex> lock(mutex);
    static void* lib = dlopen("libconcord.so", RTLD_NOW | RTLD_LOCAL);
    if (!lib) return error(env, "Cannot load libconcord.so");
    auto start = reinterpret_cast<int(*)()>(dlsym(lib,"concord_start"));
    auto host = reinterpret_cast<int(*)(const Host*)>(dlsym(lib,"concord_set_platform_host"));
    auto listen = reinterpret_cast<int(*)(const char*,const char*)>(dlsym(lib,"concord_listen"));
    auto adopt = reinterpret_cast<uint64_t(*)(int)>(dlsym(lib,"concord_adopt_fd"));
    if (!start || !host || !listen || !adopt || start()) return error(env, "Concord startup failed");
    // The VPN config excludes this entire bundle, including its extension.
    const Host excluded{nullptr, nullptr, nullptr};
    if (host(&excluded)) return error(env, "Cannot register platform host");
    if (activeToken.empty()) {
        if (listen(path.c_str(), token.c_str())) return error(env, "Cannot open private control socket");
        activeToken = token;
    }
    if (activeToken != token) return error(env, "VPN session mismatch");
    int copy = dup(fd);
    if (copy < 0) return error(env, "Cannot duplicate VPN descriptor");
    uint64_t handle = adopt(copy);
    if (!handle) return error(env, "Concord refused VPN descriptor");
    napi_value result;
    napi_create_int64(env, static_cast<int64_t>(handle), &result);
    return result;
}

static napi_value init(napi_env env, napi_value exports) {
    napi_property_descriptor method = {"attach", nullptr, attach, nullptr, nullptr, nullptr, napi_default, nullptr};
    napi_define_properties(env, exports, 1, &method);
    return exports;
}
static napi_module module = {1, 0, nullptr, init, "concord_host", nullptr, {nullptr}};
extern "C" __attribute__((constructor)) void registerHost() { napi_module_register(&module); }
