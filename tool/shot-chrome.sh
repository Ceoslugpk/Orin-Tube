#!/usr/bin/env bash
# Screenshot the player *with its control bar visible*.
#
# The smoke harness photographs whatever is on screen after a settle, and the
# chrome fades out when the pointer is idle — so the one thing a player is judged
# on was never in the picture. This parks the pointer over the video, which is
# what a person does, and takes the shot.
#
#   tool/shot-chrome.sh                     # → screenshots/chrome.png
#   BIN=/usr/bin/orin-tube tool/shot-chrome.sh
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BUNDLE=${BUNDLE:-$ROOT/build/linux/x64/release/bundle}
BIN=${BIN:-$BUNDLE/orintube}
OUT=${OUT:-$ROOT/screenshots/chrome.png}
DISP=${DISP:-:93}
VID=${VID:-dQw4w9WgXcQ}

command -v Xvfb >/dev/null || { echo "need Xvfb"; exit 2; }
command -v import >/dev/null || { echo "need imagemagick"; exit 2; }
[ -x "$BIN" ] || { echo "no binary at $BIN"; exit 2; }

Xvfb "$DISP" -screen 0 1400x900x24 -nolisten tcp >/dev/null 2>&1 &
XVFB_PID=$!
APP_PID=
cleanup() {
  [ -n "$APP_PID" ] && kill "$APP_PID" 2>/dev/null
  kill "$XVFB_PID" 2>/dev/null
}
trap cleanup EXIT
for _ in $(seq 50); do xdotool getdisplaygeometry --display "$DISP" >/dev/null 2>&1 && break; sleep 0.2; done
export DISPLAY=$DISP
export GDK_BACKEND=x11

"$BIN" "https://www.youtube.com/watch?v=$VID" >/tmp/chrome.log 2>&1 &
APP_PID=$!
sleep 12

# Pointer into the middle of the player: the chrome reveals on pointer move.
xdotool mousemove 500 300
sleep 1
xdotool mousemove 505 305
sleep 2

import -window root "$OUT"
echo "wrote $OUT"
