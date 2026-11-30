# Agent.md — how to work on Orin Tube without breaking it

Read this before touching the code. `Design.md` is the look; this is the process.
Both are normative: if you change behaviour the docs describe, update the doc in
the same change.

Repo: Flutter 3.50.1 desktop app (Linux/Windows/macOS) plus `packages/lt_core`
(pure Dart content engine). The user is a real user of the built artefacts, not a
reviewer of diffs — **a bug they can see is a verification gap on our side.**

---

## 1 · Environment

```bash
export PATH=/home/user/.cache/flutter/bin:$PATH
export PUB_CACHE=/home/user/.cache/pub
```

Headless sandbox: no GPU, no display. Build, test and `flutter analyze` all work;
anything visual needs Xvfb (`tool/measure-interaction.sh` starts its own).

---

## 2 · The loop, in order

```bash
flutter analyze lib                       # must print "No issues found!"
tool/check_kotlin.sh /tmp/sdk/android-36/android.jar   # Kotlin, with a real android.jar
python3 tool/check_android_res.py         # every @type/name and R.type.name resolves
flutter test                              # whole suite, currently green
CMAKE_BUILD_PARALLEL_LEVEL=2 flutter build linux --release
bash tool/measure-interaction.sh          # release binary, X11 clicks, timings
bash tool/smoke-linux.sh                  # 9/9 scripted UI checks on the real binary
```

`tool/check_kotlin.sh` is not optional when `android/app/src/main/kotlin` changes.
It compiles the five Kotlin files with the real `kotlinc` against a real
`android.jar`, and it is the only check in this repo that can catch a made-up
platform symbol. `0.1.0+27` failed to build because of exactly that:
`Notification.Action.SEMANTIC_ACTION_PLAY` was written from memory, does not exist
at any API level, and nothing in the Dart loop could see it. If the jar is
missing the script exits 2 — read that as a failure, not as a skip. Every
`android.*` name goes through `javap` before it goes in.

Never report a UI change as done from `flutter test` alone: widget tests cannot
see paint. Any performance claim must come from the **release** binary under Xvfb,
with build and raster reported separately (`lib/data/frame_stats.dart` →
`SlowFrames` prints `frame: build X ms · raster Y ms`).

---

## 3 · Layout of the code

```
lib/design/      tokens, theme, glass, aurora, shared widgets. No feature logic.
lib/data/        session, API facade, parsers, caches, cookies, frame stats.
lib/features/    one folder per page: home, watch, search, channel, settings, …
packages/lt_core Innertube + third-party clients (SponsorBlock, DeArrow, RYD),
                 parsers, downloader. Pure Dart: no Flutter imports, ever.
tool/            measurement + smoke scripts, benches.
```

Rules that have earned their place:

- **One implementation per behaviour.** Cookie import lives in
  `lib/features/settings/network_actions.dart` and is called by both the Settings
  page and the account popover. A second copy is how the two drifted apart before.
- **Every setting has a consumer.** `OrinSettings` fields are read where they
  matter; a toggle with no reader is a bug (DeArrow sat dead for four rounds).
  When adding a field, add its read site and a test in the same change.
- **Pure logic goes in `lt_core` or a plain function**, so it can be tested with
  no widget, no player, no network. Selection rules, skip decisions, ladders,
  URL building: all pure, all tested.
- **No filesystem walks or network calls in `build()`.**

---

## 4 · Performance rules (the reason for round 10)

The app once felt "stuck" for a reason nobody could see in the widget tree: the
**raster** thread was saturated by a full-window `ImageFilter` blur driven by a
forever-repeating controller, plus specular sweeps on every glass chip.

- Idle means **zero frames**. Verify: two screenshots 3 s apart must be identical
  (`compare -metric AE` = 0).
- No endless `repeat()` controller over anything full-window.
- Long lists scroll with `SliverList.builder`; a settings page is not one widget.
- Blur sigma ≤ 20 for `lg` glass; shadow blur ≤ 30.
- Budgets and the harness: `Design.md` §7, `tool/measure-interaction.sh`.

---

## 5 · Data and honesty

- Everything shown is parsed from a real response. Placeholders are allowed
  *while* loading (skeletons with the same box as the card) — never as a
  substitute for data that did not arrive. Channel logos were once falling back to
  a letter bubble because the parser dropped a field; the fix was in the parser,
  not the widget.
- When something cannot be fetched, say why in the UI, in one sentence, with a
  retry. A black player with no error is a bug.
- Bot walls and 403s: the ladder in `packages/lt_core/lib/src/clients.dart` is the
  single place that decides which Innertube client is used. Do not scatter retries.
### 5a · The player has one lifecycle, and it is not negotiable

`lib/data/player_engine.dart` owns **one** audio `Player` and **one** video
`Player` (the only `VideoController`, the only video texture) for the life of the
process. `PlaybackHost.acquire()` hands that engine out and `release()` does not
take it back; a page calls `close()` on the way out and **never** `dispose()`.

This is not tidiness. Building a second `VideoController` — which is what
"play the next video" used to do — gives you a second video texture, and on Linux
that texture comes up empty: mpv decodes, the audio plays, the screen shows a flat
colour. `test/player_lifecycle_test.dart` fails if `open()`/`close()` dispose
anything or if a third `Player()` appears.

The other half of the same bug is hardware interop: `Settings → Playback → Video
output` (`auto`/`software`/`hardware`, `OrinSettings.videoOutput`) selects whether
mpv hands frames over on the GPU or the CPU. `auto` = software on Linux. If a
picture does not arrive in 6 s the engine retries the *video* only, on the CPU
path, before showing the "picture did not start" banner.

- **Write down what was not verified.** The README and release notes say plainly
  what was built, what was tested, and what was only reasoned about.

---

## 6 · Shipping

```bash
# release artefacts rpms/debs land in /home/user/release/, built by packaging/
ls /home/user/release/
```

Each artefact ships with `MANIFEST.md` (sizes + sha256) and an installers zip.
Bump the round number (`r10`) only after: analyze clean, full test suite green,
release build OK, measurement harness re-run, smoke script 9/9. Update the
changelog with the *measured* numbers, not adjectives.

---

## 7 · Things that will bite you

- `flutter analyze lib` prints `No issues found!` **after** the errors it found in
  a nested package sometimes — run it on `packages/lt_core` separately too.
- Many files use `package:material_ui/material_ui.dart`, not `package:flutter/material.dart`.
  Tests need the same import to see `Color`, `SizedBox`, etc.
- `OrinColor.*` are static getters off the current palette; in a test that means
  setting `OrinColor.palette` first (see `test/design_invariants_test.dart`).
- Widget-test failures are usually ambiguous finders (`find.text('Save')` matching
  a tooltip too) — scope with `find.descendant`.
- `/tmp` is not persisted; anything you want to survive goes under `/home/user`.
- **Text outside a `Material` inherits `_errorTextStyle`.** `MaterialApp` passes
  `textStyle: _errorTextStyle` (red monospace, `decoration: underline`,
  `decorationColor: 0xFFFFFF00`, `TextDecorationStyle.double`) to `WidgetsApp`, and
  anything not under a `Material` gets it. Because our `OrinType` styles only set
  colour/size/weight, `TextStyle.merge` keeps the inherited *decoration* — so text
  looks right but every line is painted with two thin yellow rules. This bit the
  account popover (an `OverlayEntry`). **Any new overlay/popover/dialog body goes
  inside `Material(type: MaterialType.transparency)`.** `test/device_popover_test.dart`
  pins it.
- Do not explain a visible defect away as "the software rasteriser". That is what
  produced the wrong answer for the yellow lines: the evidence (a fixed colour, a
  fixed alpha, identical pixels across the whole line) pointed at paint, and only
  a bisect found it. Bisect the surface — colour the background red, replace the
  content — before blaming the backend.
- `dpkg-deb`/`rpmbuild` run as an unprivileged user here: `chown` in the staging tree
  fails and used to abort `make-deb.sh`. Ownership inside the archive comes from
  `--root-owner-group`, so the chown is now best-effort. Same for `build/deb-root`,
  which may be root-owned from an earlier run — build to a fresh `STAGE`.
- **The player's gesture surface must not contain the chrome.** `PlayerGestureLayer`
  paints a full-size transparent `GestureDetector` above its child; if the child is
  "picture + control bar", that detector claims every press meant for a button and
  the controls are dead (tapping pause toggles the chrome). The picture goes inside,
  the chrome is a sibling above. Symptom to recognise: clicks on controls do
  nothing but the chrome appears/disappears.
- **Reveal-on-hover needs `onHover`, not only `onEnter`.** A pointer that is already
  resting on the picture never "enters" again, so an enter-only `MouseRegion` can
  never bring the bar back after the auto-hide. Throttle the rearm (~500 ms): mouse
  moves arrive dozens of times a second.
- **An `OverlayEntry` inserted from the watch route built and painted nothing** in
  the release build (host built — verified with a `print` in `build` — the frame
  after the insert was rendered, and neither the card nor a plain `ColoredBox`
  appeared). The same entry shape inserted from `OrinShell` painted fine. The
  player menu is therefore an in-page `Positioned` card (`_PlayerMenuLayer`), not an
  overlay. If you need a popover on that route, put it in the page.
- **Static glass is a bug.** `OrinGlass` over static content with nothing moving
  behind it renders as a lighter smear with a diagonal seam (search field round 12,
  description card round 12). Use a flat plate — `OrinColor.fillSoft` + `glassEdge`
  border + the same radius. Glass is for surfaces over the video/aurora.
- **Verifying player clicks from Xvfb: never hard-code pixels.** The control bar
  moves with the window, the video's aspect ratio and the chrome's own animation.
  Detect the glyph row instead: threshold the bottom strip of the picture, cluster
  bright columns, index into the cluster from the right (see the temporary
  `drive*.py` pattern in the round-12 log: `CC, quality, speed, chapters, loop,
  sleep, pip, fullscreen`). Half the round-12 debugging time went to clicking the
  gap between two buttons and concluding the menu did not paint.
- `DebugPrint` throttles: `debugPrint` drops messages under load. When counting
  builds, use `print` behind `// ignore: avoid_print`, remove it before shipping.
- **Settings is tabbed now** — any test that looks for a dropdown or a group has to
  tap the section chip first, and `scrollUntilVisible` must name the page's own
  scrollable (`find.descendant(of: CustomScrollView, matching: Scrollable).first`),
  because the section chip row is a `Scrollable` too.
