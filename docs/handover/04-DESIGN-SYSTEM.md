# 04 · Design system

This is the handover summary of a contract that is **normative elsewhere**:
`Design.md` (repo root) defines the look and `lib/design/tokens.dart` defines
every value. Where this document and either of those disagree, they win and this
document is stale. It exists so a new agent has the *contract* in one screen.

## 1 · The identity, in one paragraph

A near-black canvas, a slow aurora field behind everything, and **one** glass
material for every surface. Content — thumbnails, avatars, posters — is the light
source: the aurora picks up a thumbnail's colour and carries it into the glass
above it. Nothing is a flat rectangle with a border; nothing is a white card on a
grey page. The default identity is **Mono**: white ink on true black (R = G = B
exactly), hue only where it means something (semantic red/amber and the chosen
accent).

## 2 · The four rules

1. **One material.** Every surface is `OrinGlass` at tier `sm`, `md` or `lg`.
   A screen never invents a look; it composes one.
2. **Content is the light source.** Light comes from behind content, not from a
   border or an inner shadow.
3. **No hard-coded values.** Colour, radius, gap, duration and shadow all come
   from `lib/design/tokens.dart`. Missing a token? Add one — do not inline a number.
4. **Motion explains, it does not decorate.** Anything that animates must honour
   `OrinMotion.reduce(context)` (platform reduce-motion OR the app's own switch).

## 3 · Token tables (as of round 35)

### Colour — `OrinColor.*` (static getters off the live `OrinPalette`)

Never read `OrinPalette` directly in a widget; the getters are what repaint on a
theme switch. Roles, not values, in widget code.

### Radii — `OrinRadius`

| Token | Value | Used for |
|---|---|---|
| `xs` | 10 | tiny chips, glyph plates |
| `sm` | 14 | chips, small inputs |
| `md` | 20 | cards, rows |
| `lg` | 28 | glass panels, sheets |
| `xl` | 34 | hero surfaces |
| `pill` | 999 | pills, the tab bar |

### Space — `OrinSpace`

`x1` 4 · `x2` 8 · `x3` 12 · `x4` 16 · `x5` 20 · `x6` 24 · `x8` 32

### Type — `OrinType`

`display` 28/w700/−3 % · `title` 19/w800 · `headline` 15/w700 · `body` 13.5/w600 ·
`caption` 11.5/w500 · `micro` 10/w600/+14 % · `numeric` 11/w600 tabular.

Every style sets `decoration: TextDecoration.none` **deliberately** — see
`Agent.md` §7, "text outside a Material inherits `_errorTextStyle`". Never remove it.

### Sizes — `OrinSize`

`actionPill = 34` — the one height two different widgets must agree on.

### Glass — `OrinGlassTier`

| Tier | Blur | Radius | Tint |
|---|---|---|---|
| `sm` | 10 | 14 | .06 |
| `md` | 16 | 20 | .10 |
| `lg` | 20 | 28 | .16 |

Dark mode is a translucent white tint over the frosted backdrop. **Light mode is
paper, not frost**: near-opaque white fill, elevation from a hairline border and a
shadow. A two-point gradient across a light card reads as a diagonal smudge.

**Static glass is a bug.** `OrinGlass` over content that never moves renders as a
lighter smear with a seam. Over static content use a flat plate:
`OrinColor.fillSoft` + `glassEdge` border + the same radius.

### Motion — `OrinMotion`

| Token | Value | Meaning |
|---|---|---|
| `fast` | 180 ms | taps, ticks, hover |
| `base` | 320 ms | the app's default |
| `slow` | 520 ms | large surfaces |
| `short4` | 200 ms | M3 utility (tab travel, since R35) |
| `medium2` | 300 ms | entering (M3 emphasized decelerate) |
| `medium4` | 400 ms | entering, longer distance |
| `long2` | 500 ms | in-place emphasis |
| `fadeThroughIn` | — | the fade-through used by the shell |
| curves | `out` `.22,1,.36,1` · `spring` `.34,1.46,.64,1` · `inOut` `.65,0,.35,1` · `emphasizedDecelerate` | |

**There is no `medium3`.** A round was spent on that mistake; the enum above is
the complete list.

### Shadow — `OrinShadow`

Card/plate elevations. Blur ≤ 30, glass blur sigma ≤ 20 for `lg`.

## 4 · Palettes

`OrinThemeMode` — `light`, `dark`, `night`.
`OrinAccent` — `mono` (default, neutral R=G=B), `aurora`, `mint`, `azure`,
`violet`, `magenta`, `lime`, `amber`, `rose`.

`OrinPalette` is built from (mode, accent) and is `lerp`able, so a theme switch is
an animation (420 ms cross-fade), not a flash. The choice lives in
`library.json → settings.themeMode / settings.accent`; there is no second store.

## 5 · Interaction contracts

- **Focus** — `OrinFocusRing` for anything that is not a Material button. Keyboard
  focus must always be visible.
- **Motion** — reduce motion: travel goes, opacity stays (a fade says "this
  changed" without moving anything).
- **Idle means zero frames.** Two screenshots 3 s apart must be pixel-identical.
- **Errors** — one sentence + a retry, in the page, never a silent blank.
- **Empty** — `EmptyState` with a reason, never an empty grid.

## 6 · What is asserted, and by what

`test/design_invariants_test.dart` pins the things that regressed before: no
hard-coded colours in feature widgets, token completeness, the type scale's
`TextDecoration.none`, glass tier values. If you add a token, add the assertion.
`test/theme_test.dart` renders light/dark/night and checks the palette moves.

## 7 · Density and layout

- Rail + content ≥ 900 dp; below that the floating tab bar.
- Feed: `SliverGrid` with `VideoCard`; a long list is never one widget.
- Settings is **tabbed**; a test that looks for a control must tap its section chip
  first and must name the page's own scrollable when it scrolls.
- The player's chrome is a sibling *above* the picture, never a child of the gesture
  layer (`Agent.md` §7).

## 8 · Changing the design

You may not redesign. The standing instruction from the user is that **round 25's
desktop UI is the target**: recover and port, do not redesign. A visual change is
accepted only when it is (a) reported as a bug fix, (b) shown with a screenshot
from the release build, and (c) does not introduce a new token or a new material.
