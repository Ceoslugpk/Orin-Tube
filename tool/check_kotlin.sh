#!/usr/bin/env bash
# Kotlin gate — the one check `flutter analyze` cannot do.
#
# `flutter analyze` only sees Dart. The two files under android/…/kotlin are
# invisible to it, so a scope or syntax error there survives every local check
# and only surfaces after a full Gradle build. This compiles them on their own
# in about six seconds. It is exactly the gate that would have caught the
# "Only one companion object is allowed per class" mistake before an APK build.
#
# Requirements — all of them already exist on a machine that can build an APK:
#   * kotlinc            on PATH, or set KOTLINC=/path/to/bin/kotlinc
#   * android.jar        $ANDROID_HOME/platforms/android-34/android.jar
#   * flutter.jar        $FLUTTER_ROOT/bin/cache/artifacts/engine/android-arm/flutter.jar
#   * androidx jars      lifecycle-common + lifecycle-runtime (+ annotation, core)
#                        from the Gradle cache, because FlutterActivity
#                        implements androidx.lifecycle.LifecycleOwner
#
# Usage:
#   ./tool/check_kotlin.sh
#   ANDROID_JAR=… FLUTTER_JAR=… KOTLINC=… ./tool/check_kotlin.sh
set -uo pipefail

here="$(cd "$(dirname "$0")/.." && pwd)"
src="$here/android/app/src/main/kotlin/dev/orin/orintube"

KOTLINC="${KOTLINC:-kotlinc}"
ANDROID_JAR="${ANDROID_JAR:-${ANDROID_HOME:-$HOME/Android/Sdk}/platforms/android-34/android.jar}"
FLUTTER_ROOT="${FLUTTER_ROOT:-$(dirname "$(dirname "$(command -v flutter 2>/dev/null || echo /x/flutter)")")}"
FLUTTER_JAR="${FLUTTER_JAR:-$FLUTTER_ROOT/bin/cache/artifacts/engine/android-arm/flutter.jar}"
GRADLE_CACHE="${GRADLE_CACHE:-$HOME/.gradle/caches/modules-2/files-2.1}"

fail() { printf 'check_kotlin: %s\n' "$1" >&2; exit 2; }

command -v "$KOTLINC" >/dev/null 2>&1 || fail "kotlinc not found (set KOTLINC=/path/to/bin/kotlinc)"
[ -f "$ANDROID_JAR" ] || fail "no android.jar at $ANDROID_JAR (set ANDROID_JAR)"
[ -f "$FLUTTER_JAR" ] || fail "no flutter.jar at $FLUTTER_JAR (set FLUTTER_JAR)"

scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT

# androidx ships as jars and AARs; kotlinc reads only jars, so each AAR's
# classes.jar is unpacked into the scratch dir first.
cp="$ANDROID_JAR:$FLUTTER_JAR"
i=0
while IFS= read -r f; do
  case "$f" in
    *.jar) cp="$cp:$f" ;;
    *.aar)
      i=$((i + 1))
      mkdir -p "$scratch/aar$i"
      if unzip -oq "$f" classes.jar -d "$scratch/aar$i" 2>/dev/null; then
        cp="$cp:$scratch/aar$i/classes.jar"
      fi
      ;;
  esac
done < <(
  find "$GRADLE_CACHE" \
    \( -name 'lifecycle-common*.jar' -o -name 'lifecycle-runtime*.aar' \
       -o -name 'annotation*.jar' -o -name 'core-*.aar' \
       -o -name 'collection*.jar' -o -name 'versionedparcelable*.aar' \) \
    2>/dev/null | grep -v -- '-sources' | head -20
)

"$KOTLINC" -classpath "$cp" -d "$scratch/out" "$src"/*.kt
status=$?

if [ "$status" -eq 0 ]; then
  echo "check_kotlin: clean"
else
  echo "check_kotlin: FAILED"
fi
exit "$status"
