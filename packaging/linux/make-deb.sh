#!/usr/bin/env bash
# Builds a .deb from the Flutter Linux release bundle.
#
# Like the RPM, this does not run Flutter: it packages what
# `flutter build linux --release` already produced, so a packaging host does not
# need a 1.5 GB SDK. Run that first.
#
#   packaging/linux/make-deb.sh                 # → release/orin-tube_0.1.0-6_amd64.deb
#   VERSION=0.1.1-1 packaging/linux/make-deb.sh
#
# Two things differ from the RPM and are deliberate:
#   * the bundle goes in /usr/lib/orin-tube, not /usr/lib64 — Debian has no
#     separate 64-bit library directory;
#   * the dependency names are the t64 alternatives, because Debian 13 and
#     Ubuntu 24.04 renamed the GTK/GLib packages while Debian 12 kept the old
#     names. One control file has to install on both.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
VERSION="${VERSION:-0.1.0-6}"
ARCH="${ARCH:-amd64}"
BUNDLE="$ROOT/build/linux/x64/release/bundle"
STAGE="${STAGE:-$ROOT/build/deb-root}"
OUT="${OUT:-$ROOT/../release}"

if [ ! -x "$BUNDLE/orintube" ]; then
  echo "no release bundle at $BUNDLE" >&2
  echo "run: flutter build linux --release" >&2
  exit 1
fi

# The payload has to be the payload this release claims — the same check the RPM
# spec makes, for the same reason: a package built from a stale bundle installs
# cleanly and changes nothing, and "I installed it and nothing is different" is
# indistinguishable from a broken fix until someone looks at the version.
STAMP="$(cat "$BUNDLE/build-info" 2>/dev/null || echo '<missing>')"
EXPECTED="$(echo "$VERSION" | sed 's/-/+/')"
if [ "$STAMP" != "$EXPECTED" ]; then
  echo "ERROR: bundle is $STAMP, this .deb claims $EXPECTED." >&2
  echo "       Run packaging/linux/make-bundle.sh first (it stamps the bundle)." >&2
  exit 1
fi
echo "packaging bundle $STAMP"

rm -rf "$STAGE"
mkdir -p "$STAGE/DEBIAN" \
         "$STAGE/usr/lib/orin-tube" \
         "$STAGE/usr/bin" \
         "$STAGE/usr/share/applications" \
         "$STAGE/usr/share/metainfo" \
         "$STAGE/usr/share/doc/orin-tube"

# 1 · the payload, unchanged and together
cp -a "$BUNDLE/." "$STAGE/usr/lib/orin-tube/"

# 2 · the launcher. A single placeholder, because the release-1 RPM bug was two
#     of them both expanding to a path that already contained the package name.
cat > "$STAGE/usr/bin/orin-tube" <<'LAUNCH'
#!/bin/sh
# The binary resolves lib/ and data/ relative to its own directory, so it must be
# started from inside the bundle. Never copy the binary out of it.
exec /usr/lib/orin-tube/orintube "$@"
LAUNCH
chmod 0755 "$STAGE/usr/bin/orin-tube"

# 3 · desktop entry, AppStream data, icons
cp "$ROOT/packaging/rpm/dev.orin.orintube.desktop" \
   "$STAGE/usr/share/applications/dev.orin.orintube.desktop"
cp "$ROOT/packaging/rpm/dev.orin.orintube.metainfo.xml" \
   "$STAGE/usr/share/metainfo/dev.orin.orintube.metainfo.xml"
for size in 256 512; do
  install -D -m 0644 "$ROOT/packaging/rpm/orin-icon-$size.png" \
    "$STAGE/usr/share/icons/hicolor/${size}x${size}/apps/dev.orin.orintube.png"
done

# 4 · docs and licence
cp "$ROOT/README.md" "$STAGE/usr/share/doc/orin-tube/README.md"
cp "$ROOT/LICENSE" "$STAGE/usr/share/doc/orin-tube/LICENSE"
gzip -9n -c "$ROOT/packaging/debian/copyright" > /dev/null # keep the source file plain
cp "$ROOT/packaging/debian/copyright" "$STAGE/usr/share/doc/orin-tube/copyright"

# 5 · control + maintainer scripts
sed -e "s/^Version: .*/Version: $VERSION/" \
    -e "s/^Architecture: .*/Architecture: $ARCH/" \
    "$ROOT/packaging/debian/control" > "$STAGE/DEBIAN/control"
cp "$ROOT/packaging/debian/postinst" "$ROOT/packaging/debian/postrm" "$STAGE/DEBIAN/"
chmod 0755 "$STAGE/DEBIAN/postinst" "$STAGE/DEBIAN/postrm"

# 6 · permissions: root-owned, no symlinks pointing outside the package
# Ownership inside the archive comes from `dpkg-deb --root-owner-group`; this
# chown is only for the staging tree, so an unprivileged build host must not fail
# here (it cannot chown to root without being root, and does not need to).
chown -R 0:0 "$STAGE" 2>/dev/null || true
find "$STAGE" -type d -exec chmod 0755 {} +
find "$STAGE" -type f -exec chmod 0644 {} +
chmod 0755 "$STAGE/usr/lib/orin-tube/orintube" "$STAGE/usr/bin/orin-tube"
chmod 0755 "$STAGE/DEBIAN/postinst" "$STAGE/DEBIAN/postrm"

mkdir -p "$OUT"
DEB="$OUT/orin-tube_${VERSION}_${ARCH}.deb"
dpkg-deb --build --root-owner-group "$STAGE" "$DEB" >/dev/null
echo "built: $DEB"
dpkg-deb --info "$DEB" | sed -n '1,12p'
