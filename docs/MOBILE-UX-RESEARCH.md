# The phone: what other mobile players do, and what this app now does

Written for round 15 (0.1.0-15), the companion to `docs/UX-RESEARCH.md`. That
document covered what a pointer expects from a video player and a window shell.
This one covers the other half of the same product — a finger, a narrow screen,
a system that owns the edges — and it exists because the desktop research had no
answer for any of it: bottom navigation, text scaling, gesture conflicts and safe
areas were simply all unexamined.

Sources are cited inline as plain links. Every finding below is followed by what
this app did before and what changed, because a research document that does not
end in a diff is a reading list.

---

## 1. Double tap, and where it must not be

The convention is not controversial. Both VLC's Android player and the open-source
Namida player land on the same split: double tap the left side to go back 10 s,
the right side to go forward 10 s
([vlchelp.com](https://www.vlchelp.com/top-cool-tricks-and-features-of-vlc-for-android/),
[namida gestures](https://mintlify.wiki/namidaco/namida/customization/gestures)).
Writing aimed at designers is more specific: it is the *thirds* — left third
back, right third forward, centre reserved for play/pause
([fluxplays.live](https://www.fluxplays.live/blog/streaming-ui-ux-best-practices)),
and the double tap has to be spatially obvious, because a double tap has no other
affordance ([adspyder.io](https://adspyder.io/blog/ux-design-for-video-content/)).

**Before:** a double tap anywhere on the picture seeked, with "anywhere left of
centre" meaning back. A double tap in the middle of a phone screen — the easiest
place to hit by accident, and where the thumb rests — moved the video.

**Now:** the two outer thirds seek, the middle third does nothing. `0.1.0-15`,
`player_gestures.dart`; tested by *"a double tap in the middle third does
nothing"*.

## 2. Screen edges belong to the operating system

This is the finding with the most implementations behind it, and the one this app
was getting wrong. On a gesture-navigation phone, a horizontal swipe that starts
at the left or right edge is the system's back gesture; a swipe from the bottom is
home. Apps that claim those strips lose to the OS inconsistently — sometimes the
swipe is consumed by the app and the user cannot go back, sometimes it is not and
they leave the player by accident
([soroush.uk](https://soroush.uk/writing/mobile-gesture-navigation-conflicts/)).

Two player projects fixed exactly this bug and wrote it down:

* Nuvio's mobile player stopped horizontal seeking from starting inside
  `WindowInsets.systemGestures`
  ([NuvioMedia/NuvioMobile#2542](https://github.com/NuvioMedia/NuvioMobile/pull/2542)).
* mpv-android added a horizontal dead zone at the edges for the same reason
  ([mpv-android#466](https://github.com/mpv-android/mpv-android/pull/466)) — and
  the same PR records the second half of the lesson: a *cancelled* pointer stream
  must not commit a seek. The system takes the gesture, the app sees a cancel, and
  an app that treats cancel as "end of drag" jumps the video to wherever the finger
  got to. The user swiped to leave; the video seeked instead.

The same sources say gestures are accelerators, never the only route: every
gesture needs a single-pointer alternative (WCAG 2.1 SC 2.5.1), and mobile
accessibility guidance repeats it
([accessibility.build](https://accessibility.build/guides/mobile-accessibility)).

**Before:** no edge handling at all. `systemGestureInsets` was never read, and a
drag that the OS cancelled ended in `onPanEnd`'s sibling path only by luck —
nothing reset the HUD, and nothing suppressed the commit.

**Now:**

* `PlayerGestureLayer.systemGestureInsets` (fed from
  `MediaQuery.systemGestureInsetsOf` on the watch page). A horizontal drag whose
  *press point* is inside the OS zone never becomes a seek.
* The press point, not the drag start. `onPanStart` only fires after the touch
  slop, so by then the finger has already moved 20–40 px inward and an "is this an
  edge swipe?" test on the drag start misses every real edge swipe. A `Listener`
  above the `GestureDetector` records the true down position
  (`_down`), and the dead zone is judged from that. The first version of this fix
  used the drag start and its own test failed — which is how the subtlety was
  found.
* `onPanCancel` resets the mode and hides the HUD, and commits nothing.
* On a desktop the insets are zero, so none of this changes anything there.

## 3. Bottom navigation: five destinations, labels always on

Material's navigation bar is specified rather than argued: 3–5 destinations, and a
drawer beyond that
([Material BottomNavigation](https://github.com/material-components/material-components-android/blob/master/docs/components/BottomNavigation.md));
80 dp tall (64 dp in the Expressive refresh), 24 dp icons, a 56×32 active
indicator, labels shown rather than revealed on selection
([floow.design](https://www.floow.design/blog/how-to-design-a-mobile-app-navigation)).
iOS differs by four pixels — 49 pt plus the safe-area inset — and the guidance is
explicit that the two numbers are not interchangeable. Above 600 dp the bar
becomes a rail
([designyourway.net](https://www.designyourway.net/blog/showcase-of-tab-bars-in-mobile-ui-design/)).

**Before:** four tabs, which is inside the range; but the labels were 9.5 sp
inside a fixed-height pill with `TextOverflow.fade`, so a long label was quietly
replaced by "Subscri…" — a fade is the one truncation style that looks like a
rendering bug rather than a design decision. Taps went through a bare
`GestureDetector` with no `Semantics`, so a screen reader read the icon's name
and never said "selected".

**Now:** labels stay short by design — *Subs*, *Files* — with the full name kept
as the semantic label; `TextOverflow.ellipsis` instead of a fade; each tab
announces `button`, `selected` and its label. There is still no rail at 600 dp,
because the sidebar already becomes a rail there; that is the same idea reached
from the other direction.

## 4. Enlarged text is a layout, not a font size

WCAG 1.4.4 is short: text can be resized to 200 % without loss of content or
functionality. The standard way apps fail it is a fixed-height container with
`overflow: hidden` — or, in Flutter, a `RenderFlex` with a fixed extent
([accessibility.build 1.4.4](https://accessibility.build/wcag/1-4-4),
[auditsu](https://auditsu.com/wcag/1-4-4-resize-text),
[Govt NZ](https://govtnz.github.io/web-a11y-guidance/standard/text-contrast-and-typography.html)).
Body text should be at least 16 sp and 4.5:1; 3D and layout-wise, a 320 dp wide
screen has to reflow without horizontal scrolling (SC 1.4.10,
[accessibility.build mobile guide](https://accessibility.build/guides/mobile-accessibility)),
and Android exposes the exact test switch: `adb shell settings put system
font_scale 2.0`.

**Before:** the phone tab bar had a fixed 66 dp height and 9.5 sp labels, and
every video card in every feed had a **fixed 72 dp text block** under its
thumbnail. At 100 % both were fine. At 200 % the card's title was clipped and the
grid drew overflow stripes.

**Now:**

* `VideoGrid` computes its cell extent from the text scale
  (`52 * scale + 20`) instead of the constant 72, so the title has room.
* The tab bar's height grows with the scale (`66 + (scale-1) * 22`) and its label
  is 11 sp, not 9.5.
* Two tests pin it: *"320 dp at 200 % text lays out, and the bar keeps its
  labels"* — which is what found the card bug, because it asserts no exception
  from the framework — and *"the bar grows with the text instead of clipping it"*,
  which measures the label's rendered height rather than trusting the code.

## 5. When the chrome may hide on a phone

3 seconds is the desktop figure; the mobile figure is 2
([adspyder.io](https://adspyder.io/blog/ux-design-for-video-content/)). A mouse
can ask for the controls by moving, so a longer wait costs nothing; a finger has
to tap, so every extra second is a second of picture behind a control bar.

**Before:** one constant, 3 s, for both.

**Now:** `_scheduleHide` uses 2 s after the last touch and 3 s after the last
mouse event, decided by the device kind of the last interaction. The desktop
player is unchanged; the phone gets the tighter number.

## 6. Gestures must be switchable

VLC ships a switch for every gesture it has — volume, brightness, double-tap
seek — and its own documentation names accidental triggering as the top complaint
about them: a drag that was meant to seek changes the aspect ratio instead, and
the user has no way to stop it
([vlchelp.com](https://www.vlchelp.com/top-cool-tricks-and-features-of-vlc-for-android/)).
The rule generalises: an input that is only discoverable by accident has to be
refusable.

**Before / now:** `doubleTapSeek` and `holdToSpeedUp` were already `OrinSettings`
fields with switches in Settings, and the watch page already threaded them into
the gesture layer. Nothing to add — recorded here because the research confirms
the existing behaviour was right, and because it is the fallback for everything
in §1–§2: a user who cannot live with edge-zone behaviour can turn the gestures
off entirely.

## 7. Reaching the keyboard from the phone-room, and the one thing that did not scale

The desktop gaps closed in the same release, for completeness:

* `Shift` + `?` opens a cheat sheet — three groups, all three columns at ≥720 dp,
  one column below ([YouTube's shortcut list](https://support.google.com/youtube/answer/7631406?hl=en)).
* `Home` / `End` jump to the start and to 5 s before the end. `End` stops short of
  the duration on purpose: seeking exactly to the end is how a player exits a
  video the user wanted to keep open.
* Back on a tab returns to Home instead of closing the app. Tabs are a lateral
  move, not history, so the shell's `PopScope` declines the pop while a
  non-Home tab is showing. Deep pages are real routes and still pop themselves.
* `Esc` closes the cheat sheet, installed on `HardwareKeyboard` rather than as a
  `Focus` above the panel. A `Focus` with `autofocus` only wins when nothing else
  holds focus, and in the running app something always does: the widget test
  passed while the real window ignored the key.
* The chord is matched as `question` *and* as `slash`-with-shift. GTK/X11 hand
  Flutter the shifted symbol, so the second spelling alone passes every widget
  test and does nothing on the desktop. Both of these were found by taking a
  screenshot of the real build and seeing the sheet not appear — which is the
  argument for screenshotting the release, not just testing it.
* The player's own controls — round play button, chrome bar, like/save pills —
  were `GestureDetector`s that `Tab` could not reach at all. They now sit in
  `OrinFocusRing`, which adds a focus node, `Enter`/`Space` activation and a 2 dp
  brand ring drawn only for keyboard focus (WCAG 2.1.1).

## What changed in 0.1.0-15, in one list

1. `Shift` + `?` cheat sheet (`lib/app/shortcuts_sheet.dart`), reachable from the
   shell and from the watch page.
2. `Home` / `End` on the video screen.
3. Double-tap seek split into thirds; the middle third is inert.
4. Horizontal seek never starts inside the OS gesture zones, judged from the real
   press point.
5. A cancelled drag commits nothing and clears the HUD.
6. Chrome hides after 2 s on touch, 3 s on mouse.
7. Phone tab bar: short labels, semantic labels, ellipsis not fade, height
   follows the text scale, 11 sp labels.
8. `VideoGrid` cell heights follow the text scale — the 200 % clipping fix.
9. Keyboard focus rings and keyboard activation on the player's own controls.
10. Back from a tab returns Home rather than leaving the app.
11. Two keymap/focus fixes above: `Shift` + `?` and `Esc` now work on the real
    desktop build, not only in tests.
12. Eleven new tests (`test/mobile_ux_test.dart`, `test/player_gestures_test.dart`);
    433 in total.

## Addendum: the release could not say which release it was

Installing the above and looking at it produced the reasonable question "looks
like nothing changed?" — and the app had no answer, because About said
`Orin Tube 0.1.0` for fifteen rounds running, build number and all. A release that
cannot be identified is a release nobody can verify: every one of the fixes in §3
and §4 is either subtle (a tab label, a text-height) or invisible until you
interact with it (edge zones, cancel handling), so "did this install?" became an
unanswerable question.

0.1.0-16 adds `Updates.build` and shows `Orin Tube 0.1.0 · build 16` in About and
in the settings footer, with a test that reads `pubspec.yaml` and fails when the
two disagree.

## Addendum 2: the RPM had been shipping an old binary

"I installed it and nothing changed" turned out to be literally true, and not
because the round was subtle. The RPM packages a prebuilt tarball from
`~/rpmbuild/SOURCES`; the .deb packages the live `build/` directory. Between them,
`make-bundle.sh` — the only step that regenerates the tarball — had not been run
for a dozen releases, so every RPM shipped the same stale binary while every .deb
was current. Round 15's fixes were in the .deb and nowhere else.

The fix is not "remember the step". `make-bundle.sh` now stamps the bundle with
`0.1.0+17` from `pubspec.yaml`; the spec aborts the build when the tarball's
stamp differs from `%{version}+%{release}`, and `make-deb.sh` aborts the same way.
`packaging/linux/make-release.sh` runs the whole chain in order. Verified by
extracting the rebuilt RPM and running *its* binary: `Shift` + `?` opens the
sheet, `Ctrl` + `B` folds the rail, About says build 17.

## What is still not done, honestly

* **No physical phone.** Everything above is verified on the Linux desktop build
  under Xvfb, at 320/360/420 dp and at `textScaleFactor` 1.0 and 2.0, plus widget
  tests. Real `systemGestureInsets` values, real `font_scale`, real predictive
  back and real safe-area cutouts have not been seen on a device.
* **No per-tab back stack.** YouTube keeps a stack per tab; this app treats tabs
  as lateral and falls back to Home. Cheap to add, not added.
* **Orientation is not locked to landscape for fullscreen video** on Android,
  which the research recommends; the app leaves rotation to the system.
* **The bottom bar is not a Material `NavigationBar`.** It is a custom glass pill
  that now behaves like one (labels, semantics, 4 destinations, height that
  scales). It still does not get Material's ripple or its 80 dp baseline.
