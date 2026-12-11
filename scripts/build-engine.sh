#!/usr/bin/env bash
# Build the vendored aria2-next engine (engine/) as the Tauri sidecar.
#
# Static GPAC is built once from engine/third_party/gpac; curl, OpenSSL,
# SQLite, FFmpeg, Expat and zlib come from the system. The stripped binary
# is copied to src-tauri/binaries/aria2-next-<host target triple>, which is
# git-ignored: it links the system FFmpeg, so it is built on each machine
# instead of being committed.
#
# Usage: scripts/build-engine.sh [--test] [--clean]
#   --test   also build and run the engine unit tests (ctest)
#   --clean  remove the engine build tree first (GPAC included)
# Env: ENGINE_BUILD_DIR (default engine/build/rayburstcache), JOBS (default nproc)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENGINE="$ROOT/engine"
BUILD="${ENGINE_BUILD_DIR:-$ENGINE/build/rayburstcache}"
DEPS="$BUILD/dependencies"
JOBS="${JOBS:-$(nproc 2>/dev/null || echo 4)}"
RUN_TESTS=0

for arg in "$@"; do
  case "$arg" in
    --test) RUN_TESTS=1 ;;
    --clean) rm -rf "$BUILD" ;;
    -h|--help) sed -n 2,13p "$0"; exit 0 ;;
    *) echo "Unknown argument: $arg" >&2; exit 2 ;;
  esac
done

# Fail early, naming the Arch packages to install.
missing=()
for tool in cmake:cmake ninja:ninja make:make cc:gcc c++:gcc pkg-config:pkgconf strip:binutils; do
  command -v "${tool%%:*}" >/dev/null 2>&1 || missing+=("${tool#*:}")
done
if command -v pkg-config >/dev/null 2>&1; then
  for lib in libavformat:ffmpeg libavcodec:ffmpeg libswresample:ffmpeg libavutil:ffmpeg \
             libcurl:curl openssl:openssl sqlite3:sqlite expat:expat zlib:zlib; do
    pkg-config --exists "${lib%%:*}" || missing+=("${lib#*:}")
  done
fi
if [ "${#missing[@]}" -gt 0 ]; then
  mapfile -t missing < <(printf '%s\n' "${missing[@]}" | sort -u)
  echo "Missing build dependencies. Install them with:" >&2
  echo "  sudo pacman -S --needed ${missing[*]}" >&2
  exit 1
fi

if command -v rustc >/dev/null 2>&1; then
  TRIPLE="$(rustc -vV | sed -n 's/^host: //p')"
else
  TRIPLE="$(uname -m)-unknown-linux-gnu"
fi
OUT="$ROOT/src-tauri/binaries/aria2-next-$TRIPLE"

if [ ! -f "$DEPS/lib/libgpac_static.a" ]; then
  echo "==> Building static GPAC"
  mkdir -p "$BUILD/vendor/gpac" "$DEPS"
  gpac_disabled=(ssl opensvc openhevc platinum freetype jpeg openjpeg png mad a52
    xvid faad ffmpeg freenect vorbis theora nghttp2 ngtcp2 nghttp3 oss dvb4linux
    alsa pulseaudio jack directfb hid lzma tinygl vtb ogg sdl caption mpeghdec
    libcaca curl)
  (
    cd "$BUILD/vendor/gpac"
    "$ENGINE/third_party/gpac/configure" \
      --prefix="$DEPS" \
      --static-build --disable-all --disable-x11 --disable-rmtws \
      --enable-dashin --enable-parsers --enable-vtt --enable-ttxt --enable-import --enable-txtin \
      --enable-isoff --enable-isoff-write --enable-isoff-frag \
      --enable-threads --enable-network --enable-net-cap --enable-log \
      --use-zlib=system \
      "${gpac_disabled[@]/#/--disable-}"
    make -C src -j"$JOBS" lib
  )
  cmake -DSOURCE="$ENGINE/third_party/gpac" -DBINARY="$BUILD/vendor/gpac" \
    -DPREFIX="$DEPS" -P "$ENGINE/cmake/scripts/InstallGpac.cmake"
fi

testing=OFF
[ "$RUN_TESTS" -eq 1 ] && testing=ON

echo "==> Configuring aria2-next (Release, BUILD_TESTING=$testing)"
cmake -S "$ENGINE" -B "$BUILD/engine" -G Ninja \
  -DARIA2_SUPERBUILD=OFF \
  -DBUILD_TESTING="$testing" \
  -DCMAKE_BUILD_TYPE=Release \
  -DARIA2_DEPENDENCY_ROOT="$DEPS" \
  -DARIA2_BOOST_ROOT="$ENGINE/third_party/boost" \
  -DCMAKE_RUNTIME_OUTPUT_DIRECTORY="$BUILD/bin"

echo "==> Compiling with $JOBS jobs"
cmake --build "$BUILD/engine" --parallel "$JOBS"

if [ "$RUN_TESTS" -eq 1 ]; then
  echo "==> Running engine unit tests"
  ctest --test-dir "$BUILD/engine" --output-on-failure -j"$JOBS"
fi

mkdir -p "$(dirname "$OUT")"
strip -s "$BUILD/bin/aria2-next" -o "$OUT"
chmod 755 "$OUT"
echo "==> Sidecar: $OUT"
"$OUT" --version | head -n 1
