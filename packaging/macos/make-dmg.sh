#!/usr/bin/env bash
# Builds a distributable .dmg from the macOS release bundle.
#
# Source only: needs Xcode + `flutter build macos --release`, neither of which
# exists in the sandbox this was written in. The script is `bash -n` clean and
# every step is one that can be re-run.
#
#   bash packaging/macos/make-dmg.sh [version]
set -euo pipefail

VERSION="${1:-$(sed -n 's/^version: *\([0-9.]*\).*/\1/p' pubspec.yaml)}"
APP="build/macos/Build/Products/Release/orintube.app"
OUT="build/macos/OrinTube-${VERSION}.dmg"
STAGE="build/macos/dmg-stage"

[[ -d "$APP" ]] || { echo "no release bundle at $APP — run: flutter build macos --release" >&2; exit 1; }

rm -rf "$STAGE" "$OUT"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
# The drop target every macOS disk image has.
ln -s /Applications "$STAGE/Applications"

# Sign before packing: a dmg is a zip of the bundle, and a bundle signed after
# its dmg is built is unsigned as far as Gatekeeper is concerned.
if [[ -n "${CODESIGN_IDENTITY:-}" ]]; then
  codesign --deep --force --options runtime \
    --sign "$CODESIGN_IDENTITY" "$STAGE/orintube.app"
  echo "signed with $CODESIGN_IDENTITY"
else
  echo "CODESIGN_IDENTITY unset: the dmg will be ad-hoc signed (Gatekeeper will warn)"
  codesign --deep --force --sign - "$STAGE/orintube.app"
fi

hdiutil create -volname "Orin Tube" -srcfolder "$STAGE" -ov -format UDZO "$OUT"

if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  xcrun notarytool submit "$OUT" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$OUT"
  echo "notarised and stapled"
else
  echo "NOTARY_PROFILE unset: skipping notarisation"
fi

echo "wrote $OUT"
