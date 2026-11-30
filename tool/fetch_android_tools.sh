#!/usr/bin/env bash
# Fetch the tools `tool/check_kotlin.sh` needs, into ~/.cache.
#
#   tool/fetch_android_tools.sh
#
# None of this belongs in the repository — 63 MB of `android.jar`, 82 MB of
# kotlinc — and this workspace does not carry installed tools between turns. This
# script is the one-minute way back: it downloads the platform jar, the Kotlin
# compiler and the handful of androidx jars the Flutter embedding's supertypes
# live in, then prints what it put where.
#
# After it: tool/check_kotlin.sh -> kotlin: OK
set -euo pipefail

CACHE="$HOME/.cache"
SDK="${ANDROID_JAR_DIR:-/tmp/sdk/android-36}"
API="${ANDROID_API:-36}"
PLATFORM_ZIP="platform-${API}_r01.zip"

mkdir -p "$CACHE" "$SDK" /tmp/androidx

# ── android.jar ──────────────────────────────────────────────────────────────
if [ ! -f "$SDK/android.jar" ]; then
  echo "android.jar: downloading platform $API"
  curl -fsSL -o "/tmp/$PLATFORM_ZIP" \
    "https://dl.google.com/android/repository/$PLATFORM_ZIP"
  unzip -o -q "/tmp/$PLATFORM_ZIP" '*/android.jar' -d /tmp/sdk-extract
  mv "/tmp/sdk-extract/android-$API/android.jar" "$SDK/android.jar"
  rm -rf "/tmp/$PLATFORM_ZIP" /tmp/sdk-extract
fi

# ── kotlinc ──────────────────────────────────────────────────────────────────
if [ ! -x "$CACHE/kotlinc/bin/kotlinc" ]; then
  echo "kotlinc: downloading 2.1.21"
  curl -fsSL -o "/tmp/kotlin.zip" \
    https://github.com/JetBrains/kotlin/releases/download/v2.1.21/kotlin-compiler-2.1.21.zip
  unzip -q -o "/tmp/kotlin.zip" -d "$CACHE"
  rm -f /tmp/kotlin.zip
fi

# ── androidx, for the embedding's supertypes ─────────────────────────────────
python3 - <<'PY'
import io, urllib.request, zipfile
from pathlib import Path

BASE = "https://dl.google.com/dl/android/maven2"
OUT = Path("/tmp/androidx")
ARTIFACTS = [
    ("androidx/annotation", "annotation-jvm", "1.9.1", "jar"),
    ("androidx/annotation", "annotation-experimental", "1.4.1", "aar"),
    ("androidx/lifecycle", "lifecycle-common-jvm", "2.8.7", "jar"),
    ("androidx/lifecycle", "lifecycle-runtime-android", "2.8.7", "aar"),
    ("androidx/lifecycle", "lifecycle-viewmodel-android", "2.8.7", "aar"),
    ("androidx/lifecycle", "lifecycle-viewmodel-savedstate", "2.8.7", "aar"),
    ("androidx/collection", "collection-jvm", "1.4.5", "jar"),
    ("androidx/core", "core", "1.13.1", "aar"),
    ("androidx/fragment", "fragment", "1.8.5", "aar"),
    ("androidx/activity", "activity", "1.9.3", "aar"),
    ("androidx/savedstate", "savedstate", "1.2.1", "aar"),
    ("androidx/tracing", "tracing", "1.2.0", "aar"),
    ("androidx/window", "window", "1.3.0", "aar"),
    ("androidx/versionedparcelable", "versionedparcelable", "1.1.1", "aar"),
    ("androidx/customview", "customview", "1.1.0", "aar"),
    ("androidx/loader", "loader", "1.1.0", "aar"),
    ("androidx/profileinstaller", "profileinstaller", "1.4.0", "aar"),
]
fetched = 0
for group, artifact, version, ext in ARTIFACTS:
    dest = OUT / f"{artifact}-{version}.jar"
    if dest.exists():
        fetched += 1
        continue
    url = f"{BASE}/{group}/{artifact}/{version}/{artifact}-{version}.{ext}"
    try:
        data = urllib.request.urlopen(url, timeout=60).read()
    except Exception:
        continue
    if ext == "aar":
        with zipfile.ZipFile(io.BytesIO(data)) as zf:
            if "classes.jar" in zf.namelist():
                dest.write_bytes(zf.read("classes.jar"))
                fetched += 1
    else:
        dest.write_bytes(data)
        fetched += 1
print(f"androidx: {fetched} jars in {OUT}")
PY

echo
echo "android.jar: $SDK/android.jar"
echo "kotlinc:     $CACHE/kotlinc/bin/kotlinc"
echo "now run:     tool/check_kotlin.sh $SDK/android.jar"
