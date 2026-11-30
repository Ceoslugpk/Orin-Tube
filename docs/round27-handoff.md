## 0 · Read this first (round 29)

The round-27 handoff below says no Kotlin in this repo has ever been compiled.
That is no longer true, and the first attempt is what broke `0.1.0+27`:

> `OrinMediaSession.kt:309` — `Unresolved reference 'SEMANTIC_ACTION_PLAY'`

Four `Notification.Action.SEMANTIC_ACTION_*` names were invented; they do not
exist at any API level. They are gone (media transport is `PlaybackState`, which
the session already publishes), the notification's action list is built from what
exists, and the small icon is now a real silhouette (`R.drawable.ic_stat_orin`)
instead of the launcher disc. Full write-up: `docs/round29-build-fix.md`.

**Install `0.1.0+29`**, not `+27`: it is the first build whose Kotlin half has
been through a compiler.

To keep it that way, `tool/check_kotlin.sh` compiles all five Kotlin files
against a real `android.jar` in about nine seconds:

```sh
curl -o /tmp/platform-36.zip https://dl.google.com/android/repository/platform-36_r01.zip
unzip -d /tmp/sdk /tmp/platform-36.zip '*/android.jar'
tool/check_kotlin.sh /tmp/sdk/android-36/android.jar      # -> kotlin: OK
```

Run it before every build. It is not a substitute for Gradle — resource merging,
R8 and the manifest are still Gradle's job — but it is exactly the class of error
that got through last time, and it costs less than a minute.

The splash and the icons are in this build too (round 28): the animated mark with
its halo and wordmark, the brand launch window, and the generated icon set for
Android, iOS, macOS, Windows and Linux. See `docs/round28-branding.md`.

# Round 27 — build and test handoff

Everything in this round that could be written has been written, tested and
committed. What has **not** happened is any of it running on Android: this
sandbox has no Android SDK, no emulator and no phone, so not one line of the
Kotlin in `android/app/src/main/kotlin/dev/orin/orintube/` has ever been
compiled. That is the first thing to fix, and it is expected to hurt a little.

## 1 · Build it

```sh
flutter pub get
flutter build apk --debug          # or --release for the app you keep
```

- Flutter **3.50.1** / Dart 3.14 is what this tree was written and tested
  against. `pubspec.yaml` says `version: 0.1.0+27`.
- `android/app/build.gradle.kts` takes `compileSdk`/`minSdk` from Flutter's
  defaults; the Kotlin guards against API 26/29/33 features are all behind
  `Build.VERSION.SDK_INT` checks, but a guard only helps if it compiles.
- The debug APK installs over the previous one. Nothing in this round changes the
  application id or the launcher icon aliases.

### If the Kotlin does not compile

The four files that are new or changed this round, in the order a compiler will
reach them:

| File | What it does | Most likely first error |
|---|---|---|
| `OrinMediaSession.kt` | foreground service, `MediaSession`, audio focus, becoming-noisy, notification | a notification-builder or `MediaSession` API used above the level it was added in |
| `MainActivity.kt` | channel both ways, keep-awake, PiP, metered network, **notification permission** | `checkSelfPermission` / `requestPermissions` signature, or the `Result` plumbing |
| `OrinExtractor.kt` | the WebView poToken player and the SABR hand-off | untouched this round; only listed because it is in the same build |
| `AndroidManifest.xml` | service + permissions, `POST_NOTIFICATIONS` | `foregroundServiceType` needs `FOREGROUND_SERVICE_MEDIA_PLAYBACK` on API 34+ |

Nothing in Dart depends on the Kotlin compiling: on a desktop build, and in
every test, `BackgroundAudio.supported` is false and the whole bridge is inert.

## 2 · Test it

```sh
flutter analyze lib                                   # clean, this tree
flutter test --exclude-tags live -j 2 -r compact      # 510 passed / 33 failed
```

The 33 failures are **older than this round** and are all in 27 files that
reference modules this workspace never received back (round-18–26 audits,
`app/header_bar`, `data/network_status`, `features/reminder/*`,
`download_pill`, …). Nothing under `features/watch/`, `player`,
`data/background_audio` or `data/feed_preview` fails. `docs/round27-plan.md`
lists them file by file.

Then walk `docs/phase5-device-checklist.md` — background play, the notification,
the permission dialog, audio focus, headphones, screen and battery. It is
written as a phone test, not as a claim.

## 3 · What to look at first, in order

0. **The icon and the splash** — round 28 replaced Flutter's stock launcher mark
   on all five platforms and added the animated splash
   (`docs/round28-branding.md`). Long-press the icon, check the three variants in
   Settings → Appearance, then cold-start the app: the launch window should be
   `#07070A` with the mark, and the mark should carry straight on into the
   animation. Launch it twice — the second start is the warm one, where the
   floor is what you see.

1. **The notification permission** (Android 13+): the dialog should appear once,
   the first time a video opens, and never again. Denying it must not stop
   playback — only the card disappears.
2. **Background audio**: press Home mid-video, then lock the screen for five
   minutes. The foreground service is what keeps the process alive.
3. **Fullscreen insets**: go fullscreen on a phone with a cutout. The back
   button and the bottom bar should sit clear of the notch and the gesture bar
   while the picture still runs edge to edge (`player_insets.dart`).
4. **Rotation and the mini player**: turn to landscape (fullscreen unless locked
   in Settings), swipe down (mini player bar), tap it (back into the video).
5. **Gestures**: double-tap to seek with the running total, hold for 2×, pinch to
   fill/fit, drag the bar and slide up for quarter-speed scrubbing.

## 4 · Known gaps, stated rather than hidden

- **The Kotlin is unverified.** See above. This is the whole of the risk.
- **Insets are tested, not seen.** `player_insets_test` pins the rule; a photo of
  a real notch is the proof.
- **The mini player's remembered position** is written on drag end through
  `Session.library`, which a widget test does not have; the geometry that
  restores it (`miniRestoredRect`) and the settings round trip are tested.
- **Desktop-only still**: the floating card is only reachable at ≥ 900 dp; a
  phone gets the mini player bar. `mini_player_card_test` covers the drag, snap,
  grip resize and window shrink headlessly.
- **Screenshots** in `docs/shots/` predate the last two sessions: the feed
  previews and the drag/resize affordances are invisible in a still frame (one
  needs a hover, the other a pointer), so no picture is claimed for them.
