# Orin Tube — v12 status

**Date:** 2026-11-28 · **Version:** `0.1.0+1` · **Package:** `dev.orin.orintube`
**Gate:** `tool/selftest.sh` → **5 of 5 stages PASS** (last run 2026-11-28).

v12 is the "finish it" drop. v11 closed M7 except for Shorts; this one closes
Shorts, the live-stream and feed-filter partials, and the two M5 items that can
be done without a desktop toolchain.

## Gate record

| Stage | Result |
|---|---|
| 1 · analyse | `flutter analyze` **0 issues** · `dart analyze packages/lt_core` **0 issues** |
| 2 · unit | **20 files / 154 tests, all pass** |
| 3 · kotlin | `kotlinc 2.0.21` over 4 files in `android/app/src/main/kotlin` |
| 4 · live pipeline | **17 of 17** checks (was 14) |
| 5 · bench | HTTP surface + **11 of 11** browser checks: itag 137 + 140, 1920×1080 decoded, t≈3.8 s, CDN 206 |

Per test file: `app_icon` 5 · `backup` 5 · `caption_download` 6 · `client_ladder`
5 · `deep_links` 19 · `download_queue` 7 · `feed_filters` 11 · `frame_stats` 6 ·
`groups` 7 · `kotlin_source` 9 · `live_edge` 6 · `playback_queue` 10 · `potoken`
4 · `region` 3 · `search_filters` 10 · `shorts_feed` 9 · `stream_pick` 14 ·
`theme` 5 · `updates` 11 · `window_chrome` 2.

New live checks (stage 4): `shorts sequence answers` (9–11 shorts, continuation
present) · `a short is playable` (VISIONOS, 63 s, 14 video / 110 audio) ·
`a channel Shorts tab answers` (3 shorts, 3 thumbnails).

## What was added in v12

### 1 · Feed filters (`data/feed_filters.dart`, `features/home/feed_filter_sheet.dart`)

Hide watched · hide Shorts · hide live. Applied to every Home chip, to
Subscriptions (per group), and to the Shorts feed's exclude set. Reachable from
the Home header (sliders button, tinted while a filter is on), the Subscriptions
chip row, and Settings → Feed. Persisted in `OrinSettings`
(`feedHideWatched` / `feedHideShorts` / `feedHideLive`, default off).

Design decisions worth keeping:

- **"Watched" means *has history*, not *finished*.** A video you are forty
  seconds into is one you have watched.
- **Unparsable duration is never hidden.** `1:00` is a Short, `1:01` is not, and
  `LIVE` or `premiere` is neither — the parser returns null and the row stays.
  The alternative (treat junk as zero) deletes rows for a reason the user cannot
  see, which is how a feed starts looking broken.

### 2 · Live-stream polish (`data/live_edge.dart`, `player_engine.dart`, watch chrome)

- `PlayerEngine.isLive` comes from the extractor, never from the duration: a DVR
  window gives a live stream a length, and a video with a broken duration must
  not be mistaken for one.
- The chrome shows a **LIVE** badge in place of `elapsed / total` (a DVR window is
  not a length anyone wants to read) and a **Go live** button once you are more
  than `kLiveEdgeThreshold` (20 s) behind the edge.
- The rule is a pure function in its own file, so it is tested without loading
  media_kit — that import alone made the test compiler crash at 2 GB of RAM.

### 3 · Shorts (`features/shorts/shorts_page.dart`, `lt_core` surfaces)

A vertical `PageView`, one `PlayerEngine` reopened per page (two decoders is one
too many on a phone), poster until the stream is ready, tap to pause, save /
queue / open-in-watch actions, and infinite continuation.

Where the content comes from — this is the interesting part, documented in
`docs/PARITY.md` §7:

```
POST reel/reel_watch_sequence {"videoId":ID}                    → 400
POST reel/reel_watch_sequence {"videoId":ID,"params":…}         → 400
POST reel/reel_watch_sequence {"videoId":ID,"sequenceParams":…} → 200  ✓
POST reel/reel_item_watch     {"videoId":ID}                    → telemetry only
```

So there is no global Shorts feed to read, but every `reelWatchEndpoint` carries
a `sequenceParams` blob that opens the recommended queue around that video
(9–11 entries + its own continuation). The app seeds it from the first
subscribed channel with Shorts, and falls back to composing the channels' Shorts
tabs round-robin. Entries after the first ship with ids and posters only; title,
channel and duration are filled in as each one opens.

Two parsing bugs found by testing, both now covered: Shorts lockups sometimes
carry the poster only inside `onTap.reelWatchEndpoint.thumbnail`, and their image
list is called `sources`, not `thumbnails`. Without the fixes, every Short from a
large channel had no poster.

`/shorts/ID` now opens the Shorts page at that video instead of the 16:9 watch
page; `deep_links_test` was updated to assert the new behaviour rather than the
old one.

### 4 · M5 remainder that did not need a toolchain

- **Custom window chrome** (`app/window_chrome.dart`, `window_manager 0.5.1`):
  hidden system title bar on Linux/Windows/macOS, 36 px drag region, own
  min/max/close, double-click to maximise, macOS keeps its traffic lights,
  phones keep the system chrome. Every call is guarded — no window manager means
  the system bar stays, not a white screen.
- **120 Hz** (`data/frame_stats.dart` + Settings → Frame timing): measures four
  seconds of real frames and reports p50/p90/p99 against *this display's*
  budget — 8.33 ms at 120 Hz, 16.67 at 60 — plus how many frames missed it. The
  point is that an 11 ms frame passes at 60 Hz and is dropped at 120.

## Verified, and not verified

Verified in this sandbox: everything in the gate table above, plus the live
probes named in it (`tool/probe_shorts.dart`, `tool/selftest.dart` checks
13–16, `tool/probe_search_filters.dart`).

**Not verified — do not read the green gate as otherwise:**

- **No device or emulator exists here.** The Shorts page, the feed-filter sheet,
  the live chrome and the desktop title bar have never been rendered on a screen.
  They are type-checked, unit-tested and reviewed, which is not the same thing.
- **No desktop build was run.** `flutter build linux` needs GTK headers, clang,
  ninja and libmpv; none are installed. `window_manager`'s native registrants were
  regenerated and type-check, but the window has not opened.
- **120 Hz was never measured on 120 Hz hardware.** The arithmetic is tested; the
  panel is not here. On this box Settings → Frame timing reports a 16.7 ms budget.
- **APK still cannot be built here** (no Android SDK), so `OrinIconAlias.kt` and
  the custom chrome compile under `kotlinc`/analyzer only.
- **Shorts pagination depth** is one continuation verified, not ten: the second
  page returned 9–10 items with no repeats, and nobody has swiped a hundred.

## Environment notes

Flutter 3.50.1 / Dart 3.14 · media_kit 1.1.11 · window_manager 0.5.1 · Kotlin
2.0.21 · Node 20 + Playwright · 2 GB RAM, 1 GB `/tmp` (tmpfs).

Two flakes seen and handled honestly: the Dart test compiler occasionally dies
loading a file on this box (every test still passes afterwards), and
`download_queue_test` fails when the machine is loaded. `tool/selftest.sh` retries
a file **once and only** when the log says `The Dart compiler exited
unexpectedly` — a real assertion failure is never retried.
