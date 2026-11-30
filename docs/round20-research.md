# Round 20 — research, audit, and what changed

Three questions were asked: **how does a media player behave on each device
(and does this one match YouTube?)**, **is every pop-up the same glass material**,
and **how should screens change and animate**. Each answer below is the research
finding, then what the code does now. Sources are listed at the end with the
specific claim they support.

---

## 1. Player behaviour per device

### Desktop (mouse + keyboard)

YouTube's desktop player is a keyboard-first surface with a mouse for scrubbing.
The behaviours that matter, and that a "YouTube-like" client is expected to have:

| Input | YouTube | Orin before | Orin now |
|---|---|---|---|
| click on the picture | play / pause | play / pause | same |
| double-click | full screen | full screen (non-touch only) | same |
| `space` / `k` | play-pause | play-pause | same |
| `j` / `l` | −10 s / +10 s | −10 s / +10 s | same |
| `←` / `→` | **−5 s / +5 s** | −10 s / +10 s | **−5 s / +5 s** |
| `↑` / `↓` | volume ±5 % | volume ±5 % | same |
| `m` | mute | mute | same |
| `f` | full screen | full screen | same |
| `c` | captions | captions | same |
| `0`–`9` | jump to 0–90 % | jump to 0–90 % | same |
| `home` / `end` | start / end | start / end−5 s | same |
| `shift` + `.` / `,` | speed one rung up / down | **missing** | **added** |
| `i` | mini player | **missing** | **added** |
| `t` | theatre | chapters (this app has no theatre mode) | unchanged, documented |
| `s` | — | sleep timer (Orin extra) | unchanged |

The arrow-key change is the substantive one: the key map's own documentation
claimed 5 s while the handler did 10 s, so there was no keyboard way to step back
a couple of seconds. YouTube splits it exactly as now implemented — arrows fine,
J/L coarse.

### Touch (phone / tablet)

| Gesture | YouTube | Orin before | Orin now |
|---|---|---|---|
| single tap | show/hide controls | show/hide controls | same |
| double tap left / right third | ∓10 s, **with a translucent disc + "10 seconds"** | seek happened, **no feedback** | seek **and the disc**, counting up on repeats |
| triple tap | 20 s (taps add up) | 20 s (silently) | 20 s, label follows |
| double tap centre | nothing | nothing | nothing (correct — the split YouTube and VLC both use) |
| long press | 2× while held | 2× while held | same |
| swipe left/right | scrub with a preview clock | same | same |
| swipe up/down | full screen / minimise | brightness/volume (deliberate: those are the gestures this app's users asked for, and full screen has a button) | unchanged |
| drag from screen edge | system back | left to the OS | same |

The double-tap disc is the visible gap that was closed. It is a flat black disc,
not glass: it sits directly on a moving video frame, and blurring live pixels
under a 60 px shape reads as noise rather than depth.

### TV / D-pad

No leanback UI in this app, and none is claimed. The one TV-relevant rule that is
implemented is that *every* control has a keyboard equivalent and a focus ring,
so a D-pad mapped to arrow keys + Enter can reach the whole player. Full leanback
(focus-first navigation, backdrops, 10-foot type) is **not** in this build and is
not pretended to be.

---

## 2. Pop-up audit

### What was found

Every floating surface in the app was inventoried
(`grep -rn "showModalBottomSheet\|showDialog\|AlertDialog\|Dialog(" lib`):

| Surface | Sites | Material before | Now |
|---|---|---|---|
| bottom sheets | 13 | flat opaque `bg1` slab with a rim; five of them with their own `Align`/`ConstrainedBox`/`Container` boilerplate | `showOrinSheet` + `OrinPopupSurface` (glass) |
| dialogs | 4 | Material `AlertDialog` / `Dialog` (ColorScheme grey, not the palette) and a hand-rolled `showGeneralDialog` with its own barrier colour | `showOrinDialog` / `showOrinConfirm` / `showOrinPrompt` + `OrinDialogFrame` |
| player menus | 1 | flat `bg2` card | `OrinGlass(md)` |
| account popover | 1 | flat `bg1` card | `OrinGlass(lg)` |
| search suggestions | 1 | glass already | unchanged |
| player toast / download pill / autoplay card / mini player | 4 | glass already | unchanged |

So: 18 of 24 surfaces were **not** the same material as the rest of the app, and
four of them were Material defaults that ignore the palette entirely.

### The rules applied

From the glassmorphism research: blur 12–20 px, fill that stays legible over
whatever is behind it, a 1 px rim to define the edge, a soft shadow for lift, and
a hard cap on how many blurred surfaces may share a screen (3–5; each one costs a
backdrop pass). Applied here:

* **One material, three tiers** — `OrinGlassTier.sm/md/lg` (blur 10/16/20). Sheets
  and dialogs use `lg`; menus over video use `md` (less blur, cheaper over moving
  pixels); the toast uses `md`.
* **Never nest glass in glass.** `showOrinSheet(surface: false)` exists exactly
  for sheets that already bring their own `OrinPopupSurface`, so a migrated sheet
  has one rim, not two.
* **Light mode is paper, not frost.** `OrinGlass` already refuses to blur on a
  light palette (a 100 % white panel over a near-white page gains nothing and
  smears the aurora); the new pop-ups inherit that.
* **No repeating highlight on pop-ups.** `sweep: false` — a repeating specular
  animation forces its subtree to repaint for as long as the sheet is open.
* **Contrast is not left to the blur.** Text on every pop-up uses `OrinType`
  inks on a surface whose fill opacity is set by the tier, not by the backdrop.

---

## 3. Navigation and animation

### What the research says

* **M3 easing/duration pairs**: entering the screen → *emphasized decelerate*
  (400 ms in the spec; 300 ms here, because the travel distances are short);
  leaving → *emphasized accelerate* (200 ms); something that begins and ends on
  screen → *emphasized* (500 ms); small utility changes → *standard* (200–300 ms).
* **M3 transitions**: a *hierarchical* move (open a detail page) is a shared-axis
  slide; a *lateral* move (switch top-level destination) is **fade through** —
  the outgoing page fades out in ~90 ms, the incoming fades in over ~210 ms while
  scaling up from 92 %. YouTube's own apps follow this split.
* **Reduce motion** means no travel at all, not faster travel.

### What the app did before

| Thing | Before | Now |
|---|---|---|
| Page push | `ZoomPageTransitionsBuilder` on every platform — an 1180 px window zooming from 85 % | 28 px slide + fade, emphasized decelerate in / accelerate out, fade-only under reduce motion |
| Tab switch | one 260 ms fade with a 10 px lift (a shared-axis move used where M3 asks for fade-through) | two beats: 90 ms out, 210 ms in from 92 % scale |
| Sheets | Material's default sheet animation, durations per call site | `AnimationStyle(300 ms in, 200 ms out)` from the tokens, zero under reduce motion |
| Dialogs | Material fade (no scale) or a hand-rolled `.97` scale | fade + scale .96 → 1 on emphasized decelerate / accelerate |
| Durations & curves | three private constants, plus ad-hoc `Duration(milliseconds: …)` at call sites | M3 token names in `OrinMotion` (`medium2`, `short4`, `emphasizedDecelerate`, …) — the numbers are named once |

### Behaviour fixes that came with it

* Tapping a tab while already on it no longer re-runs the fade for nothing (the
  `key` only changes when the index does).
* Escape still takes a tab back to Home, and pops a pushed page (player first
  closes its menu, then leaves full screen, then pops).
* Reduced motion now removes the tab cross-scale as well as the page slide; the
  opacity fades remain, because a fade is not vestibular motion.

---

## Sources

1. M3 easing and duration pairs — <https://github.com/Glavo/md3-reference-hub/blob/main/docs/styles/motion/easing-and-duration/applying-easing-and-duration.md>
2. M3 motion token values (duration/easing table) — <https://github.com/hamen/material-3-skill/blob/master/skills/material-3/references/typography-and-shape.md>
3. YouTube desktop shortcut table (K/J/L, arrows ±5 s, 0–9, shift+./,, home/end, f, c, m, i, t) — <https://vidorca.com/blog/youtube-keyboard-shortcuts/> and <https://youtubebookmarkpro.com/blog-youtube-keyboard-shortcuts-complete/>
4. YouTube double-click = full screen, double-tap = seek — <https://softwareeggs.com/youtube-keyboard-shortcuts/>
5. YouTube mobile gestures (double tap seek with ripple, taps add up, long-press 2×, chapter taps) — <https://www.slashgear.com/1470005/things-you-didnt-know-you-can-do-youtube-app/> and <https://www.androidauthority.com/android-gestures-3077957/>
6. Glassmorphism production numbers (blur 12–20 px, fill 12–25 %, rim, 3–5 surfaces, contrast) — <https://uxmagic.ai/blog/what-is-glassmorphism> and <https://axesslab.com/glassmorphism-meets-accessibility-can-frosted-glass-be-inclusive/>
