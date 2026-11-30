# Round 28 — the logo, the icons, the splash

Two things every build before this one got wrong: the launcher icon was still
Flutter's blue mark on all five platforms, and the app had no splash at all —
`main()` waited for the library behind a **white** launch window, so a cold start
was a white rectangle and then the app.

## The logo

Approved from two candidates (the pick was the first: a filled aperture disc with
the play triangle cut out). It is a full-bleed mark, which is what makes it work
at 16 px: no thin strokes to disappear, one negative space to recognise.

| Property | Value |
|---|---|
| Master | `assets/brand/orin_mark.png`, 1843 px, RGBA, transparent |
| Palette | aqua `#5CE1E6` → blue `#4C8DFF` → violet `#7B61FF`, glyph `#EAF6FF` |
| Background (where a platform needs one) | `#07070A` — the app's dark `bg0` |
| Light plate (the light launcher alias) | `#F4F3F7` |
| Generator | `tool/make_icons.py` |

Everything is generated from the master, so the icon set cannot drift:

```sh
python3 tool/make_icons.py     # needs Pillow + numpy
```

## What it produced

| Platform | Files | Notes |
|---|---|---|
| Android legacy | `mipmap-{m,h,x,xx,xxx}dpi/ic_launcher.png` (48 → 192) | the mark, transparent |
| Android adaptive | `mipmap-anydpi-v26/ic_launcher.xml` + `ic_launcher_foreground.png` per density (108 dp canvas, logo in the middle 72 dp) | background layer is a `@color/orin_bg0` shape |
| Android light alias | `ic_launcher_light.png` + `ic_launcher_light_foreground.png` + its own adaptive XML | plate `#F4F3F7`, for light launchers |
| Android monochrome | `ic_launcher_mono*` + `<monochrome>` in the adaptive XML | the disc with the play glyph **punched out**, not a filled circle — an alpha copy of the master was a featureless blob |
| iOS | 16 `Icon-App-*.png` in the appiconset | **opaque, RGB**: an App Store icon with any alpha is rejected at upload |
| macOS | 7 `app_icon_*.png` | squircle plate, 22.5 % radius |
| Windows | `windows/runner/resources/app_icon.ico` | 16 → 256 px, alpha |
| Linux | `packaging/rpm/orin-icon-{256,512}.png`, `packaging/flatpak/dev.orin.orintube.svg` | the SVG embeds the master raster rather than tracing it — one logo, not two |

The manifest already switches icons through `<activity-alias>` (`OrinIconAlias`),
so `default` / `mono` / `light` now each have real artwork behind them.

## The splash

Two halves, because the first frame of a Flutter app is not Flutter's.

### The window (before the engine)

| File | What it does |
|---|---|
| `res/values/colors.xml` | `orin_bg0`, `orin_bg0_light` — the same two colours as `OrinPalette` |
| `res/drawable/launch_background.xml`, `drawable-v21/…` | `@color/orin_bg0` + the mark centred at 96 dp (was `@android:color/white`, empty) |
| `res/values/styles.xml`, `values-night/styles.xml` | launch/normal themes on `bg0` instead of `?android:colorBackground` |
| `res/values-v31/styles.xml` | Android 12's `windowSplashScreenBackground` + `windowSplashScreenAnimatedIcon` (288 dp canvas, 192 dp artwork, because the system masks it) |

### The animation (inside Flutter)

`lib/app/splash_gate.dart`:

- **`OrinSplash`** — the mark fades up and settles (1100 ms), a faint halo ring
  carries a brand comet around it (one turn every 2.6 s), and the wordmark
  arrives last, 450 ms in. `FadeTransition` × `ScaleTransition` / `SlideTransition`,
  so nothing is rebuilt by hand and nothing keeps ticking once the widget is
  gone.
- **`SplashGate`** — shows the splash until the boot future resolves **and** a
  900 ms floor has passed, then cross-fades (320 ms) to the shell. A boot that
  throws is recorded in `Diagnostics` and the shell is shown anyway; `boot: null`
  skips the splash entirely, which is what tests and hot restarts get.

`main()` changed to match: `MediaKit.ensureInitialized`, `Diagnostics.install`
and `SlowFrames.install` still run before `runApp` (they must), and everything
slow — `getApplicationSupportDirectory`, `Session.boot`, `wireFeedPreviews`,
`installDesktopChrome` — moved into the future the gate waits for.

Reduced motion (`MediaQuery.disableAnimations`) paints the finished state and
starts no ticker.

## Proof

```sh
flutter analyze lib                                   # clean
flutter test test/splash_test.dart                    # 9 passed
flutter test --exclude-tags live -j 2 -r compact      # 519 passed / 33 failed
```

The 33 failures are unchanged and older than this round (the 27 Phase-0 files).

Screenshots, rendered headlessly from the real widgets by
`tool/shot_splash_test.dart`:

- `docs/shots/round28-splash-early.png` — 320 ms in: mark arriving, no wordmark.
- `docs/shots/round28-splash-settled.png` — the composed splash.
- `docs/shots/round28-splash-reduced-motion.png` — the still frame.

**Not claimed:** none of this has been seen on a device. The Android 12 splash
attributes, the launch-window bitmaps and the adaptive-icon masks are all
compiled-but-unverified in this sandbox — see `docs/round27-handoff.md` for the
phone pass, and look at the icon and the launch first.
