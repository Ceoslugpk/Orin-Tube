# Orin Tube — Flutter app

Private, libre video. Liquid Glass on Android, iOS, Linux, Windows and macOS.

**112 Dart files · 28,966 lines** in `lib` + `test`, over a 4,017-line pure-Dart engine. `flutter
analyze` is clean (0 issues of any severity) and `flutter test` runs **383 tests** across 47 files — parsers,
library and queue state machines, backup round-trips, palettes, DeArrow's selection rule, design invariants, plus
widget and responsive-layout audits. The extractor is verified against **live YouTube** (33 assertions, 0
failures — see `docs/CONTENT_PIPELINE.md`).

Two documents are normative, not commentary: **`Agent.md`** (how to work on the code: environment, the verification
loop, performance rules, what will bite you) and **`Design.md`** (the look: colour roles, the one material, space,
radius, type, the per-frame budgets — asserted by `test/design_invariants_test.dart`).

The colour system is fully live: **three palettes (light / dark / night) × eight accents**, switchable
in-app and persisted in `library.json`.

## What exists

### Design system (M0)

| Area | File |
|---|---|
| Design tokens + the live `OrinColor` palette facade + `ThemeController` (420 ms cross-fade) | `lib/design/tokens.dart` |
| `OrinThemeMode`, `OrinAccent`, `OrinPalette` (3 modes × 8 accents, `lerp`) | `lib/design/orin_theme.dart` |
| `OrinGlass` — the one material (blur + tint + rim + animated specular sweep), 3 tiers | `lib/design/orin_glass.dart` |
| `OrinMark` / `OrinLockup` — the aperture-play mark as a CustomPainter (vector, any size) | `lib/design/orin_mark.dart` |
| `AuroraField` — 4 drifting blobs, 62 px blur, reduce-motion aware | `lib/design/aurora.dart` |
| 52 custom SVG glyphs (incl. sun / moon / midnight / palette) + `OrinIcon` tinted with `srcIn` | `assets/icons/`, `lib/design/orin_icons.dart` |
| Feed widgets: `VideoCard`, `VideoThumb`, `ContinueCard`, `SkeletonCard`, `EmptyState`, `ErrorState` | `lib/design/media_widgets.dart` |
| Shell: aurora → page → floating glass tab bar with a spring lens; rail ≥ 900 dp | `lib/app/shell.dart` |

### Content engine — `packages/lt_core` (pure Dart, zero dependencies)

| File | Job |
|---|---|
| `http.dart` | `HttpTransport` + `IoHttpTransport` (injectable, streamed ranges) |
| `clients.dart` | The playback ladder — ANDROID_VR → IOS → ANDROID → WEB, as *data* |
| `innertube.dart` | Bootstrap, `/player`, search, channel, comments, continuation tokens |
| `surfaces.dart` | Search filters, playlists, related, channel tabs + paging, descriptions, storyboards, RSS |
| `sponsorblock.dart` / `dearrow.dart` | Hash-prefix SponsorBlock, DeArrow, Return YouTube Dislike |
| `sha256.dart` | Pure-Dart SHA-256, so SponsorBlock never sees a video id |
| `download.dart` | Resumable ranged downloader (`.part`, 206-aware, cancel-safe) |
| `tool/verify.dart` | Live canary: 8 sections, 33 assertions |
| `tool/surfaces_test.dart` | Live canary for every surface above |
| `tool/dump.dart` | Dumps any endpoint, so a YouTube change is a 30-second diagnosis |

### App layer

| File | Job |
|---|---|
| `lib/data/orin_api.dart` | Extractor → UI mapping, quality cap, caching, Android fallback |
| `lib/data/library.dart` | Subscriptions, history, saved, downloads, settings — one atomic JSON file |
| `lib/data/download_queue.dart` | Sequential queue: pause / resume / cancel / retry, persisted per item, re-armed at launch after a kill; a finished download keeps its thumbnail, chapters, duration and SponsorBlock ranges on disk |
| `lib/data/library_backup.dart` | Export, summarise and restore the library (merge or replace) |
| `lib/data/diagnostics.dart` | Error recorder, on-device self-test, copyable report |
| `lib/data/playback_host.dart` | Keeps an engine alive when the watch page is dismissed (mini player) |
| `lib/data/platform_pip.dart` | Android picture-in-picture, with a graceful "not available" answer elsewhere |
| `lib/data/player_engine.dart` | **Two players**: audio is the clock, video re-syncs at >220 ms drift. No muxing, no FFmpeg |
| `lib/data/extractor_bridge.dart` | Method channel: WebView player (poToken) + SABR handoff |
| `lib/features/home/` | Home (subscriptions + history + real searches) and the Subscriptions tab |
| `lib/features/search/` | Search with YouTube's own type filters, live suggestions |
| `lib/features/channel/` | Six real channel tabs, each paged by continuation |
| `lib/features/watch/` | Player, chapter-aware scrub bar, subtitles, sleep timer, auto-advance, SponsorBlock, comments, download |
| `lib/features/watch/player_sheets.dart` | Captions / sleep-timer / chapters sheets + player toast |
| `lib/features/watch/player_gestures.dart` | Scrub / volume / dim gestures with a HUD, double-tap ±10 s |
| `lib/features/watch/player_shortcuts.dart` | Desktop key map (space, j/l, arrows, m f c s t, 0–9) |
| `lib/features/watch/mini_player.dart` | Floating card that keeps the same `VideoController` after dismissal |
| `lib/features/library/` | Subscriptions / history / saved / downloads + offline player |
| `lib/features/settings/` | Appearance (mode + accent), quality cap, SponsorBlock, DeArrow, RYD, storage report |
| `lib/features/playlist/` | Playlist page with header stats and paging |
| `android/.../OrinExtractor.kt` | poToken WebView + SABR binding point |

## Run it

Needs **Flutter 3.50+** (Material split out into `material_ui`).

```bash
cd orintube
flutter pub get
flutter run -d linux        # or windows / macos / <android device> / <ios simulator>
```

The platform folders are generated already (`android/ ios/ linux/ macos/ windows/`).

## Verify it

```bash
# app: static analysis + tests (fake transport, no network needed)
flutter analyze                   # No issues found!
flutter test --concurrency=1      # 399 tests in 53 files (see note below)
./tool/test.sh                    # same tests, one process per file
./tool/check_kotlin.sh            # the Kotlin files, which analyze cannot see

# what the user actually feels: the RELEASE binary, clicked, timed
flutter build linux --release
./tool/measure-interaction.sh     # `theme:` frames + `frame: build/raster` lines
./tool/smoke-linux.sh             # 10 screens/actions, screenshots, pass/fail

# engine: live YouTube, from the sandbox
cd packages/lt_core
dart pub get
dart run tool/verify.dart          # 33 assertions
dart run tool/surfaces_test.dart   # playlists, tabs, descriptions, RSS, storyboards
dart run tool/fetch.dart           # real download to /tmp, byte count checked
dart run tool/resume_test.dart     # seeded .part → cancel → resume → byte-exact
```

### A note on the Kotlin gate

`flutter analyze` sees Dart only, so `android/app/src/main/kotlin/` is invisible to it — and that
gap let a real bug through: `OrinExtractor.kt` briefly declared two `companion object`s, which fails
`:app:compileDebugKotlin` and nothing else. `tool/check_kotlin.sh` compiles those two files with
`kotlinc` against `android.jar` + `flutter.jar` in about six seconds, and
`test/kotlin_source_test.dart` guards the source-level invariants (one companion object, a nested
`Js` holder, channel names that match the Dart side, PiP flags still in the manifest) inside the
normal test run.

### A note on `--concurrency=1`

The suite passes either way, but this sandbox has 2 GB of RAM and `flutter test` compiles each test
file with its own frontend server; running five of those at once occasionally kills the Dart compiler
("The Dart compiler exited unexpectedly"). Serial execution takes ~16 s and never trips it. On a
normal machine the default concurrency is fine.

## Why there is no Piped / Invidious / API key

Orin talks to `youtube.com`'s own endpoints from the device and rebuilds playback URLs
itself — the same approach LibreTube takes, re-implemented in Dart so it runs on five
platforms rather than one. `docs/CONTENT_PIPELINE.md` documents the whole path: which
client answers what, why WEB playback is poToken-gated, how the VR client dodges that,
how downloads resume, and what happens when YouTube changes something.

## Deliberately not done

- **Mixes / radio (`RD…`)** — not a missing feature, a dead endpoint: YouTube answers
  *"This playlist type is unviewable"* for `browse` on them (probe in `docs/CONTENT_PIPELINE.md`).
  Auto-advance into the next related video covers the same intent without pretending.
- **SABR/UMP downloader in Kotlin** — the interface, the progress contract and the error path are in
  `OrinExtractor.kt`; the UMP parser itself is the one piece that needs a device to develop against,
  and the Range path covers every download the app currently offers.
- **Refraction shader tier** — glass is blur + tint + rim + sweep today. A real refraction pass needs
  Impeller fragment shaders and a `FakeGlass` fallback per platform; the tiers are already abstracted
  (`OrinGlassTier`), so it slots in without touching call sites.
- **Likes / dislikes as actions** — there is no account by design, so these are read-only (RYD counts);
  tapping one explains that instead of silently doing nothing.
- **Packaging** (Flatpak / MSIX / DMG / F-Droid) — store artefacts, not code; the platform folders and
  display names are in place.
- **A background notification worker** — polling subscriptions while the app is closed would mean a
  permanent foreground service (Android) or a background task (iOS) that phones home on its own. The
  brief was a private client with no server, so the feed refreshes when the app is open instead.
  Pull-to-refresh on Home merges every channel's RSS by absolute timestamp.
- **An update check** — the same reason: Orin never phones home. Version and licence live in About.

## Licence

GPL-3.0 — see `LICENSE` (full text) and `NOTICE` (upstream attribution, NewPipeExtractor
lineage, dependency licences, community-service terms). The extraction and download logic is a
Dart re-implementation of LibreTube's (GPL-3.0), which builds on NewPipeExtractor's work.
Attribution also appears in the app's About line.
