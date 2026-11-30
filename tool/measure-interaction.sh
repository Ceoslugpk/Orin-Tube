#!/usr/bin/env bash
# Measure what the user feels: click the theme toggle in the header, and the
# gear, in the *release* binary, and read what the app reports.
#
#   tool/measure-interaction.sh                # dev bundle
#   BIN=/usr/bin/orin-tube tool/measure-interaction.sh
#
# The app prints `theme: N frames, X ms` per completed palette transition
# (lib/design/tokens.dart). This script collects those lines plus the time from
# the click to the next painted frame, so "laggy" and "took a few seconds"
# become numbers instead of adjectives.
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BUNDLE=${BUNDLE:-$ROOT/build/linux/x64/release/bundle}
BIN=${BIN:-$BUNDLE/orintube}
DISP=${DISP:-:95}
LOG=${LOG:-/tmp/measure.log}
WAIT=${WAIT:-9}

command -v Xvfb >/dev/null || { echo "need Xvfb"; exit 2; }
[ -x "$BIN" ] || { echo "no binary at $BIN"; exit 2; }

Xvfb "$DISP" -screen 0 1400x900x24 -nolisten tcp >/dev/null 2>&1 &
XVFB_PID=$!
trap 'kill "$XVFB_PID" 2>/dev/null' EXIT
for _ in $(seq 50); do xdotool getdisplaygeometry --display "$DISP" >/dev/null 2>&1 && break; sleep 0.2; done
export DISPLAY=$DISP

"$BIN" >"$LOG" 2>&1 &
APP=$!
trap 'kill $APP 2>/dev/null; kill "$XVFB_PID" 2>/dev/null' EXIT

for _ in $(seq 90); do
  xdotool search --name "Orin" >/dev/null 2>&1 && break
  sleep 0.5
done
sleep "$WAIT"

click() { # x y
  xdotool mousemove "$1" "$2" click 1
}

say() { printf '\n== %s\n' "$*"; }

say "theme: dark -> light (moon button in the header)"
click 1150 124
sleep 3

say "theme: light -> dark"
click 1150 124
sleep 3

say "accent: open settings, pick a colour"
click 1269 124          # gear
sleep 4
click 220 360           # first accent swatch row (Mono->Aurora is the 2nd circle)
sleep 3

say "open settings from the previous screen (cold-ish)"
kill $APP 2>/dev/null
wait $APP 2>/dev/null
"$BIN" >>"$LOG" 2>&1 &
APP=$!
for _ in $(seq 90); do xdotool search --name "Orin" >/dev/null 2>&1 && break; sleep 0.5; done
sleep "$WAIT"
T0=$(date +%s%N)
click 1269 124
sleep 5
T1=$(date +%s%N)
printf 'click->settled: %s ms\n' $(( (T1 - T0) / 1000000 ))

say "app log (theme transitions + any stderr)"
grep -E "theme:|ms/frame|frame: build|Exception|Error" "$LOG" | tail -24 || true
