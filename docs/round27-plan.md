# Round 27 — mobile player behaviour: plan

Target: the checklist in `docs/mobile-player-spec.md` (gestures, orientation and
layout, controls overlay, mini player, background audio, audio/system behaviour,
quality, the settings menu).

This plan is written against the **current tree**, and the current tree has a
problem that decides the order of everything below. That is Phase 0.

---

## Phase 0 · The tree is behind its own tests (blocker)

`lib/` in this workspace is an earlier state than the docs, the tests and
`pubspec.yaml` claim. Evidence, all reproducible:

```
$ grep -c "ShellNav"            lib/app/shell.dart           → 0     (round 26 added it)
$ ls lib/data/network_status.dart lib/features/watch/mini_player_geometry.dart
                                → No such file (rounds 24, 25)
$ wc -l lib/features/watch/watch_page.dart → 2299  (round 26 ended near 3300)
$ grep "LibraryPage" lib/app/shell.dart → line 54: LibraryPage()  (round 26 made it a tab)
```

**22 modules the tests import do not exist**, which breaks **18 test files**
before a single assertion runs:

| Missing module | Breaks |
|---|---|
| `app/header_bar.dart` | 4 files (audit_r18, header_bar, round23, round24) |
| `app/nav_scope.dart` | audit_r18 |
| `app/orin_page_transitions.dart` | round20_audit |
| `app/shell_nav.dart` | round26 |
| `app/shortcuts_sheet.dart` | mobile_ux |
| `app/typing_guard.dart` | audit_r19 |
| `data/autostart.dart` | autostart |
| `data/channel_logos.dart` | channel_avatar |
| `data/network_status.dart` | network_status |
| `data/subscription_alerts.dart` | subscription_alerts |
| `design/orin_overlays.dart` | round20_audit, round23 |
| `features/reminder/reminder_panel.dart`, `reminder_text.dart` | round24 |
| `features/search/suggestion_panel.dart` | round22_audit |
| `features/settings/device_popover.dart` | device_popover |
| `features/watch/download_activity.dart` | round21_audit |
| `features/watch/download_pill.dart` | 3 files |
| `features/watch/mini_player_geometry.dart` | mini_player_geometry, round26 |
| `features/watch/player_chrome_button.dart` | round24 |
| `features/watch/player_menu.dart` | audit_r19, player_menu |
| `features/watch/related_paging.dart` | round23 |
| `features/watch/volume_control.dart` | round24 |

Repaired so far this turn, so the tree compiles and `flutter analyze lib` is
clean again:

- Flutter **3.50.1 / Dart 3.14** reinstalled at `~/.cache/flutter` (the SDK lives
  outside the snapshot, so a fresh sandbox has to fetch it).
- `assets/icons/expand.svg`, `replay.svg`, `warning.svg` were declared in
  `pubspec.yaml` but absent — every `flutter test` run died in the asset bundler.
- `SlowFrames` (the frame-timing installer behind
  `frame: build X ms · raster Y ms`) was gone from `data/frame_stats.dart` while
  `main.dart` still called it; re-implemented over the existing pure helpers.

### Measured baseline (this sandbox, after repair)

| Check | Result |
|---|---|
| Toolchain | Flutter 3.50.1 / Dart 3.14 reinstalled; cmake, ninja, clang, GTK 3, libmpv installed |
| Memory | box has 2 GB; the AOT frontend was OOM-killed until a 4 GB swapfile was added |
| `flutter analyze lib` | **No issues found** |
| `flutter build linux --release` | **built** in 58 s, `build/linux/x64/release/bundle/orintube` |
| `flutter test --exclude-tags live` | **297 passed, 37 failed** (18 files cannot compile) |
| `test/gesture_policy_test.dart` (new) | **24 passed** |

**Why this blocks round 27:** three of the missing modules are exactly what the
mobile work edits — `player_menu.dart` (the whole settings menu), the player
chrome in `watch_page.dart`, and the mini player. Building the new gestures and
menus on this tree would mean writing them twice: once here, once again when the
round-25/26 code comes back.

### The decision this needs

1. **Rebuild the missing rounds from the tests.** The 18 broken test files are a
   specification: they name the API, the labels and the behaviour. Honest cost:
   this is re-doing rounds ~18–26 — several sessions, and the result still won't
   be byte-identical to what was approved.
2. **Ship me the last good source tree** (`orin-tube-src-r26.zip`, or the repo at
   that commit). Cheapest by far: drop it in the workspace and Phase 0 becomes a
   copy.
3. **Start the mobile round on this tree** and re-add only the modules the mobile
   spec needs (`player_menu`, `player_chrome_button`, `volume_control`,
   `mini_player_geometry`, `related_paging`) — the app is then a slightly older
   app plus new mobile behaviour, and the rounds-18–26 regressions stay.

Recommendation: **2, else 1**. Option 3 builds new work on a tree that already
fails 18 of its own test files, and that gap grows every round.

---

### Already started, because it survives either choice

`lib/features/watch/gesture_policy.dart` + `test/gesture_policy_test.dart`
(24 tests) land the *arithmetic* of Phase 1 with no UI attached: double-tap
accumulation (10 → 20 → 30 s, and a delta that stays one step), the dead centre
zone that separates "show the controls" from "seek", swipe resolution with both
a distance and a flick threshold, two-state pinch, hold-to-2× restoring the
chosen rate, and bar scrubbing including the quarter-speed fine mode after 48 dp
of upward travel. Whatever `watch_page.dart` ends up being, this file is the
brain it calls.

## Progress log

### Session 1 (this one)

Landed, verified, and green:

| Item | Where | Proof |
|---|---|---|
| Gesture arithmetic: double-tap accumulation, dead centre, swipe resolution (distance + flick), two-state pinch, hold-rate restore, fine scrub | `lib/features/watch/gesture_policy.dart` | `test/gesture_policy_test.dart` — 24 tests |
| Gesture layer rewritten onto that policy: accumulating double tap with ripple + running total, swipe up/down → fullscreen/collapse, pinch → fill/fit, fine scrub, edge-only dim/volume | `lib/features/watch/player_gestures.dart` | `test/player_gestures_test.dart` — 13 widget tests |
| Swipe and pinch wired to the page: fullscreen, mini player, `resizeMode` fill/fit | `lib/features/watch/watch_page.dart` (`_onSwipe`, `_onZoom`) | same file's handlers + analyze |
| Seek bar: drag scrubs with a time preview pill, thumb follows the target, sliding up drops to a quarter speed and says "fine", seek commits on release | `lib/features/watch/watch_page.dart` (`_ScrubBar` → stateful, `_ScrubPreview`) | `player_surface_test` still green |

Numbers: `flutter analyze lib` clean · `flutter test --exclude-tags live`
**335 passed / 36 failed** (the 36 are the missing-rounds files from Phase 0;
the baseline was 297/37) · Linux release build **built**.

Not done yet, in the order they come next:

1. **Overlay layout** — prev/next flanking play/pause in the centre, captions and
   settings top-right, auto-hide 3 s but never while *buffering* (paused is
   already handled).
2. **Buffered range on the bar** — the engine tracks no buffer today; media_kit
   exposes it, so this is `PlayerEngine` → `_ScrubBar` plumbing.
3. **Mini player** — the brief's swipe-down-to-bar, swipe-away-to-close and
   tap-to-expand. Blocked by Phase 0: `mini_player_geometry.dart` is missing.
4. **Settings menu** — `player_menu.dart` is missing (Phase 0); the new rows
   (stable volume, ambient, lock screen, fit, feed previews) need `OrinSettings`
   fields.
5. **Background audio, media notification, audio focus, headset buttons, keep
   awake** — Android platform work, written but unverifiable here; the user has
   accepted testing it on a device.

### Session 2

The overlay is now split into pieces that can be tested without a video, and the
two Phase-0 blockers the player work needed are gone.

| Item | Where | Proof |
|---|---|---|
| Controls overlay: centre prev / play-pause / next, captions + gear + cast top-right, buffered band on the bar, auto-hide after 3 s but never while paused / buffering / stalled / fullscreen / under a pointer | `watch_page.dart`, `player_chrome_button.dart`, `playback_cluster.dart`, `scrub_bar.dart`, `chrome_visibility.dart` | `playback_cluster_test` 7, `scrub_bar_test` 12, `chrome_visibility_test` 11 |
| The bar's drag tracks the thumb by *position*, not by summed deltas (a dropped frame no longer loses travel) | `scrub_bar.dart` | `scrub_bar_test` (drag, fine mode) |
| Mini player: phone width gets a bottom **bar** (picture, title, clocks, prev/play-pause/next, close, swipe away), desktop keeps the floating card | `mini_player.dart`, `playback_host.dart` (`dismiss()`) | `mini_player_test` 9 (existing spec), `mini_player_bar_test` 9 |
| Mini player geometry — the missing Phase-0 module, written from its own test | `mini_player_geometry.dart` | `mini_player_geometry_test` **19/19** |
| Rotation: landscape → fullscreen unless the setting locks it, portrait → back, and a fullscreen the person asked for is never undone by turning the phone | `rotation_policy.dart` + `didChangeMetrics` | `rotation_policy_test` 8 |

Numbers: `flutter analyze lib` clean · `flutter test --exclude-tags live`
**455 passed / 33 failed** after session 3 (422 at the start of it,
335/36 at the start of the round). Every one of
the 33 lives in the 18 Phase-0 files that still cannot compile (`app/*`,
`data/network_status`, `features/reminder/*`, `download_pill`, `round20–26`
audits); nothing under `watch/` or `player` fails.

Tooling note for the next session: `theme.fontFamily` does **not** reach text in
a widget test (the test font wins) — the family has to sit on a
`DefaultTextStyle` the text inherits from. `tool/shot_chrome_test.dart` does
that, and is how the screenshots below were made.

### Session 3

Phase 6 and Phase 7, on top of session 2's overlay work.

| Item | Where | Proof |
|---|---|---|
| Quality menu: Auto / Higher / Data saver / 144p–2160p, each a ceiling, committed by reopening the stream at the playhead | `data/quality_menu.dart`, `watch_page._openQuality` | `quality_menu_test` 25 |
| Mobile-data limit as a *cap* that never raises a lower ceiling and never overrides Higher | `quality_menu.effectiveQualityHeight` | same file |
| Audio track row, only when the video offers more than one; switching reopens that URL at the same position | `player_engine.switchAudio`, `_openAudioTracks` | engine + sheet |
| Stable volume (mpv `dynaudnorm`, applied to every newly opened stream and to a running one when the switch moves) | `player_engine.setStableVolume` | device-unverified |
| Ambient mode: a 28 px halo behind the picture, opt-in | `_PlayerSurface.ambient` | — |
| Touch lock: hides the chrome, neutralises the gestures, one pill left to unlock | `_locked`, `player_status_overlays.LockPill` | `player_status_overlays_test` 8 |
| Buffering spinner: "Buffering" while waiting, "Still loading" when the download ran out | `player_status_overlays.BufferingBadge` | same file |
| Settings rows for stable volume, ambient, mobile-data limit, playback in feeds | `settings_page.dart` | — |

Screenshots: `docs/shots/round27-quality.png` joins the chrome and mini-bar
shots, all from `tool/shot_chrome_test.dart`.

Known gap, stated rather than hidden: the **mobile-data limit has no network
source to read**. `data/network_status.dart` is one of the modules this tree
never got back, so the player passes `onMobileData: false` — the safe direction,
since it can only fail to downgrade, never silently downgrade a Wi-Fi stream.
The policy and its tests are ready for the one-line wiring when that module
returns.

### Session 4

Phase 5 (Android background audio) and Phase 8 (feed previews), plus the Phase 6
gap closed.

| Item | Where | Status |
|---|---|---|
| Mobile-data limit now reads the real network | `session.dart` (`Session.net`), `watch_page._load` | **wired** — it was passing `false`; the Android bridge already answered this for downloads |
| Foreground service + MediaSession: notification with artwork, title, channel, prev/play-pause/next; lock-screen transport | `android/.../OrinMediaSession.kt` | written, **never compiled** |
| Audio focus (loss pauses, transient loss pauses and resumes, can-duck ducks), becoming-noisy pause, hardware keys | same file | written, unverified |
| Channel both ways + keep-awake (`FLAG_KEEP_SCREEN_ON`) | `MainActivity.kt` | written, unverified |
| Dart seam: payload, command parsing, no-op off Android | `data/background_audio.dart` | `background_audio_test` 12 |
| Engine → card, card → engine, notification outliving the page | `data/playback_broadcast.dart`, `playback_host.dart` | `playback_broadcast_test` 7 |
| Audio-only in background, screen awake only while playing | `watch_page.dart` | — |
| Device checklist | `docs/phase5-device-checklist.md` | the test plan for the first phone |
| Feed previews: six-clause policy, one reused silent engine, hover **and** focus, dwell 620 ms | `data/feed_preview.dart`, `features/home/feed_preview_host.dart` | `feed_preview_test` 16 |

Numbers: `flutter analyze lib` clean · **490 passed / 33 failed** (455 at the
start of the session; the 33 are the same round 24-26 files).

Not claimed: anything on the Kotlin side. There is no Android SDK, emulator or
device here — `OrinMediaSession.kt` has never been compiled, so the first
`flutter build apk` is where its mistakes will show. That is what the checklist
opens with.

### Session 5 — the leftovers

The three items session 4 left open, and nothing else.

| Item | Where | Proof |
|---|---|---|
| POST_NOTIFICATIONS asked at runtime on Android 13+, once per run, when the player opens; a denial never blocks playback | `MainActivity.kt` (`requestNotifications`, `onRequestPermissionsResult`), `data/background_audio.dart`, `data/playback_broadcast.dart` | `background_audio_test` 14, `playback_broadcast_test` 9 |
| Fullscreen chrome clears the cutout and the gesture bar (the video still runs edge to edge) | `features/watch/player_insets.dart`, wired around the chrome in `watch_page.dart` | `player_insets_test` 6 |
| Desktop mini player: drag, snap to a corner, resize from the bottom-left grip, remembered in the settings | `mini_player.dart` (`_FloatingCard`), `data/models.dart` (`miniLeft`/`miniTop`/`miniWidth`) | `mini_player_card_test` 10 |
| `miniCaptionHeight` corrected 44 → 76: the card is now sized from its geometry, and 44 was where the caption *started* | `mini_player_geometry.dart` | the card no longer overflows by 26 dp |

Numbers: `flutter analyze lib` clean · `flutter test --exclude-tags live`
**510 passed / 33 failed** — the same 33 in the same 27 Phase-0 files, all of
them older than this round (`app/header_bar`, `data/network_status`,
`features/reminder/*`, `download_pill`, the round-20-26 audits). Everything
under `watch/`, `player`, `data/background_audio` and `data/feed_preview` passes.

Still open, and honestly so:

1. **Nothing on the Kotlin side has ever been compiled.** No Android SDK, no
   emulator, no device in this sandbox. `flutter build apk --debug` is the first
   step on a machine that has one; `docs/phase5-device-checklist.md` is the plan
   for what comes after it.
2. **Insets are tested, not seen.** The rules are pinned by widget tests and the
   chrome is where the tests put it, but a notch is a physical thing: the first
   phone frame is the real proof.
3. **The mini player's memory is untested end to end.** `miniRestoredRect` and
   the settings round trip are tested; the *write* happens on drag end and needs
   a booted `Session.library`, which a widget test does not have.

### Screenshot status

The full release build still cannot be photographed here: the frame pipeline
stalls on 2 vCPU (build ~500 ms/frame, then no repaint at all). So the chrome was
rasterised headlessly instead, by `tool/shot_chrome_test.dart`, from the real
widgets at phone size:

- `docs/shots/round27-chrome.png` — the overlay over a stand-in frame: title +
  captions/gear/cast, centre prev/play/next, chapter name, and the bar with the
  played gradient (24 %), the downloaded band (55 %), chapter ticks and
  `4:12 / 17:08`.
- `docs/shots/round27-mini-bar.png` — the phone mini player bar: picture slot,
  title, `4:12 / 17:08 · Veritasium`, prev / play-pause / next / close.

What is *not* in a picture: the doubles-tap ripple, the pinch and the swipe
transitions (they need a running player), and the settings sheet (it needs the
page's state). Those are covered by widget tests; a device photo is still owed.

## Phase 1 · Gestures (the core of the brief)

Owner files: `features/watch/player_gestures.dart`, `watch_page.dart`,
`data/player_engine.dart`.

| # | Behaviour | Approach |
|---|---|---|
| 1.1 | Single tap toggles chrome | Already present; re-verify the tap/double-tap arbitration window is 300 ms |
| 1.2 | Double tap ±10 s with **accumulation** and ripple | Keep a running accumulator per side that resets 700 ms after the last tap; each tap pushes a `_TapFlash` with +10 s / +20 s / +30 s |
| 1.3 | Swipe up → fullscreen, swipe down → exit | Vertical drag recogniser on the picture, 40 dp threshold, velocity-aware, **cancelled** when the gesture starts on the bar |
| 1.4 | Swipe down when windowed → mini player | Same gesture, different exit: below threshold+speed it collapses instead of doing nothing |
| 1.5 | Pinch → fill / fit | `ScaleGestureRecognizer`: pinch-in sets `BoxFit.cover` (zoom), pinch-out returns to `contain`; two states, not free scale |
| 1.6 | Press and hold → 2× | Long-press start sets rate 2.0, release restores the **previous** rate (including a user 1.5×) |
| 1.7 | Bar drag with time preview | Preview bubble follows the thumb, shows target time; hide the elapsed clock while dragging |
| 1.8 | Drag up from the bar → fine scrub | Track vertical travel during a bar drag and scale dx by 1/4 past ~48 dp, with a "fine" label on the bubble |
| 1.9 | Horizontal swipe seek (optional) | Only if it does not fight 1.3/1.4 — gate it behind a setting that is off by default |

Verification: widget tests driving `TestGesture` (tap counts, drag distances,
hold duration, pinch), plus Xvfb screenshots of the ripple and the scrub bubble.

## Phase 2 · Orientation and layout — **rotation done, insets need a device**

- Landscape → fullscreen unless rotation is locked; portrait → exit
  (`OrientationBuilder` + `SystemChrome.setPreferredOrientations`, honouring
  `settings.fullscreenOrientation`).
- Portrait: player on top, details/comments below (already the shape; verify the
  player height and the comment list under it).
- Notches and system bars: `SafeArea` for the windowed player,
  `SystemUiMode.immersiveSticky` + edge-to-edge in fullscreen. Needs a device
  with a notch to confirm.

Verification: widget tests at phone sizes with fake `MediaQueryData(padding: …)`
and a `viewPadding` inset; visual check on device.

Landed: `rotation_policy.dart` + `didChangeMetrics` (`rotation_policy_test`,
8 tests) — landscape enters fullscreen unless `fullscreenOrientation` locks it,
portrait leaves it *only if rotation is what put it there*. Still owed: the notch
and system-bar check, which needs a phone with a notch.

## Phase 3 · Controls overlay — **done**

- Centre: play/pause, next, previous — reorder the current bar so prev/next flank
  play/pause instead of sitting in a flat row.
- Bottom: seek bar + time.
- Top-right: captions, settings (and the existing menu).
- Auto-hide ≈3 s while playing; **never** while paused or buffering (Orin already
  has the paused rule; add buffering). Fullscreen keeps the bar (round 26 rule).

Verification: widget tests over the timer with `pump(Duration)`, plus screenshot.

## Phase 4 · Mini player — **done (bar + card), drag/resize pending**

- Collapse on swipe-down / back, expand on tap, close on flick-away or the ×;
  playback continues (the engine is handed to `PlaybackHost`, never stopped).
- Phone widths (< 640 dp) get a **bar** along the bottom — picture, title,
  `4:12 / 17:08 · channel`, prev / play-pause / next / close. Wider windows keep
  the floating card with the same transport. Shot:
  `docs/shots/round27-mini-bar.png`.
- `mini_player_geometry.dart` is back, written from `mini_player_geometry_test`
  (19/19): default corner, min/max width, snap-to-corner threshold, window-resize
  clamp, bottom-left grip resize with a fixed anchor, and remembered-rectangle
  restore with a `-1,-1,0` sentinel.
- Still owed: the *card's* drag / snap / resize gestures on desktop, which is UI
  over the geometry that now exists. No phone behaviour depends on it.

## Phase 5 · Background audio and system integration (Android) — **written, unverified**

New platform work, no equivalent today (`data/platform_pip.dart` is PiP only):

- `audio_session` (or a small platform channel): request music focus, pause on
  call, duck for notification, resume after; pause on headphone/Bluetooth
  disconnect.
- Foreground service + `MediaSession` for audio-only playback with lock-screen and
  notification controls (artwork, title, channel, play/pause, next/prev).
- `wakelock`: keep the screen awake while playing, release on pause/exit.
- Hardware keys: volume via the platform's own stream; headset play/pause/next
  through a media button receiver.

Verification: cannot be verified here — this sandbox has no Android device or
emulator. Deliverable is code + unit tests for the Dart side + a written device
checklist (call arrives, headphones unplugged, lock screen controls, notification
artwork). **Round-25-style honesty applies: if it isn't tested on a phone, it
isn't claimed as working.**

## Phase 6 · Playback quality — **done**

- Auto by default (already `stream_policy`/`capForNetwork`); add the explicit
  mobile-data limit and the menu entries (Phase 7).
- Buffering spinner and buffered range on the bar — partially present; wire the
  buffer chip to the new bar.
- Errors: clear message + retry with a **fresh** stream (the round-26 rule; must
  be re-applied to whatever player code Phase 0 lands).

## Phase 7 · The settings menu — **done**

`player_menu.dart` (missing — Phase 0) plus new entries:

| Group | Items |
|---|---|
| Main | Quality (Auto / Higher / Data saver / Advanced → 144p…4K), Captions (off / language / auto / translate), Speed 0.25×–2× with Normal, Audio track (only when >1) |
| Additional | Stable volume, Loop video, Ambient mode, Sleep timer (already present), Lock screen (touch lock), Video zoom/fit, Playback in feeds |

Each item needs a persisted setting in `OrinSettings` (one field, one migration,
one test), a menu row, and — for the ones that change playback — an engine call.

## Phase 8 · Feed autoplay previews — **done**

`Playback in feeds` setting + muted inline preview on hover/focus in the feed.
Lowest risk, ships last.

Landed: `data/feed_preview.dart` decides when a preview may play (setting,
reduced motion, hover, live streams, something already playing, dwell) and owns
one reused silent engine; `features/home/feed_preview_host.dart` is the pointer
and the paint, wired into `VideoCard` and hooked up once in `main.dart`.

---

## Order and checkpoints

```
Phase 0  tree restored                                     ← needs your decision
Phase 1  gestures            widget tests + screenshots
Phase 2  orientation         widget tests + device
Phase 3  overlay             widget tests + screenshot
Phase 4  mini player         widget tests + screenshot
Phase 6  quality/errors      widget tests
Phase 7  settings menu       widget tests + screenshot
Phase 8  feed previews       widget tests
Phase 5  background/audio    code + device checklist      ← last, cannot verify here
```

Each phase lands the way rounds 25/26 did: `flutter analyze lib` clean, whole
suite green, Linux release build, Xvfb screenshots for anything visual, notes in
`docs/`, and a version bump only when a whole round is done.

## What I need from you to start Phase 1 today

Anything on Phase 0 (restore vs. rebuild vs. skip). Until that is answered I can
only work on code that Phase 0 will not rewrite — and in this tree that is very
little: the player chrome, the menu and the mini player are all scheduled for
replacement.
