# 01 · Project state

What this project is, what is finished, what is not, and what must not be claimed.

## 1 · Identity

| | |
|---|---|
| Product | **Orin Tube** — private, libre video. No account, no tracking, no ads. |
| Package / app id | `dev.orin.orintube` (Linux binary: `orintube`) |
| Version | `0.1.0+35` (`pubspec.yaml`) → build `35` (`lib/data/updates.dart`) → RPM `0.1.0-35` |
| Platforms | Linux (primary, fully built here), Windows, macOS, Android, iOS |
| Stack | Flutter 3.50.1 · Dart ≥ 3.4 · `media_kit` (libmpv) · pure-Dart engine `packages/lt_core` |
| Licence | GPL-3.0-or-later (`LICENSE`, `NOTICE`) |
| Repo | `github.com/Ceoslugpk/Orin-Tube` |

## 2 · Branches — read this before you push

The repository has carried **two unrelated root histories** since the R31
redesign. This is the single most confusing thing about the repo, so it is first.

| Ref | What it is |
|---|---|
| `main` | The default branch. Since round 35 it is a **merge commit** whose tree is identical to `r25`'s; its second parent is `b983210`. |
| `r25` | The working line. Every round from 28 to 35 was built, tested and committed here, one commit per file. **This is where work happens.** |
| `archive/r31-main` | The old `main` (`16e7c61`, the R31 desktop-rail line). Kept so nothing was lost when `main` was repointed. Do not delete. |
| `releases` | Artefact branch: RPM, zip, links. Never code. |

`git merge-base main r25` used to return **nothing** — they had no common
ancestor. Never attempt a plain merge between them without
`--allow-unrelated-histories`; round 35's reconciliation is already done and
frozen into `main`.

**Workflow that keeps `main` looking alive:** commit per file to `r25`, push each
one, and at the end of the round merge `r25` into `main` (one merge commit, tree
must match). The user watches `main`.

## 3 · What "done" has meant, round after round

The project is organised in numbered rounds. Each round is a list of visible bugs
from the user, in the order given, each fixed in its own commit. Later rounds
have been almost entirely **bug-fix and polish** work, not new features.

- **Rounds 1–25** — build-out: design system, feed, player, library, downloads,
  settings, mobile UI. `main`'s archived history is mostly the R25–R31 line
  (desktop rail redesign + the plan to restore R25's look).
- **Rounds 26–33** — restoring the R25 desktop look on a newer codebase
  ("R25 is the base; recover/port, do not redesign"), plus player correctness.
- **Round 34** — mobile media player: background audio, pinch, touch lock,
  metered-aware quality, and seven more. RPM + zip published to `releases`.
- **Round 35** — seven desktop bugs from a screenshot (below).

## 4 · Round 35 — the current state of the work

| # | Report | Status | Where |
|---|---|---|---|
| 1 | Title duplicated inside the media player | **fixed** | in-player title is `if (fullscreen)` only |
| 2 | Lock icon invisible | **fixed** | `assets/icons/lock.svg` was missing from `pubspec.yaml` |
| 3 | Video renders late / seek bar skips half the video | **fixed** | `player_engine.dart` 600 ms seek-settle window |
| 4 | Page switching not smooth | **fixed** | 200 ms fade + 10 px directional travel in `shell.dart` |
| 5 | No splash screen, no proper logo | **splash done; logo awaiting approval** | `lib/app/splash_screen.dart`, `05-BRAND-AND-ICON.md` |
| 6 | Double-tap fullscreen does not fill the screen | **fixed** | `windowManager.setFullScreen` on desktop |
| 7 | Player goes invisible for seconds after a video ends | **fixed** | video widget no longer unmounted on completion |

Two extra defects were found while verifying #5 and were fixed as part of it:

- The splash was hung off `home`, i.e. **below the navigator**, so the study
  notice (raised from `initState`) painted over its first second. It now wraps the
  navigator in the app `builder`.
- `lib/data/updates.dart` still said *build 25*; the About row had been lying
  since round 25. Now `35`.

### Still open at round 35

1. **Logo approval — blocks the icon master.** Two variants exist; only variant 1
   has been presented. Do not ship an icon master or rewrite `OrinMark` before the
   user answers. See `05-BRAND-AND-ICON.md`.
2. **RPM + zip for 0.1.0-35** are not built yet — deliberately, they wait for the
   logo so the round ships once. Command sequence in `10-BUILD-AND-RELEASE.md`.
3. Three fixes cannot be verified in this sandbox: background audio on a phone,
   the splash on Android/iOS, and desktop fullscreen under Wayland. See §6.

## 5 · Verification ledger (what has actually been run)

At `b983210`:

```text
flutter analyze lib                     → No issues found!
flutter test                            → 649 passed · 1 failed (live_download_test, needs network)
flutter build linux --release           → ✓ built build/linux/x64/release/bundle/orintube
tool/smoke-linux.sh SMOKE=home,watch    → SMOKE PASS — every screen painted content
Xvfb :94 1400x900, splash photographed  → mark → halo → wordmark, then shell
```

`flutter analyze test` is **not** clean (about 30 lints in test files, mostly
`require_trailing_commas`). That is pre-existing and not a gate; `lib` is the gate.

## 6 · What cannot be verified here, and must never be claimed

This sandbox has no GPU, no Android SDK, no device, and no display except Xvfb
software rendering (≈700–900 ms per raster).

| Claim | Why it is unverifiable here |
|---|---|
| Background/lock-screen audio on Android | libmpv lives in the activity's Flutter engine; nothing can be tested without a phone |
| The splash on Android/iOS | same — the code is platform-neutral, the behaviour is not proven |
| Fullscreen on Wayland | `window_manager.setFullScreen` depends on the compositor; only X11/Mutter was exercised |
| Real-GPU frame times | everything measured here is software raster; report build and raster separately |
| Any APK/AAB | `flutter build apk` is impossible (no SDK, no network for Gradle) |

State these plainly in every report. The user builds and tests the APK themselves
and their standing instruction is that a bug they can see is a verification gap
on our side.

## 7 · How the user wants to be reported to

Non-negotiable, learned over 35 rounds:

- `e:` prefixed lines for each item finished, in their order.
- `BUILD FAILED`, `APK_EXIT`, `PUB_EXIT` style for command outcomes.
- SHA-256 for every artefact, plus the `version:` string.
- **One commit per file change**, pushed individually.
- The RPM must reach GitHub every round, with a link.
- No adjectives where a number belongs; no "looks better" without a screenshot.
- Say what was not verified, explicitly, in the same message.
