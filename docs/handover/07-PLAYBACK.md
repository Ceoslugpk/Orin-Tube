# 07 · Playback

The most delicate subsystem in the app. Read `02-ARCHITECTURE.md` §4 first: the
engine is a process-wide singleton with exactly one video texture, and half the
player bugs in this project's history came from forgetting that.

## 1 · How a video is played

YouTube serves **separate video-only and audio-only DASH streams**. Orin opens both
and plays them side by side, in one `PlayerEngine`:

```
                 ┌──────────── PlayerEngine (lib/data/player_engine.dart) ────────────┐
 OrinApi.streams │  audio Player ──── audio-only stream (m4a/webm)                     │
 → StreamInfo    │  video Player ──── video-only stream ──► VideoController ──► texture │
                 │  one sync timer (2 s) · drift correction · seek settle · recovery   │
                 └────────────────────────────────────────────────────────────────────┘
```

Why not mux: muxing needs FFmpeg. Two players need nothing beyond libmpv, which
`media_kit_libs_video` already ships. The cost is that the two tracks can drift,
and that cost is paid explicitly in §3.

## 2 · Numbers that matter (do not change them casually)

| Constant | Value | Meaning |
|---|---|---|
| `PlayerEngine.syncInterval` | 2 s | how often drift is checked |
| `driftTolerance` | 220 ms | beyond this the audio position pulls the video |
| `_settleWindow` | 600 ms | **after a seek, drift correction stays out of the way** |
| `stallTimeout` | 6 s | no picture in this long → retry the video surface, then show the banner |
| `liveEdgeThreshold` (`kLiveEdgeThreshold`) | 20 s | how far behind live counts as "behind" |
| completion epsilon | last 500 ms | "at the end" |

**Never run drift correction during a seek.** It re-seeks the video repeatedly and
looks like a video that refuses to move — that was round 35 bug #3: audio landed
first, the video looked "behind by more than 220 ms", and it was re-seeked every
2 s. The `_seeking` flag plus `_settledAt` window exist for exactly this. The fix
is `lib/data/player_engine.dart`; the regression test is in
`test/player_recovery_test.dart` / `test/stream_policy_test.dart` neighbourhood.

## 3 · The rules that keep the picture alive

1. **One `VideoController` per process.** A second one gives a second texture; on
   Linux that texture is empty — mpv decodes, audio plays, the screen is a flat
   colour. `test/player_lifecycle_test.dart` fails if a third `Player()` appears.
2. **`close()` never `dispose()`.** The watch page closes the engine on the way
   out; only the process disposes it.
3. **Never unmount the video widget at the end of playback.** It used to be gated
   on `!engine.isCompleted`, which threw away mpv's last frame and left a black
   gap with a thumbnail over it (round 35 bug #7). A finished video still has its
   final picture; the thumbnail overlay is only for `!engine.hasPicture`.
4. **Video output is a setting.** `Settings → Playback → Video output`
   (`auto` / `software` / `hardware`). `auto` = software on Linux. If no picture
   arrives within `stallTimeout`, the engine retries **the video only**, on the CPU
   path, before showing the "picture did not start" banner.
5. **A stale signed URL is not a broken video.** `stream_recovery.dart` allows
   exactly one re-resolve (`isStaleStreamLink`), then the error card is honest.
6. **Seeking is a single operation.** `seek()` sets `_seeking`, seeks both tracks,
   and clears it after the settle window.

## 4 · Background audio (Android)

**Honest limit, state it in every report:** libmpv lives in the activity's Flutter
engine, so playback survives screen-lock/backgrounding only while the activity
lives. There is no separate Dart isolate and no Kotlin-side mpv instance.

- Dart side: `lib/data/background_audio.dart` — turns engine state into the payload
  the media session shows, and system button presses back into commands.
- Kotlin side: `android/.../OrinMediaSession.kt` — foreground service, media
  session, audio focus, notification. The manifest declares
  `OnlinePlayerService` / `OfflinePlayerService` with `mediaPlayback`.
- On a desktop every call in this file is a **no-op**, deliberately: no media
  session, no metered network, no lock screen.
- `pauseOnBackground` (default `true`) decides whether leaving the app pauses.

## 5 · Live streams

- `live_edge.dart` holds the one rule: being behind by less than the manifest
  refresh interval is normal, so "behind" is `> kLiveEdgeThreshold` (20 s).
- The chrome shows **LIVE** instead of elapsed/total, and offers "Go live" only
  when actually behind.
- Duration is not trustworthy on live; never use it for progress arithmetic.

## 6 · The mini player

- It is **metadata over the same engine** (`PlaybackHost.info`), not a second
  player and not a second page.
- `mini_player_geometry.dart` owns where it may sit, how big it may be and where it
  snaps — one place, so a test can hold it to account.
- Position/size persist in `settings.miniLeft/miniTop/miniWidth`.
- Expanding from the mini player **adopts** the running engine (same position, no
  re-resolve). Opening a *different* video clears the card's metadata first.
- Watching a video in a page clears the mini player for that id — otherwise the
  card kept announcing the previous video.

## 7 · Gestures, chrome and keyboard

- `player_gestures.dart` — the gesture layer paints a full-size transparent
  detector *over the picture only*. **The chrome must never be its child**, or
  every press meant for a button is swallowed (`Agent.md` §7).
- Auto-hide: 2500 ms windowed, 3000 ms fullscreen; paused keeps the controls.
  `onHover` is required, not just `onEnter` — a pointer already resting on the
  picture never enters again.
- `player_shortcuts.dart` follows the conventions people already have (space,
  ←/→, J/K/L, F, M, ↑/↓ for volume). Typing must disable them
  (`typing_guard.dart`).
- Fullscreen on desktop is `windowManager.setFullScreen` — `SystemChrome` cannot
  resize a desktop window (round 35 bug #6). On a phone it is orientation +
  `SystemChrome`.

## 8 · Speed, pitch and captions

- Speed is a `settings.playbackSpeed` default plus a per-page override; hold-to-2×
  remembers and restores the previous rate.
- Captions come from the chosen track; size from `captions.dart`. Captions are
  none of the engine's business.
- SponsorBlock segments arrive as seconds and are cut on a normal seek; the mode
  (`auto` / ask / off) is a setting, and the category list is a setting.

## 9 · Testing playback without a phone or a GPU

- `test/player_lifecycle_test.dart` — one engine, no dispose, no second controller.
- `test/player_gestures_test.dart` — gesture maths, no widgets painted.
- `test/player_surface_test.dart` — fit modes and orientation rules.
- `test/stream_policy_test.dart`, `test/stream_pick_test.dart`,
  `test/stream_recovery_test.dart` — which stream, when to retry.
- `test/player_recovery_test.dart`, `test/repeat_test.dart`, `test/live_edge_test.dart`.
- Real clicks and real paint need the release binary under Xvfb:
  `tool/shot-chrome.sh`, `tool/measure-interaction.sh`, `tool/smoke-linux.sh`.

If you cannot verify it, say so — "the picture is fine now" without a release
build and a screenshot is exactly the report this project keeps having to correct.
