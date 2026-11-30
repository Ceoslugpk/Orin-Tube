# 12 · Conventions

How code, commits and docs are written here. These are the rules that the codebase
actually follows; match the file you are editing.

## 1 · Dart

- `dart format -l 100`. No exceptions in `lib/`.
- `package:material_ui/material_ui.dart` for widgets — **not**
  `package:flutter/material.dart`. Tests need the same import to see `Color`,
  `SizedBox`, etc.
- Prefer `const`; `flutter analyze lib` must stay at zero issues.
- A file starts with a `///` doc comment that says what the file is *for* and why,
  in prose. `03-CODEMAP.md` is generated from those lines.
- Comments explain **why**, never what. Every non-obvious constant in this codebase
  carries the bug that produced it; imitate that.
- No abbreviations in public names. `engine`, `library`, `settings` — not `eng`,
  `lib`, `cfg`.
- Nothing hidden behind a package: no provider/riverpod/bloc, no code generation,
  no `freezed`, no `json_serializable`.

## 2 · Structure

- One implementation per behaviour. If two pages need it, it moves to `data/` or
  `design/`; a copy in each page is how behaviour drifts (cookie import, round 12).
- Pure logic goes in `packages/lt_core` or a plain function — testable with no
  widget, no player, no network.
- No filesystem walks or network calls in `build()`.
- Feature folders do not import each other.
- Every setting has a consumer, added in the same change as the field.

## 3 · Naming

- Files `snake_case.dart`; classes `UpperCamel`; members `lowerCamel`.
- Orin prefix (`OrinGlass`, `OrinMark`, `OrinColor`, `OrinType`) is for the design
  system and shared widgets only — a page-private widget is `_Pill`, not `OrinPill`.
- Test files: `<area>_test.dart`, or `roundNN_test.dart` / `audit_rNN_test.dart`
  when the test exists to pin a specific round's fix.

## 4 · Errors and logging

- Displayed errors: one sentence, in the page, plus a retry. Never a bare blank.
- Uncaught: `Diagnostics` (Settings → Diagnostics), which redacts cookies.
- `debugPrint` throttles under load; when counting builds use `print` behind
  `// ignore: avoid_print` and remove it before shipping.
- Never log a cookie, a token or a full signed media URL.

## 5 · Accessibility and input

- Keyboard focus is always visible (`OrinFocusRing`).
- Every icon-only control has a tooltip/label.
- Shortcuts stay inert while a text field has focus (`typing_guard.dart`).
- Reduce motion is honoured everywhere it matters; opacity may stay, travel must go.
- Touch targets ≥ 40 dp; the player's pills are 34 dp **height** by design
  (`OrinSize.actionPill`) — do not mix.

## 6 · Internationalisation

- The app ships English strings inline; there is no ARB/gen-l10n pipeline.
- The **only** translated surface is the study reminder (20 languages,
  `lib/features/reminder/reminder_text.dart`), chosen by `reminderLanguage` or the
  system locale.
- If you add user-facing text elsewhere, keep it short, plain and free of idioms:
  it may be translated later.

## 7 · Commits

The user's standing rule: **one commit per file change**, pushed individually.

```
<area>: <imperative sentence, what the user now sees>

Why it was wrong, in the user's terms. What the fix does, and the number or
structure that proves it, if any. What it does not fix.
```

Areas used so far: `engine`, `watch`, `app`, `shell`, `splash`, `splash`, `pubspec`,
`updates`, `player`, `docs`, `test`, `packaging`, `version`. No emoji, no
"misc", no squashed rounds.

## 8 · Docs

- `docs/handover/` is this pack; `docs/*.md` are round research notes, kept as
  history (do not rewrite them).
- If a change makes a sentence in this pack false, fix that sentence in the same
  commit.
- Numbers, not adjectives. "649 tests pass" not "tests pass".
- Never write a claim you did not run; write "unverified" instead.

## 9 · The traps that keep recurring

Collected here because they have cost the most time (long form in `Agent.md` §7):

1. Text outside a `Material` → yellow underline.
2. Assets must be listed individually in `pubspec.yaml`.
3. `OrinMotion` has no `medium3`.
4. The gesture layer must not contain the chrome.
5. `onHover`, not only `onEnter`, for a pointer already resting on the player.
6. `OverlayEntry` from the watch route paints nothing in release — put popovers in
   the page.
7. Static glass is a bug; use a flat plate over static content.
8. Never construct a second `Player`/`VideoController`.
9. Never dispose the engine from a page.
10. Never run drift correction during a seek.
11. Do not gate the video widget on `isCompleted`.
12. `/tmp` is tmpfs; screenshots and clones eat it.
