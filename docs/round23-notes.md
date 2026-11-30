# Round 23 — the player and the three library screens

Build **0.1.0+23**. Fifteen reported items, all of them fixed in this build, plus
two things found while fixing them (below). 531 tests, `flutter analyze lib
packages` clean, `SMOKE=all` pass.

## What changed, item by item

### 1 · The Download pill was a different size from the pills beside it
`DownloadPill` sized itself from `vertical: 6` padding around a 20 dp progress
ring; `_Pill` sized itself from `vertical: 9` around a 15 dp glyph. They came out
two pixels apart, with the labels on different baselines. Both now take one
number — `OrinSize.actionPill = 34` (`design/tokens.dart`) — and pad only
horizontally. `test/round23_test.dart` renders the pill and asserts its height.

### 2 · Clicking Quality a second time restarted the video, then it hung
`_openQuality` awaited the menu, and when the menu was *dismissed* the result was
`null` — which fell through the `picked == -1 ? null : picked` line as "Auto" and
swapped the video track at the current position. A track swap restarts the
demuxer, which is the second-long black and then the stall. A dismissal now
returns before anything is chosen (`if (!mounted || picked == null) return;`).

### 3 · Fullscreen controls were "not responsive and hiding"
The control bar is a *sibling* of the gesture layer, so pointer motion over a
button never reached the code that re-arms the hide timer: aim at pause, wait a
second, and the bar faded out from under the pointer. The bar now has its own
`MouseRegion` (`_setBarHover`) which parks the timer while the pointer is on it,
and fullscreen waits 5 s instead of 3 s, because the pointer has a whole screen
to cross.

### 4 · Black screen for a few seconds between videos
Two causes, one fix each:
* the video texture paints black until it has a frame — at the start of every new
  stream and again at the end, when mpv lets the last one go. The player now
  paints the video's thumbnail *over* the texture whenever
  `engine.isCompleted || !engine.hasPicture`;
* the thumbnail was fetched at that moment, so it arrived late. It is now
  precached when the stream opens.

### 5 · Every toast is one small glass pill
`showPlayerToast` was a `SnackBar` with `backgroundColor: transparent` and a bare
`Row` inside — so "Added to queue" arrived as loose text with no surface at all.
`showOrinToast` (a real glass pill: `OrinPopupSurface`, tier `sm`, 11.5 pt
caption, two seconds) is now the single implementation, and all eleven
`showSnackBar` call sites across the app go through it — subscriptions, shorts,
the watch page, the player sheets, groups, settings (three), diagnostics, the
playlist page. A second toast replaces the first instead of stacking. The one
toast with an action ("Download cancelled · Undo") stays five seconds.

### 6 · No mouse gestures on the desktop player; volume on the arrow keys
`PlayerGestureLayer` gained `dragGestures` (false on Linux/Windows/macOS, via
`WatchPage._desktopGestures`). With it off, there is no brightness drag, no
volume drag, no scrub drag and no hold-to-2×; the dim overlay never paints.
Volume was already on ↑/↓ (5 % a step) and still is. The "Play next" pill is
gone — it queued the video that was already playing.

### 7 · The queue popup is the download popup
`showQueueSheet` was an `OrinPopupSurface` with a drag handle and no close
button. It is now the `DownloadSheet` shell exactly: `showOrinSheet` →
`OrinGlass(radius: xl)` → 20 pt title, subtitle, `OrinIcons.x` close button at
the top right. The handle is gone; `Clear` sits next to the title.

### 8 · "Up next" never runs out
`lt_core` has had `related(videoId, {continuation})` and `RelatedFeed.nextPage`
all along; `OrinApi.relatedFeed` was throwing the token away. `RelatedBundle`
now carries `nextPage`, `OrinApi.relatedMore(videoId, token)` fetches a page, and
the watch page appends it when the sidebar scrolls within 480 px of the end
(`mergeRelated` drops duplicates — YouTube's pages overlap, and a duplicate key
in that list is a crash). The old `_related.take(12)` cap is gone.

### 9 · Copy the description
A 28 dp copy glyph at the end of the description block (with `Show more` on the
left) copies the text and any hashtags, and says "Description copied" in the new
toast. New 53rd glyph: `assets/icons/copy.svg`.

### 10 · The settings gear stayed white in light mode
The header buttons are `const`, and a const child is skipped when the header
rebuilds — so on a theme change the gear kept the colour it was built with. Each
`OrinHeaderButton` now listens to `ThemeController` itself, and its idle colour
is `OrinColor.ink2` read in that rebuild.

### 11 · No Subscriptions tab in the Library
The Library is what *this device* keeps — history, saves, downloads. The fourth
tab was a thinner copy of the Subscriptions page the sidebar already opens, so it
is gone and the tabs are `History · Saved · Downloads`. `initialTab` shifted one
left; every caller (sidebar Destination rows, the download toast links) updated.

### 12 · History, Saved and Downloads on a desktop
* **History** and **Saved** are now the same card grid as Home and Search at
  ≥ 900 px — with a section header ("Watch history · N videos · this device
  only", "Clear history" on the right) and the card menu for removing an entry.
  Below 900 px the old single-column list is unchanged, because that layout is
  right on a phone.
* **Downloads** keeps the queue banner and gets card rows: 120 dp thumbnail,
  title, progress bar or "Ready offline · container", cancel/trash on the right.
  The column is capped at 1040 dp and centred, instead of stretching a
  `ListTile` across 1600 dp of window.

### 13 · The mini player and the back button
* Back from the player now **minimises**: `_goBack` hands off to `_minimise()`,
  and the header chevron — the back button you can actually see — is wired to
  `_goBack` instead of popping the route itself. Escape and the player's own
  button already went that way; all three now end in the same place. Stopping is
  still the card's ×.
* A watch page that starts playing now clears the card
  (`PlaybackHost.instance.release()` when the id differs), so the old video can
  no longer be left behind when you search, play something else and come back.

## Found while fixing

* The header chevron bypassed `_goBack` entirely (item 13) — the *only* visible
  back button was the one path that did not minimise.
* `dart format` reflowed `onCancel: _download == null ? null : …`, which broke a
  round-21 source guard on the literal string. The guard is now
  whitespace-insensitive: it is guarding behaviour, not layout.

## Verification

```
flutter analyze lib packages      → No issues found
flutter test --exclude-tags live  → 531 passed (508 before, +23 in round23_test)
SMOKE=all bash tool/smoke-linux.sh → SMOKE PASS
```

Live on Xvfb (llvmpipe), build 23: action row with the Download pill in line,
Queue sheet on the Download shell, "Download cancelled · Undo" toast, light-mode
header with a dark gear, Library with three tabs, History as a grid, Downloads as
cards, back → mini player with the right video and title.

Screenshots: `uploads/r23-01-player-actions.png` … `r23-07-player-miniplayer.png`.

## Known limits in this sandbox

* No audio device, so many videos "end" within seconds of opening
  (`diagnostics: playback — ended … within seconds`). The player treats that as a
  broken stream, not as an end, and does not auto-advance.
* llvmpipe rasterises at about one frame a second, so a two-second toast can fall
  between two captured frames; the five-second "Undo" toast is the one to look at
  in the screenshots.
