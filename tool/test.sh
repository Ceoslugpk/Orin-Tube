#!/usr/bin/env bash
# Run the whole suite one file at a time.
#
# `flutter test` normally compiles every test file in parallel. On a small
# machine (2 cores / 2 GB is enough to trigger it) that occasionally takes the
# Dart frontend down with "The Dart compiler exited unexpectedly" or leaves a
# file stuck at "loading …" forever — while each file on its own passes in
# seconds. Serialising whole processes, not just tests, removes the contention.
#
# Usage: ./tool/test.sh [extra flutter test args…]
set -uo pipefail

cd "$(dirname "$0")/.." || exit 2
command -v flutter >/dev/null || { echo "tool/test.sh: flutter not on PATH" >&2; exit 2; }

# A cold frontend can also hang outright rather than exit, so each attempt gets
# its own hard limit; a timeout is treated as a retry, not a failure.
limit="${TEST_TIMEOUT:-420}"
failed=()

for file in test/*_test.dart; do
  printf '\n── %s\n' "$file"
  ok=0
  for attempt in 1 2 3; do
    if out=$(timeout "$limit" flutter test --concurrency=1 --timeout 300s "$@" "$file" 2>&1); then
      echo "$out" | tail -1
      ok=1
      break
    fi
    if [ "$attempt" -lt 3 ]; then
      echo "   (attempt $attempt did not finish: cold-cache frontend, retrying in ${attempt}0s)"
      sleep "${attempt}0"
    fi
  done
  if [ "$ok" -eq 0 ]; then
    echo "$out" | tail -20
    failed+=("$file")
  fi
done

if [ ${#failed[@]} -eq 0 ]; then
  echo
  echo "tool/test.sh: all files green"
  exit 0
fi

printf '\ntool/test.sh: FAILED in %s\n' "${failed[*]}"
exit 1
