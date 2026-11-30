#!/usr/bin/env bash
# One release, in the order that cannot go wrong.
#
#   packaging/linux/make-release.sh
#
# Why this exists: for a dozen releases the RPM was built from a stale
# `~/rpmbuild/SOURCES/orin-tube-0.1.0-linux-x64.tar.gz` because the only step that
# regenerates it (`make-bundle.sh`) was remembered some rounds and not others. The
# .deb packages the live build directory, so it stayed current, and the RPM quietly
# shipped a months-old binary. Users installed it and saw no change, which is
# exactly what they reported.
#
# The guards in the spec and in make-deb.sh now make that unshippable, but they
# only help if the steps are run in order — so this runs them in order:
#
#   flutter build linux --release   (inside make-bundle.sh)
#   stamp + tarball                 (make-bundle.sh)
#   rpmbuild                        (fails if the tarball disagrees with the spec)
#   make-deb.sh                     (fails if the bundle disagrees with the version)
#   installers zip + sha256
#
# The version comes from pubspec.yaml, so nothing here needs to be told which
# release it is.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
RPMDIR="${RPMDIR:-$HOME/rpmbuild}"
RELEASE_DIR="${OUT:-$ROOT/../release}"

FULL="$(sed -n 's/^version:[[:space:]]*\(.*\)$/\1/p' "$ROOT/pubspec.yaml" | head -1 | tr -d '[:space:]')"
BASE="${FULL%%+*}"
BUILD="${FULL##*+}"
[[ "$FULL" == *+* ]] || { echo "pubspec version lacks +build: '$FULL'" >&2; exit 1; }

echo "== release $FULL (package version $BASE-$BUILD)"

# 1 · build, stamp, tarball, spec, sources
VERSION="$BASE" "$ROOT/packaging/linux/make-bundle.sh" "$BASE"

# 2 · the RPM refuses to build a bundle that is not this release
sed -i "s/^Release:.*/Release:        $BUILD%{?dist}/" "$RPMDIR/SPECS/orin-tube.spec"
rpmbuild -bb --define "_topdir $RPMDIR" "$RPMDIR/SPECS/orin-tube.spec"

# 3 · the .deb refuses the same thing
STAGE="$ROOT/build/deb-root-$BUILD" VERSION="$BASE-$BUILD" \
  "$ROOT/packaging/linux/make-deb.sh"

# 4 · collect + checksum
mkdir -p "$RELEASE_DIR"
cp "$RPMDIR/RPMS/x86_64/orin-tube-$BASE-$BUILD.x86_64.rpm" "$RELEASE_DIR/"
rm -f "$RELEASE_DIR/orin-tube-$BASE-$BUILD-linux-installers.zip"
( cd "$RELEASE_DIR" && zip -q -j "orin-tube-$BASE-$BUILD-linux-installers.zip" \
    "orin-tube-$BASE-$BUILD.x86_64.rpm" "orin-tube_${BASE}-${BUILD}_amd64.deb" )

echo
echo "== built"
ls -l "$RELEASE_DIR"/*"$BUILD"*
sha256sum "$RELEASE_DIR"/orin-tube-"$BASE"-"$BUILD".x86_64.rpm \
          "$RELEASE_DIR"/orin-tube_"$BASE"-"$BUILD"_amd64.deb \
          "$RELEASE_DIR"/orin-tube-"$BASE"-"$BUILD"-linux-installers.zip
