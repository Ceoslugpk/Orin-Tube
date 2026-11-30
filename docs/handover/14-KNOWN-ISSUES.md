# 14 · Known issues

Three lists that must not be merged: what is **broken**, what is **unverified**
(and therefore not claimable), and what is **owed** to the user.

## A · Broken, reproducible in this sandbox

| # | Issue | Where | Notes |
|---|---|---|---|
| A1 | `test/live_download_test.dart` fails without network | test | Expected in a sandbox; passes on a connected machine. Not a code bug. |
| A2 | `flutter analyze test` reports ~30 lints | test | Mostly `require_trailing_commas`; `lib` is clean and is the gate. |
| A3 | `README.md` statistics are stale (383 tests / 28,966 lines) | root | Trust `09-TESTING-AND-VERIFICATION.md`. Cheap to fix; nobody has. |
| A4 | Linux/RPM icons are pre-approval PNGs | `packaging/rpm/orin-icon-*.png` | Deliberately not regenerated until the logo is approved (D-10). |
| A5 | Splash cannot be photographed at real speed here | harness | Software raster is 700–900 ms/frame; a 1.4 s animation spans ~2 frames. Raise `SplashGate.minimumVisible` temporarily to shoot it, then revert. |

## B · Unverified — do not state these as working

| # | Claim | Why unverified | How to close it |
|---|---|---|---|
| B1 | Background/lock-screen audio on Android | libmpv lives in the activity's engine; no phone here | build an APK on a device, background the app, confirm audio + notification controls |
| B2 | The splash on Android/iOS | code is platform-neutral, behaviour is not proven | same APK; watch the launch |
| B3 | Fullscreen under Wayland | only X11/Mutter exercised | run on a Wayland session, double-tap fullscreen |
| B4 | Real-GPU frame times | everything measured here is llvmpipe | `tool/measure-interaction.sh` on real hardware |
| B5 | iOS build at all | no macOS/Xcode | a Mac |
| B6 | Windows/macOS builds | no toolchain | CI or a machine per platform |
| B7 | Downloads over a real metered connection | no metered link here | phone on mobile data; check the cap is applied by `launchInEngine` too |
| B8 | PoToken necessity today | YouTube changes; the header in `clients.dart` is a dated observation | re-run `pot_probe/` |

## C · Owed to the user (round 35, in their order)

| # | Owes | Blocked by |
|---|---|---|
| C1 | Logo decision → icon masters → `OrinMark` update | **the user's approval** (variant 1 presented, variant 2 held) |
| C2 | RPM `orin-tube-0.1.0-35.x86_64.rpm` + round-35 zip on `releases`, with links | C1 — the round ships once |
| C3 | A report of the above with SHA-256s | C2 |

## D · Technical debt, in rough order of risk

1. **`watch_page.dart` is ~3,300 lines.** It works and is heavily commented, but it
   is the file every player change lands in. Splitting it (chrome / scrim /
   controls / page state) is the highest-value refactor and the easiest to get
   wrong — do it with the suite green and no behaviour change.
2. **No CI.** Everything is run by hand in this sandbox. A GitHub Actions job for
   `analyze lib` + `flutter test` + Linux build would catch the class of regression
   that currently needs a human to remember.
3. **Desktop and phone code paths share files** (`branch on Platform` inside
   widgets). It is deliberate and readable, but each branch needs its own test.
4. **The source-text test style** pins strings. It is honest but brittle; every
   intentional behaviour change costs an edit to a test. Keep the round comment.
5. **`orintube.iml` and build output are in the tree** (`build/`). Harmless here,
   noise in a fresh clone.
6. **Kotlin is only syntax-checked** (`tool/check_kotlin.sh`), never compiled here.
   Any Kotlin change must be treated as unverified until the user's APK build.

## E · Things that look like bugs but are not

- The player shows the *previous* video's final frame for a moment when autoplay
  advances — the engine has not opened the next stream yet; this is the fix for
  round 35 bug #7, not a regression.
- Settings is tabbed; controls "missing" from a test usually means the section chip
  was never tapped.
- Mono theme has no colour anywhere except semantics — by design (D-17).
- A downloaded file's row can outlive the file if the user deletes it outside the
  app; it offers re-download instead of failing.
