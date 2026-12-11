#!/usr/bin/env bash
# Remove a RayburstCache installed by packaging/install.sh.
#
# Settings (~/.local/share/dev.cicalooo.rayburstcache), downloads and the
# download cache are kept. An upstream Rayburst in /usr/lib/Rayburst is not touched.
# Usage: packaging/uninstall.sh
set -euo pipefail

PREFIX=/usr
PRODUCT=RayburstCache
BINARY=rayburstcache
LIB="$PREFIX/lib/$PRODUCT"

if pgrep -x "$BINARY" >/dev/null 2>&1; then
  echo "RayburstCache is running: quit it first." >&2
  exit 1
fi

echo "==> Removing $LIB"
sudo rm -rf --one-file-system -- "$LIB"
sudo rm -f -- "$PREFIX/bin/$BINARY" "$PREFIX/share/applications/$PRODUCT.desktop" \
  "$PREFIX"/share/icons/hicolor/*/apps/"$BINARY".png
sudo rm -rf -- "$PREFIX/share/licenses/$BINARY"

command -v update-desktop-database >/dev/null 2>&1 && sudo update-desktop-database -q "$PREFIX/share/applications" || true
command -v gtk-update-icon-cache >/dev/null 2>&1 && sudo gtk-update-icon-cache -qf "$PREFIX/share/icons/hicolor" || true

echo "==> Uninstalled. Kept: settings in ~/.local/share/dev.cicalooo.rayburstcache and the download cache."
