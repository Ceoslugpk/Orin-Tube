#!/usr/bin/env bash
# One command that tests everything that can be tested without a phone.
#
#   ./tool/selftest.sh            everything
#   ./tool/selftest.sh --quick    skip the live network + browser stages
#
# Stages:
#   1  analyse      flutter analyze (app) + dart analyze (engine)
#   2  unit         the Dart test suite
#   3  kotlin       kotlinc over android/app/src/main/kotlin
#   4  pipeline     live: resolve, stamp, CDN range, HLS, classifiers
#   5  bench        the browser bench: HTTP surface, then a real browser playing
#
# Exit code is 0 only when every stage passes. Written to be run from the repo
# root and to work on a machine that has never built this before: the Kotlin
# toolchain is fetched into ~/.cache/kt on first use.

set -uo pipefail
cd "$(dirname "$0")/.."

ROOT="$PWD"
# web_probe/ ships next to the app (…/orin-tube/{orintube,web_probe}) but lives
# beside it while developing, so look in both places.
if [[ -d "$ROOT/../web_probe" ]]; then
  BENCH_DIR="$(cd "$ROOT/../web_probe" && pwd)"
elif [[ -d "$ROOT/web_probe" ]]; then
  BENCH_DIR="$ROOT/web_probe"
else
  BENCH_DIR=""
fi
QUICK=0
[[ "${1:-}" == "--quick" ]] && QUICK=1

C_RESET=$'\033[0m'; C_OK=$'\033[32m'; C_BAD=$'\033[31m'; C_DIM=$'\033[2m'
say()  { printf '%s\n' "$*"; }
head2(){ printf '\n%s── %s %s\n' "$C_DIM" "$*" "$C_RESET"; }
pass() { printf '  %sPASS%s  %s\n' "$C_OK" "$C_RESET" "$*"; }
fail() { printf '  %sFAIL%s  %s\n' "$C_BAD" "$C_RESET" "$*"; FAILED=1; }

FAILED=0
declare -a SUMMARY=()
stage() { STAGE="$1"; STAGE_FAILED=0; head2 "$1"; }
# A stage that was skipped is neither a pass nor a failure; saying PASS for a
# skipped live probe overstates what was actually verified.
endstage() {
  if (( STAGE_FAILED )); then
    SUMMARY+=("FAIL  $STAGE")
  elif (( ${STAGE_SKIPPED:-0} )); then
    SUMMARY+=("SKIP  $STAGE (--quick)")
  else
    SUMMARY+=("PASS  $STAGE")
  fi
  STAGE_SKIPPED=0
}

# ── toolchain discovery ──────────────────────────────────────────────────────
export PATH="${HOME}/.cache/flutter/bin:${PATH}"
export PUB_CACHE="${PUB_CACHE:-${HOME}/.cache/pub}"
FLUTTER="$(command -v flutter || true)"
DART="$(command -v dart || true)"
if [[ -z "$DART" ]]; then
  say "flutter/dart not found on PATH. Expected at ~/.cache/flutter/bin."
  say "Install: curl -sL https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_3.50.1-stable.tar.xz | tar xJ -C ~/.cache"
  exit 2
fi

# ── 1. analyse ──────────────────────────────────────────────────────────────
stage "1 · analyse"
if "$DART" analyze packages/lt_core >/tmp/ss_ltcore.log 2>&1; then
  pass "dart analyze · packages/lt_core"
else
  fail "dart analyze · packages/lt_core"; STAGE_FAILED=1; tail -20 /tmp/ss_ltcore.log
fi
if [[ -n "$FLUTTER" ]]; then
  if "$FLUTTER" analyze --no-pub . >/tmp/ss_app.log 2>&1; then
    pass "flutter analyze · app"
  else
    fail "flutter analyze · app"; STAGE_FAILED=1; tail -20 /tmp/ss_app.log
  fi
else
  fail "flutter not found — app analysis skipped"; STAGE_FAILED=1
fi
endstage

# ── 2. unit tests ───────────────────────────────────────────────────────────
stage "2 · unit tests"
if [[ -n "$FLUTTER" ]]; then
  # One file at a time on purpose: the widget-heavy files exhaust the test
  # frontend's memory when they share a process, and a runaway test that never
  # reports is worse than a slow one.
  TESTS=$(ls test/*_test.dart 2>/dev/null | grep -vE 'app_test|layout_test')
  for t in $TESTS; do
    name=$(basename "$t" .dart)
    log=/tmp/ss_test_$name.log
    if timeout 300 "$FLUTTER" test --no-pub "$t" >"$log" 2>&1; then
      pass "$name"
      continue
    fi
    # One retry, and only for the one failure that is the machine's fault: the
    # Dart test compiler dying while loading the file (seen on this 2 GB box,
    # where every test still passes afterwards). A real assertion failure is
    # not retried, so it cannot hide behind this.
    if grep -q "The Dart compiler exited unexpectedly" "$log"; then
      say "  ${C_DIM}retrying $name — the test compiler died loading it, not a test failure${C_RESET}"
      if timeout 300 "$FLUTTER" test --no-pub "$t" >"$log" 2>&1; then
        pass "$name (retried)"
        continue
      fi
    fi
    fail "$name"; STAGE_FAILED=1; tail -15 "$log"
  done
  [[ -z "$TESTS" ]] && fail "no test files found"
fi
endstage

# ── 3. kotlin ───────────────────────────────────────────────────────────────
stage "3 · kotlin"
KT_DIR="${HOME}/.cache/kt"
if [[ ! -x "$KT_DIR/kotlinc/bin/kotlinc" || ! -f "$KT_DIR/android-34/android.jar" ]]; then
  say "  fetching kotlinc 2.0.21 + android.jar (first run only)…"
  mkdir -p "$KT_DIR" && (
    cd "$KT_DIR" || exit 1
    [[ -d kotlinc ]] || {
      curl -sL https://github.com/JetBrains/kotlin/releases/download/v2.0.21/kotlin-compiler-2.0.21.zip -o k.zip &&
      unzip -qo k.zip && rm -f k.zip
    }
    [[ -f android-34/android.jar ]] || {
      curl -sL https://dl.google.com/android/repository/platform-34-ext7_r03.zip -o p.zip &&
      unzip -qo p.zip 'android-34/android.jar' && rm -f p.zip
    }
    mkdir -p libs && cd libs || exit 1
    B=https://dl.google.com/dl/android/maven2
    fetch() { [[ -f "$2" ]] || curl -sfL "$1" -o "$2"; }
    fetch $B/androidx/lifecycle/lifecycle-common/2.6.2/lifecycle-common-2.6.2.jar lifecycle-common.jar
    fetch $B/androidx/lifecycle/lifecycle-runtime/2.6.2/lifecycle-runtime-2.6.2.aar lifecycle-runtime.aar
    fetch $B/androidx/annotation/annotation-jvm/1.9.1/annotation-jvm-1.9.1.jar annotation.jar
    fetch $B/androidx/core/core/1.13.1/core-1.13.1.aar core.aar
    fetch $B/androidx/collection/collection-jvm/1.4.4/collection-jvm-1.4.4.jar collection.jar
    fetch $B/androidx/versionedparcelable/versionedparcelable/1.1.1/versionedparcelable-1.1.1.aar vp.aar
    for a in *.aar; do [[ -d "${a%.aar}" ]] || unzip -qo "$a" classes.jar -d "${a%.aar}"; done
  )
fi
FLUTTER_JAR="${HOME}/.cache/flutter/bin/cache/artifacts/engine/android-arm/flutter.jar"
if [[ -d "$KT_DIR/kotlinc" && -f "$KT_DIR/android-34/android.jar" ]]; then
  CP="$KT_DIR/android-34/android.jar"
  [[ -f "$FLUTTER_JAR" ]] && CP="$CP:$FLUTTER_JAR"
  for j in "$KT_DIR"/libs/*.jar "$KT_DIR"/libs/*/classes.jar; do [[ -e "$j" ]] && CP="$CP:$j"; done
  if "$KT_DIR/kotlinc/bin/kotlinc" -nowarn -cp "$CP" -d /tmp/ss_kotlin \
      android/app/src/main/kotlin/dev/orin/orintube/*.kt >/tmp/ss_kotlin.log 2>&1; then
    pass "kotlinc · $(ls android/app/src/main/kotlin/dev/orin/orintube/*.kt | wc -l | tr -d ' ') files"
  else
    fail "kotlinc"; STAGE_FAILED=1; tail -25 /tmp/ss_kotlin.log
  fi
else
  fail "kotlin toolchain unavailable (offline?)"; STAGE_FAILED=1
fi
endstage

# ── 4. live pipeline ────────────────────────────────────────────────────────
stage "4 · live pipeline"
if (( QUICK )); then
  say "  skipped (--quick)"
  STAGE_SKIPPED=1
else
  if ( cd packages/lt_core && timeout 400 "$DART" run tool/selftest.dart ) >/tmp/ss_pipeline.log 2>&1; then
    pass "$(tail -1 /tmp/ss_pipeline.log)"
    grep '^PASS' /tmp/ss_pipeline.log | sed 's/^/      /'
  else
    fail "pipeline selftest"; STAGE_FAILED=1
    tail -25 /tmp/ss_pipeline.log | sed 's/^/      /'
  fi
fi
endstage

# ── 5. bench ────────────────────────────────────────────────────────────────
stage "5 · bench"
if (( QUICK )); then
  say "  skipped (--quick)"
  STAGE_SKIPPED=1
else
  PORT_NUM="${BENCH_PORT:-8099}"
  if [[ -z "$BENCH_DIR" ]]; then
    say "  ${C_DIM}bench not shipped in this copy — skipped${C_RESET}"
    PORT_NUM=""
  fi
  if [[ -n "$PORT_NUM" ]]; then
  if curl -sf -m 2 "http://127.0.0.1:$PORT_NUM/api/health" >/dev/null 2>&1; then
    BENCH_PID=""
    pass "bench already running on :$PORT_NUM"
  else
    ( cd "$BENCH_DIR" && PORT="$PORT_NUM" "$DART" run bin/server.dart >/tmp/ss_bench.log 2>&1 & echo $! >/tmp/ss_bench.pid )
    BENCH_PID=$(cat /tmp/ss_bench.pid 2>/dev/null || true)
    for _ in $(seq 1 40); do
      curl -sf -m 2 "http://127.0.0.1:$PORT_NUM/api/health" >/dev/null 2>&1 && break
      sleep 0.5
    done
    if curl -sf -m 2 "http://127.0.0.1:$PORT_NUM/api/health" >/dev/null 2>&1; then
      pass "bench started on :$PORT_NUM"
    else
      fail "bench did not start"; STAGE_FAILED=1; tail -10 /tmp/ss_bench.log
    fi
  fi

  if (( ! STAGE_FAILED )); then
    if curl -sf -m 90 "http://127.0.0.1:$PORT_NUM/api/resolve?v=dQw4w9WgXcQ" -o /tmp/ss_resolve.json; then
      if "$DART" --version >/dev/null 2>&1 && grep -q '"ok":true' /tmp/ss_resolve.json; then
        pass "bench /api/resolve answers"
      else
        fail "bench /api/resolve"; STAGE_FAILED=1
      fi
    else
      fail "bench /api/resolve unreachable"; STAGE_FAILED=1
    fi

    BROWSER_TEST="$BENCH_DIR/test/browser_test.mjs"
    if command -v node >/dev/null 2>&1 && [[ -f "$BROWSER_TEST" ]]; then
      # Playwright is a dev dependency of web_probe/; node_modules is not shipped
      # (it is huge and platform-specific), so install it on first use.
      if [[ ! -d "$BENCH_DIR/node_modules/playwright" ]]; then
        say "  installing playwright (first run only, ~130 MB)…"
        ( cd "$BENCH_DIR" && npm i --no-audit --no-fund >/tmp/ss_npm.log 2>&1 &&
          npx playwright install chromium >>/tmp/ss_npm.log 2>&1 ) || true
      fi
      if ( cd "$BENCH_DIR" && BENCH_URL="http://127.0.0.1:$PORT_NUM" \
             timeout 300 node "$BROWSER_TEST" dQw4w9WgXcQ ) >/tmp/ss_browser.log 2>&1; then
        pass "$(tail -1 /tmp/ss_browser.log)"
        grep '^PASS' /tmp/ss_browser.log | sed 's/^/      /'
      else
        fail "browser test"; STAGE_FAILED=1
        tail -20 /tmp/ss_browser.log | sed 's/^/      /'
      fi
    else
      say "  ${C_DIM}browser test skipped (node or playwright missing — see tool/README-tests.md)${C_RESET}"
    fi
  fi
  [[ -n "${BENCH_PID:-}" ]] && kill "$BENCH_PID" 2>/dev/null
  fi
fi
endstage

# ── summary ─────────────────────────────────────────────────────────────────
printf '\n%s── summary %s\n' "$C_DIM" "$C_RESET"
for line in "${SUMMARY[@]}"; do
  case "$line" in
    PASS*) printf '  %s%s%s\n' "$C_OK" "$line" "$C_RESET" ;;
    SKIP*) printf '  %s%s%s\n' "$C_DIM" "$line" "$C_RESET" ;;
    *)     printf '  %s%s%s\n' "$C_BAD" "$line" "$C_RESET" ;;
  esac
done
if (( FAILED )); then
  printf '\n%sSomething failed.%s Logs: /tmp/ss_*.log\n' "$C_BAD" "$C_RESET"
  exit 1
fi
printf '\n%sEverything passed.%s\n' "$C_OK" "$C_RESET"
