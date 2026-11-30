#!/usr/bin/env bash
# Installs the Linux release bundle into the user's prefix — no Flatpak, no
# root. For a machine that just wants the app.
#
#   bash packaging/linux/install-local.sh
set -euo pipefail

PREFIX="${PREFIX:-$HOME/.local}"
BUNDLE="build/linux/x64/release/bundle"

[[ -d "$BUNDLE" ]] || { echo "no bundle at $BUNDLE — run: flutter build linux --release" >&2; exit 1; }

install -d "$PREFIX/lib/orintube" "$PREFIX/bin" \
  "$PREFIX/share/applications" "$PREFIX/share/icons/hicolor/scalable/apps"
cp -r "$BUNDLE/." "$PREFIX/lib/orintube/"
ln -sf "$PREFIX/lib/orintube/orintube" "$PREFIX/bin/orintube"
install -m644 packaging/linux/orintube.desktop "$PREFIX/share/applications/orintube.desktop"
install -m644 packaging/flatpak/dev.orin.orintube.svg \
  "$PREFIX/share/icons/hicolor/scalable/apps/dev.orin.orintube.svg"
command -v update-desktop-database >/dev/null && update-desktop-database "$PREFIX/share/applications" || true
echo "installed to $PREFIX"
