#!/usr/bin/env bash
# Check the runtime libraries RayburstCache needs on Arch Linux.
#
# Exits 1 and prints the pacman command to run when any is missing.
# Usage: packaging/check-runtime.sh [ENGINE_BINARY]
#   ENGINE_BINARY  also check that this aria2-next resolves all its libraries
set -euo pipefail

REQUIRED=(webkit2gtk-4.1 gtk3 libayatana-appindicator ffmpeg)
# The library each package provides, for systems without pacman.
declare -A LIBRARY=(
  [webkit2gtk-4.1]=libwebkit2gtk-4.1.so.0
  [gtk3]=libgtk-3.so.0
  [libayatana-appindicator]=libayatana-appindicator3.so.1
  [ffmpeg]=libavformat.so
)

missing=()
if command -v pacman >/dev/null 2>&1; then
  # pacman -T prints the dependencies that are not installed.
  mapfile -t missing < <(pacman -T "${REQUIRED[@]}" || true)
else
  for package in "${REQUIRED[@]}"; do
    ldconfig -p 2>/dev/null | grep -q "${LIBRARY[$package]}" || missing+=("$package")
  done
fi

if [ "${#missing[@]}" -gt 0 ]; then
  echo "RayburstCache is missing runtime packages: ${missing[*]}" >&2
  echo "Install them with: sudo pacman -S --needed ${missing[*]}" >&2
  exit 1
fi

if [ $# -gt 0 ]; then
  engine="$1"
  unresolved="$(ldd "$engine" 2>/dev/null | awk '/not found/ {print $1}' || true)"
  if [ -n "$unresolved" ]; then
    echo "The engine $engine needs libraries that are not installed:" >&2
    echo "$unresolved" | sed 's/^/  /' >&2
    echo "Rebuild it against this system with scripts/build-engine.sh (FFmpeg is linked dynamically)." >&2
    exit 1
  fi
fi

echo "Runtime libraries OK: ${REQUIRED[*]}"
