# Orin Tube — Release 11

2026-11-28. The whole round is the player. The user's report, in their words:

> First video is ok playing but next all of video showing blue screen only and
> audio playing · once the video is playing there is no button to go back ·
> make sure under video all controls working · player control and youtube width
> looks shit · enhance and make better this image-4 bar also

Five complaints, four causes. None of them was "the decoder is wrong".

## 1 · The blue screen was a lifecycle bug, not a codec

Every video built its **own** `Player` and its **own** `VideoController`. A
`VideoController` is a libmpv video output and a GL texture handed to Flutter, so
"play the next video" meant "throw the old video output away and ask the driver
for a new one". The second texture in a process comes up empty on Linux: mpv
decodes (mpv's log even reports `TextureGL: Resize: (1920, 1080)`), the audio
player keeps time, and the area shows a flat colour — the blue in the screenshot.

The fix is structural, in `lib/data/player_engine.dart` and
`lib/data/playback_host.dart`:

- **One `PlayerEngine` for the process**, created by `PlaybackHost.acquire()` and
  kept. `release()` no longer nulls the host's field (that alone re-created the
  engine every time you came back from the mini player); `adopt()` disposes
  nothing; `close()` only ends playback.
- **Two `Player`s, created once**: the audio player (the clock) and the muted
  video player (the only `VideoController`, so the only video texture). `open()`
  re-opens media on them. `dispose()` is the only teardown, and only the process
  calls it.
- **Watch pages never dispose the engine** — `unawaited(_engine.close())` in
  `dispose()`.

### 1a · …and a second cause behind the first

Hardware interop is how mpv normally hands frames to the compositor, and it is
the path that fails *silently*. On this machine it fails for **every** video:
first video blue, later videos black. `enableHardwareAcceleration: false` on the
`VideoController` (mpv hands over frames on the CPU) renders correctly.

So it is now a setting, not a guess: **Settings → Playback → Video output**
(`auto` · `software` · `hardware`). `auto` picks software on Linux and hardware
everywhere else; `hardware` is there for the machine that proves `auto` wrong.
The stored choice is `OrinSettings.videoOutput`, pushed into the engine by the
watch page before it opens a stream.

If the picture still does not arrive after 6 s, the engine re-opens **only** the
video player on the CPU path (the audio keeps playing, no gap), and only then —
if there is still no frame — shows the banner *"Playing audio — the picture did
not start"* with a retry. Every one of those steps is recorded in
`diag.Diagnostics`.

### Verified

Release binary, Xvfb, no GPU, `xdotool` clicking the first "Up next" row:

| check | before | after |
|---|---|---|
| video texture creations for 3 videos | 1 per video | **1 for the process** |
| video #1 picture | flat colour `rgb(0,13,128)` | real frames |
| video #2 picture (after clicking Up next) | flat colour | **real frames** |
| video #3 picture | flat colour | **real frames** |

## 2 · There was no way back while playing

The back control only existed in the chrome, and the chrome auto-hides 3 s after
playback starts — so on a full-screen video it was simply gone. Now:

- A round back button, **always on screen**, top-left, dark disc + white glyph
  (`_PlayerRoundButton`), at 82 % opacity while the chrome is hidden and 100 %
  while it is up. It pops the page (or leaves fullscreen first).
- **Escape** leaves fullscreen, or the page — bound with
  `HardwareKeyboard.instance.addHandler` from the state, the only mechanism that
  works here (`CallbackShortcuts` inside an overlay never fires).

## 3 · Controls under the video that actually do something

- **Like / dislike** were a toast that said "Orin has no account". True, and
  useless: two visible buttons that did nothing. They are now a **local verdict**
  (`Library.setRating`, persisted in the library file, `1` / `-1` / cleared on a
  second press), shown on the pill. The *count* is still the community's, from
  Return YouTube Dislike.
- **Download** showed a stale label. The page only listened to the *player*, so a
  download that finished while you watched kept saying "Queued" until you left
  the page. The page now listens to the library too. Tapping it when the video is
  already queued or saved opens **Library → Downloads** (new
  `LibraryPage(initialTab:)`) instead of only toasting.
- Share, Save, Queue, Play next: unchanged, and each still opens its sheet or
  acts immediately.

## 4 · Width

The wide layout capped the player at `availableHeight * 16 / 9` as well as at the
space left over, which on a wide window gave the player two thirds of the width
and left a black band between it and the sidebar. The player now takes
**every pixel the 360 dp sidebar does not need**, and its height follows the
*real* frame shape (`engine.aspectRatio`, from `stream.videoParams`) instead of an
assumed 16:9 — a 4:3 upload is no longer letterboxed inside a 16:9 hole.

Non-fullscreen height cap went from 0.58 to **0.72** of the window.

## 5 · The "Up next in N" card

It was a 340 px box in the dead centre of the picture: covering the frame you are
still looking at, too small to say what is coming, and centred, which reads as a
modal error. It is now a **bottom-right card**, where every video player puts
"what plays next":

- the next video's own thumbnail (104 × 59, dimmed, play glyph), so the decision
  needs no reading;
- `UP NEXT IN 4` in spaced caps with tabular figures, so the number does not
  jitter as it counts down;
- `· 3 in queue` when the queue has more after this one;
- the countdown as a 2 px line across the card's top edge;
- **Play now** (filled, brand gradient) and **Stay on this video** (ghost pill);
- a bottom-third scrim only, so the picture above stays readable;
- 220 ms rise-into-place, and a 300 px width when the player is narrower than
  520 px.

## Also changed

- `_ScrubBar` restyled for video: 4 px track, white knob, chapter ticks, time
  labels, chapter caption.
- `_ChromeButton` glyphs are white on the picture, 40 px targets.
- The bar is responsive: volume from 560 px, the extras cluster from 420 px.
- `PaletteMotion` untouched; nothing here re-blurs a surface per frame.

## Verification

- `flutter analyze lib` → **No issues found**
- `flutter test` → **399 / 399** (was 386; +13: `player_lifecycle_test.dart`,
  `library_rating_test.dart`, and the rewritten `autoplay_overlay_test.dart`)
- `bash tool/smoke-linux.sh` → **SMOKE PASS**, every screen painted content
- Release binary under Xvfb: three videos in a row, each with a picture (table in
  §1), chrome, countdown card, and the local-rating pills.
- Clicked in the running app (`xdotool`): the like pill fills and the saved pill
  reads **Saved**, and `~/.local/share/dev.orin.orintube/library.json` gains
  `"ratings": {"dQw4w9WgXcQ": 1}` and the saved entry. Clicking again clears
  both — the toggle works in both directions and survives a restart.

## Not verified

- **A GPU.** This box is llvmpipe. The hardware-interop failure here may not be
  the one on the user's machine, which is why `videoOutput` is a setting and why
  the reuse fix stands on its own: one texture for the process is a correct thing
  to do even where hardware interop works.
- **Android / iOS / Windows / macOS.** Same code, Linux bundle only.
- **The card on a real video.** The screenshot used a synthetic frame; the
  countdown itself was captured in the running app on the previous build.

## Packages

`orin-tube-0.1.0-11.x86_64.rpm` and `orin-tube_0.1.0-11_amd64.deb`, checksums in
`MANIFEST.md`. Unsigned.
