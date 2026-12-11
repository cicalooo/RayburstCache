#!/usr/bin/env bash
# Install a RayburstCache build on Arch Linux.
#
# Takes the RPM that `pnpm tauri build` writes (bsdtar reads it directly)
# and installs everything under /usr/lib/RayburstCache, with a
# /usr/bin/rayburstcache link, the desktop entry and the icons. An upstream
# Rayburst in /usr/lib/Rayburst is left alone.
#
# Usage: packaging/install.sh [--bundle FILE.rpm] [--cache DIR]
#   --bundle  the RPM to install (default: the newest in src-tauri/target/release/bundle/rpm)
#   --cache   the download cache to create (default: /mnt/FAST/rayburst/inprogress)
# Settings and the cache are never removed; see packaging/uninstall.sh.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PREFIX=/usr # Tauri finds the bundle's resources in /usr/lib/<product name>.
PRODUCT=RayburstCache
BINARY=rayburstcache
LIB="$PREFIX/lib/$PRODUCT"
BUNDLE=""
CACHE="/mnt/FAST/rayburst/inprogress"

while [ $# -gt 0 ]; do
  case "$1" in
    --bundle) BUNDLE="$2"; shift 2 ;;
    --cache) CACHE="$2"; shift 2 ;;
    -h|--help) sed -n 2,12p "$0"; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; exit 2 ;;
  esac
done

"$ROOT/packaging/check-runtime.sh"
command -v bsdtar >/dev/null 2>&1 || { echo "bsdtar is required: sudo pacman -S --needed libarchive" >&2; exit 1; }

if [ -z "$BUNDLE" ]; then
  BUNDLE="$(ls -t "$ROOT"/src-tauri/target/release/bundle/rpm/*.rpm 2>/dev/null | head -n1 || true)"
fi
[ -n "$BUNDLE" ] && [ -f "$BUNDLE" ] || {
  echo "No RayburstCache RPM found. Build one first: scripts/build-engine.sh && pnpm tauri build" >&2
  exit 1
}

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
bsdtar -xf "$BUNDLE" -C "$STAGE"
for file in "usr/bin/$BINARY" usr/bin/aria2-next usr/bin/rayburst-browser-launcher "usr/share/applications/$PRODUCT.desktop"; do
  [ -e "$STAGE/$file" ] || { echo "$BUNDLE is not a RayburstCache bundle: $file is missing" >&2; exit 1; }
done

# The engine links the system FFmpeg: it must run here before it is installed.
"$ROOT/packaging/check-runtime.sh" "$STAGE/usr/bin/aria2-next" >/dev/null
"$STAGE/usr/bin/aria2-next" --help=#file 2>/dev/null | grep -q -- --temp-files-dir || {
  echo "The bundled engine has no download cache (--temp-files-dir): rebuild it with scripts/build-engine.sh" >&2
  exit 1
}

echo "==> Installing $(basename "$BUNDLE") to $LIB"
sudo install -d "$LIB/bin" "$PREFIX/bin"
sudo install -m755 "$STAGE/usr/bin/$BINARY" "$STAGE/usr/bin/aria2-next" \
  "$STAGE/usr/bin/rayburst-browser-launcher" "$LIB/bin/"
# Resources (GeoIP data, native messaging manifests) sit beside bin/.
sudo cp -a "$STAGE/usr/lib/$PRODUCT/." "$LIB/"
sudo ln -sfn "$LIB/bin/$BINARY" "$PREFIX/bin/$BINARY"
# Exec names the bare binary; the link above puts it on PATH.
sudo install -Dm644 "$STAGE/usr/share/applications/$PRODUCT.desktop" "$PREFIX/share/applications/$PRODUCT.desktop"
for icon in "$STAGE"/usr/share/icons/hicolor/*/apps/"$BINARY".png; do
  [ -e "$icon" ] || continue
  sudo install -Dm644 "$icon" "$PREFIX/share/icons/hicolor/${icon#"$STAGE"/usr/share/icons/hicolor/}"
done
sudo install -Dm644 "$ROOT/LICENSE" "$PREFIX/share/licenses/$BINARY/LICENSE"

command -v update-desktop-database >/dev/null 2>&1 && sudo update-desktop-database -q "$PREFIX/share/applications" || true
command -v gtk-update-icon-cache >/dev/null 2>&1 && sudo gtk-update-icon-cache -qf "$PREFIX/share/icons/hicolor" || true

if mkdir -p "$CACHE" 2>/dev/null && [ -w "$CACHE" ]; then
  echo "==> Download cache: $CACHE"
else
  echo "Warning: cannot create or write $CACHE; choose another in Preferences > Advanced > Temporary Files Directory." >&2
fi

echo "==> Installed: $("$LIB/bin/aria2-next" --version | head -n1)"
echo "    Start it with: $BINARY"
