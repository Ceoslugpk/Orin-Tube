# 11 · Runbook

Something is broken. Find the symptom, follow the steps, stop when the cause is
named. Every entry ends in a *fix location*, not a workaround.

## 0 · First five things, always

```bash
cd /home/user/orintube
git log --oneline -5 && git status --porcelain      # what am I actually running?
flutter analyze lib                                  # is it even compiling clean?
flutter test 2>&1 | tail -5                          # is it the suite or the app?
tail -30 /tmp/orin.log                               # or wherever the binary's stdout went
df -h /tmp                                           # tmpfs full = bizarre build errors
```

## 1 · The player is a black rectangle

1. Is audio playing? If yes, it is the **video texture** — see 2.
2. If neither plays: `streams` failed. Settings → Diagnostics should have the
   client that failed and its `playabilityStatus`. Ladder: `clients.dart`.
3. `videoOutput`: try `software`, then `hardware`. `auto` is software on Linux.
4. If it goes black only *after* a video ends → the video widget was unmounted at
   completion. It must stay mounted (`07-PLAYBACK.md` §3.3).
5. If it is black only on Linux and everything else works: a second
   `VideoController` exists somewhere. Grep for `VideoController(` — there must be
   exactly one, in `player_engine.dart`.

## 2 · Audio plays, picture does not

- Linux/llvmpipe: expected under Xvfb software rendering for some codecs; check the
  same file on the release binary with `videoOutput: software`.
- Real hardware: `mpv-libs` present? The RPM requires it explicitly.
- Stall: after `stallTimeout` (6 s) the engine retries the video only, on the CPU
  path, then shows the banner. If the banner appears, the *banner's* reason is the
  answer, not the picture.

## 3 · Seek bar jumps backwards, or the video "skips"

Drift correction is fighting a seek. `_seeking` / `_settleWindow` (600 ms) in
`player_engine.dart` exist for this; if it regressed, the sync loop is seeking again
during a seek. Check the two-track positions in Diagnostics.

## 4 · A dialog or toast appears above the splash

`SplashGate` must sit in `MaterialApp.builder`, wrapping the navigator. Hung off
`home` it is under every dialog. `lib/app/orin_app.dart`.

## 5 · Yellow double underline under text

The tree is missing a `Material` ancestor — text inherits Flutter's error style.
Fix by wrapping the surface in `Material(type: MaterialType.transparency)`, never by
changing the text colour. `OrinType` already forces `decoration: none`, so a
failure here means someone built a `TextStyle` by hand.

## 6 · An icon renders as nothing

The asset is probably not in `pubspec.yaml`. Asset lists are **per file** — an
undeclared SVG builds fine and draws nothing (round 35's invisible padlock):

```bash
grep -c 'assets/icons/' pubspec.yaml ; ls assets/icons/*.svg | wc -l
```

## 7 · The feed is empty but nothing failed

- `feedFilters` hiding everything? (`feedHideWatched/Shorts/Live`)
- Not subscribed at all? Home falls back to trends, but Subscriptions is honestly
  empty.
- Bot wall: the ladder exhausted. Diagnostics names the last client.

## 8 · "It works on my machine" / the RPM ships old code

Stale tarball. Run `packaging/linux/make-release.sh` (it regenerates SOURCES and
fails on a version mismatch) — never `rpmbuild` on its own.

## 9 · The window cannot be moved or closed

The desktop chrome wraps the **navigator** in `MaterialApp.builder`. If it is inside
the shell, it disappears on the first pushed route. `lib/app/window_chrome.dart`.

## 10 · Fullscreen fills the layout, not the screen

`SystemChrome` cannot resize a desktop window. Desktop fullscreen must call
`windowManager.setFullScreen`; phones keep `SystemChrome` + orientation.
Wayland behaviour is **unverified** — say so.

## 11 · The player went invisible for a second after the video ended

The video widget was conditionally mounted. It must be mounted unconditionally while
a controller exists; the thumbnail overlay is only for `!engine.hasPicture`.

## 12 · Settings does nothing / a toggle is dead

Every setting must have a consumer (round 10 lesson: DeArrow sat dead for four
rounds). Grep the field name outside `models.dart`:

```bash
grep -rn "useDeArrow" lib --include=*.dart | grep -v models.dart
```

Zero hits outside the model = the bug.

## 13 · Tests fail in a way that looks unrelated

- A pending `Timer` → something on the app path schedules work and the test ends
  first (the splash does this; `await tester.pump(Duration(seconds: 2))`).
- Ambiguous finder → scope with `find.descendant`.
- `OrinColor`/palette in a test → set `OrinColor.palette` first, as
  `test/design_invariants_test.dart` does.
- `test/live_download_test.dart` fails without network — expected.

## 14 · Build fails with strange linker/CMake errors

Check `/tmp` free space first, then `CMAKE_BUILD_PARALLEL_LEVEL=1`, then wipe
`build/linux`. An OOM-killed AOT compile looks like a random C++ error.

## 15 · Rolling back

Artefacts: rebuild from the previous tag/commit with `make-release.sh`.
Code: `git revert <sha>` (per-file commits make this surgical), or reset `main` to
`archive/r31-main`'s tip if the whole line is wrong — round 35's reconciliation is
the only destructive-looking operation performed so far, and it is documented in
`01-PROJECT-STATE.md` §2.
