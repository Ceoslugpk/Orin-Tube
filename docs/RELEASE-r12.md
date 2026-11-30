# Orin Tube — Release 12

2026-11-27. Thirteen asks in one round. Most of them were small. Two of them
turned out to be one bug each that had been sitting under the UI the whole time:
the player's control bar was eating its own taps, and a translucent panel over a
static page painted as a smear.

| # | Ask | What shipped |
|---|-----|--------------|
| 1 | Search filter chips touch the cards | chips got their own band and a bottom gap |
| 2 | Sidebar must collapse | real collapse + two missing sidebar settings |
| 3 | YouTube-style search suggestions | suggestion panel, keyboard-navigable |
| 4 | Only Dark and Light | third mode deleted, stored `night` folds to dark |
| 5 | Re-arrange Settings, add the missing ones | tabbed into six sections, five new settings |
| 6 | Skeletons the size of real cards | grid-shaped skeletons, not one block |
| 7 | Logo belongs in the sidebar | lockup in the rail, mark only when collapsed |
| 8 | Tab switching must animate | cross-fade + lift, pages stay alive |
| 9 | Feature parity beyond LibreTube | see §7 |
| 10 | Download becomes a filling circle + % | `DownloadPill` with a real progress ring |
| 11 | Player controls must work, with animation | hit-test fixed, hover reveal, press states, quality switch |
| 12 | Small floating popovers, not full-screen | `PlayerMenuCard` anchored to its button |
| 13 | Comments under the video description | moved out of the sidebar, paged with "Load more" |

## 1 · The player's controls were not receiving taps

Ask 11 was "make sure player controls are working". They were not, and the cause
was structural.

`PlayerGestureLayer` — the widget that handles tap-to-pause, double-tap-to-seek,
hold-to-2× and drag-for-volume — wrapped its child in a **full-size transparent
`GestureDetector` painted above it**:

```dart
Stack(children: [child, dim, Positioned.fill(GestureDetector(...)), hud])
```

The child was the video **and the chrome**, so every press on a control button
was claimed by the gesture surface first. Tapping pause toggled the chrome
instead of pausing; tapping Subtitles did nothing at all. The buttons were never
broken — they were never reached.

The fix splits the picture from the chrome, in `watch_page.dart`:

```dart
Stack(
  fit: StackFit.expand,
  children: [
    PlayerGestureLayer(child: ColoredBox(color: black, child: picture)),
    chrome,   // a sibling, painted above the gesture surface
  ],
)
```

The gesture surface now covers only the picture. Buttons take their own taps;
everything else falls through to the picture.

### 1a · Hover reveals the chrome

The bar also only appeared on a click: the surface had no hover path, so a
playing video looked like it had no controls at all. `PlayerGestureLayer` gained
an `onHover`, fired from a `MouseRegion` with **`onHover` as well as `onEnter`** —
a pointer already resting on the picture stays "entered" forever, so an
enter-only handler can never bring the bar back after the 3 s auto-hide.

### 1b · Controls answer the pointer

`_ChromeButton` and `_PlayerRoundButton` are stateful now: a disc fades in under
the pointer, the glyph brightens, the button dips 4 % on press, and play→pause
cross-fades instead of swapping between two frames. The chrome itself fades *and
lifts* 3 % when it hides — a blink was what made it read as broken.

## 2 · Quality switching, inside the player

There was no quality control at all. There is one now, next to the subtitles
button, and it does not re-open the stream:

`PlayerEngine.switchVideo(format)` swaps **only the video track**, at the position
the audio clock is already at. The audio player *is* the clock in this engine, so
it keeps running; the sync loop corrects the last few milliseconds. Re-opening
the whole stream for a resolution change would drop the audio for a second and
restart the picture — which is why the old sheet-based path felt like a reload.

`Auto` honours `Settings → Video quality`; explicit picks are remembered on the
page so the tick is right and a reload keeps the choice.

## 3 · One card, not five sheets

Ask 12: *"instead of full screen pop ups there should be small floating pop ups"*.
Speed, subtitles, sleep, chapters and quality all used modal bottom sheets — a
scrim over the whole window, a panel sliding up over the picture you were still
watching.

They are now one widget, `PlayerMenuCard` (`lib/features/watch/player_menu.dart`):

- a 264 dp plate **8 px above the button that opened it**, below it when the
  button is near the top of the window;
- the current value ticked, a one-line "why" under each row, a note at the
  bottom;
- Escape or a tap anywhere else closes it, and closing returns the pick to the
  waiting `await`;
- it never covers more of the picture than the button did, and it is not a
  scrim: the video keeps playing at full brightness behind it.

**It is a widget in the page, not an `OverlayEntry`.** An entry inserted from this
route built and laid out and then painted nothing in the release build, while an
identical entry inserted from the shell painted fine. A card parented to the page
has no such failure mode, closes with the page, and needs no `Navigator`.

## 4 · Download is a progress control

The pill used to say "Queued" and then nothing, for minutes.

`DownloadPill` (`lib/features/watch/download_pill.dart`) keeps the pill shape and
turns the glyph into a ring that fills **clockwise with the real byte fraction**
the download manager reports. The label becomes the percentage, the pill tints
with the accent while it runs, and it settles on a check and "Saved". Queued is a
distinct, empty ring — the difference between "waiting" and "moving" is visible
at a glance.

## 5 · Comments are under the description

Ask 13. On desktop the comments used to live in the right-hand column under
"Up next", which made that column a second reading column and hid the comments
from anyone who did not scroll past twelve recommendations. They are now a
section of the main column, directly under the description:

- on desktop the sidebar is "Up next" only;
- on the narrow layout the order is description → comments → up next;
- the list loads on its own, shows how many are in, and pages with **Load more
  comments** — the old build cut the list at twenty with no way past it.

## 6 · The description card painted as a smear

Visible in the release-12 smoke screenshot and fixed in it: the description block
was an `OrinGlass`. A static card of text on a static page has nothing behind it
worth blurring, and on this build the blur layer painted as a **lighter smear
across the left two-thirds of the card, with a diagonal seam running through the
text**.

Same failure, same fix as the search field in the same round: a flat plate —
`OrinColor.fillSoft`, `glassEdge` border, same radius. Glass is for surfaces over
things that move (the player, the tab bar); a text block is not one.

## 7 · What else changed in this round

- **Themes**: `OrinThemeMode.choices` is `[light, dark]`. `night` survives only as
  a parse-compatibility member that `normalize()` folds into `dark`, so an old
  `library.json` still opens. Settings iterates `choices`; the home header button
  is a straight flip.
- **Settings** is tabbed: Appearance · Playback · Downloads · Feed · Privacy ·
  About. New, and wired: **Collapsed sidebar**, **Default speed** (the speed a
  video opens at), **Play next video** (the autoplay guard in `_onCompleted`).
- **Search**: the field is a plain `AnimatedContainer` plate (the `OrinGlass`
  backdrop was the grey rectangle beside the field), suggestions are
  keyboard-navigable, and the chip strip has its own band above the grid.
- **Sidebar**: 232 dp open / 76 dp collapsed, remembered across launches, and the
  lockup lives in the rail — mark only when collapsed.
- **Player menus are reachable from the keyboard**: `c` subtitles, `s` sleep,
  `t` chapters — anchored to the control bar, since there is no pressed button.

## 8 · Verification, and what it does not cover

Verified on this machine (Linux, Xvfb 1400×900, software rendering):

- `flutter analyze lib` → **No issues found!**
- `flutter test` → **406/406 pass**, including new `test/player_menu_test.dart`
  (rows, tick, note, pick) and `test/download_pill_test.dart` (label per state,
  ring drawn, ring repaints with the fraction).
- `flutter build linux --release` → OK.
- `SMOKE=all bash tool/smoke-linux.sh` → **"SMOKE PASS — every screen painted
  content"**. `screenshots/smoke/watch.png` was read back by eye: controls bar,
  Download pill, description plate without the seam, Up next alone on the right.
- The player card was confirmed on screen: hovering the picture reveals the bar,
  the speed button opens the card above it, "Normal" is ticked, the note reads
  under the list.

**Not verified here**, and not claimed: GPU rendering, Android, macOS, Windows;
quality switching against a video that actually offers more than one resolution
("Me at the zoo" has one track, so the menu correctly answers "This video offers
one quality only"); a download actually running to completion inside the pill
(the pill's states and ring are unit-tested, the byte feed is not filmed).
