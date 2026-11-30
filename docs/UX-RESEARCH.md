# Player and shell behaviour: what other platforms do, and what this app now does

Written for round 14 (0.1.0-14). Sources are cited inline as plain links. The
point of the exercise was the user's report — *"only the seek bar responds"*,
*"the header disappears on the video screen"* — and the question behind it: what
do people already expect from a video player and an app shell, so this app can
meet those expectations instead of inventing its own.

---

## 1. Keyboard: the de-facto standard is YouTube's, not ours

YouTube's own help page is the canonical list ([support.google.com](https://support.google.com/youtube/answer/7631406?hl=en)).
The parts that matter:

| Key | YouTube | This app (0.1.0-14) |
|---|---|---|
| `k` / `Space` | play / pause | yes |
| `←` / `→` | ±5 s on the seek bar | **±10 s** (the user asked for 10 s; `j`/`l` also ±10 s) |
| `j` / `l` | −10 s / +10 s | yes |
| `↑` / `↓` | volume ±5 % | yes |
| `m` | mute | yes |
| `f` | fullscreen (Esc leaves it) | yes |
| `c` | captions | yes |
| `0`–`9` | jump to 0–90 % | yes (plus numpad) |
| `Home` / `End` | start / last seconds | not bound (0 and 9 cover it) |
| `/` | focus the search box | opens search (the field is in the header on every page now) |
| `Shift` + `?` | shortcut cheat sheet | not built yet — see §6 |

Two findings changed the implementation:

* **Space is not reliable in the browser, and the reason is focus.** YouTube's
  own documentation says the spacebar only plays/pauses *when the seek bar is
  selected*; if a button has focus it activates that button instead. Several
  shortcut references repeat this and recommend `k` for exactly that reason
  ([youtubebookmarkpro.com](https://youtubebookmarkpro.com/blog-youtube-keyboard-shortcuts-complete/),
  [lilachbullock.com](https://www.lilachbullock.com/youtube-keyboard-shortcuts/)).
  This app had the same class of bug, only worse: all player keys lived under a
  `Focus(autofocus: true)`, so the first click anywhere in the window took them
  away. They are now installed on `HardwareKeyboard` and only stand down while a
  text field has focus — which is the one case where a key press must not be
  stolen.
* **Tooltips should name the shortcut.** Material's date-picker guidance makes
  the general rule explicit: "ensure keyboard shortcuts are readily available …
  by providing the shortcut key in the tooltip"
  ([m3.material.io](https://m3.material.io/components/date-pickers/accessibility)).
  Every header action now has a tooltip like `Settings (Ctrl+,)`.

## 2. Clicking the picture: mouse and finger want different things

There is no single convention; there are two, split by input device, and players
that get this right pick by pointer type:

* **Desktop:** single click on the picture toggles play/pause, double click
  toggles fullscreen, and the controls come back on hover. A well-documented
  example spells the reasoning out: clicking the *panel background* must do
  nothing, so a missed button never pauses by accident
  ([perfect-video-player](https://github.com/madprops/perfect-video-player)).
* **Touch:** tap toggles the chrome, double tap on either side skips ∓10 s, and
  the chrome auto-hides after ~3 s
  ([spec discussion](https://github.com/titanaprilian/private-movie/issues/715)).

Before this round the app used the touch grammar for both: a click revealed the
controls and a double click skipped 10 s, so a mouse user clicking a paused
picture got no playback change and the only way to resume was the button. It now
reports the pointer kind from the gesture layer and answers in the right dialect
(`_onSurfaceTap`): mouse click = play/pause, mouse double click = fullscreen,
touch tap = chrome, touch double tap = ±10 s.

## 3. When the controls may hide

The consistent rule across players and the guidance pieces:

* hide after 2–3 s of *idle while playing* ([spec](https://github.com/titanaprilian/private-movie/issues/715),
  [PR #633](https://github.com/sachin1228/uxcommunity/pull/633) uses 2.4 s);
* **never** hide while paused, while a menu is open, or mid-drag — the last one
  is stated as "never hide in the middle of a drag"
  ([perfect-video-player](https://github.com/madprops/perfect-video-player));
* any keyboard interaction brings them back.

The app already had the 3 s timer and the "only while playing" rule; it is now
also held off while a player menu is open and while any pointer is down on the
player, and every key press re-arms it.

## 4. End of video: what people expect to see

Two patterns, both documented:

* **Autoplay with a countdown** over an end screen — YouTube shows the next video
  with a countdown and a Cancel, then plays it
  ([androidpolice](https://www.androidpolice.com/how-i-beat-one-of-youtubes-most-hated-features-without-turning-it-off/));
  a TV-oriented port of the same idea uses a 10 s countdown plus Replay and two
  rows of related videos, because "the screen goes black" was the bug report
  ([my_tube PR #14](https://github.com/Shivamingale3/my_tube/pull/14)).
* **Autoplay is a switch, and it is on by default** — a design decision with
  known effects on session length ([why the next video plays itself](https://aimlessscrolling.com/how-youtube-shorts-keeps-you-scrolling/why-the-next-video-plays-itself/)).

What this app does now: a poster frame instead of a black rectangle, an "Up next
in N" card with cancel, Replay via the play button (play at the end restarts
from 0:00), and no countdown at all when the stream "ended" seconds after it
opened — that case is a device or stream failure, not a finished video, and the
old behaviour turned it into an endless queue of two-second videos.

## 5. The shell: chrome belongs to the window, not to the page

This is the part the user actually asked about: *"make sure same header stays on
video screen also."*

What comparable apps do:

* YouTube's watch page keeps the masthead (logo, search, avatar) and only the
  page body changes.
* Netflix and Prime Video keep their top bar across the player.
* On the web, leaving a page and coming back restores the scroll position and the
  page state, because the list was never destroyed.

Two concrete failures in this app, both fixed in 0.1.0-14:

1. **The app header was per-page.** Home built its own (search field, theme,
   filters, settings, avatar), the player page built nothing, the other tabs used
   a 30 px display title with no actions. Opening a video took the search box and
   every action off screen. There is now one `OrinHeaderBar`
   (`lib/app/header_bar.dart`) used by Home, Trends, Subscriptions, Library and
   the player page; page-specific actions (feed filters, region picker, Save) are
   passed in as actions rather than baked in.
2. **The window's own title bar was inside the shell.** It was drawn by
   `OrinShell`, so as soon as any route was pushed — a video, settings, search —
   the drag area and the minimise/maximise/close buttons vanished: a window you
   could not move or close while a video was open. It is now installed through
   `MaterialApp.builder`, so it wraps the navigator and every route has it.

Back navigation: the Android navigation guidance and every issue tracker that has
been through this agree on the invariants — Back returns to the screen you came
from *with its state*, tab switching keeps per-tab state, and Back never jumps to
Home unexpectedly ([example issue](https://github.com/edrisranjbar/Nour-Adhkar-App/issues/50),
[guide](https://copyprogramming.com/howto/handling-back-button-in-android-navigation-component)).
The app's tab pages are kept alive (Offstage + TickerMode), so scroll and filter
state survive tab switches and returning from the player; `_goBack` now pops when
it can and falls back to Home instead of silently doing nothing.

## 6. Motion: durations, and the reduced-motion switch

The consensus numbers across motion-design write-ups are consistent: 100–150 ms
for micro-feedback, 200–300 ms for transitions, nothing above ~500 ms for
functional UI; ease-out for entrances, ease-in for exits; and every animation
must honour the platform's reduce-motion setting
([motion rules](https://superfiles.in/motion-design-principles-for-ui.php),
[micro-interactions](https://uidrop.dev/blog/micro-interactions-the-small-animations-that-make-your-ui-feel-premium)).

The app's tokens (`OrinMotion.fast = 180 ms`, `base = 320 ms`, `slow = 520 ms`)
sit inside that window. What was missing was the reduced-motion path: only the
tab cross-fade checked it. Now:

* `OrinMotion.reduce(context)` / `OrinMotion.of(context, duration)` centralise the
  answer — `MediaQuery.disableAnimations`, which Flutter maps from the platform
  switch, plus a new **Settings → Appearance → Reduce motion** toggle for people
  who never open their desktop environment's settings.
* Route pushes cross-fade instead of zooming/sliding when it is on; the sidebar
  width, header hover tints and the search field border stop animating.
* Fades and state feedback stay on: they communicate what just happened, and the
  guidance is explicit that reduced motion means *less* motion, not none.

## 7. Sizes and focus: the numbers everyone agrees on

* Material 3: 48×48 dp touch targets, 44×44 dp for pointers; the hit area, not the
  glyph, has to reach it ([Android accessibility](https://support.google.com/accessibility/android/answer/7101858?hl=en),
  [comparison](https://www.procurveux.com/blog/tap-target-size-guidelines)).
* Apple HIG: 44×44 pt. WCAG 2.2 SC 2.5.8: 24×24 CSS px minimum, 44 recommended.
* WCAG 2.2 SC 2.4.7/2.4.11: a visible focus indicator, 2 px minimum, 3:1 contrast
  ([field guide](https://www.designsystemscollective.com/a-designers-field-guide-to-wcag-ios-and-android-rules-31ba5d01d46a)).

Measured in this app before the round: header icon buttons were **38×38** with no
hover state and no focus ring; the account dot was **32×32**. Header actions are
now `kOrinHeaderTarget = 44` square with a hover tint, a cursor change, a
Semantics label and a tooltip that names the shortcut — and there is a test that
fails if an action shrinks below 44 dp.

---

## What changed in 0.1.0-14, in one list

| Area | Change |
|---|---|
| Header | One `OrinHeaderBar` on Home, Trends, Subscriptions, Library, player |
| Window chrome | Title bar wraps the navigator, so it survives every pushed route |
| Player keys | Already global (0.1.0-13); tooltips now advertise them |
| Picture click | Mouse = play/pause, double click = fullscreen; touch = chrome, double tap = ±10 s |
| Chrome hide | Held while paused, while a menu is open, or while a pointer is down |
| End state | Poster, countdown with Cancel, no countdown on a failed open |
| Back | Pops when it can, goes Home when it cannot |
| Motion | Settings toggle + platform switch; cross-fade routes; no travel effects |
| Targets | 44 dp header actions, hover/focus feedback, Semantics labels |

Known gaps, deliberately left for a later round:

* `Shift` + `?` cheat sheet of every shortcut.
* `Home` / `End` on the seek bar.
* Per-tab back stacks (today a tab switch is a horizontal move, not history).
* Focus ring styling for widgets outside the header (the player's own buttons
  show hover states but not a keyboard focus ring).
