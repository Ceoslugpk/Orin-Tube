#!/usr/bin/env bash
# Headless smoke harness for the Linux build.
#
#   tool/smoke-linux.sh                                   # the dev bundle
#   BUNDLE=/usr/lib64/orin-tube tool/smoke-linux.sh       # the installed package
#   SMOKE=watch,search tool/smoke-linux.sh                # only some cases
#   KEEP=1 tool/smoke-linux.sh                            # keep the PNGs (default: keep)
#
# Boots the real binary on a private Xvfb display, waits for the window to map,
# screenshots every screen, and fails when a screen is blank or uniform. That is
# the class of bug `flutter test` cannot see: a page that renders, throws while
# laying out nothing, and paints a flat background — which looks like success to
# every widget test in the suite and like a broken app to a person.
#
# Exits non-zero if the app dies, no window appears, or any frame is flat.
#
# Requires: Xvfb, imagemagick (`import`, `convert`), xdotool (only for clicks).
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BUNDLE=${BUNDLE:-$ROOT/build/linux/x64/release/bundle}
BIN=${BIN:-$BUNDLE/orintube}
OUT=${OUT:-$ROOT/screenshots/smoke}
DISP=${DISP:-:91}
SETTLE=${SETTLE:-9}     # seconds per screen: first frame + one network round trip
FLAT=${FLAT:-0.02}      # stddev (0..1, greyscale) below which a frame is "flat"
SMOKE=${SMOKE:-}

VID=dQw4w9WgXcQ          # a video that has existed for longer than this app will
CH=UCuAXFkgsw1L7xaCfnd5JJOw   # Rick Astley — a channel that exists; the old id answered "This channel does not exist."

# name | argv | clicks (window fractions "x,y" — clicked in order, one settle each)
CASES=$(cat <<EOF
home||
watch|https://www.youtube.com/watch?v=$VID|
search|orintube://search?q=music|
channel|https://www.youtube.com/channel/$CH|
playlist|https://www.youtube.com/playlist?list=PLFgquLnL59alCl_2TQvOiD5Vgm1hCaGSI|
shorts|https://www.youtube.com/shorts/$VID|
nav-trends||0.10,0.206
nav-library||0.10,0.279
settings||0.928,0.040
account-popover||0.974,0.040
EOF
)

fail=0
note() { printf '%s\n' "$*"; }
bad()  { fail=$((fail+1)); printf 'SMOKE FAIL: %s\n' "$*"; }

command -v Xvfb >/dev/null || { echo "need Xvfb"; exit 2; }
command -v import >/dev/null || { echo "need imagemagick"; exit 2; }
[ -x "$BIN" ] || { echo "no binary at $BIN — run: flutter build linux --release"; exit 2; }
mkdir -p "$OUT"

# ── a HOME that is already past the first-run reminder ──────────────────────
# The reminder is a modal: its barrier eats the first click of every click case,
# so `nav-library` photographed the dialog and passed (the hover highlight
# changed the frame). A throwaway HOME with the reminder dismissed makes the
# clicks land where the case means them to. Override with SMOKE_HOME=/some/dir.
if [ -z "${SMOKE_HOME:-}" ]; then
  SMOKE_HOME=$(mktemp -d)
fi
export HOME=$SMOKE_HOME
mkdir -p "$HOME/.local/share/dev.orin.orintube"
printf '{"settings":{"showReminder":false}}' \
  >"$HOME/.local/share/dev.orin.orintube/library.json"

# ── display ──────────────────────────────────────────────────────────────────
Xvfb "$DISP" -screen 0 1400x900x24 -nolisten tcp >/dev/null 2>&1 &
XVFB_PID=$!
trap 'kill "$XVFB_PID" 2>/dev/null' EXIT
for _ in $(seq 50); do xdotool getdisplaygeometry --display "$DISP" >/dev/null 2>&1 && break; sleep 0.2; done
export DISPLAY=$DISP

# A frame is "not flat" when it has real variation. Threshold picked so the flat
# charcoal of an empty page fails and a real page (cards, thumbnails, text) does
# not: a rendered home screen sits around 0.15, a blank one at ~0.00.
stddev() { convert "$1" -colorspace Gray -format '%[fx:standard_deviation]' info: 2>/dev/null; }

window_id() { xdotool search --onlyvisible --class "$1" 2>/dev/null | tail -1; }

# Did the screen change? RMSE 0..1; a threshold well below any real navigation
# (a tab switch repaints most of the page — >0.05) and well above cursor jitter.
changed() {
  local rmse
  rmse=$(compare -metric RMSE "$1" "$2" null: 2>&1 | sed 's/.*(\(.*\))/\1/')
  awk "BEGIN{exit !($rmse > 0.01)}"
}

run_case() {
  local name=$1 args=$2 clicks=$3 shot log wid pid i
  shot=$OUT/$name.png
  log=$OUT/$name.log
  rm -f "$shot"
  # shellcheck disable=SC2086
  "$BIN" $args >"$log" 2>&1 &
  pid=$!
  wid=""
  for i in $(seq 120); do
    wid=$(window_id orintube)
    [ -n "$wid" ] && break
    kill -0 "$pid" 2>/dev/null || break
    sleep 0.25
  done
  if ! kill -0 "$pid" 2>/dev/null; then
    bad "$name — process died before the window mapped (see $log)"
    tail -5 "$log" | sed 's/^/    /'
    return
  fi
  if [ -z "$wid" ]; then
    bad "$name — no window mapped in 30s"
    kill "$pid" 2>/dev/null
    return
  fi
  sleep "$SETTLE"
  local before=$OUT/.$name-before.png
  if [ -n "$clicks" ]; then
    import -window root "$before" 2>/dev/null
    local gx gy w h
    read -r gx gy w h <<<"$(xdotool getwindowgeometry --shell "$wid" |
      awk -F= '/^X=/{x=$2}/^Y=/{y=$2}/^WIDTH=/{w=$2}/^HEIGHT=/{h=$2}END{print x,y,w,h}')"
    local step
    for step in ${clicks//;/ }; do
      # XTEST, not `--window`: a synthetic XSendEvent goes into the void, GTK
      # never delivers it, and the harness then photographs a screen it never
      # actually clicked. Move the real pointer instead.
      local px py
      px=$(awk "BEGIN{printf \"%d\", $gx + $w * ${step%,*}}")
      py=$(awk "BEGIN{printf \"%d\", $gy + $h * ${step#*,}}")
      if ! xdotool mousemove "$px" "$py" 2>/dev/null; then
        bad "$name — could not move the pointer to $px,$py"
        return
      fi
      sleep 0.3
      xdotool click 1 2>/dev/null
      sleep "$SETTLE"
    done
  fi
  kill -0 "$pid" 2>/dev/null || { bad "$name — process died while on screen (see $log)"; return; }
  if ! import -window root "$shot" 2>/dev/null; then
    bad "$name — screenshot failed"
  else
    local sd
    sd=$(stddev "$shot")
    if [ -z "$sd" ]; then
      bad "$name — could not measure $shot"
    elif awk "BEGIN{exit !($sd < $FLAT)}"; then
      bad "$name — FLAT frame (stddev $sd): rendered nothing"
    elif [ -n "$clicks" ] && ! changed "$before" "$shot"; then
      bad "$name — clicks changed nothing: the tap did not reach the app"
    else
      note "  ok  $name  (stddev $sd)"
    fi
  fi
  kill "$pid" 2>/dev/null
  for i in $(seq 20); do kill -0 "$pid" 2>/dev/null || break; sleep 0.1; done
  kill -9 "$pid" 2>/dev/null
  wait "$pid" 2>/dev/null
  # A crash after the frame was captured still counts: this app has aborted
  # once already (the ALSA mixer) in a way a single screenshot would have missed.
  if grep -qiE 'abort|segmentation|Fatal|GLib-ERROR|unhandled exception' "$log"; then
    bad "$name — log reports a fault"
    grep -iE 'abort|segmentation|Fatal|GLib-ERROR|unhandled exception' "$log" | head -3 | sed 's/^/    /'
  fi
}

note "binary : $BIN"
note "display: $DISP (1400x900, no window manager)"
note "shots  : $OUT"
echo
while IFS='|' read -r name args clicks; do
  [ -z "${name// }" ] && continue
  if [ -n "$SMOKE" ] && [[ ",$SMOKE," != *",$name,"* ]]; then continue; fi
  note "→ $name"
  run_case "$name" "$args" "$clicks"
done <<<"$CASES"

echo
if [ "$fail" -eq 0 ]; then
  echo "SMOKE PASS — every screen painted content"
else
  echo "SMOKE FAIL — $fail problem(s); screenshots in $OUT"
fi
exit $((fail > 0))
