#!/usr/bin/env bash
# Round-26 screenshots: the five things this round changed.
#
#   tool/shots-round26.sh              # → screenshots/round26/
#
# 1. Home, photographed while thumbnails are still in flight: the one grey
#    placeholder, the same on every card.
# 2. The player with its chrome up: the name lives in the header row above the
#    picture, not inside it.
# 3. The same player at full screen: the picture takes the whole surface and the
#    control bar is still there after the pointer goes idle.
# 4. The mini player parked over Home, fully on screen.
# 5. Library: one screen, its own section rail beside the app rail.
#
# Everything after the first shot happens in one app instance, and the video is
# opened by clicking a card rather than by launch URL: with a deep link the
# player is the first route, and the shell's key handler — which is what `f` and
# `i` go through — is not above it.
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BUNDLE=${BUNDLE:-$ROOT/build/linux/x64/release/bundle}
BIN=${BIN:-$BUNDLE/orintube}
OUT=${OUT:-$ROOT/screenshots/round26}
DISP=${DISP:-:94}

command -v Xvfb >/dev/null || { echo "need Xvfb"; exit 2; }
command -v import >/dev/null || { echo "need imagemagick"; exit 2; }
[ -x "$BIN" ] || { echo "no binary at $BIN — run: flutter build linux --release"; exit 2; }
mkdir -p "$OUT"

# A throwaway HOME, reminder already dismissed: the panel is a modal, and a
# photograph of the first-run panel is a photograph of nothing this round did.
HOME=$(mktemp -d)
export HOME
mkdir -p "$HOME/.local/share/dev.orin.orintube"
printf '{"settings":{"showReminder":false}}' \
  >"$HOME/.local/share/dev.orin.orintube/library.json"

Xvfb "$DISP" -screen 0 1400x900x24 -nolisten tcp >/dev/null 2>&1 &
XVFB_PID=$!
APP_PID=
cleanup() {
  [ -n "$APP_PID" ] && kill "$APP_PID" 2>/dev/null
  kill "$XVFB_PID" 2>/dev/null
}
trap cleanup EXIT
for _ in $(seq 50); do
  xdotool getdisplaygeometry --display "$DISP" >/dev/null 2>&1 && break
  sleep 0.2
done
export DISPLAY=$DISP GDK_BACKEND=x11

"$BIN" >/tmp/r26.log 2>&1 &
APP_PID=$!
for _ in $(seq 90); do
  [ -n "$(xdotool search --onlyvisible --class orintube 2>/dev/null)" ] && break
  sleep 0.25
done

# 1 — the grey placeholder frame.
#
# Two conditions, checked per frame: the page is painted (real contrast), and the
# thumbnail band is unsaturated (grey, no picture in it yet). The first frame
# that satisfies both is the one the report is about.
GREY_BAND=300x170+358+236
for _ in $(seq 40); do
  import -window root /tmp/r26-probe.png 2>/dev/null
  sd=$(convert /tmp/r26-probe.png -colorspace Gray -format '%[fx:standard_deviation]' info: 2>/dev/null)
  sat=$(convert /tmp/r26-probe.png -crop $GREY_BAND +repage -colorspace HSL \
    -channel G -separate -format '%[fx:mean]' info: 2>/dev/null)
  if [ -n "$sd" ] && [ -n "$sat" ] &&
    awk "BEGIN{exit !($sd > 0.02 && $sat < 0.20)}"; then
    cp /tmp/r26-probe.png "$OUT/01-home-grey-placeholders.png"
    echo "wrote $OUT/01-home-grey-placeholders.png  (contrast $sd, saturation $sat)"
    break
  fi
  sleep 0.2
done
[ -f "$OUT/01-home-grey-placeholders.png" ] ||
  echo "no grey-placeholder frame this run — thumbnails beat the camera"

sleep 4   # let the feed finish arriving before the card is clicked

# 5 — Library, the one with the rail. Photographed before playback: the rail is
# a shell page's furniture, and a floating card over Home is a different shot.
xdotool mousemove 228 278; sleep 0.8; xdotool click 1
sleep 4
import -window root "$OUT/05-library-with-sidebar.png"
echo "wrote $OUT/05-library-with-sidebar.png"
xdotool mousemove 228 165; sleep 0.8; xdotool click 1
sleep 3

# A card in the second row: the first row of a "For you" feed is often live, and
# a live stream in a headless box has no audio device to play through.
xdotool mousemove 506 560; sleep 0.6; xdotool click 1
sleep 14
xdotool mousemove 500 300; sleep 0.5; xdotool mousemove 505 305; sleep 2

# 2 — the player with its chrome up and no name inside the picture.
import -window root "$OUT/02-watch-no-title-in-player.png"
echo "wrote $OUT/02-watch-no-title-in-player.png"

# 3 — full screen. The bar must survive the idle timer, so the pointer is parked
# and the camera waits past it.
xdotool key --clearmodifiers f
sleep 4
xdotool mousemove 700 860; sleep 0.5; xdotool mousemove 705 865; sleep 3
import -window root "$OUT/03-fullscreen-fills-display.png"
echo "wrote $OUT/03-fullscreen-fills-display.png"
xdotool key --clearmodifiers f
sleep 2

# 4 — the card, in its corner, over Home.
xdotool mousemove 640 420; sleep 0.5
xdotool key --clearmodifiers i
sleep 4
import -window root "$OUT/04-mini-player-on-screen.png"
echo "wrote $OUT/04-mini-player-on-screen.png"

# The card is stopped before the run ends: a lingering window from a killed
# process is what the next screen would be photographed over.
xdotool mousemove 1118 688; sleep 0.4; xdotool click 1
sleep 2
kill "$APP_PID" 2>/dev/null
echo done
