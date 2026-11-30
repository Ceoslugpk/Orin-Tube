# Round 26 — one Library, quiet player, and a card that stays put

Build **26** (`0.1.0+26`, package version `0.1.0-26`). Seven reports, four of them
things a screenshot cannot show and only a person at the keyboard could have
found. Everything below was verified on the release Linux build, not on a mock.

---

## 1 · The Library exists once

**Was.** Two Libraries. The rail's Library entry opened a page in the shell; every
other door — the player's Download button, a `Downloads` deep link, the phone
section strip — pushed a *second* `LibraryPage` on top of the shell, complete with
its own back chevron and its own section tabs. The same screen, twice, with
different chrome depending on how you got there.

**Now.** One `LibraryPage`, mounted as a shell tab beside Home and Trends.
Anything that wants it calls `ShellNav.instance.openLibrary(section)` — a value
notifier the page listens to, so a request switches the section even when Library
is already open (asking for History from History works). No `MaterialPageRoute`
points at a Library any more.

The section rail is always there and follows the window:

| Window width | Section rail | Rows |
|---|---|---|
| ≥ 720 dp | 236 dp, icon + label + hint | full |
| < 720 dp | 34 % of the page, clamped to 96–176 dp | icon only, tooltip on hover |

**The chevron is gone.** Library is a destination now, not a detour, so its header
carries no back arrow: the rail is the way back. `Esc` still returns to Home, as
it does from every tab.

## 2 · The title lives above the player, not inside it

The page header — back chevron, video title, channel name — is the one place the
name appears while windowed. The chrome's top scrim no longer paints a second copy
eight pixels below it.

Fullscreen keeps it: there the header is not on screen at all, and the scrim is
the only thing that says what is playing. That is the one documented exception,
and it is guarded by a single `if (fullscreen)`.

## 3 · "Failed to open … googlevideo.com"

The common case, reproduced: a URL resolved while the feed was loading, minutes
before the player used it. Two faults in a row.

1. **The mini player adopted a dead engine.** `_adoptRunning()` took
   `PlaybackHost`'s engine whenever the id matched — including an engine that had
   already failed. The watch page then showed a black picture and the launcher's
   error, and no retry could clear it because the failure belonged to the adopted
   engine. Adoption now requires `hasStream && error == null && !isCompleted`.
2. **A stale link was reported, never retried.** A first failure now triggers one
   automatic retry with a **fresh** stream (`_load(refresh: true)` →
   `Session.api.streams(videoId, refresh: true)`), with a toast — "Reconnecting
   with a fresh link" — instead of the error card. One retry per page: a genuine
   network outage still surfaces, because a loop of silent retries is a lie.

The mini player gets the same treatment, and it needed it: a card holding a URL
that ages out shows exactly the raw string from the report — "video: Failed to
open https://rr2---sn-….googlevideo.com/videoplayback?expire=…" — because the
retry lived only on the watch page. The card now re-resolves once by itself
(toast, not a dialog), re-arms as soon as the engine is healthy, and its own
Retry button still asks for a fresh stream.

The launcher now applies `capForNetwork` too, so a retry on a slow link comes
back at a size the link can carry instead of re-failing at 1080p.

## 4 · The window manager draws the header

`TitleBarStyle.normal` — the system title bar, no app-drawn one. A desktop app
that paints its own header under the real one has two headers, and the fake one
eats the drag region.

## 5 · One grey placeholder

`Video.art` no longer hashes a video id into a per-video colour pair. Every
thumbnail waits in the same neutral grey — the same gradient for every card, at
every size, in every rail — with a shimmer while it loads and the ring only when
there is genuinely no thumbnail to load. The feed stops looking like a colour
chart while it arrives.

## 6 · Fullscreen is the picture, and the bar stays

- The player surface is `SizedBox.expand` inside the fullscreen branch: the whole
  window is the player, and the video is letterboxed inside it, not capped to a
  16:9 box with dead space around.
- **The bar never hides.** Three routes led to a hidden bar; all three now start
  with the same guard:

| Path | Was | Now |
|---|---|---|
| idle timer (`_scheduleHide`) | hidden after 3 s | shown, timer unused |
| toggle (`_toggleChrome`) | could hide | forced visible |
| **pointer leaves the player** (`_hideChromeSoon`) | **hidden after 250 ms** | shown |

The third one is the report: on a two-monitor desk the pointer spends its life
off the player, and a bar that vanishes the moment it wanders is a bar you cannot
aim at. Nothing else changed — windowed playback still auto-hides, because there
the bar covers the picture.

## 7 · The mini player stays in its box

Three separate faults, one symptom ("it slides under the bottom edge"):

- Placement is computed against **the widget's own viewport** (`_viewport`,
  captured from the `LayoutBuilder`), never `MediaQuery.sizeOf(context)`, which
  on a phone is the screen rather than the space above the tab bar.
- The card is a `Positioned` inside a `Stack` that is *given* the viewport, so a
  card wider or taller than the slot is clipped to it rather than escaping into
  the window.
- Drag, snap, resize and restore all run through `clampMiniRect` with that same
  viewport, so a card remembered at 1080 px tall lands fully inside a 720 px
  window instead of half off the bottom.

**And `I` now works from a deep link.** Launched with a `youtube.com/watch` URL,
the player *is* the first route; `maybePop()` did nothing, so the card was built
while the page stayed put and the key looked dead. It now falls through to
`pushReplacement(OrinShell)`, exactly as the back chevron already did.

## 8 · Slow-link false positive (found while testing 3)

Stream resolution includes BotGuard and a client ladder, so a perfectly good link
can take 1.2 s to appear. The old thresholds — 900 ms, two probes — read that as a
slow connection and pinned playback to 480p. Now 1500 ms, three probes: five
samples of 1200 ms stay "not slow", three of 2400 ms are still slow.

---

## Verification

| Check | Result |
|---|---|
| `flutter analyze lib` | **No issues found** |
| `flutter test --exclude-tags live` | **655 passed, 0 failed** |
| `test/round26_test.dart` | **23 passed** (new; one group per report) |
| `network_status_test.dart` | 20 passed |
| Smoke harness (`tool/smoke-linux.sh`, all 10 cases) | **PASS** — every screen painted |
| Linux release build | built, `build/linux/x64/release/bundle/orintube` |
| rpm / deb / installers zip / source zip | built, see `MANIFEST.md` |

### Two harness fixes this round

- **A modal was eating the clicks.** `nav-library` "passed" while photographing
  the first-run reminder: the dialog's barrier took the click, and the hover
  highlight was enough to satisfy the "something changed" check. The harness now
  runs each case in a throwaway `HOME` whose reminder is already dismissed.
- **Click coordinates moved.** Removing the app's own header lifted the whole
  layout by ~36 px, so the settings gear was no longer where the old fraction
  pointed. Fractions updated; `settings` and `nav-library` now photograph the
  screen they name.

## Screenshots

`screenshots/round26/`, produced by `tool/shots-round26.sh`:

| File | What it shows |
|---|---|
| `01-home-grey-placeholders.png` | the feed mid-load: every card the same grey |
| `02-watch-no-title-in-player.png` | chrome up, name only in the header |
| `03-fullscreen-fills-display.png` | fullscreen, bar still there after the pointer leaves |
| `04-mini-player-on-screen.png` | the card bottom-right over Home, fully visible |
| `05-library-with-sidebar.png` | Library: app rail + section rail, no chevron |

## Known limits, stated plainly

- **Xvfb has no window manager.** `setFullScreen` asks the WM to resize the
  window, and there is none on the harness display, so shot 03 shows the player
  filling *the window* (which is what the layout controls) rather than the
  1400×900 screen. The display-filling part is the WM's job on a real desktop.
- The headless box has no audio device, so some streams end immediately
  ("audio device or stream failure") and media_kit prints
  `TransformLayer … invalid matrix` while software-rendering a resized texture.
  Neither is an app defect; both are in the log, both are noted so nobody chases
  them again.
- `flutter analyze` (whole project) reports style infos in `test/` and `tool/`;
  `lib/` is clean, which is the bar this project keeps.
