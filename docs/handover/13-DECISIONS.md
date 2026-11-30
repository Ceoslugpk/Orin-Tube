# 13 · Decisions

Short records of choices someone would otherwise reverse by accident. Each one
names the alternative that was rejected, because "we could just do X instead" is
the sentence that undoes a good decision.

---

### D-01 · Two DASH tracks instead of muxed media
**Context.** YouTube serves video-only and audio-only streams. Muxing needs FFmpeg.
**Decision.** Open both in one `PlayerEngine` and play them side by side.
**Rejected.** Shipping FFmpeg (≈ 20 MB per platform, licence and build cost).
**Consequence.** Drift must be managed explicitly (220 ms tolerance, 600 ms
post-seek window). Never let the sync loop seek during a seek.

### D-02 · One engine for the whole process
**Context.** "Play the next video" used to build a second `VideoController`.
**Decision.** `PlaybackHost` owns one engine; pages `acquire()` and `close()`.
**Rejected.** A player per page, a player per mini player.
**Consequence.** On Linux a second video texture is empty — this is not tidiness,
it is the difference between a picture and a flat colour.

### D-03 · No state-management package
**Decision.** `ChangeNotifier` + singletons + `setState`.
**Rejected.** provider / riverpod / bloc.
**Consequence.** One less layer between a bug and its cause; the cost is discipline
about who writes the `Library`.

### D-04 · One JSON file for the library
**Decision.** `library.json`, atomic write, loaded before the first frame.
**Rejected.** sqlite for library state (sqlite *is* used for cookies, via
`sqlite3`, where the format is somebody else's).
**Consequence.** The whole state is one backup, one diff, one file to corrupt —
which is why writes are atomic and restore validates.

### D-05 · Round 25 is the base; port, do not redesign
**Context.** Rounds 26–31 redesigned the desktop UI; the user rejected the result.
**Decision.** Recover the R25 look and port it forward. No new design direction.
**Consequence.** A visual change is only accepted as a bug fix, with a screenshot
from the release build.

### D-06 · The client ladder is data in one file
**Decision.** `clients.dart` lists clients and their headers; first success wins.
**Rejected.** Retries spread across call sites, per-endpoint client choices.
**Consequence.** When YouTube breaks, exactly one file changes.

### D-07 · Playback policy is a pure function
**Decision.** `stream_policy.dart`: settings + network → height/bitrate/codec.
**Consequence.** Both the watch page and `launchInEngine` must call it. The launcher
skipping the metered check was a real bug (fixed R35).

### D-08 · The splash covers the navigator, not the home route
**Context.** Hung off `home`, the study notice painted over the splash.
**Decision.** `SplashGate` inside `MaterialApp.builder`, wrapping the navigator.
**Consequence.** Dialogs, sheets and pushed routes are all covered; the window
chrome stays above (it belongs to the window).

### D-09 · Splash has a minimum visible time
**Decision.** 1500 ms minimum, then a 320 ms fade; the app builds underneath.
**Rejected.** Gating boot on the animation.
**Consequence.** Tests that mount the app must pump past it
(`await tester.pump(const Duration(seconds: 2))`).

### D-10 · The logo is an approval gate
**Decision.** Two variants generated, one presented, nothing finalised until the
user picks.
**Consequence.** No icon masters, no `OrinMark` change, no release artefacts before
that answer. See `05-BRAND-AND-ICON.md`.

### D-11 · The RPM ships a prebuilt bundle
**Decision.** The spec packages `flutter build linux --release` output; it never
runs Flutter.
**Rejected.** Building Flutter inside `rpmbuild`.
**Consequence.** `make-bundle.sh` must run first — which is why
`make-release.sh` exists and why the spec fails on a version mismatch.

### D-12 · One folder for downloads, flat
**Context.** Files were filed per uploader, which split a channel on rename.
**Decision.** `<folder>/Title [videoId].mp4`, sanitised, with a migration.
**Consequence.** `consolidateChannelFolders()` must stay idempotent.

### D-13 · Downloads live in the OS Downloads folder
**Decision.** `DownloadLocations` prefers XDG/known folders; a setting wins.
**Consequence.** Files survive an uninstall and are where users look.

### D-14 · The desktop window chrome wraps the navigator
**Context.** Inside the shell, min/close vanished on the first pushed route.
**Decision.** Chrome belongs to the window, above all routes.
**Consequence.** Any new overlay that must cover the chrome has to sit above it
(the splash does, one layer inside).

### D-15 · Popovers live in the page on the watch route
**Context.** An `OverlayEntry` inserted from the watch route painted nothing in
release.
**Decision.** `_PlayerMenuLayer` is an in-page `Positioned` card.
**Consequence.** Do not "simplify" it back into an overlay.

### D-16 · Source-text assertions are legitimate tests
**Context.** Some regressions are structural (a widget mounted when it should not
be) and cannot be seen from a widget tree.
**Decision.** Assert on the source string, with a comment naming the round.
**Consequence.** They must be *updated* when behaviour intentionally changes —
rounds 23 and 24 asserted the very bugs round 35 fixed.

### D-17 · Mono is the default accent
**Decision.** `OrinAccent.mono`, neutral R = G = B, no colour except semantic and
the chosen accent.
**Consequence.** Nine accents exist; none of them may change layout.

### D-18 · Three version numbers, one truth
**Decision.** `pubspec.yaml` is the only place the version is written; `updates.dart`
and the RPM spec must be kept equal, and a test enforces the first pair.
**Consequence.** Bumping one is bumping all three, in one round.

### D-19 · Unverified claims are stated, not implied
**Decision.** Every report ends with what could not be tested here.
**Consequence.** Background audio, the phone splash and Wayland fullscreen stay in
`14-KNOWN-ISSUES.md` until a device proves them.

### D-20 · The repository has two histories and `main` mirrors `r25`
**Context.** `main` and `r25` had no common ancestor; the default branch looked
dead for hours.
**Decision.** One merge commit on `main` whose tree equals `r25`'s, every round.
**Rejected.** Force-pushing `main` (would delete the R31 line).
**Consequence.** Never merge `r25` into `main` with a naive `git merge`; the
procedure in `10-BUILD-AND-RELEASE.md` §6 is the one that works.
