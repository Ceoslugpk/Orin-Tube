# Design.md — the Orin Tube look, and how to change it without breaking it

This is the normative design document. If code and this file disagree, the code
is wrong or this file is stale — fix one of them in the same commit. The goal is
that two people building the same screen produce the same pixels.

Every value below is a token in `lib/design/tokens.dart`. Do not hard-code a
colour, radius, gap, duration or shadow anywhere else; if a value is missing, add
a token.

---

## 1 · What the app looks like, in one paragraph

A near-black canvas, a slow aurora field of light behind everything, and a single
glass material for every surface. Content — thumbnails, avatars, posters — is the
light source: the aurora picks up a thumbnail's colour and carries it into the
glass above it. Nothing is a flat rectangle with a border; nothing is a white card
on a grey page. The default identity is **Mono**: white ink on true black
(R = G = B exactly), hue only where it means something (semantic red/amber and the
chosen accent).

---

## 2 · The three rules

1. **One material.** Every surface is `OrinGlass` at one of three intensities
   (`sm`, `md`, `lg`) and one of the radii in §4. A screen never invents a look;
   it composes.
2. **Content is the light source.** Light comes from behind the content, not from
   above it. No top-down gradients on a surface, no drop-shadow-as-decoration.
3. **Motion is caused.** Interaction animates with a spring and visible overshoot;
   layout changes ease over ~200–260 ms; **nothing animates on its own** except
   the aurora when it is explicitly enabled. See §7 — this rule is the one that
   has been broken before and it is the reason the app once felt stuck.

---

## 3 · Colour

`OrinColor` is a static view of `OrinPalette`, which `ThemeController` swaps when
the mode or accent changes.

| Role | Token | Use |
|---|---|---|
| canvas | `bg0` | the window background, under the aurora |
| panel | `bg1`, `bg2` | sheets, popovers, side rail |
| plate | `plate` | thumbnail placeholders, skeletons |
| brand | `brand1/2/3` | the accent's three stops; never on text below 14 px |
| support | `mint`, `violet`, `warn`, `danger` | state only — signed-in, unread, warning, destructive |
| ink | `ink`, `ink2`, `ink3` | primary / secondary / tertiary text |
| glass | `glassTop`, `glassBottom`, `glassEdge`, `fillSoft/Mid/Strong` | the material |
| scrim | `scrim` | dimming under a popover or sheet |

Rules:

- **Never** introduce a literal colour in a widget. `Color(0xFF…)` in `lib/features`
  is a bug unless it is a one-off paint inside a `CustomPainter` that also has a
  token for the neutral case.
- Mono means **R = G = B**. Tests assert this; do not "warm up" the greys.
- An accent is an *accent*: a ring, a selected row, a progress bar, one emphasis
  per screen. If two things on a screen are accent-coloured, one of them is wrong.
- Light mode is a first-class palette, not an inversion: `OrinColor.isLight` gates
  shadows, edges and scrim strength separately. Anything that reads as "dimmed"
  in dark mode reads as "raised" in light mode.

---

## 4 · Space, radius, type

- **Space** — `OrinSpace.x1…x10` (4, 8, 12, 16, 20, 24 …). Gaps are 4-multiples.
  A 6 px gap is allowed only inside a text block (label → meta line).
- **Radius** — `xs 10`, `sm 14`, `md 20`, `lg 28`, `xl 34`, `pill 999`.
  Cards are `md`; sheets and popovers `lg`; the player `lg`; chips `pill`.
  Nested radii must nest: inner ≤ outer − 8.
- **Type** — `OrinType.display / title / headline / body / caption / micro / numeric`.
  Titles use −3 % letter-spacing and 1.25 line height; all numerals use
  `FontFeature.tabularFigures()` so counters do not jitter.
  **Use the sizes as they are.** A `copyWith(fontSize: 12.5)` invents a size that
  exists nowhere else in the app, which is how the popover drifted off the scale
  (and made every one of its lines a different optical weight). Weight is the only
  thing a widget may override, plus `height` where a paragraph needs air.
- **Text needs a `Material` ancestor.** `MaterialApp`'s fallback text style is red
  monospace with a double yellow underline; anything outside a `Material` gets it,
  and `TextStyle.merge` keeps the underline even when the colour and size are
  overridden. Overlays and popovers wrap their body in
  `Material(type: MaterialType.transparency)`.

---

## 5 · The material (`OrinGlass`)

```dart
OrinGlass(
  intensity: GlassIntensity.md,   // sm | md | lg
  radius: OrinRadius.lg,
  child: …,
)
```

Internals, in paint order: a `BackdropFilter` blur (`sm 10 / md 16 / lg 20`
sigma), `glassTop → glassBottom` 2 % gradient, a 1 px `glassEdge` hairline that is
brighter at the top, and `OrinShadow.glass` beneath.

- Blur sigma is deliberately small. Larger sigmas were what made every frame cost
  400 ms on a GPU-less Linux box; 20 is the ceiling for `lg`.
- The specular sweep (`sweep:`) is **off by default**. It is a repeating
  `AnimationController` per chip; turn it on for one hero surface at most, never
  in a list.
- `OrinGlassSurface` is the cheap variant: same tokens, no `BackdropFilter`. Use it
  for long lists and for anything inside a scroll view that the user flicks.
- **Glass only over something that moves.** A `BackdropFilter` blurs the pixels
  behind it; over a static text block on a static page there is nothing to blur,
  and on the Linux build the layer paints as a lighter smear with a diagonal seam
  across the card (the search field and the description block in round 12 both hit
  this). Static panels are flat plates: `OrinColor.fillSoft`, a `glassEdge`
  hairline, the same radius, no blur. Glass belongs on the player, the tab bar and
  the sidebar — surfaces over video or over the aurora.

### 5a · Popovers

A control's answer to a question is a **small card anchored to the control**, never
a modal sheet over the picture: 264 dp wide, 8 px above the button (below it when
the button is in the top quarter of the window), current value ticked, one line of
"why" per row, one note at the bottom, Escape or a tap elsewhere to close.
`PlayerMenuCard` is the implementation; `showSpeedSheet` and friends are gone from
the player.

The card is opaque (`OrinColor.bg2`), not glass: it floats over video, where a
translucent panel either turns into a smear or makes the text unreadable. Its
entrance is `AnimatedSlide` + `AnimatedOpacity` driven by a flag flipped one frame
after it appears — a `TweenAnimationBuilder` over the whole card keeps a
`saveLayer` alive over the video for the duration of the animation for no gain.

---

## 6 · The aurora (`AuroraField`)

A four-blob radial light field, `still: true` by default. `still` paints once;
the animated mode re-blurs the whole window every frame and is opt-in only
(Settings → Appearance → "Animated background") and disabled under
reduce-motion.

Under Mono the blobs are white at 4–9 % alpha; with an accent, one blob takes the
accent and the rest stay neutral. The aurora never sits above content.

---

## 7 · Performance is a design constraint

Measured on the release binary, Xvfb, no GPU (see `tool/measure-interaction.sh`):

| Interaction | Budget |
|---|---|
| theme cross-fade, per frame | ≤ 220 ms raster (180–200 today) |
| settings palette repaint | ≤ 50 ms/frame (42.8 today) |
| idle window | **zero** frames — two screenshots 3 s apart must be byte-identical |
| build phase | ≤ 30 ms/frame always; if build is high, fix the widget tree, if raster is high, fix the paint |

Rules that follow from that:

- No forever-repeating controller drives anything full-window.
- Lists build rows on demand (`SliverList.builder`); a settings page of 200 rows
  is not one widget.
- Shadows stay under 30 px blur; a shadow wider than the element it belongs to is
  a rectangle of blur the compositor pays for on every frame.
- If you add a blur, a shadow or an animation, re-run the harness and put the
  number in the changelog.

---

## 8 · Layout

- **Shell** — left rail (collapsed 76 px, expanded 244 px) + content. The rail is
  glass `md`, pinned, and never scrolls with content.
- **Breakpoints** — `< 900` one column (phone layout); `≥ 900` watch page splits
  player / info; `≥ 1040` settings and grids go two columns; `≥ 1400` grids gain a
  column. Breakpoints live in the page, not in a global constant.
- **Density** — cards are 16:9 thumb + 2-line title + one meta line. Titles clamp
  at 2 lines; a third line is never shown to make a card taller.
- **Popovers** (account, quality, speed) are `lg` radius, max 380 px wide, anchored
  to the control that opened them, dismissed by tapping outside or Escape. They are
  an **opaque `bg1` plate** with the glass hairline and `OrinShadow.glass` — not a
  `BackdropFilter`. A popover sits over a page that is not moving; blurring it is a
  full backdrop pass per frame for an effect nobody can see. Real backdrop glass is
  reserved for chrome that floats over *media* (player controls).
  They are inserted as an `Overlay` entry, never a non-opaque route: a route
  snapshots the page underneath into a second full-window layer, which on a
  software rasteriser shows up as ghosted text.

### 8a · The player

The watch page is the one screen that floats chrome over *media*, so it is the one
place real backdrop glass and inversion (white-on-picture) are used.

- **Player box** — in the wide layout it takes every pixel the 360 dp sidebar does
  not need; height cap is **0.72** of the window (it was 0.58, which read as "the
  video is a small object in a large page"). Height follows the *real* frame shape
  from `engine.aspectRatio`, never an assumed 16:9.
- **Chrome** — auto-hides 3 s after playback starts. Everything in it is drawn
  white on a bottom-up gradient scrim, and every target is ≥ 40 px
  (`_ChromeButton`), with the play/pause button filled white.
- **The back button is the exception to auto-hide** — it is the only control that
  must exist when the chrome does not. Round disc, white glyph, 82 % opacity while
  hidden, 100 % while shown (`_PlayerRoundButton`). Escape does the same thing
  from the keyboard.
- **Up-next card** — bottom-right, `lg` glass, 380 px (300 px when the player is
  under 520 px wide), thumbnail + `UP NEXT IN N` in spaced caps with tabular
  figures + a 2 px countdown line across its top edge + *Play now* / *Stay on this
  video*. It rises 12 px over 220 ms. It is never centred: a centred card covers
  the frame you are still looking at and reads as a modal error.
- **Pills** — an "on" state is a *filled* pill (`OrinColor.brandGradient`) with
  `OrinColor.onBrand` text, never a tinted label: the mono accent's brand
  (#F7F7F7) and ink (#F7F4F8) are the same colour to the eye.
- **Failure states** — a picture that never starts says so ("Playing audio — the
  picture did not start") with a retry, and the engine tries the CPU video path
  once, silently, before that banner appears.

---

## 9 · States

Every list has four: **loading** (`SkeletonGroup`, same box as the real card),
**empty** (`EmptyState`, one sentence + one action), **error** (`ErrorState`,
cause + retry), **content**. A page that shows a bare black rectangle is a bug —
that rule came from a black player with no explanation on it.

---

## 10 · Verification

```bash
export PATH=/home/user/.cache/flutter/bin:$PATH PUB_CACHE=/home/user/.cache/pub
flutter analyze lib && flutter test          # design tokens have their own tests
CMAKE_BUILD_PARALLEL_LEVEL=2 flutter build linux --release
bash tool/measure-interaction.sh             # prints `theme:` and `frame:` lines
```

`test/design_tokens_test.dart` and friends pin the numbers in §3–§5 (mono
equality, radius nesting, type scale). If a design change needs a new number, the
test is updated in the same commit and this file gets the new row.
