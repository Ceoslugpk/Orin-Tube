# Phase 5 — background audio: device checklist

Everything below is **written, not verified**. This sandbox has no Android
device and no emulator, and the Kotlin half has never been compiled — there is no
Android SDK here either. Treat this page as the test plan for the first run on a
phone, not as a claim.

What is code-complete:

| Piece | File |
|---|---|
| Foreground service, MediaSession, audio focus, becoming-noisy, notification | `android/app/src/main/kotlin/dev/orin/orintube/OrinMediaSession.kt` |
| Manifest: service, permissions | `android/app/src/main/AndroidManifest.xml` |
| Channel both ways, keep-awake flag, POST_NOTIFICATIONS request | `MainActivity.kt` (`dev.orin.orintube/playback`) |
| Payload, commands, no-op off Android | `lib/data/background_audio.dart` |
| Engine → card, commands → engine | `lib/data/playback_broadcast.dart` |
| Wiring, audio-only in background, screen awake | `lib/features/watch/watch_page.dart`, `lib/data/playback_host.dart` |

Dart-side tests: `test/background_audio_test.dart`.

---

## Before anything else

1. `flutter build apk --debug` — the Kotlin has never compiled. Expect the first
   build to be where syntax and API-level mistakes surface.
2. Check the Kotlin API levels against `minSdk`: `startForeground(id, notif,
   FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)` needs API 29, the notification
   channel API 26, `registerReceiver(..., RECEIVER_NOT_EXPORTED)` API 33. All are
   guarded, but the guards only help if they compile.

## Background play

- [ ] Play a video, press Home. Audio continues.
- [ ] Lock the screen. Audio continues for at least five minutes (this is the
      foreground service; without it Android kills the process).
- [ ] Unlock. The video picture is back, at the same position.
- [ ] Turn on *Pause on background* in Settings → Playback. Play, press Home.
      Audio pauses and the notification shows a play button.

## The notification and lock screen

- [ ] The notification shows title, channel and the video's thumbnail.
- [ ] Play/pause in the notification works, and its icon follows the state.
- [ ] Next and previous work when the queue has a neighbour, and do nothing
      (and look disabled) when it does not.
- [ ] Tapping the notification opens the app on the same video.
- [ ] The lock screen shows the same card and the same controls.
- [ ] On Android 13+ the first video you open asks for notification permission,
      with Android's own dialog. Record which moment it appears at.
- [ ] Deny it: playback still works, audio continues in the background, and the
      card is absent — that is the documented behaviour, not a bug.
- [ ] Open a second video: the dialog must **not** appear again.
- [ ] Grant it from Settings → Apps → Orin → Notifications, then play something:
      the card appears without a restart.

## Where the permission is asked from

`PlaybackBroadcast.attach()` — that is, the moment a watch page opens for an
engine this app owns, on Android only, at most once per run. It is
fire-and-forget: the result of the dialog is never awaited by anything that
plays. `BackgroundAudio.requestPostNotifications()` answers with the *current*
state, so a caller may use it to explain itself; nothing currently does.

Verbs on the channel: Dart → Kotlin `requestNotifications`, Kotlin → Dart a
single `bool`. Kotlin is `MainActivity.requestNotifications` plus
`onRequestPermissionsResult` (request code 41); the pending Dart call is kept in
`notificationResult` and answered exactly once, so a second ask while the dialog
is up returns `false` instead of leaking the first.

## Audio focus

- [ ] Start music in another app, then play a video in Orin: the other app
      pauses (Orin asked for music focus).
- [ ] Trigger a notification while a video plays: the volume dips and returns.
      It must not pause.
- [ ] Take a phone call: playback pauses; hanging up resumes it.
- [ ] Ask the assistant something: playback pauses for the prompt and resumes.

## Headphones and Bluetooth

- [ ] Playing with wired headphones, pull the plug: audio pauses (this is
      `ACTION_AUDIO_BECOMING_NOISY`; the alternative is music in a quiet train).
- [ ] Playing over Bluetooth, walk out of range: audio pauses.
- [ ] The headset's play/pause button toggles playback; the next/previous
      buttons change track when the queue has them.
- [ ] Hardware volume keys change the media stream, not the ringtone.

## Screen and battery

- [ ] A video left playing does not dim the screen or trigger the lock timeout.
- [ ] Pause, wait for the display timeout: the screen dims as usual (the flag is
      released).
- [ ] Play with *Pause on background* off, press Home for ten minutes: battery
      use is closer to audio than to video (the video track is dropped).

## Known limits, stated on purpose

- **Audio track switching while backgrounded** reopens the audio player; the
  notification survives, but the position resets by the network gap. Untested.
- **The artwork fetch** is a plain `HttpURLConnection` on a worker thread with no
  disk cache: a cold start re-downloads a thumbnail. Acceptable, not optimal.
- **No `androidx.media`**: the platform `MediaSession` covers everything here,
  but Android Auto and Wear are out of scope without it.
- **Desktop is untouched**: no media session, no meter, no keep-awake — the
  window manager handles the last one, and the other two do not exist there.
