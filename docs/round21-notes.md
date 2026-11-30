# Round 21 — cancel a download, and a click that plays

Two reports, then everything else the two reports turned up.

> "When video is downloading there is no way to cancel it directly."
>
> "Click on media player once also have pause and play feature."

Both were true, and both had a concrete cause in this codebase. This file records
the cause, the fix, and the extra defects found while fixing them.

---

## 1. "No way to cancel a download"

### What was there

`DownloadQueue.cancel(videoId)` existed and worked: it sets a flag the transfer
checks between chunks, deletes the `.part` file, and removes the row. The problem
was **reach**: the only control that called it was a bare trash glyph on
Library → Downloads, two navigations away from the video you had just queued.

Worse, the one download control *on the screen where the download was started* —
the Download pill in the player — routed to `_startDownload()`, which:

* for `done` → navigated to Downloads (fine),
* for `queued` → navigated to Downloads (fine),
* for **`running`** → fell through to the quality sheet and let you queue the same
  video a second time, resetting its progress.

So the pill you were looking at while a download ran could not stop it, and could
actively restart it.

### What it does now

| Where | Control | Behaviour |
|---|---|---|
| Player action row | `DownloadPill` — ring + `%` | opens the **download status sheet** |
| Player action row | `DownloadPill` — the `×` inside it | **cancels immediately**, no navigation, no dialog |
| Status sheet | `Cancel download` (danger) | cancels, closes, offers **Undo** |
| Status sheet | `Pause queue` / `Resume queue` | queue-level pause, live |
| Status sheet | `Open downloads` | jumps to the queue page |
| Library row (live) | `Cancel` (labelled, red) | cancels the transfer |
| Library row (done) | trash glyph | asks first — deleting a saved file is the one action here that breaks offline |
| Library banner | `Cancel` | cancels the item in flight, by name |

The status sheet is `lib/features/watch/download_activity.dart`. It shows the real
numbers: `6.3 MB of 183 MB · 0.3 MB/s · 10:27 left` — the byte count from the row,
the speed and ETA measured from two progress samples (one sample is a guess, so
until there are two it shows bytes only).

Cancelling is undoable: the row is removed and a toast offers **Undo**, which puts
the item back in the queue *at the quality it was asked for* (5 s toast, because a
toast you can act on has to stay long enough to aim at).

### Queue defects found while doing it

1. **A pause was recorded as a failure.** The downloader answers "stop" with
   `core.DownloadCancelled` for both cancel and pause; the queue's single `catch`
   filed both as `failed`. Pausing the queue mid-transfer therefore put a
   *failed* row on the Downloads page for a download that was merely paused.
   Now `on core.DownloadCancelled` decides: cancelled → row removed, paused →
   row back to `queued` **with its byte count**, and the `.part` file is kept so
   resuming continues the bytes instead of starting over.
2. **Progress updates threw away the quality you chose.** `_run` rewrote the whole
   `DownloadEntry` on every tick, without `maxHeight` / `audioQuality`, and
   `DownloadEntry.copyWith` did not carry them either. So the first progress
   update lost the 480p you picked, and a resume fell back to the playback
   ceiling. All state changes are now `copyWith`, and `copyWith` carries every
   field.
3. **The cancel flag leaked.** `cancel()` added the id to `_cancelled` even for a
   row that was only queued, and nothing ever removed it. Now only the in-flight
   item is flagged, and the flag is cleared when the transfer ends.
4. A failed row read "Download" on the pill — an idle-looking button over a row
   that says failed. It now reads **Retry** and retries.

---

## 2. "A single click on the player should play/pause"

### Cause: the chrome was a wall

The gesture layer *did* handle a click: `_onSurfaceTap` toggled playback for a
mouse. The click never arrived. The control bar's background was written as

```dart
Container(decoration: BoxDecoration(gradient: …), child: Column(…))
```

and a `BoxDecoration` answers a hit test with *"yes, that point is inside me"*.
The chrome is painted above the picture, so **every pixel of the player became
chrome** while the controls were up — which, on a desktop, is as long as the
pointer is over the picture. Clicking the picture did nothing, and neither did
dragging to scrub or double-clicking for fullscreen.

The scrim is now a `DecoratedBox` inside an `IgnorePointer`, with the controls as
its sibling in a `Stack`. `test/round21_audit_test.dart` keeps both halves of this
as a test: the wrapped version passes a click through, the unwrapped one does not.

### One rule for every device

`_onSurfaceTap` now means the same thing everywhere:

* **one click / one tap = play/pause** (desktop: what every browser player, VLC
  and mpv do; touch: what was asked for),
* the tap also *reveals* the chrome and never hides it, so one tap can never both
  pause the video and take the controls away,
* double click = fullscreen on desktop, ±10 s on touch (unchanged),
* hold = 2× (unchanged), drag sideways = scrub (now reachable while the chrome is up),
* a **play/pause disc** (52 px, flat black, 200 ms in / 300 ms out) flashes the
  glyph the click applied, so a click is never silent.

### The offline player had no gestures at all

`OfflinePlayerPage` was `mk.Video(controller: …, controls: null)` plus a floating
action button. Clicking a downloaded video's picture did *nothing* — no play/pause,
no scrub, no volume. It now uses the same `PlayerGestureLayer` as the online
player: click to play/pause, double click ±10 s, drag to scrub, left half to dim,
right half for volume.

---

## Research that informed the changes

| Question | Source conclusion | Applied |
|---|---|---|
| What does a click on a video mean on desktop? | YouTube, VLC, mpv, every browser player: play/pause; double click: fullscreen | single click → toggle; double click → fullscreen (kept) |
| What does a tap mean on touch? | YouTube mobile: reveal chrome. Other players: toggle chrome. The user asked for pause/play | tap → pause/play **and** reveal chrome (never hide) |
| How do players show the action of a tap? | YouTube paints a disc on the half you double-tapped; the "skip 10 s" label counts repeated taps | play/pause disc added, same flat-black treatment as the existing skip disc |
| How does a download UI handle cancel? | Direct, immediate, with undo — a confirm dialog for a resumable transfer is friction | immediate cancel + 5 s undo toast |
| Should a paused transfer look failed? | No: pause and failure are different states; a queue that lies about them cannot be trusted | `on core.DownloadCancelled` distinguishes them |
| Where should hit-testing be transparent? | Only over the picture; controls own their own pixels | scrim inside `IgnorePointer`, controls above it |

---

## Verification

* `flutter analyze lib` → **No issues found**.
* `flutter test --exclude-tags live` → **485 pass** (469 before; +16 in
  `test/round21_audit_test.dart`, +6 in `test/download_queue_test.dart`).
* `test/download_queue_test.dart` also became *deterministic*: it counted
  event-loop turns (`pumpEventQueue(times: 40)`) and failed on a cold machine with
  the same code that passed warm. It now polls for the state it asserts, and its
  fixtures capture the temp directory instead of reading a shared field that the
  next test reassigns.
* `SMOKE=all bash tool/smoke-linux.sh` → SMOKE PASS.
* RPM payload: `build-info` = `0.1.0+21`, and `libapp.so` contains
  `Cancel download`, `Removed from the queue`, `PlayPauseFlash`.

## Known limitations

* The play/pause disc is **500 ms**; the software renderer in this sandbox paints
  a frame every ~1 s, so it could not be photographed. It is covered by a widget
  test (`one click on the picture flashes the glyph it applied`), and the state
  change it accompanies is photographed (four frames, `screenshots/r21/1–4`).
* Touch behaviour is implemented and unit-tested but was not exercised on a real
  touch device — there is none in this sandbox.
* Android background-download (`WorkManager`) is still not implemented; cancelling
  only covers downloads owned by the app's own queue while it runs.
* `test/live_download_test.dart` still fails before any network call in this
  sandbox (`Binding has not yet been initialized`); excluded via `--exclude-tags
  live`, unrelated to this round.
