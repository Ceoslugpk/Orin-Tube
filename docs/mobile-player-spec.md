# Orin Tube — mobile player behaviour spec

Captured from the brief on 2026-11-27. This is the target behaviour for the
player on a phone: the reference is the official YouTube app, with the
divergences Orin already decided on (no account, no Premium gate, no cast).

Nothing here is implemented by this document. It is the checklist a round should
be measured against — one row per behaviour, with a column for the code that
owns it.

---

## 1 · Touch gestures

| Behaviour | Notes |
|---|---|
| Single tap shows/hides the controls | |
| Double tap left / right seeks −10 s / +10 s | Repeated taps **accumulate** (+20 s, +30 s) and each shows a ripple on the tapped half |
| Swipe up on the player → fullscreen | |
| Swipe down → leave fullscreen, or minimise to the mini player when already windowed | |
| Pinch → zoom to fill the screen / restore the original fit | Two-step, not free-scale |
| Press and hold → 2× while held, back to the previous rate on release | Rate must be restored exactly, including a user rate of e.g. 1.5× |
| Drag on the seek bar → scrub with a time preview | Preview = target time, not the elapsed clock |
| Slide up while dragging the bar → finer control | Coarser-to-finer mapping, still one gesture |
| Horizontal swipe on the picture → seek | "In some versions"; optional in Orin — do not let it fight the vertical fullscreen swipes |

## 2 · Orientation and layout

- Rotating to landscape enters fullscreen **unless rotation is locked**; rotating
  back exits it.
- Portrait: video on top, details and comments below. Landscape fullscreen hides
  everything else.
- Respect notches and system bars; hide both in fullscreen (immersive).

## 3 · Controls overlay

- Centre: play/pause, next, previous.
- Bottom: seek bar with time.
- Top-right: captions, settings, cast (Orin: cast is not a feature — the slot
  goes to the existing menu or stays empty).
- Auto-hide ≈ 3 s while playing; stays visible while **paused or buffering**.
- (Standing Orin rule from round 26: fullscreen never hides the chrome.)

## 4 · Mini player

- Swipe down, or back, collapses the video into a bar at the bottom.
- The bar shows thumbnail, title, play/pause and close.
- Tapping expands the full player; swiping it away closes it.
- Playback continues while the user browses.
- (Orin ships a draggable, snappable, resizable card rather than a bar; the
  behaviours above are the contract, not the shape.)

## 5 · Background

- Audio-only background play with lock-screen and notification controls.
- The media notification shows artwork, title, channel, play/pause and
  next/previous.
- Orin: not a Premium gate — if it ships, it ships for everyone.

## 6 · Audio and system behaviour

- Requests audio focus; pauses for calls, ducks for notifications, resumes after.
- Pauses when headphones or Bluetooth disconnect.
- Keeps the screen awake during playback.
- Responds to hardware volume keys and headset buttons (play/pause, next,
  previous).

## 7 · Playback quality

- Automatic by default, limitable on mobile data.
- Buffering shows a spinner; the buffered range is drawn on the seek bar.
- Errors show a clear message **with a retry**.

## 8 · Settings menu (the player's own gear)

Main items:

- **Quality** — Auto (recommended), Higher picture quality, Data saver, and
  Advanced listing exact resolutions 144p → 4K.
- **Captions** — on/off and language, including auto-generated and translated.
- **Playback speed** — 0.25× to 2×, Normal at 1×.
- **Audio track** — shown only when the video has more than one language or dub.

Additional:

- **Stable volume** — evens out loud and quiet passages.
- **Loop video** — repeats the current video.
- **Ambient mode** — soft glow around the player.
- **Sleep timer** — stops playback after a set time.
- **Lock screen** — disables touch controls so a tap cannot interrupt playback.
- **Video zoom / fit** — where available.
- **Playback in feeds** — controls autoplay previews.

---

## Round checklist

Fill this in before a round starts, so the work is scoped by evidence rather
than by memory. `have` / `partial` / `missing` are about the **phone** build; a
desktop-only implementation counts as partial.

| Area | State | Where it lives |
|---|---|---|
| Tap to toggle chrome | | `features/watch/player_gestures.dart`, `watch_page.dart` |
| Double-tap seek with accumulation + ripple | | `player_gestures.dart` (`_playFlash`, `_TapFlash`) |
| Swipe up/down fullscreen | | `player_gestures.dart` |
| Pinch zoom / fit | | — |
| Hold for 2× | | `player_gestures.dart` |
| Scrub preview + fine control on vertical drag | | `watch_page.dart` `_ScrubBar` |
| Landscape → fullscreen, portrait → exit | | `settings.fullscreenOrientation`, `watch_page.dart` |
| Fullscreen hides system bars / respects notches | | `SystemChrome.setEnabledSystemUIMode` |
| Auto-hide 3 s, stay visible when paused/buffering | | `watch_page.dart` `_scheduleHide` |
| Mini player (collapse, expand, close, keep playing) | | `features/watch/mini_player.dart` |
| Background audio + media notification | | — (`data/platform_pip.dart` is PiP only) |
| Audio focus, calls, ducking, headphone unplug | | — |
| Keep screen awake | | — |
| Hardware volume / headset buttons | | — |
| Auto quality, mobile-data cap | | `data/stream_policy.dart`, `network_status.dart` |
| Buffer range on the bar, spinner, error + retry | | `watch_page.dart` `_ScrubBar.bufferAhead`, `player_sheets.dart` |
| Quality menu (Auto / Higher / Saver / Advanced) | | `player_menu.dart`, `player_sheets.dart` |
| Captions menu (on/off, language, auto, translate) | | `player_sheets.dart` |
| Speed menu 0.25–2× | | `player_sheets.dart` |
| Audio-track menu (only when multi) | | `player_sheets.dart` |
| Stable volume / loop / ambient / sleep / lock / zoom / feed previews | | mixed — verify each |

The two rows that are certainly missing on the phone today are **background
audio with a media notification** and **audio focus / headset handling**: both
need platform work (Android foreground service + `MediaSession`, and
`audio_session`), and neither belongs in the same round as gesture polish.
