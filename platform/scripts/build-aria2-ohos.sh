#!/usr/bin/env bash
#
# Cross-compile aria2 (and its OpenSSL dependency) for HarmonyOS / OpenHarmony arm64.
#
# Toolchain : OHOS NDK clang wrapper (aarch64-unknown-linux-ohos-clang)
# zlib      : taken from NDK sysroot (libz.so already present)
# openssl   : built static (libssl.a / libcrypto.a) -> linked into aria2
# aria2     : autotools, --host=aarch64-linux-ohos, dynamic libc/libc++/libz
#
# Usage:  bash build-aria2-ohos.sh [stage]
#   stage = smoke | openssl | aria2 | verify | all   (default: all)
#
# Idempotent: each stage writes a .done-<stage> marker under $WORK and is skipped
# on re-run. Delete the marker (or the whole $WORK dir) to force a rebuild.

set -euo pipefail

# ----------------------------------------------------------------------------
# Config (override via environment)
# ----------------------------------------------------------------------------
OHOS_NDK="${OHOS_NDK:-/home/hanversion/ohos-sdk/command-line-tools/sdk/default/openharmony/native}"
WORK="${WORK:-$HOME/aria2-ohos}"
# OpenSSL 1.1.x has no "provider" split: RC4/legacy algos are built in, so aria2's
# Platform.cc does NOT call OSSL_PROVIDER_load('legacy') (that code is guarded by
# OPENSSL_VERSION_NUMBER >= 0x30000000L). With a static OpenSSL 3.x build there is
# no legacy.so on-device and aria2 aborts at startup -> use 1.1.1w here.
OPENSSL_VER="${OPENSSL_VER:-1.1.1w}"
ARIA2_VER="${ARIA2_VER:-1.37.0}"
# Where to copy the final artifact so Windows can pick it up (optional).
REPO_OUT="${REPO_OUT:-/mnt/e/Projects/Motrix/platform/prebuilt/aria2-ohos-arm64}"

HOST_TRIPLE="aarch64-linux-ohos"            # real OHOS triple -> sysroot lib dir name
CLANG_TRIPLE="aarch64-unknown-linux-ohos"   # clang wrapper prefix (fixed --target)
# autotools --host label only. OHOS == aarch64 + linux + musl, and old bundled
# config.sub files reject 'ohos' but accept 'musl'. The actual codegen target is
# still ohos (baked into the clang wrapper), so the produced ELF is genuine OHOS.
CONFIG_HOST="aarch64-linux-musl"

SYSROOT="$OHOS_NDK/sysroot"
TOOLBIN="$OHOS_NDK/llvm/bin"
SYSLIB="$SYSROOT/usr/lib/$HOST_TRIPLE"

SRC="$WORK/src"
PREFIX="$WORK/prefix"        # install dir for deps (openssl)
DIST="$WORK/dist"            # final aria2c lands here
LOG="$WORK/build.log"

mkdir -p "$SRC" "$PREFIX" "$DIST"

# ----------------------------------------------------------------------------
# Toolchain env (the clang wrapper auto-injects --target + --sysroot)
# ----------------------------------------------------------------------------
export CC="$TOOLBIN/${CLANG_TRIPLE}-clang"
export CXX="$TOOLBIN/${CLANG_TRIPLE}-clang++"
export AR="$TOOLBIN/llvm-ar"
export RANLIB="$TOOLBIN/llvm-ranlib"
export STRIP="$TOOLBIN/llvm-strip"
export NM="$TOOLBIN/llvm-nm"
export LD="$TOOLBIN/ld.lld"
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"
export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig"

JOBS="$(nproc 2>/dev/null || echo 4)"

banner() { echo ""; echo "==================== $* ===================="; }
have()   { [ -f "$WORK/.done-$1" ]; }
mark()   { touch "$WORK/.done-$1"; }

# dl <url> <outfile> : try direct, then a GitHub mirror for github.com URLs
dl() {
  local url="$1" out="$2"
  [ -f "$out" ] && { echo "  cached: $out"; return 0; }
  echo "  download: $url"
  if curl -fL --connect-timeout 15 --retry 2 -o "$out" "$url"; then return 0; fi
  case "$url" in
    https://github.com/*)
      echo "  primary failed, trying mirror..."
      curl -fL --connect-timeout 15 --retry 2 -o "$out" "https://gh-proxy.com/$url"
      ;;
    *) return 1 ;;
  esac
}

# ----------------------------------------------------------------------------
# Stage: smoke — prove CC + sysroot + link produce a runnable OHOS arm64 ELF
# ----------------------------------------------------------------------------
stage_smoke() {
  banner "STAGE smoke: toolchain sanity"
  local d="$WORK/smoke"; mkdir -p "$d"
  printf '#include <stdio.h>\nint main(void){printf("hello ohos\\n");return 0;}\n' > "$d/hello.c"
  "$CC" "$d/hello.c" -o "$d/hello"
  echo "--- file ---"; file "$d/hello"
  echo "--- readelf (arch + interp) ---"
  "$TOOLBIN/llvm-readelf" -h "$d/hello" | grep -E "Machine|Class"
  "$TOOLBIN/llvm-readelf" -l "$d/hello" | grep -i "interpreter" || true
  mark smoke
  echo "smoke OK"
}

# ----------------------------------------------------------------------------
# Stage: openssl — static libssl.a / libcrypto.a for OHOS arm64
# ----------------------------------------------------------------------------
stage_openssl() {
  banner "STAGE openssl: $OPENSSL_VER"
  if have openssl && [ -f "$PREFIX/lib/libssl.a" ]; then echo "  already built"; return 0; fi
  cd "$SRC"
  # openssl.org keeps a consistent filename for both 1.1.1w and 3.x; github tag
  # naming differs across the 1.1.1/3.x lines, so try the canonical source first.
  dl "https://www.openssl.org/source/openssl-$OPENSSL_VER.tar.gz" "openssl-$OPENSSL_VER.tar.gz" \
    || dl "https://github.com/openssl/openssl/releases/download/openssl-$OPENSSL_VER/openssl-$OPENSSL_VER.tar.gz" "openssl-$OPENSSL_VER.tar.gz"
  rm -rf "openssl-$OPENSSL_VER"
  tar xf "openssl-$OPENSSL_VER.tar.gz"
  cd "openssl-$OPENSSL_VER"
  # linux-aarch64 + our clang via $CC; no-asm keeps the first pass simple/safe.
  ./Configure linux-aarch64 \
    no-shared no-tests no-asm no-engine \
    -fPIC \
    --prefix="$PREFIX" --openssldir="$PREFIX/ssl"
  make -j"$JOBS"
  make install_sw
  mark openssl
  echo "openssl OK -> $PREFIX/lib/libssl.a"
}

# ----------------------------------------------------------------------------
# Stage: aria2 — the actual binary
# ----------------------------------------------------------------------------
stage_aria2() {
  banner "STAGE aria2: $ARIA2_VER"
  if have aria2 && [ -f "$DIST/aria2c" ]; then echo "  already built"; return 0; fi
  cd "$SRC"
  dl "https://github.com/aria2/aria2/releases/download/release-$ARIA2_VER/aria2-$ARIA2_VER.tar.gz" "aria2-$ARIA2_VER.tar.gz"
  rm -rf "aria2-$ARIA2_VER"
  tar xf "aria2-$ARIA2_VER.tar.gz"
  cd "aria2-$ARIA2_VER"

  # aria2 + bundled deps/wslay (WebSocket lib, required for aria2's WebSocket RPC,
  # which is exactly how Motrix talks to aria2) ship OLD config.sub files that
  # reject our host triple. Patch every occurrence with the host's automake
  # config.sub (knows 'musl'); we pass --host=aarch64-linux-musl. No network.
  SYS_CFGSUB="$(ls /usr/share/automake-*/config.sub 2>/dev/null | head -1)"
  SYS_CFGGUESS="$(ls /usr/share/automake-*/config.guess 2>/dev/null | head -1)"
  if [ -n "$SYS_CFGSUB" ]; then
    find . -name config.sub -exec cp -f "$SYS_CFGSUB" {} \;
    [ -n "$SYS_CFGGUESS" ] && find . -name config.guess -exec cp -f "$SYS_CFGGUESS" {} \;
    echo "  patched config.sub ($SYS_CFGSUB) -> $(find . -name config.sub | tr '\n' ' ')"
  else
    echo "  WARN: no system automake config.sub found; configure may reject host"
  fi

  ./configure \
    --host="$CONFIG_HOST" \
    --prefix="$DIST" \
    --with-openssl --without-gnutls \
    --with-libz \
    --without-libxml2 --without-libexpat \
    --without-libcares --without-libssh2 --without-sqlite3 \
    --enable-libaria2 \
    --disable-nls --disable-shared --enable-static \
    PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig" \
    OPENSSL_CFLAGS="-I$PREFIX/include" \
    OPENSSL_LIBS="-L$PREFIX/lib -lssl -lcrypto" \
    ZLIB_CFLAGS="-I$SYSROOT/usr/include" \
    ZLIB_LIBS="-L$SYSLIB -lz" \
    CPPFLAGS="-I$PREFIX/include -I$SYSROOT/usr/include" \
    LDFLAGS="-L$PREFIX/lib -L$SYSLIB" \
    CFLAGS="-fPIC" \
    CXXFLAGS="-O2 -fPIC"

  make -j"$JOBS"
  cp src/aria2c "$DIST/aria2c"
  "$STRIP" "$DIST/aria2c" || true
  mark aria2
  echo "aria2 OK -> $DIST/aria2c"
}

# ----------------------------------------------------------------------------
# Stage: verify
# ----------------------------------------------------------------------------
stage_verify() {
  banner "STAGE verify"
  local bin="$DIST/aria2c"
  [ -f "$bin" ] || { echo "ERROR: $bin not found"; return 1; }
  echo "--- file ---";   file "$bin"
  echo "--- arch ---";   "$TOOLBIN/llvm-readelf" -h "$bin" | grep -E "Machine|Class|Type"
  echo "--- interp ---"; "$TOOLBIN/llvm-readelf" -l "$bin" | grep -i interpreter || true
  echo "--- needed shared libs ---"
  "$TOOLBIN/llvm-readelf" -d "$bin" | grep -i needed || true
  echo "--- size ---";   ls -lh "$bin" | awk '{print $5, $9}'
  if [ -n "${REPO_OUT:-}" ]; then
    mkdir -p "$REPO_OUT" && cp "$bin" "$REPO_OUT/aria2c" && echo "copied -> $REPO_OUT/aria2c"
  fi
  echo ""
  echo ">>> aria2c for OHOS arm64 built successfully."
}

# ----------------------------------------------------------------------------
# Stage: rpctest — build a tiny libaria2 program that asks aria2 to start its
# RPC server in-process (enable-rpc + keepRunning). Run it ON THE DEVICE TERMINAL
# and watch for "127.0.0.1:6800 -> OPEN": that confirms the addon can host aria2
# RPC in-process and Motrix's existing WebSocket client connects unchanged.
# ----------------------------------------------------------------------------
stage_rpctest() {
  banner "STAGE rpctest: libaria2 in-process RPC probe"
  local asrc="$SRC/aria2-$ARIA2_VER"
  local lib="$asrc/src/.libs/libaria2.a"
  local hdr="$asrc/src/includes"
  local wslay="$asrc/deps/wslay/lib/.libs/libwslay.a"
  [ -f "$lib" ] || { echo "ERROR: libaria2.a not found ($lib). Re-run the aria2 stage with --enable-libaria2."; return 1; }
  [ -f "$wslay" ] || wslay=""

  cat > "$WORK/rpc_probe.cc" <<'PROBE_EOF'
// Does a libaria2 session with enable-rpc start aria2's RPC server in-process?
#include <aria2/aria2.h>
#include <cstdio>
#include <cstring>
#include <string>
#include <thread>
#include <chrono>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <unistd.h>
using namespace std::chrono;

static void checkPort(int port) {
  std::this_thread::sleep_for(seconds(2));
  int fd = ::socket(AF_INET, SOCK_STREAM, 0);
  if (fd < 0) { printf("[RPC-PROBE] socket() failed\n"); fflush(stdout); return; }
  sockaddr_in a; memset(&a, 0, sizeof(a));
  a.sin_family = AF_INET; a.sin_port = htons(port);
  inet_pton(AF_INET, "127.0.0.1", &a.sin_addr);
  int r = ::connect(fd, (struct sockaddr*)&a, sizeof(a));
  printf("[RPC-PROBE] connect 127.0.0.1:%d -> %s\n", port,
         r == 0 ? "OPEN  <<< in-process RPC server IS listening >>>"
                : "CLOSED (no RPC server started)");
  fflush(stdout);
  ::close(fd);
}

int main() {
  const int port = 6800;
  printf("[RPC-PROBE] libaria2 in-process RPC probe starting\n"); fflush(stdout);
  if (aria2::libraryInit() != 0) { printf("[RPC-PROBE] libraryInit failed\n"); return 1; }

  aria2::KeyVals options;
  options.push_back({"enable-rpc", "true"});
  options.push_back({"rpc-listen-all", "false"});
  options.push_back({"rpc-listen-port", std::to_string(port)});
  options.push_back({"rpc-secret", "motrix"});

  aria2::SessionConfig config;
  config.keepRunning = true;
  config.useSignalHandler = false;

  aria2::Session* session = aria2::sessionNew(options, config);
  if (!session) { printf("[RPC-PROBE] sessionNew FAILED (RPC setup likely threw)\n"); aria2::libraryDeinit(); return 1; }
  printf("[RPC-PROBE] sessionNew OK: enable-rpc, port %d, keepRunning=true\n", port); fflush(stdout);

  std::thread(checkPort, port).detach();

  auto start = steady_clock::now();
  long iters = 0;
  while (duration_cast<seconds>(steady_clock::now() - start).count() < 12) {
    aria2::run(session, aria2::RUN_ONCE);
    ++iters;
    std::this_thread::sleep_for(milliseconds(20));
  }
  printf("[RPC-PROBE] ran %ld run(RUN_ONCE) iters; finalizing\n", iters);
  aria2::sessionFinal(session);
  aria2::libraryDeinit();
  printf("[RPC-PROBE] done\n");
  return 0;
}
PROBE_EOF

  echo "  compiling rpc_probe.cc (libaria2=$lib wslay=${wslay:-none})"
  "$CXX" -std=c++14 "$WORK/rpc_probe.cc" -I"$hdr" -o "$DIST/rpc_probe" \
    -Wl,--start-group "$lib" $wslay "$PREFIX/lib/libssl.a" "$PREFIX/lib/libcrypto.a" -Wl,--end-group \
    -L"$SYSLIB" -lz
  "$STRIP" "$DIST/rpc_probe" || true
  echo "--- file ---"; file "$DIST/rpc_probe"
  if [ -n "${REPO_OUT:-}" ]; then mkdir -p "$REPO_OUT" && cp "$DIST/rpc_probe" "$REPO_OUT/rpc_probe" && echo "copied -> $REPO_OUT/rpc_probe"; fi
  echo ""
  echo ">>> rpc_probe built. Push it to the device and run IN THE TERMINAL:"
  echo "    chmod 755 rpc_probe && ./rpc_probe"
  echo "    Expect: '127.0.0.1:6800 -> OPEN' = Design A confirmed."
}

# ----------------------------------------------------------------------------
# Stage: addon — build aria2_engine.node (N-API), per the OHOS sqlite3-addon
# recipe: napi headers + libshim.a + -DHIDE_NAPI_AND_UV + -D__MUSL__=1, linked
# against our static libaria2 + openssl + wslay + zlib. The .node goes in the
# HAP libs dir (libs/arm64-v8a) and is require()'d by absolute sandbox path.
# Requires the aria2 stage to have been built with -fPIC (static objs -> shared).
# ----------------------------------------------------------------------------
stage_addon() {
  banner "STAGE addon: aria2_engine.node (N-API)"
  local asrc="$SRC/aria2-$ARIA2_VER"
  local lib="$asrc/src/.libs/libaria2.a"
  local wslay="$asrc/deps/wslay/lib/.libs/libwslay.a"
  [ -f "$lib" ] || { echo "ERROR: libaria2.a not found ($lib). Run the aria2 stage (with -fPIC) first."; return 1; }
  [ -f "$wslay" ] || wslay=""

  local napi="$WORK/napi/electron-napi-library"
  if [ ! -f "$napi/lib/libshim.a" ]; then
    echo "  extracting electron-napi-library..."
    rm -rf "$WORK/napi"; mkdir -p "$WORK/napi"
    python3 -c "import zipfile; zipfile.ZipFile('/mnt/e/Projects/Motrix/platform/docs/electron-napi-library.zip').extractall('$WORK/napi')"
  fi
  [ -f "$napi/lib/libshim.a" ] || { echo "ERROR: libshim.a not found after extract"; return 1; }

  tr -d '\r' < /mnt/e/Projects/Motrix/platform/scripts/aria2_engine.cc > "$WORK/aria2_engine.cc"

  echo "  compiling aria2_engine.node (napi=$napi)"
  # -fvisibility=hidden + --exclude-libs,ALL force ALL statically-linked symbols
  # (libshim's napi_*, openssl, aria2, wslay) to be LOCAL in the .node. Critical:
  # the OHOS process also hosts the system ArkTS NAPI (libace_napi.z.so) which
  # globally exports napi_*; without this, libshim's INTERNAL napi cross-calls get
  # interposed by ArkTS -> a V8 napi_env is handed to the ArkTS runtime -> SIGSEGV.
  "$CXX" -std=c++14 -fPIC -fvisibility=hidden -D__MUSL__=1 -DHIDE_NAPI_AND_UV -DNAPI_VERSION=8 -DNODE_GYP_MODULE_NAME=aria2_engine \
    -I"$napi/include/electron_node/src" \
    -I"$napi/include/electron_node/deps/uv/include" \
    -I"$napi/include/electron_node" \
    -I"$asrc/src/includes" \
    -shared -o "$DIST/aria2_engine.node" \
    "$WORK/aria2_engine.cc" \
    -Wl,-Bsymbolic \
    -Wl,--exclude-libs,ALL \
    -Wl,--start-group "$lib" $wslay "$PREFIX/lib/libssl.a" "$PREFIX/lib/libcrypto.a" -Wl,--end-group \
    "$napi/lib/libshim.a" \
    -L"$SYSLIB" -lz
  "$STRIP" "$DIST/aria2_engine.node" || true
  echo "--- file ---"; file "$DIST/aria2_engine.node"
  echo "--- undefined napi/uv syms (resolved at runtime by host electron) ---"
  "$TOOLBIN/llvm-nm" -u "$DIST/aria2_engine.node" 2>/dev/null | grep -iE "napi_|uv_" | head -8 || true

  mkdir -p "$REPO_OUT" && cp "$DIST/aria2_engine.node" "$REPO_OUT/aria2_engine.node"
  local libsdir="/mnt/e/Projects/Motrix/platform/electron/libs/arm64-v8a"
  if [ -d "$libsdir" ]; then cp "$DIST/aria2_engine.node" "$libsdir/aria2_engine.node" && echo "placed -> electron/libs/arm64-v8a/aria2_engine.node"; fi
  echo ""
  echo ">>> aria2_engine.node built. On device it loads from /data/storage/el1/bundle/libs/arm64/aria2_engine.node"
}

# ----------------------------------------------------------------------------
main() {
  local stage="${1:-all}"
  echo "OHOS_NDK = $OHOS_NDK"
  echo "WORK     = $WORK"
  echo "CC       = $CC"
  [ -x "$CC" ] || { echo "ERROR: CC not executable: $CC"; exit 1; }
  case "$stage" in
    smoke)   stage_smoke ;;
    openssl) stage_openssl ;;
    aria2)   stage_aria2 ;;
    verify)  stage_verify ;;
    rpctest) stage_rpctest ;;
    addon)   stage_addon ;;
    all)     stage_smoke; stage_openssl; stage_aria2; stage_verify; stage_rpctest; stage_addon ;;
    *) echo "unknown stage: $stage"; exit 2 ;;
  esac
}

main "$@" 2>&1 | tee -a "$LOG"
exit "${PIPESTATUS[0]}"
