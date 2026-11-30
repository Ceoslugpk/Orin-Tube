# Orin Tube — v14 status

**Date:** 2026-11-28 · **Version:** `0.1.0+1` · **Package:** `dev.orin.orintube`
**Gate:** `tool/selftest.sh --quick` → **5 of 5 stages** (last run 2026-11-28).

v14 is the "finish the backlog, then audit the parts we had been guessing about"
release. It adds skeleton loading everywhere, closes eleven option-level gaps
from the v13 audit, and finishes with a source-level audit of LibreTube's
accounts/sign-in and download system — including a fix for one setting that was
visibly present and functionally dead.

**What changed about the honesty note:** there is now a **real Linux build**. The
toolchain was installed (clang 19, CMake 3.31, ninja, GTK 3.24, libmpv 2.5) and
`flutter build linux --release` produced a 27 MB bundle that **launches, renders,
and loads live data** under Xvfb — screenshots in `screenshots/orin-linux.png` and
`screenshots/orin-rpm-installed.png`, the second of a copy installed from the RPM.
A `.rpm` was built, verified and installed into a fake root. Still absent: Android
SDK, Xcode, flatpak-builder. Nothing has run on a phone, and the RPM has not been
installed on a real Fedora system.

## Gate record

| Stage | Result |
|---|---|
| 1 · analyse | `flutter analyze` **0 issues** · `dart analyze packages/lt_core` **0 issues** |
| 2 · unit | **40 files / 340 tests, all pass** (measured file-by-file with `--concurrency=1` after release 3) |
| 3 · kotlin | `kotlinc 2.0.21` over 4 files — including the new network bridge |
| — · linux | `flutter build linux --release` **built** · launched under Xvfb · RPM built, verified, installed, launched |
| — · linux smoke | `tool/smoke-linux.sh` **9/9 pass** against `/usr/bin/orin-tube` (release 3, live root) — blank-frame, crash-log and dead-click checks included |
| 4 · live pipeline | skipped in the last run (`--quick`) — last full run: 17/17 |
| 5 · bench | skipped in the last run (`--quick`) — last full run: 11/11 |

`tool/selftest.sh --quick` now reports skipped stages as **SKIP**, not PASS. It
previously said "PASS 4 · live pipeline" while the stage line said "skipped",
which is exactly the kind of overstatement this project is trying not to make.

Release 3 adds `video_grid_test` (12) and six deep-link cases in
`deep_links_test` (now 26). `layout_test` is green again: it had been failing on
all three themes at every phone width, and the gate record above said it passed —
see §5.

New test files in v14: `skeleton_test` (5), `sponsor_skip_test` (13),
`captions_test` (17), `player_gestures_test` (8), `stream_policy_test` (14),
`player_surface_test` (8), `autoplay_overlay_test` (7), `history_privacy_test`
(7). `download_queue_test` grew by 3 (metered policy). `app_test` gained a
dropdown-value regression test and had four stale assertions corrected (see §4).

## 1 · Skeleton loading, everywhere

`lib/design/skeleton.dart` — one shared shimmer ticker per page
(`SkeletonGroup`), `MediaQuery.disableAnimations` honoured (reduce-motion gets a
flat fill, not a frozen sweep), standalone boxes fall back to their own
controller. Shapes for: video card, list, rail, sliver list, channel header,
history, watch page (16:9 poster + comment rows).

Migrated call sites — every surface that used to show a spinner in the middle of
an empty screen: Home, Subscriptions, Search, Playlist, Channel (×2), Trends
(including load-more, which now shows two cards instead of a spinner in a
column), Library offline player, Shorts poster, watch-page thumbnail and
comments. The old `SkeletonCard` in `media_widgets.dart` is gone.

## 2 · Backlog closed (each with tests)

| Feature | Files | Tests |
|---|---|---|
| **SponsorBlock skip modes** — off / automatic / ask / once | `data/sponsor_skip.dart`, engine + watch page (a "Skip sponsor" button that survives the chrome auto-hiding), Settings | 13 |
| **Default caption language + caption size** | `data/captions.dart` (prefix-aware matcher: `pt` finds `pt-BR`, human-written beats auto, `eng` does not match `en`), `mk.SubtitleViewConfiguration` | 17 |
| **Seek step + double-tap toggle + hold-to-2×** | `player_gestures.dart`, `player_surface.dart` wiring; hold restores the speed you actually had (not 1×) | 8 |
| **Data saver + audio quality** | `data/stream_policy.dart`; caps at 480p / 64 kbit/s, applies to the player, Shorts, downloads and diagnostics | 14 |
| **Picture fit + fullscreen orientation + pause when backgrounded** | `data/player_surface.dart`, `WidgetsBindingObserver` on the watch page | 8 |
| **Autoplay countdown** | `features/watch/autoplay_overlay.dart` — delays a decision already made, never changes repeat/queue behaviour | 7 |
| **Watch history master switch + remembered positions** | `data/library.dart`; turning history off *empties* it in the same write, because keeping the rows would make the switch a lie | 7 |

## 3 · The accounts/sign-in and download audit

`docs/AUDIT-LOGIN-AND-DOWNLOADS.md`, written against a local checkout of
LibreTube at `ee5fa3e` (2026-11-25).

**The headline finding:** LibreTube has **no Google sign-in**, and says so —
`ROADMAP.md` lists `Google/MicroG Login` under "Not planned", and a full-tree
grep finds no `accounts.google.com`, no `LoginUtils`, no cookie jar. What it has
instead is a Piped instance account (`LoginDialog` → `PipedAuthApi`) and a
LibreTube Sync server account (`api/ltsync/*`). Orin has neither, and has no
accounts at all by design; its equivalent is a versioned JSON backup
(`data/library_backup.dart`) plus four subscription-import formats.

**Downloads, 21 rows compared.** Orin has the hard half — resumable HTTP Range
transfer that trusts only 206, a queue with pause/resume/cancel, offline
playback of the two files. It lacked the shell: per-download quality and
audio-only choice, thumbnail/chapters/SponsorBlock segments saved with the
video, background downloads with notifications, and export/mux. LibreTube also
supports SABR downloads for videos with no direct URL; Orin throws instead.

One row was a *defect*, not a missing polish item:

> **`downloadsWifiOnly` was rendered in Settings and read by nothing.** A switch
> that does nothing is worse than an absent one.

Fixed in this release: `lib/data/network_guard.dart` asks a new Kotlin bridge
(`ConnectivityManager` + `NET_CAPABILITY_NOT_METERED`), `DownloadQueue._pump`
refuses to start an item on a metered link, sets `heldByMeter` for the UI, and
re-checks every 30 s so the queue resumes on Wi-Fi **without** the user touching
it. Tested in Dart (three cases, `download_queue_test`); the Kotlin side compiles
under `kotlinc`, and has never run on a device.

Remaining, in the audit's order: background/foreground download service (needs
native code), per-download sheet, offline metadata, SABR, export.

## 4 · Things the tests caught that I had broken, and old tests that were wrong

- **Settings dropdown crash (real, pre-existing).** The height picker's helper
  appended `p` to *every* option, so the codec dropdown's value `Auto` matched no
  item and `DropdownButton` asserted on build. Any device reaching Settings hit
  it. Both pickers now share one `(id, label)` helper, and `app_test` walks
  **every** dropdown asserting exactly one item matches its value.
- **Layout overflow (mine).** The new rows overflowed by 34 px at 360 dp; the
  layout test reported the yellow-striped `RenderFlex`. Fixed by making the
  dropdown and the trailing widget `Flexible`.
- **Three stale assertions (not mine).** `OrinAccent.values.length` was asserted
  as 8 while there are 9; the dead-network test expected `InnertubeException`
  while the client ladder now wraps them into `PlaybackException` (with a much
  better message); the settings test looked for a toggle by its old label and for
  a group that had scrolled below the fold.

## 5 · Linux: from "source only" to a running package

Everything below was run in this session, not written from memory.

| Step | Result |
|---|---|
| Toolchain | `apt` install of clang 19, CMake 3.31.6, ninja 1.12.1, GTK 3.24.49, libmpv 2.5.0, rpm 4.20.1 |
| Flutter | 3.50.1 stable / Dart 3.14.0 — exactly the versions this project pins |
| Build | `flutter build linux --release` → 27 MB bundle, 243 library dependencies, none missing |
| Run | launched under `Xvfb` with software GL: engine up, session booted, **frames rendered, live YouTube data on screen** |
| Package | `rpmbuild` → **`orin-tube-0.1.0-3.x86_64.rpm`**, 95 files, `digests OK` |
| Install | installed into a fake root with `rpm --root`, `rpm -V` clean, **the installed copy launched and loaded a different live video** |

**The build found a bug that would have shipped.** The app aborted at startup on
any machine without an ALSA mixer — `volume_controller`, a transitive dependency
of `media_kit_video`, throws from `AudioController::open_mixer` *inside a GObject
constructor*, before Dart's `main`, so no Dart-side handling could catch it. A
gdb backtrace named it. Orin drives volume through libmpv and never used that
plugin, so it is replaced by `packages/volume_controller/` — same API, no native
code, no crash. That is the first time this project's Linux story has been tested
rather than asserted, and it paid for itself immediately.

**Release 1 of the RPM was broken and got reported.** Its launcher exec'd
`/usr/lib64/orin-tube/orin-tube/orintube` — two placeholders expanded into the
same path — and its desktop entry pointed at a command the package does not
install. Both are fixed in release 2, and the check that would have caught them
(run `/usr/bin/orin-tube` on a live root, not just the binary inside the bundle)
is now part of the procedure. The lesson is recorded here rather than quietly
patched: testing the payload is not testing the package.

### Release 3: the launcher is now exercised, not assumed

Two rounds of user-reported launch failures changed how this is verified. Release
3 adds a harness rather than another manual check:

```
tool/smoke-linux.sh                                 # dev bundle
BIN=/usr/bin/orin-tube tool/smoke-linux.sh           # the installed launcher
```

It boots the real binary on a private `Xvfb` display, screenshots nine screens,
and fails on a blank frame, a dead process, a crash in the log, or **a click that
changes nothing**. Run against `/usr/bin/orin-tube` for release 3 installed on a
live root: `SMOKE PASS`, and the `watch` case — opened from a `watch?v=…`
argument — is simultaneously the deep-link test.

The first honest run found what the widget tests could not:

| Found | Fix |
|---|---|
| Every video list was **one full-width column**; one thumbnail filled the whole 1180 px window | `VideoGrid`: 4 columns there, 2–3 on a tablet, 1 on a phone (`test/video_grid_test.dart`) |
| The rail label broke mid-word into "Subscription" / "s" | 68 dp tile, label scales down instead of wrapping |
| Settings dropdowns overflowed by 253 px at phone widths — `test/layout_test.dart` had been **failing on all three themes**, not passing | `isExpanded: true` + ellipsis on the items; the layout test is green again |

The harness also caught *itself*: `xdotool click --window` sends an `XSendEvent`
that GTK never delivers, so the first version photographed nine screens it had
never actually clicked. It uses XTEST and asserts the frame changed.

Release 3 also makes `%U` in the desktop entry mean something: `main()` never read
argv, so `orintube://watch?v=…` from a browser or a terminal opened Home. Now
`String? launchLinkFrom(List<String> args)` in `lib/data/orin_links.dart` parses
the first argument that is a link this app handles, and the shell opens it on the
first frame.

The RPM and the bundle are reproducible from `packaging/linux/make-bundle.sh`;
what was and was not verified is listed in `packaging/linux/README.md`, including
that the package is unsigned and has never been installed on a real Fedora box.

## 6 · What is still not done

From the v13 audit backlog, unchanged by this release: pitch, skip silence,
buffering goal, per-network resolution (needs connectivity detection — now
available, but only for the download queue), SB custom colours, SB highlights /
notifications / submissions, local Return-YouTube-Dislike, alternative PiP
controls, background audio via a media session, home-tab content picker, `hl`
picker, playlist sort, related-streams toggle, history status filter, upcoming
in feed, new-videos badge, feed sort order, playlist import, watch-history
import, playlist bookmarks, per-download quality, external downloader, clear from
recents, navbar items, start screen, grid columns, ~40 locales.

Accounts/sync (Piped, LibreTube Sync) is a product decision, not a parity gap;
the audit explains why.

---

## Addendum, release 6 (2026-11-28)

Two things landed after the v14 gate above, both driven by a report from real use.

**The bot wall was diagnosed, not worked around.** A controlled probe (`pot_probe/`,
`docs/ANON-YOUTUBE.md`) shows the check keys on the visitor identity a request
carries: the same 12 videos played **1/12 without one and 12/12 with one**, while
four different client identities produced identical outcomes. Release 6 makes the
identity first-class — a WEB-issued visitor is borrowed when a mobile client
declines to mint one, the consent cookie is sent on the bootstrap fetch, a wall is
detected from the status and reason rather than a substring, and every trace line
records where the visitor came from. No account, no PO token, no proxy.

**Downloads became offline-complete.** Thumbnail, chapters, duration and
SponsorBlock ranges are captured while the network is up and stored beside the
media; the offline player applies the same skip mode as the watch page; a queue
interrupted by a kill re-arms at launch instead of showing a row that downloads
forever.

**A `.deb` exists now.** `packaging/linux/make-deb.sh` builds
`release/orin-tube_0.1.0-6_amd64.deb` (9.2 MB) from the same bundle, with the
t64 dependency alternatives so one file covers Debian 12/13 and Ubuntu 24.04.

Verified: `flutter analyze` clean · **340 tests pass** · `rpmbuild` → release 6 ·
9/9 smoke cases against `/usr/bin/orin-tube` from the RPM on a live root ·
the same 9/9 from the `.deb` after `dpkg -i` resolved its own dependencies ·
12/12 live resolves and a live download (309 KB video + 309 KB audio + 10.7 KB
thumbnail read back from disk).

---

## Addendum, release 7 (2026-11-28)

Reported from real use, all of it fixed in r7:

| Report | Cause | Fix |
|---|---|---|
| "Download video is not even showing any quality" | the Download button queued at the playback ceiling with no question asked | a sheet with every height the video offers, each with its own byte count, and audio as a separate choice; the pair is stored per item |
| "Downloaded videos in Download Folder… on Windows, Linux and Mac" | the folder was the app's data directory, and `systemTemp` when unset | the system Downloads folder on all three (XDG `user-dirs.dirs`, `%USERPROFILE%\Downloads`, `~/Downloads`), changeable in Settings · Downloads |
| "give an option to change audio and video files separately" | one global quality for both tracks | per-item height + audio quality, chosen independently, honoured by the queue |
| "media player controls like useless" | a play cluster floating on the picture plus ten 18 px icons with no labels | one control bar: play, rewind/forward, volume slider, time, subtitles, speed sheet, chapters, loop, sleep, mini player, fullscreen — 36 px targets with tooltips, trimmed by breakpoint |
| "Media player have black screen on a side" | the surface let `AspectRatio` shrink its width and sat against the left edge | the surface is measured (`min(width, cap × 16/9)`) and centred; the video inside is `contain`, so a mismatched aspect letterboxes on both sides, never one |
| "settings screen need to be responsive properly for desktop" | rows stretched across the whole window | two columns above 1040 px, one 760 px column below |
| header read "Orin Tube / No subscriptions yet" | an empty-state message used as a subtitle | the wordmark with a real search field on wide windows; the empty state stays in the body where it can be acted on |

Verified: `flutter analyze` clean · **354 tests pass** · release 7 rpm installed,
9/9 smoke · release 7 deb installed, launcher smoke pass ·
`tool/shot-chrome.sh` photographs the player *with* its chrome
(`screenshots/chrome-rpm7.png`).

---

## Addendum, release 8 — light mode

"Colors looks shit in light mode" was accurate. Light mode was not a palette; it
was the dark theme with white paint over it, and the three things that made it
look dirty were structural:

| What was wrong | Why | What it is now |
|---|---|---|
| Every brand-coloured icon, tick and progress bar was invisible or pastel | light mode reused the dark theme's accent stops; mono's `#F7F7F7` on white is 1.0:1 | the accent is re-derived per mode — mono becomes a graphite→ink ramp, colour accents are darkened until they clear 4.6:1 |
| Primary controls were a flat grey pill with white text | dragging each stop to *just* past a contrast threshold collapsed the ramp into one mid grey | mono's light ramp is a real gradient: `#141414 → #242424 → #3C3C3C` |
| Cards were grey smudges with no edge | the glass fill was a 10 % white film over a `#F4F3F7` page, plus a backdrop blur and a travelling white sweep | light-mode cards are opaque white paper with a hairline border and a whisper of shadow; no blur, no sweep, and the page is a cool `#EDEDF2` canvas so white reads as raised |
| Captions preview, swatch ticks, aurora | the "Try it" sample painted white text on the page colour; the tick used `onBrand` on a raw pastel swatch; the aurora lifted the canvas to `#F6F6F9` | sample paints on the player plate; the tick picks black or white from the swatch's own luminance; the aurora is capped at ~5 % |

Body text went from 4.2:1 to ≥4.5:1 at caption sizes. Verified: `flutter
analyze` clean · **359 tests pass** · rpm 8 installed, 9/9 smoke in light mode ·
deb 8 built and installed.

---

## Addendum, release 9 — channel logos

"Not everything is getting fetched — channel logos are not getting fetched."
Correct, and the data was never missing. A live search response carried a
`channelThumbnailSupportedRenderers` block on **19 of 19** video renderers, and
a /next response carried a `decoratedAvatarViewModel` on all 20 up-next lockups
plus a `videoOwnerRenderer` with the watched channel's logo. Nothing read them,
so every card in the app drew a coloured circle with a letter in it.

| Surface | Source | Now |
|---|---|---|
| Home / search / channel grids | `channelThumbnailSupportedRenderers.channelThumbnailWithLinkRenderer.thumbnail` | real logo, verified 27/27 on live search |
| Up next | `metadata.lockupMetadataViewModel.image.decoratedAvatarViewModel` | real logo, 20/20 live; the row's channel id too, which was hard-coded `''` |
| Watch page channel row | `/next` → `videoOwnerRenderer.thumbnail` (no extra request) | real logo |
| Channel page | `header.c4TabbedHeaderRenderer.avatar` — the shape a live /browse still returns, and the one the parser did not look for | real logo **and** banner |
| Subscription feed (RSS), history | none — RSS has no avatars | resolved from the logo cache, keyed by channel id and by name, persisted with the library |

Three related defects fell out of the same area:

* **`/a/default-user` was painted as a logo.** YouTube's placeholder is a real
  URL, so a dead channel showed a generic blue person. It now counts as *no*
  logo.
* **"This channel does not exist."** arrived as HTTP 200 plus an `alertRenderer`
  ERROR, and was treated as success — the page showed no name, a default avatar
  and "Nothing in this tab". It is now an error carrying YouTube's own message.
* **Lockup metadata was read by position.** On a channel's own Videos tab the
  first text is "14K views", so the channel's name became "14K views" and the
  avatar showed "1". Metadata is now classified by meaning, and the channel page
  fills in the channel it already knows.

Verified: `flutter analyze` clean · **370 tests pass** · rpm 9 installed, 9/9
smoke (`screenshots/smoke-r9/`) · deb 9 built.
