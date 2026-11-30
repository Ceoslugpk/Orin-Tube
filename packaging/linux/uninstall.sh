#!/usr/bin/env bash
# Removes Orin Tube completely: the package, the bundle it left behind, the
# launcher, the desktop entry, the icons — and, unless you ask it not to, the
# data the app wrote into your home directory.
#
#   packaging/linux/uninstall.sh              # ask, then remove everything
#   packaging/linux/uninstall.sh --dry-run    # print what would go, touch nothing
#   packaging/linux/uninstall.sh --keep-data   # package only, keep subscriptions
#   packaging/linux/uninstall.sh --yes         # no prompts (for scripts)
#   packaging/linux/uninstall.sh --find        # list candidates, delete nothing
#
# Downloaded *videos* are never deleted here: they live in your Downloads folder
# (or wherever Settings points), and a file you asked for is your file. The
# script counts them so you know they are still there.
set -euo pipefail

ASSUME_YES=0
DRY=0
KEEP_DATA=0
FIND=0
for arg in "$@"; do
  case "$arg" in
    --yes|-y) ASSUME_YES=1 ;;
    --dry-run|-n) DRY=1 ;;
    --keep-data) KEEP_DATA=1 ;;
    --find) FIND=1 ;;
    -h|--help) sed -n '2,15p' "${BASH_SOURCE[0]}"; exit 0 ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done

# The app id is the single source for every path below.
APP_ID="dev.orin.orintube"
DATA_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/$APP_ID"
LEGACY_DATA_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/orintube"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/$APP_ID"
CACHE_DIRS=("${XDG_CACHE_HOME:-$HOME/.cache}/$APP_ID" "${XDG_CACHE_HOME:-$HOME/.cache}/orintube")
FLATPAK_DATA="$HOME/.var/app/$APP_ID"
BUNDLES=(/usr/lib64/orin-tube /usr/lib/orin-tube /opt/orin-tube)
LAUNCHERS=(/usr/bin/orin-tube /usr/local/bin/orin-tube /usr/bin/orintube /usr/local/bin/orintube)
DESKTOP_FILES=(/usr/share/applications/$APP_ID.desktop "$HOME/.local/share/applications/$APP_ID.desktop")
METAINFO=(/usr/share/metainfo/$APP_ID.metainfo.xml)
ICONS=(/usr/share/icons/hicolor/256x256/apps/$APP_ID.png /usr/share/icons/hicolor/512x512/apps/$APP_ID.png "$HOME/.local/share/icons/hicolor/256x256/apps/$APP_ID.png" "$HOME/.local/share/icons/hicolor/512x512/apps/$APP_ID.png")

say() { printf '%s\n' "$*"; }
run() {
  if [ "$DRY" = 1 ]; then say "  would run: $*"; else "$@"; fi
}
# /usr/share is root-owned; the home directory is not. One helper, so the list of
# paths above does not have to repeat "sudo" per entry and get it wrong.
rmpath() {
  case "$1" in
    /usr/*|/opt/*|/etc/*) run sudo rm -rf "$1" ;;
    *) run rm -rf "$1" ;;
  esac
}
confirm() {
  [ "$ASSUME_YES" = 1 ] && return 0
  # A dry run has nothing to decide, and asking in one fails under a pipe
  # (`/dev/tty: No such device or address`), which turned "show me the plan" into
  # "keep everything".
  [ "$DRY" = 1 ] && return 0
  printf '%s [y/N] ' "$1"
  read -r reply </dev/tty || return 1
  case "$reply" in y|Y|yes|YES) return 0 ;; *) return 1 ;; esac
}

say "Orin Tube — uninstall$([ "$DRY" = 1 ] && echo ' (dry run)')"
say ""

# ── 1. which packaging ────────────────────────────────────────────────────────
# Both databases are queried, not one. A machine can hold the RPM *and* the .deb
# (people try one, then the other), and an old RPM registration can outlive the
# files it owns — asking only "is this rpm or deb?" picked the wrong remover and
# left the other registration behind, which is exactly the kind of leftovers this
# script exists to prevent.
FOUND_PKG=0
if command -v rpm >/dev/null 2>&1 && rpm -q orin-tube >/dev/null 2>&1; then
  FOUND_PKG=1
  say "Found: RPM package  $(rpm -q orin-tube)"
  # Normal erase first (it runs scriptlets, removes cleanly); --nodeps only as a
  # fallback for a registration whose dependencies have already gone. Either way
  # this step must not abort the rest of the cleanup.
  if [ "$DRY" = 1 ]; then
    say "  would run: sudo rpm -e orin-tube"
  else
    sudo rpm -e orin-tube 2>/dev/null || sudo rpm -e --nodeps orin-tube 2>/dev/null || true
  fi
fi
if command -v dpkg >/dev/null 2>&1 && dpkg -s orin-tube >/dev/null 2>&1; then
  FOUND_PKG=1
  say "Found: Debian package  $(dpkg-query -W -f='${Version}' orin-tube 2>/dev/null)"
  # purge, not remove: 'remove' leaves /etc conffiles behind and the label
  # "not installed" while the leftovers are still there.
  if [ "$DRY" = 1 ]; then
    say "  would run: sudo apt-get purge -y orin-tube"
  else
    sudo apt-get purge -y orin-tube 2>/dev/null || sudo dpkg -P orin-tube 2>/dev/null || true
    sudo apt-get autoremove -y 2>/dev/null || true
  fi
fi
if command -v flatpak >/dev/null 2>&1 && flatpak list --app 2>/dev/null | grep -q "$APP_ID"; then
  FOUND_PKG=1
  say "Found: Flatpak $APP_ID"
  run flatpak uninstall -y "$APP_ID"
  run flatpak uninstall --unused -y
fi
if [ "$FOUND_PKG" = 0 ]; then
  say "No rpm, deb or flatpak package found — looking for a manual install."
fi

# ── 2. anything the package manager did not own ───────────────────────────────
say ""
say "Bundle and launcher:"
for b in "${BUNDLES[@]}"; do
  [ -e "$b" ] && { say "  $b"; rmpath "$b"; }
done
for l in "${LAUNCHERS[@]}"; do
  [ -e "$l" ] && { say "  $l"; rmpath "$l"; }
done
for f in "${DESKTOP_FILES[@]}" "${METAINFO[@]}" "${ICONS[@]}"; do
  [ -e "$f" ] && { say "  $f"; rmpath "$f"; }
done
if [ -d /usr/lib64/orin-tube ] || [ -d /usr/lib/orin-tube ] || [ -d /opt/orin-tube ]; then
  run sudo update-desktop-database /usr/share/applications 2>/dev/null || true
  run sudo gtk-update-icon-cache -f -t /usr/share/icons/hicolor 2>/dev/null || true
fi

# ── 3. your data ─────────────────────────────────────────────────────────────
if [ "$KEEP_DATA" = 1 ]; then
  say ""
  say "Keeping your data (--keep-data). Subscriptions and history stay in:"
  say "  $DATA_DIR"
else
  say ""
  say "Your data (subscriptions, history, queue, settings, cookies):"
  for d in "$DATA_DIR" "$LEGACY_DATA_DIR" "$CONFIG_DIR" "${CACHE_DIRS[@]}" "$FLATPAK_DATA"; do
    [ -e "$d" ] || continue
    say "  $d  ($(du -sh "$d" 2>/dev/null | cut -f1))"
    if confirm "Delete $d?"; then
      run rm -rf "$d"
    else
      say "  kept."
    fi
  done
fi

# ── 4. downloaded videos ─────────────────────────────────────────────────────
DL_DIR="$(xdg-user-dir DOWNLOAD 2>/dev/null || true)"
[ -n "$DL_DIR" ] && [ -d "$DL_DIR" ] || DL_DIR="$HOME/Downloads"
if [ -d "$DL_DIR" ]; then
  n=$(find "$DL_DIR" -maxdepth 2 -type f \( -name '*.mp4' -o -name '*.m4a' -o -name '*.webm' \) 2>/dev/null | wc -l)
  [ "$n" -gt 0 ] && say ""
  [ "$n" -gt 0 ] && say "Left alone: $n video/audio file(s) in $DL_DIR — your downloads are yours."
fi

# ── 4b. anything else with the name in it ─────────────────────────────────────
if [ "$FIND" = 1 ]; then
  say ""
  say "Anything else that looks like this app (nothing is deleted by --find):"
  hits=$( { find "$HOME" -maxdepth 4 \( -iname '*orin*tube*' -o -iname 'orintube*' \) \
              -not -path '*/.cache/*' -not -name 'uninstall-orin-tube.sh' 2>/dev/null
            find /opt /usr/local -maxdepth 4 \( -iname '*orin*tube*' -o -iname 'orintube*' \) 2>/dev/null
          } | sort -u )
  if [ -n "$hits" ]; then say "$hits"; else say "  nothing found."; fi
  say ""
  say "Downloaded videos are not listed: they are ordinary files in your Downloads folder."
fi

# ── 5. prove it ──────────────────────────────────────────────────────────────
if [ "$DRY" = 0 ]; then
  say ""
  say "Leftovers:"
  found=0
  for p in orin-tube orintube; do
    command -v "$p" >/dev/null 2>&1 && { say "  still on PATH: $p"; found=1; }
  done
  for b in "${BUNDLES[@]}"; do [ -e "$b" ] && { say "  still there: $b"; found=1; }; done
  command -v rpm >/dev/null 2>&1 && rpm -q orin-tube >/dev/null 2>&1 &&
    { say "  still registered with rpm: $(rpm -q orin-tube)"; found=1; }
  command -v dpkg >/dev/null 2>&1 && dpkg -s orin-tube >/dev/null 2>&1 &&
    { say "  still registered with dpkg"; found=1; }
  [ -e "$DATA_DIR" ] && { say "  data kept: $DATA_DIR"; found=1; }
  [ "$found" = 0 ] && say "  none."
  say ""
  say "Done."
fi
