#!/usr/bin/env bash
# Put back everything that is generated rather than written.
#
#   tool/restore.sh
#
# The icon sets, the splash bitmaps and the launch drawables are produced by
# `tool/make_icons.py` from one master PNG. That is deliberate: the master is the
# only copy of the artwork, and the sixty files built from it are rebuildable.
#
# It also matters practically. This workspace has lost generated binaries more
# than once (a reset took the whole `drawable-*dpi` tree and `assets/brand` with
# it), and a missing `orin_splash_icon.png` is an aapt2 failure 46 seconds into a
# build. So: run this first, then the two checkers.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO"

MASTER=assets/brand/orin_mark.png
SOURCE=/home/user/logo-candidates/orin-mark.png

if [ ! -f "$MASTER" ]; then
  if [ -f "$SOURCE" ]; then
    echo "$MASTER is missing — trimming it back out of $SOURCE"
    mkdir -p assets/brand
    python3 - "$SOURCE" "$MASTER" <<'PY'
import sys
from PIL import Image
src, dest = sys.argv[1], sys.argv[2]
im = Image.open(src).convert("RGBA")
im.crop(im.getbbox()).save(dest, "PNG", optimize=True)
print(f"  wrote {dest} {Image.open(dest).size}")
PY
  else
    echo "no master at $MASTER and no $SOURCE to rebuild it from" >&2
    exit 1
  fi
fi

chmod +x tool/*.sh   # executable bits do not always survive a workspace reset

python3 tool/make_icons.py | tail -3
python3 tool/check_android_res.py | tail -1

# The round-29 fix, as an invariant rather than a memory: this workspace has
# reverted that file once already, and a reverted file is a build that fails.
BAD=$(grep -nE 'SEMANTIC_ACTION_(PLAY|PAUSE|SKIP_TO_NEXT|SKIP_TO_PREVIOUS)' \
  android/app/src/main/kotlin/dev/orin/orintube/OrinMediaSession.kt \
  | grep -v '^\s*[0-9]*:\s*\*' || true)
if [ -n "$BAD" ]; then
  echo "OrinMediaSession.kt has invented semantic actions again:" >&2
  echo "$BAD" >&2
  exit 1
fi
if ! grep -q 'setSmallIcon(R.drawable.ic_stat_orin)' \
  android/app/src/main/kotlin/dev/orin/orintube/OrinMediaSession.kt; then
  echo "OrinMediaSession.kt lost its dedicated status icon" >&2
  exit 1
fi
echo "media session: OK"
echo
echo "next:"
echo "  tool/check_kotlin.sh [android.jar]   # if a platform jar is present"
echo "  flutter analyze lib && flutter test  # if the SDK is present"
