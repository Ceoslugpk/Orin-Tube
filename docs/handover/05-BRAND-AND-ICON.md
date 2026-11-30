# 05 · Brand, mark, icon and splash

Everything about how the app identifies itself, and the one rule that is
currently blocking: **no icon master ships before the user approves a logo.**

## 1 · The approval gate (read first)

The user's standing instruction, given in round 35:

> "No splash screen, no proper logo: **generate 2, ask for approval for 1**."

What that means for you:

1. Two logo variants exist — `assets/logo-v1.svg` (Aperture Play) and
   `assets/logo-v2.svg` (One Blade).
2. Only **variant 1** has been shown to the user (sheet:
   `assets/logo-variant-1-sheet.png`). Variant 2 is the alternative if they reject it.
3. **Do not** regenerate Android/iOS/desktop icon masters, do not replace
   `OrinMark`, and do not change the splash mark until the user picks.
4. Once they pick: produce the masters (§5), swap the painter (§4), and only then
   bump the version and build the round's artefacts.

This is a deliberate stop, not an oversight. The user has reasserted it more than
once; shipping an unapproved master is a correction, not a shortcut.

## 2 · What already exists in code

| Thing | Where | Notes |
|---|---|---|
| The mark | `lib/design/orin_mark.dart` → `OrinMark` | Vector `CustomPainter`, works from 20 px to 1024 px |
| Lockup (mark + wordmark) | same file → `OrinLockup` | used in the header |
| Splash | `lib/app/splash_screen.dart` | `SplashScreen` + `SplashGate` |
| Android icon aliases | `lib/data/app_icon.dart`, `OrinIconAlias.kt`, one `<activity-alias>` per icon in the manifest | user-switchable launcher icon |
| Linux icons | `packaging/rpm/orin-icon-256.png`, `orin-icon-512.png` | static PNGs — **stale**, regenerate from the approved master |

The current mark is **"aperture play"**, drawn in a 100 × 100 grid:

```
aperture ring : circle  centre (50,50)  r = 31   stroke 9.4   brand gradient 0° → 62°
play glyph    : M 42.5 36.5  L 67 50  L 42.5 63.5   close   #EAF6FF
                filled *and* stroked with the same colour at 4.2 for rounded joins
```

## 3 · Variant 1 — Aperture Play (presented to the user)

`assets/logo-v1.svg`, 1024 × 1024 master. It is the existing app mark drawn
properly as an icon: same ring, same glyph, same 62° gradient, on a near-black
squircle (`#0A0A0B`, corner radius 224) with a soft radial glow (white at 10 % → 0
over r = 392).

Geometry in the 1024 grid (scale 9.5 from the 100 grid):

```
ring    centre (512,512)  r 294.5  stroke 89.3
glyph   M 440.75 383.75  L 673.5 512  L 440.75 640.25   (#F7F7F7, stroke 39.9, round joins)
```

**Size rule — this is the finding that matters:** below 24 px the ring and the
glyph fuse into a dot. So the icon has two drawings:

| Size | Drawing |
|---|---|
| ≥ 24 px | ring + glyph (`logo-v1.svg`) |
| 16–20 px | **glyph alone** (`logo-v1-small.svg`, glyph enlarged to fill the squircle) |

Android's `48 dp` legacy icon, the 32 px tray, the 24 px tab and the 16 px
window-chrome icon all land on one side or the other of that line.

## 4 · Variant 2 — One Blade (held back)

`assets/logo-v2.svg`. A single thick arc (outer r 352, inner r 250), cut 46° either
side of 3 o'clock, with the play glyph standing in the gap so the ring and the
glyph are one shape. Same palette. Weaker at small sizes than variant 1 — the gap
closes up at 24 px — which is why variant 1 was presented first.

## 5 · Producing the masters (only after approval)

Required set:

| Platform | Sizes | Notes |
|---|---|---|
| Linux / RPM | 512, 256 PNG | `packaging/rpm/orin-icon-*.png`; the spec installs them into `hicolor` |
| Windows | 256 `.ico` | `packaging/windows/` |
| macOS | 1024 → `.icns` | `packaging/macos/make-dmg.sh` |
| Android | 48/72/96/144/192 legacy **+** adaptive foreground 432 × 432 (safe zone 66 %) | adaptive background = `#0A0A0B`; the alias system expects a foreground-only layer |
| iOS | 1024 | `ios/Runner/Assets.xcassets/AppIcon.appiconset` |
| In-app | SVG or painter | `OrinMark` for ≥ 24; `glyphOnly` below |

Render with `rsvg-convert` (already used in this project):

```bash
rsvg-convert -w 512 -h 512 docs/handover/assets/logo-v1.svg -o packaging/rpm/orin-icon-512.png
rsvg-convert -w 256 -h 256 docs/handover/assets/logo-v1.svg -o packaging/rpm/orin-icon-256.png
# adaptive foreground: render on transparency, art inside the middle 66 %
rsvg-convert -w 432 -h 432 foreground.svg -o android/app/src/main/res/mipmap-anydpi-v26/ic_launcher_foreground.png
```

**Do not** put text into any icon. **Do not** use the wordmark inside the squircle.

## 6 · The splash (built, in `lib/app/splash_screen.dart`)

Order, and why: three things arriving at once is a loading screen; three things
arriving in sequence is a title.

1. **mark** fades in, scales 92 % → 100 %, 0–34 % of the controller (ease-out);
2. **halo ring** draws itself 18–72 %, with a comet travelling the same circle
   afterwards so the screen is never frozen while the app finishes booting;
3. **wordmark** arrives last, 50–86 %, after the mark is at rest.

`SplashScreen.duration` = 1400 ms. `SplashGate.minimumVisible` = 1500 ms, then a
320 ms fade. Reduce motion: everything at rest, ring complete, fades only.

Placement: `SplashGate` wraps the **navigator**, inside `MaterialApp.builder`,
below the window chrome and above every route and dialog. It was previously hung
off `home`, which put it *under* the first-launch study notice. Do not move it back.

Splash colours follow the active accent; under the default Mono accent it is
white-on-black, which is what the user saw.

## 7 · Naming

- Product name: **Orin Tube** (two words, always both capitalised).
- Binary / package: `orintube`, `dev.orin.orintube`.
- RPM: `orin-tube`.
- Never "OrinTube", "OrinTubeTube", "Orin Player" in user-facing copy.
