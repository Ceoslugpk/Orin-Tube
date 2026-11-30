#!/usr/bin/env bash
# Builds the Linux release bundle and stages it for rpmbuild.
#
#   ./packaging/linux/make-bundle.sh [version]
#
# Expects flutter on PATH and the GTK/libmpv development packages installed; see
# README.md in this directory. On a 2 GB machine set CMAKE_BUILD_PARALLEL_LEVEL
# to 1 or 2 and make sure some swap exists, or the AOT compile gets OOM-killed.
set -euo pipefail

VERSION="${1:-0.1.0}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
BUNDLE="$ROOT/build/linux/x64/release/bundle"
RPMDIR="${RPMDIR:-$HOME/rpmbuild}"

cd "$ROOT"
flutter config --enable-linux-desktop >/dev/null
flutter pub get
flutter build linux --release

[[ -x "$BUNDLE/orintube" ]] || { echo "no bundle at $BUNDLE" >&2; exit 1; }

# Stamp the bundle with what it is.
#
# `pubspec.yaml` is the only place the version is written down; the RPM spec
# compares this file with %{version}+%{release} and refuses to build when they
# disagree, which is how a stale SOURCES tarball stops being shippable. Keep the
# format `x.y.z+n` — the spec parses it literally.
FULL="$(sed -n 's/^version:[[:space:]]*\(.*\)$/\1/p' "$ROOT/pubspec.yaml" | head -1 | tr -d '[:space:]')"
[[ "$FULL" == *+* ]] || { echo "pubspec version lacks a +build suffix: '$FULL'" >&2; exit 1; }
echo "$FULL" > "$BUNDLE/build-info"
echo "stamped bundle: $FULL"

mkdir -p "$RPMDIR/SOURCES"
tar czf "$RPMDIR/SOURCES/orin-tube-$VERSION-linux-x64.tar.gz" -C "$BUNDLE" .
cp "$ROOT/packaging/rpm/orin-tube.spec" "$RPMDIR/SPECS/" 2>/dev/null || {
  mkdir -p "$RPMDIR/SPECS"; cp "$ROOT/packaging/rpm/orin-tube.spec" "$RPMDIR/SPECS/"; }
cp "$ROOT"/packaging/rpm/{dev.orin.orintube.desktop,dev.orin.orintube.metainfo.xml,orin-icon-256.png,orin-icon-512.png} "$RPMDIR/SOURCES/"
cp "$ROOT/README.md" "$ROOT/LICENSE" "$RPMDIR/SOURCES/"

echo "staged:"
ls -lh "$RPMDIR/SOURCES/orin-tube-$VERSION-linux-x64.tar.gz"
echo
echo "next:  rpmbuild -bb --define \"_topdir $RPMDIR\" $RPMDIR/SPECS/orin-tube.spec"
