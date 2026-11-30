# Everything added between R25 and R31

Answering, literally: what is in this tree that R25 does not have. Source of truth
for each line is named, so a line can be checked rather than believed.

**The two rounds that hurt the desktop UI are at the end (R26, R31).** Everything
above them in each round's list is a fix or a capability, not a redesign.

## R26 — `0.1.0+26` · `docs/round26-notes.md`

| # | Change | Visible where |
|---|---|---|
| 1 | **One Library.** Subscriptions, History, Saved, Downloads became four sections of a single `LibraryPage` mounted as a shell tab, instead of a second Library pushed on top of the shell. Removed the back chevron. **← this is what cut the sidebar from ten rows to four** | Library, sidebar |
| 2 | Video title moved out of the picture to above the player | watch |
| 3 | `Failed to open … googlevideo.com` is retried with a fresh URL before it is ever shown | watch |
| 4 | The window manager draws the header (no app-drawn duplicate) | desktop shell |
| 5 | One grey thumbnail placeholder instead of three different loading greys | feed, everywhere |
| 6 | Fullscreen is the picture and the control bar stays | watch |
| 7 | The mini player stays inside its box | mini player |
| 8 | Slow-link false positive fixed | watch |

## R27 — `0.1.0+27` · `docs/round27-plan.md`, `docs/mobile-player-spec.md`

| # | Change | Visible where |
|---|---|---|
| 1 | **Gestures**: double-tap to seek, vertical swipe for volume/brightness, hold to speed, pinch to zoom | watch |
| 2 | **Rotation and layout**: landscape layout, safe-area insets, player surface measured instead of `AspectRatio` | watch, phone |
| 3 | **Controls overlay**: chrome that hides, one control bar with play, ±10 s, volume, subtitles, speed, chapters, loop, sleep, mini player, fullscreen; 36 px targets and labels | watch |
| 4 | **Mini player**: bar + card, drag, resize, snap, remembered rect, adopt-not-restart | desktop + phone |
| 5 | **Background audio and system integration (Android)**: foreground playback service, media session, notification with transport buttons, `POST_NOTIFICATIONS` at runtime, audio focus, becoming-noisy receiver, keep-awake | Android |
| 6 | **Playback quality**: quality picker per video, ceiling, metered-network cap | watch, settings |
| 7 | **The settings menu**: player menu (quality, audio track, stable volume, ambient, touch lock, picture fit, sleep, loop) | watch |
| 8 | **Feed autoplay previews**: pointer, dwell, one borrowed player | home feed |

## R28 — `0.1.0+28` · `docs/round28-branding.md`

| # | Change | Visible where |
|---|---|---|
| 1 | **The mark**: one transparent master PNG, replacing Flutter's blue icon on all five platforms | every launcher, every store |
| 2 | **Generated icon sets**: Android legacy + adaptive + monochrome + light alias, 16 iOS icons (opaque, App Store rejects alpha), macOS squircle, Windows `.ico`, Linux hicolor + flatpak SVG | every platform |
| 3 | **Brand launch window**: `#07070A` background with the mark, instead of white | Android |
| 4 | **API 31+ splash**: `windowSplashScreenBackground` + 288 dp icon | Android |
| 5 | **The animated splash screen**: mark fade + scale, halo ring with a travelling comet, wordmark arriving last, 900 ms floor, reduced-motion honoured, boot behind it instead of before `runApp` | every platform |

## R29 — `0.1.0+29` · `docs/round29-build-fix.md`

| # | Change | Visible where |
|---|---|---|
| 1 | **The Android build compiles.** Invented `Notification.Action.SEMANTIC_ACTION_*` removed | — (`0.1.0+27` did not build) |
| 2 | Compact view gets indices for buttons that exist; prev/next omitted instead of fake-disabled | Android notification |
| 3 | `R.drawable.ic_stat_orin` — a real status-bar silhouette instead of the launcher disc | Android |
| 4 | `tool/check_kotlin.sh` — compiles the Kotlin against a real `android.jar` | build |
| 5 | `tool/check_android_res.py` — every `@type/name` and `R.type.name` resolves | build |
| 6 | `tool/restore.sh`, `tool/fetch_android_tools.sh` | build |
| 7 | Source-guard tests for the Kotlin (11 checks) | tests |

## R30 — `0.1.0+30` · `docs/round30-player-fix.md`

| # | Change | Visible where |
|---|---|---|
| 1 | **The player plays on Android.** `af=dynaudnorm` only requested where libmpv has audio filters (desktop), never on Android/iOS | watch, phone |
| 2 | `isHarmlessPlayerError()` — a missing audio filter is a Diagnostics line, not "Cannot play this video" | watch |
| 3 | `dismissError()` + **Keep watching** action on the error card | watch |
| 4 | Settings and the player menu say **Desktop only** where levelling cannot work | settings |

## R31 — `0.1.0+31` · `docs/round31-desktop-rail.md`

| # | Change | Visible where |
|---|---|---|
| 1 | **Sidebar restored to the R25 shape**: wordmark at the top, ten rows with a hint under each label, dividers, glass panel filling the column, **Collapse** to a 74 px icon rail | desktop sidebar |
| 2 | Page header says the page's name on desktop ("Home") and keeps the lockup on phone | home |
| 3 | `librarySectionRequest` / `librarySectionShown` — the rail can open Library · History / Downloads / Saved, and the lit row follows the section | Library + sidebar |

---

## Since you want R25 back as-is

This list is the inventory of what will be missing if R25 is restored verbatim.
Nothing here is a reason not to do it — it is the thing to look at afterwards.

What I need is the R25 tree itself. It is not in this repository (history begins at
the round-26/27 root commit), not in any of the six archives on disk, and not in
`screenshots/` (which has the pictures, not the code).

Drop it in the chat — a zip of the project root at R25, `pubspec.yaml` showing
`version: 0.1.0+25` — and the next thing I do is:

1. commit it untouched on a branch `r25` and push it, so it can never be lost again;
2. build it and screenshot it, so we both see the same thing;
3. hand you that build as `0.1.0+25` to install.

No feature work, no merge, no redesign. Straight restore.
