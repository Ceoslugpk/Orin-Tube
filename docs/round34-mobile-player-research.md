# Round 34 — the mobile player, researched against LibreTube

The eight items are the R27 plan. This round is research only: what LibreTube
actually does, file by file, so the mobile player is built from a known-good
design instead of invented. Background audio gets the deepest pass, because it is
the one item that cannot be approximated — either the process survives the screen
going off or it does not.

Everything below was read from LibreTube's `master` at the commit that last
touched each file (`AndroidManifest.xml` last changed in `99b70bb`). Paths are
given so each claim can be checked rather than trusted.

## The stack difference that decides everything

| | LibreTube | Orin Tube |
|---|---|---|
| Language / UI | Kotlin, Views + MotionLayout | Dart/Flutter |
| Player | Media3 **ExoPlayer** | **libmpv** via `media_kit` |
| Background audio | Media3 `MediaLibraryService` in a `mediaPlayback` foreground service | does not exist in R25 |
| Session / notification | Media3 `MediaSession` + `DefaultMediaNotificationProvider` | does not exist in R25 |
| Gestures | `GestureDetector` + `ScaleGestureDetector` on a `PlayerView` | R27–R31 line had Flutter gestures; R25 has none |
| Quality | `DefaultTrackSelector` track parameters | our own stream policy (`pickVideo`, `capForNetwork`) |

Three consequences worth stating before any code:

1. **ExoPlayer gives LibreTube audio focus, becoming-noisy and wake lock for free**
   — three constructor flags. libmpv gives us none of that; every one has to be
   asked for explicitly from Kotlin.
2. **Media3 gives LibreTube the notification for free** — `DefaultMediaNotificationProvider`
   builds a MediaStyle notification, transport actions, and a seek bar from the
   session. We have to draw ours.
3. **ExoPlayer lives in the service; libmpv lives in the Flutter engine.** That is
   the real work in item 5, and it is architectural, not decorative.

## What R25 has today

`android/app/src/main/…`: four Kotlin files (`MainActivity.kt`,
`OrinExtractor.kt`, `OrinIconAlias.kt`, `OrinPoToken.kt`), **one** permission —
`INTERNET` — and no `<service>`, no `<receiver>`, no media session. So on the
mobile side, items 1–8 are all absent, and half of item 5 is not "make it better",
it is "make it exist".

The R27–R31 line built that half already: `OrinMediaSession.kt` (466 lines),
`FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MEDIA_PLAYBACK`, `POST_NOTIFICATIONS`,
`WAKE_LOCK`, and a `<service android:foregroundServiceType="mediaPlayback">`. That
file compiled against a real `android.jar` in R29. It is the fastest honest route
to item 5: lift it into R25 rather than rewrite it.

---

## 5 · Background audio — the full chain in LibreTube

This is the item the user singled out, so it is documented end to end, in the
order Android requires it.

### 5.1 Manifest

`app/src/main/AndroidManifest.xml`:

```xml
<uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK" />
<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />
<uses-permission android:name="android.permission.WAKE_LOCK" />
<uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />
<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED" />
```

```xml
<service
    android:name=".services.OnlinePlayerService"
    android:enabled="true"
    android:exported="false"
    android:foregroundServiceType="mediaPlayback">
    <intent-filter>
        <action android:name="androidx.media3.session.MediaSessionService" />
    </intent-filter>
</service>
```

`OfflinePlayerService` is declared identically; `DownloadService` and
`PlaylistDownloadEnqueueService` use `foregroundServiceType="dataSync"`.
`OnClearFromRecentService` and a `NotificationReceiver` sit beside them.

Two activity details that matter more than they look:

* `MainActivity` is `launchMode="singleTask"` with
  `configChanges="…orientation|screenSize|smallestScreenSize…"` and
  `supportsPictureInPicture="true"`. **singleTask is what makes tapping the
  notification land back in the player instead of a fresh task**, and the
  `configChanges` list is why rotating does not recreate the activity (item 2).
* An `<intent-filter>` for `android.intent.action.MUSIC_PLAYER` +
  `CATEGORY_APP_MUSIC` — that is how the system recognises the app as a music
  player at all.

### 5.2 The service is the media session

`services/AbstractPlayerService.kt`:

```kotlin
abstract class AbstractPlayerService : MediaLibraryService(), MediaLibrarySession.Callback
```

`onCreate()` builds three things in order: `NowPlayingNotification` →
`setMediaNotificationProvider(...)` → `createPlayerAndMediaSession()`. Inside
that last one:

```kotlin
val trackSelector = DefaultTrackSelectorWithAudioQualitySupport(this)
val player = PlayerHelper.createPlayer(this, trackSelector)
// prevent android from putting LibreTube to sleep when locked
player.setWakeMode(if (isOfflinePlayer) C.WAKE_MODE_LOCAL else C.WAKE_MODE_NETWORK)
```

`setWakeMode` is the wake lock: **there is no manual `PowerManager` code in the
service** — Media3 acquires the partial wake lock itself because `WAKE_LOCK` is
declared. The `WAKE_MODE_NETWORK` variant keeps the Wi-Fi radio up too, which is
what stops playback dying mid-video on a locked phone.

Then `MediaLibrarySession.Builder(this, forwardingPlayer, this)` with a
`MediaSessionForwarder`, and `onConnect` adds the custom commands and
`COMMAND_SEEK_TO_NEXT/PREVIOUS` to what controllers (the notification, Android
Auto, a Wear device) may call.

Control reaches the service through four custom commands, not through bindings:

```kotlin
START_SERVICE_ACTION      // create the service, then startPlayback()
STOP_SERVICE_ACTION       // onDestroy()
RUN_PLAYER_COMMAND_ACTION // quality, audio track, captions, skip silence, …
RELOAD_VIDEO_ACTION       // re-resolve the current video
```

`RUN_PLAYER_COMMAND_ACTION` is a bag of keys — `SET_RESOLUTION`,
`SET_AUDIO_LANGUAGE`, `SET_AUDIO_ROLE_FLAGS`, `SET_CAPTION_TRACK`,
`SET_VIDEO_TRACK_TYPE_DISABLED`, `TOGGLE_AUDIO_ONLY_MODE`, `SKIP_SILENCE`,
`PLAY_VIDEO_BY_ID`, `PLAY_NEXT_VIDEO`. That single funnel is how the UI changes
anything about playback once the player lives in a service.

### 5.3 Audio focus and becoming-noisy — two flags

`helpers/PlayerHelper.kt`, `createPlayer()`:

```kotlin
val audioAttributes = AudioAttributes.Builder()
    .setUsage(C.USAGE_MEDIA)
    .setContentType(C.AUDIO_CONTENT_TYPE_MOVIE)
    .build()

return ExoPlayer.Builder(context)
    .setHandleAudioBecomingNoisy(true)   // pause when headphones are pulled
    .setAudioAttributes(audioAttributes, /* handleAudioFocus = */ true)
    .build()
```

That is the whole of it: `handleAudioFocus = true` means a phone call, a
navigation prompt or another player ducks/pauses LibreTube without any listener
code of theirs. `setHandleAudioBecomingNoisy(true)` is the headphone-unplug case.

**For us this is the gap.** libmpv requests no Android audio focus. In Orin Tube
we have to call `AudioManager.requestAudioFocus(...)` with
`AUDIOFOCUS_GAIN`/`AUDIOFOCUS_LOSS_TRANSIENT` handling ourselves and register a
`BroadcastReceiver` for `AudioManager.ACTION_AUDIO_BECOMING_NOISY`, forwarding
both to the engine as pause/resume/duck. That is a real file of Kotlin we do not
have yet.

Also relevant: a load control that will not stall on a locked phone —
`setBufferDurationsMs(min 10 s, bufferingGoal from the user's preference,
default 50 s)` and a 3-minute back buffer.

### 5.4 Audio-only playback — the trick itself

Background playback is **not a second player**. It is the same session with the
video track switched off:

```kotlin
// OnlinePlayerService.onServiceCreated
isAudioOnlyPlayer = args.getBoolean(IntentData.audioOnly)
trackSelector?.updateParameters { setTrackTypeDisabled(C.TRACK_TYPE_VIDEO, isAudioOnlyPlayer) }
```

and reversible at runtime through `PlayerCommand.TOGGLE_AUDIO_ONLY_MODE`. Because
it is the same player with the same position, coming back to the video is a
track re-enable, not a re-resolve — no rebuffer, no jump. **This is the design
decision to copy**: an "audio only" mode of one engine, not a separate audio
engine.

The mpv equivalent is `vid=no` (`player.setProperty('vid', 'no')` in media_kit),
which also stops the decoder doing video work — the data saving is real, not
cosmetic.

### 5.5 Starting it — `BackgroundHelper`

`helpers/BackgroundHelper.kt`:

```kotlin
fun playOnBackground(context: Context, playerData: PlayerData) {
    // remove the PlayerFragment, then:
    stopBackgroundPlay(context)
    startMediaService(context, service, bundleOf(
        IntentData.playerData to playerData,
        IntentData.noInternet to noInternet,
        IntentData.audioOnly to true
    ))
}
```

`startMediaService` builds a `SessionToken` for the service, connects a
`MediaController` asynchronously, sends `START_SERVICE_ACTION` with the bundle —
and retries after 200 ms on failure, with a comment pointing at
androidx/media#1096 (two services racing to create a session crash). That retry
is a bug they hit; expect to hit it too.

### 5.6 The notification

`util/NowPlayingNotification.kt` implements `MediaNotification.Provider` over
`DefaultMediaNotificationProvider`:

```kotlin
nProvider = DefaultMediaNotificationProvider.Builder(context)
    .setNotificationId(NotificationId.PLAYER_PLAYBACK.id)
    .setChannelId(PLAYER_CHANNEL_NAME)
    .setChannelName(R.string.player_channel_name)
    .build()
...
mediaSession.setSessionActivity(pendingIntent)   // tap → back to the player
nProvider.setSmallIcon(R.drawable.ic_launcher_lockscreen)
```

Three details worth stealing:

* `setSessionActivity(...)` with a `PendingIntent` built by
  `PendingIntentCompat.getActivity(..., FLAG_UPDATE_CURRENT, false)` — this is the
  "tap the notification and you are back in the player, at the same second" path,
  and it only works with `singleTask`/`singleTop` as noted above.
* A dedicated **monochrome** small icon (`ic_launcher_lockscreen`), not the
  launcher icon — the same lesson as our `ic_stat_orin` in R29.
* Custom transport buttons are delivered as a **broadcast** back to the fragment
  (`PlayerHelper.getIntentActionName(context)` + `PlayerEvent` extra) rather than
  by mutating the session — that is how they keep notification and UI in sync
  without the service knowing about the UI.

### 5.7 The two edge cases they bothered with

* `OnClearFromRecentService` — declared and used so swiping the app out of recents
  stops playback instead of leaving an orphan session; without it users report
  audio that cannot be stopped.
* `pausePlayerOnScreenOffEnabled` (`PAUSE_ON_SCREEN_OFF`, default **false**) — the
  opposite preference, for people who want playback to end when the screen locks.
  Default false is the right default for a video app that has an audio mode.

### 5.8 What this means for a Flutter + libmpv app — the honest problem

ExoPlayer is created **inside** the service, so when the activity dies the player
does not. libmpv in `media_kit` is created **inside the Flutter engine**, so the
question is whether the engine outlives the activity.

The two viable designs:

**A. Cached engine + foreground service (recommended first attempt).**
Create the `FlutterEngine` in a custom `Application`, hold it in
`FlutterEngineCache`, attach each `FlutterActivity` to it, and start the
`mediaPlayback` service when playback begins. The process is foreground, so the
engine is not torn down, so libmpv keeps decoding; the activity is only a view.
This keeps one player and one code path, and it is what `audio_service`-style
apps do. Risk: the engine's `Activity`-scoped plugins (window_manager, video
texture) must tolerate a detached activity, and video texture on re-attach has to
be handled (we already re-open the video track on the CPU path — this is the same
class of problem as R25's `_reopenPictureOnCpu`).

**B. Audio in Kotlin via Media3, video in Flutter.** What LibreTube has by
construction. Reliable, and it makes Android Auto / Wear / lockscreen seek work
properly, but it means two players, two position clocks, and a seam at every
context switch. Only worth it if A proves flaky on a real device.

Either way, four things are ours to write regardless: audio focus, becoming-noisy,
the wake lock (if not inherited), and the notification.

---

## 1 · Gestures

`ui/listeners/PlayerGestureController.kt` — one `GestureDetector` and one
`ScaleGestureDetector` fed from `onTouchEvent` on `PlayerView`.

| Gesture | Implementation detail |
|---|---|
| Double-tap seek | `onDoubleTapEvent`; horizontal position < `LEFT_AREA_VIEW_PERCENTAGE` → rewind, > `RIGHT_AREA_VIEW_PERCENTAGE` → forward, else play/pause. Slop check against `scaledDoubleTapSlop` |
| Repeat-seek by tapping | `onSingleTapConfirmed` inside `DOUBLE_TAP_REPEAT_TIME_THRESHOLD_MILLIS` replays the double-tap — so tap-tap-tap-tap keeps seeking forward without re-pairing |
| Seek amount | `seekIncrement` preference, default **10 s** (this is where "±10 s" comes from) |
| Long press → speed | `onLongPress` sets `longPressInProgress`; speed becomes `FAST_FORWARD_SPEED_FACTOR = 2f`, previous speed kept in `rememberedPlaybackSpeed` and restored on `ACTION_UP`/`CANCEL` |
| Swipe brightness / volume | `onScroll` ignores moves near the border (`BORDER_THRESHOLD`) and horizontal moves (`abs(distanceX) > abs(distanceY)`), then vertical drag on the left half → `BrightnessHelper` (window brightness), right half → `AudioHelper` (stream volume) |
| Pinch | `ScaleGestureDetector`: cumulative `scaleFactor < 0.8` on end → minimise to mini player; `> 1.2` → zoom/fullscreen |
| Locked controls | `areControlsLocked` — `ACTION_DOWN` returns false and shows the lock hint, so nothing can be triggered by accident |
| Landscape top strip | touch starting in the top 10 % of the view in landscape is not consumed, so the status-bar/gesture area still works |

All of it is behind preferences: `PLAYER_SWIPE_CONTROLS`, `FULLSCREEN_GESTURES`,
`PLAYER_PINCH_CONTROL`, `DOUBLE_TAP_TO_SEEK`, `LONG_PRESS_FAST_FORWARD`.

**For us:** R25 has none of it; the R27 line had a Flutter version. The one idea
worth taking from LibreTube that we did not have is **tap-stacking** (single taps
continuing a seek burst) and **not consuming the top strip in landscape** — both
are why LibreTube's player feels less finicky than a naive implementation.

## 2 · Rotation, landscape, insets, measured surface

* `PlayerHelper.getFullscreenOrientation(isVerticalVideo)` maps a preference
  (`FULLSCREEN_ORIENTATION`, default `"ratio"`) to `ActivityInfo`:
  `ratio` → `USER_PORTRAIT` for vertical videos (Shorts) and `SENSOR_LANDSCAPE`
  for normal ones; `auto` → `SENSOR`; `landscape`; `portrait`.
* `autoFullscreenEnabled` / `autoFullscreenShortsEnabled` — enter fullscreen on
  rotation, separately for normal and vertical video.
* `MainActivity` declares `configChanges` including `orientation|screenSize`, so
  rotation does not recreate the activity (and the player keeps its surface);
  `PlayerViewModel.isOrientationChangeInProgress` covers the cases where it does.
* Insets/bars: `toggleSystemBars` in `ui/extensions`, `WindowInsetsCompat` in
  `CustomExoPlayerView` for controller padding; fullscreen is a `Window` the view
  is told about (`currentWindow`), not a global toggle.
* **Measured surface**: `CustomExoPlayerView` extends `PlayerView` and puts the
  video in an `AspectRatioFrameLayout` with a user-chosen `resizeMode`
  (`RESIZE_MODE_FIT` default, plus fill/zoom/stretch) persisted as
  `PLAYER_RESIZE_MODE`. "Picture fit" in item 7 is this preference.

**For us:** R25's watch page uses `AspectRatio`, which is the thing R27 replaced
with a measured surface. Port the measurement, not just the rotation.

## 3 · Controls overlay

`res/layout/exo_styled_player_control_view.xml` — a bottom bar with position,
duration, `TimeBar` progress with **chapter markers** (`exoProgress.clearSegments()`),
current chapter name, and the fullscreen toggle; `useController = false` on the
`PlayerView` so their own XML replaces the stock controller entirely.

Auto-hide is `toggleController(...)` / `hideController()` with a `Handler`; a
single tap toggles.

In PiP, controls come from `PlayerHelper.getPiPModeActions(activity, isPlaying)` —
`RemoteActionCompat`s for rewind / play-pause / forward, with an
`ALTERNATIVE_PIP_CONTROLS` preference swapping forward for next and adding a
**"background mode"** action (headphones icon) that calls `PlayerEvent.Background`
— i.e. PiP has a button that turns the picture off and keeps the audio.

**For us:** that last one is a genuinely good idea and cheap — the PiP action
that switches to audio-only is exactly the affordance people look for and do not
find.

## 4 · Mini player

* Layout: `fragment_player.xml` is a **`MotionLayout`** with a full-player state
  and a mini state; the transition is the animation. No second surface, no second
  player.
* State: `CommonPlayerViewModel.isMiniPlayerVisible` (`MutableLiveData<Boolean>`),
  read by the activity to show/hide the bottom navigation.
* Swipe down minimises (the fullscreen swipe gesture controller watches for it);
  pinch-in also minimises (`scaleFactor < 0.8`).
* Going back to full removes the intermediate fragment only **after the motion
  transition completes** (`addTransitionListener { onTransitionCompleted }`),
  because removing it earlier makes the navigation bar animate wrong. Two of
  their changelog bugfixes are exactly this class of bug ("mini player overlaps
  navigation bar", "mini player minimized when opening video via link").
* Playback is never restarted across the transition — same player, different
  bounds. That is the "adopt, don't restart" requirement in item 4, and it is why
  they get it right: there is only ever one player.

**For us:** R25's mini player exists as a Flutter widget with drag/resize/snap and
a remembered rect, and R27 added adopt-not-restart. What LibreTube adds is the
**visual continuity** (MotionLayout morph between states) and the rule that the
fragment is removed after, not during, the transition. If we want the same feel
we need a shared element / implicit-animation path between the watch page and the
card, not a pop + fade.

## 6 · Playback quality

* `DefaultTrackSelectorWithAudioQualitySupport` (their own subclass) plus
  `SET_RESOLUTION`, applied as
  `setMinVideoSize(Int.MIN_VALUE, resolution)` + `setMaxVideoSize(Int.MAX_VALUE, resolution)`
  — a **ceiling and a floor at once**, which is what makes "1080p" mean 1080p and
  not "up to 1080p, maybe 480p".
* Default quality is **network-aware and screen-aware**:
  `getDefaultResolution(context, isFullscreen)` picks `DEFAULT_RESOLUTION_MOBILE`
  when `NetworkHelper.isNetworkMetered(context)` is true, else
  `DEFAULT_RESOLUTION`, and appends `_no_fullscreen` for the non-fullscreen case —
  so a metered connection and a fullscreen session have separate defaults.
* HDR only offered when `DisplayHelper.supportsHdr(context)`.
* Audio quality handled the same way through the track selector
  (`SET_AUDIO_ROLE_FLAGS`, `SET_AUDIO_LANGUAGE`).

**For us:** our `stream_policy.dart` already has `effectiveMaxHeight` +
`capForNetwork(slow:)` (R25 applies it on the watch page). What we do not have is
LibreTube's split: **metered** vs **unmetered** defaults (ours keys off "slow
link" only), a **floor** as well as a ceiling, and separate defaults for
fullscreen and inline. Those are three small, testable changes to
`stream_policy.dart`, independent of the UI work.

## 7 · The settings menu

The player's own sheet is `ui/sheets/PlaybackOptionsSheet`; per-video quality,
audio track and captions come from `CustomExoPlayerView` popups. The full set they
expose in player settings:

| Ours (item 7) | LibreTube's mechanism |
|---|---|
| quality | `SET_RESOLUTION`, `DEFAULT_RESOLUTION[_MOBILE][_no_fullscreen]`, `PLAYER_RESIZE_MODE` |
| audio track | `SET_AUDIO_LANGUAGE` + `SET_AUDIO_ROLE_FLAGS` (main / dub / descriptive / auto-generated) |
| subtitles | `SET_CAPTION_TRACK`, `SYSTEM_CAPTION_STYLE`, `RICH_CAPTION_RENDERING`, `CAPTIONS_SIZE` |
| stable volume / leveling | **not present** — LibreTube has `SKIP_SILENCE` instead; our `dynaudnorm` is an mpv advantage |
| ambient / background | audio-only mode (5.4) |
| touch lock | `areControlsLocked` in the gesture controller |
| picture fit | `PLAYER_RESIZE_MODE` (fit / fill / zoom / stretch) |
| sleep | `ui/tools/SleepTimer` + `SleepTimerSheet` (timer that pauses, or stops) |
| loop | `repeatMode` preference + `RepeatModeBottomSheetItem` |
| extras | playback speed (max `8f`), skip silence, SponsorBlock per category, stats |

**For us:** item 7's list maps onto R25 almost one-to-one — R25's
`player_menu.dart` already exists — except "stable volume" (ours, mpv-only) and
"sleep". LibreTube's `SleepTimer` is worth copying as a model: it lives outside
the player so it survives navigation, and it can pause instead of stop.

## 8 · Feed autoplay previews — not a LibreTube feature

The request exists in their tracker — **issue #4768, "Show video preview in
thumbnails" — and is closed as *not planned***. Their feed shows static
thumbnails; there is no hover or dwell preview, and no borrowed player for it.

So for mobile there is nothing to copy. The honest options:

* **Drop it for mobile.** Previews are a pointer affordance. A phone has no hover,
  the data cost is real on metered connections, and neither LibreTube nor NewPipe
  does it. It was in the R27 plan because the R27 plan was written for desktop.
* **Long-press to preview**, muted, in the card, stopping on release — if it is
  wanted at all. That is the gesture other Android video apps use, and it is
  compatible with "one borrowed player".

Recommendation: defer it until items 1–7 work on a phone. It is the only one of
the eight that is a net loss on mobile if done naively.

---

## What can and cannot be verified here

* **Cannot**: run Android. No emulator, no device. The mobile work is verified by
  reading, by `flutter analyze`, by a Kotlin compile against a real `android.jar`
  (`tool/check_kotlin.sh` pattern from R29), and by resource resolution checks —
  never by watching a phone play audio with the screen off. The user tests.
* **Can**: everything on the desktop side of the shared Dart code (gesture maths,
  stream policy, mini-player geometry, overlays), because those are Flutter tests
  and the Linux build runs here.

## Proposed order

1. **5 — background audio.** The keystone: it forces the service, the session, the
   notification, the permissions and the audio-focus plumbing, and items 3 and 4
   both want the session underneath them. Lift `OrinMediaSession.kt` from the R27
   line, add the four missing pieces (focus, noisy, wake lock, notification), then
   decide A or B on the engine-lifetime question with a real device in hand.
2. **3 — controls overlay**, because it is where the session's state is shown.
3. **1 — gestures**, and **2 — rotation/insets/measured surface** in the same pass;
   they are one layout problem.
4. **4 — mini player** continuity (morph + remove-after-transition).
5. **6 — quality policy** (metered split, floor, fullscreen default) and **7 — the
   settings menu** around it.
6. **8 — feed previews**: deferred, and only as long-press-to-preview if wanted.
