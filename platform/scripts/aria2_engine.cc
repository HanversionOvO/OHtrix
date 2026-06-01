// aria2_engine.node — N-API addon for the Motrix HarmonyOS port.
//
// The OHOS app sandbox (W^X) forbids exec'ing an external aria2c binary, but a
// .node (.so) loaded from the HAP libs dir is mapped executable. This addon
// embeds aria2 via libaria2 and starts aria2's *RPC server* in-process
// (enable-rpc + keepRunning) on a background thread. All download control then
// flows through that RPC over WebSocket exactly as on desktop, so Motrix's
// renderer/main RPC clients (`@shared/aria2`) connect unchanged — only
// src/main/core/Engine.js swaps spawn() for require(addon).start().
//
// JS API:
//   const engine = require('/data/storage/el1/bundle/libs/arm64/aria2_engine.node')
//   engine.start({ 'rpc-listen-port': '16800', 'rpc-secret': '...', dir: '...' , ... })
//   engine.isRunning()  // bool
//   engine.stop()

#ifndef NAPI_VERSION
#define NAPI_VERSION 8
#endif
#include <node_api.h>
#include <aria2/aria2.h>

#include <atomic>
#include <chrono>
#include <string>
#include <thread>

namespace {

// engine state: 0 idle, 1 starting, 2 running, 3 failed
std::atomic<int> g_state{0};
std::atomic<bool> g_stop{false};
std::thread g_thread;

void engineLoop(aria2::KeyVals options) {
  if (aria2::libraryInit() != 0) { g_state = 3; return; }
  aria2::SessionConfig config;
  config.keepRunning = true;        // keep the engine (and RPC server) alive with no downloads
  config.useSignalHandler = false;  // we are a library inside Electron, don't grab signals
  aria2::Session* session = aria2::sessionNew(options, config);
  if (!session) { g_state = 3; aria2::libraryDeinit(); return; }
  g_state = 2;                       // RPC port is bound by now (DownloadEngineFactory binds at session creation)
  while (!g_stop.load()) {
    aria2::run(session, aria2::RUN_ONCE);
    std::this_thread::sleep_for(std::chrono::milliseconds(10));
  }
  aria2::sessionFinal(session);
  aria2::libraryDeinit();
  g_state = 0;
}

napi_value makeBool(napi_env env, bool v) {
  napi_value r; napi_get_boolean(env, v, &r); return r;
}

// start(optionsObject?) -> bool (launched). optionsObject: { "<aria2-opt>": "<value>", ... }
napi_value Start(napi_env env, napi_callback_info info) {
  size_t argc = 1; napi_value argv[1] = {nullptr};
  napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);

  if (g_state.load() == 2 || g_state.load() == 1) return makeBool(env, true);

  aria2::KeyVals options;
  options.push_back({"enable-rpc", "true"});
  options.push_back({"rpc-listen-all", "false"});

  if (argc >= 1 && argv[0]) {
    napi_valuetype t; napi_typeof(env, argv[0], &t);
    if (t == napi_object) {
      napi_value keys = nullptr;
      if (napi_get_property_names(env, argv[0], &keys) == napi_ok && keys) {
        uint32_t n = 0; napi_get_array_length(env, keys, &n);
        for (uint32_t i = 0; i < n; ++i) {
          napi_value k = nullptr; napi_get_element(env, keys, i, &k);
          char kbuf[256]; size_t kl = 0;
          if (napi_get_value_string_utf8(env, k, kbuf, sizeof(kbuf), &kl) != napi_ok) continue;
          napi_value v = nullptr; napi_get_property(env, argv[0], k, &v);
          napi_value vs = nullptr;
          if (napi_coerce_to_string(env, v, &vs) != napi_ok) continue;
          char vbuf[2048]; size_t vl = 0;
          napi_get_value_string_utf8(env, vs, vbuf, sizeof(vbuf), &vl);
          options.push_back({std::string(kbuf, kl), std::string(vbuf, vl)});
        }
      }
    }
  }

  g_stop = false;
  g_state = 1;
  g_thread = std::thread(engineLoop, options);
  g_thread.detach();
  return makeBool(env, true);
}

napi_value Stop(napi_env env, napi_callback_info /*info*/) {
  g_stop = true;
  return makeBool(env, true);
}

napi_value IsRunning(napi_env env, napi_callback_info /*info*/) {
  return makeBool(env, g_state.load() == 2);
}

napi_value State(napi_env env, napi_callback_info /*info*/) {
  napi_value r; napi_create_int32(env, g_state.load(), &r); return r;
}

napi_value Init(napi_env env, napi_value exports) {
  struct { const char* name; napi_callback fn; } entries[] = {
    {"start", Start}, {"stop", Stop}, {"isRunning", IsRunning}, {"state", State},
  };
  for (auto& e : entries) {
    napi_value fn = nullptr;
    napi_create_function(env, e.name, NAPI_AUTO_LENGTH, e.fn, nullptr, &fn);
    napi_set_named_property(env, exports, e.name, fn);
  }
  return exports;
}

}  // namespace

NAPI_MODULE(NODE_GYP_MODULE_NAME, Init)
