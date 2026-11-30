# Orin Tube — Release 10

2026-11-28. This round was about two things the user named directly: **the profile
button did nothing**, and **light ↔ dark, accents and Settings felt stuck**. Both
had causes; neither was cosmetic.

## What changed

### 1 · The account button opens something

The "OT" circle in the header was decoration. It is now a real button, with a mint
ring when a browser session is imported, and it opens a popover anchored under it:

- **"Import your cookies for a better experience."** — the prompt, in one line,
  with the reason under it: signed out, YouTube treats playback as a bot check.
- **Import cookies from browser** — the same one-click import as Settings → Network.
- **Copy cookies.txt path** — the exact path Orin reads, for a manual export.
- **All settings** — the full Settings page.

Escape or a click outside closes it. It is an `Overlay` entry, not a route: no page
snapshot, no route transition, one card's worth of paint. Both the popover and
Settings → Network now call **one** implementation (`lib/features/settings/network_actions.dart`);
they used to be two copies of the same code.

### 2 · The lag was the raster thread, not the UI thread

Instrumented both halves of every frame (`SlowFrames`, `lib/data/frame_stats.dart`,
prints `frame: build X ms · raster Y ms`). Release binary, Xvfb, no GPU:

| | before | after |
|---|---|---|
| idle window | raster **420–680 ms on every frame, forever** | **none**; two screenshots 3 s apart are byte-identical (AE = 0) |
| theme cross-fade | 2 frames, 591–647 ms (~400 ms/frame) | 3 frames, 419–529 ms (**140–176 ms/frame**) |
| Settings palette repaint | 93.1 ms/frame | **42.8 ms/frame** |
| build phase | 0–30 ms | 0–30 ms (never was the problem) |

Three causes, all fixed at the source:

1. `AuroraField` re-blurred the **whole window every frame** behind a
   forever-repeating controller. Now `still: true` by default (and still off under
   reduce-motion).
2. `OrinGlass` specular sweeps ran on **every** glass chip. Now `sweep: false` by
   default.
3. Shadows (44 → 28 px) and glass blur sigma (14/22/28 → 10/16/20) were larger than
   anything visible, and a blur is paid on every repaint.

Then the Settings body itself: one eagerly-built sliver of ~15 panels/200 rows
became `SliverLayoutBuilder` + `SliverList.builder`, one- and two-column, rows built
on demand.

### 3 · DeArrow now works

`useDeArrow` was declared, stored, and read by nothing — a dead switch. It now
fetches branding from `sponsor.ajay.app` on the watch page and replaces the title
and poster, with a badge that carries the real title in its tooltip. The selection
rule is a tested pure function (`DeArrowClient.pickBranding`): original submissions
never beat a community one, zero-vote jokes are ignored, moderator-locked entries
win. 7 tests.

### 4 · Docs that keep the look identical

- **`Agent.md`** — the process: environment, the verification loop, code layout,
  performance rules, the honesty rules, what will bite you.
- **`Design.md`** — the normative design: colour roles, the one material, space/
  radius/type, the aurora, the per-frame budgets, layout breakpoints, states.
- **`test/design_invariants_test.dart`** — the numbers in `Design.md` are asserted:
  Mono is neutral (within one 8-bit step at night, 5 % in light paper), radii nest,
  glass sigma ≤ 20, shadow blur ≤ 30, aurora still and sweep off by default.

### 5 · Settings audit

All 33 `OrinSettings` fields were grepped for a read site. Every one is honoured
except the ones that are intentionally Android-only (`appIcon`, `resizeMode`,
`fullscreenOrientation` — no phone to apply them to). `useDeArrow` was the only
dead one, and it is now implemented.

## Verification

```
flutter analyze lib              No issues found!   (also packages/lt_core)
flutter test                     383/383 passed     (was 370; +7 DeArrow, +6 design)
flutter build linux --release    OK
tool/smoke-linux.sh              10/10 passed       (new case: account-popover)
tool/measure-interaction.sh      numbers above, release binary
```

Also verified against the release binary under Xvfb, by screenshot:

- clicking the avatar opens the popover; clicking **Import cookies from browser**
  runs the real import and reports honestly ("No browser cookie store found" — this
  box has no browser);
- **Escape** closes it, and the screen returns **byte-identical** to the frame
  before the click (`compare -metric AE` = 0).

Packages: `orin-tube-0.1.0-10.x86_64.rpm` (12,308,231 B, sha256
`9fe62845…8deba1c`), `orin-tube_0.1.0-10_amd64.deb` (9,281,308 B, sha256
`7c51c74c…2844a3`). The deb payload was extracted and run under Xvfb (starts,
renders, exits clean). Unsigned — checksums in `MANIFEST.md`.

## Not verified

- **Real hardware.** Every number above is from a GPU-less Xvfb box, where the
  absolute cost of a blur is many times a real GPU's. The *ratio* (before → after)
  is the claim; "the app now feels instant" is for the user to confirm.
- **The popover on Windows/macOS.** Built from the same widget code, but only the
  Linux bundle was run here.
- **No real GPU, no Wayland, no HiDPI display.** X11/Xvfb at 1× only.
- ~~Screenshots of that popover show coloured bands under the caption text — the
  software OpenGL rasteriser.~~ **Wrong, and fixed.** The user asked why the yellow
  lines were there, and they were ours: the card is an `OverlayEntry`, so it was
  outside any `Material`, so it inherited `MaterialApp`'s `_errorTextStyle` — red
  monospace with `decorationColor: 0xFFFFFF00` and `TextDecorationStyle.double`.
  `TextStyle.merge` keeps an inherited `decoration` when ours sets none, so every
  line of the card was painted with two thin yellow rules under it. The card is now
  wrapped in `Material(type: MaterialType.transparency)`, its type is back on the
  token scale (no invented 12.5/10.5 px sizes), and
  `test/device_popover_test.dart` fails if either regresses. Zero saturated-yellow
  pixels remain in the card region of the screenshot.
- **Animated background** (Settings → Appearance) is off by default for exactly the
  reason above: it re-blurs the window every frame. Turning it on brings the old
  cost back, on purpose.
