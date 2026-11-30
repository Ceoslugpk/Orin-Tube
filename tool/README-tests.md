# Orin's test suite

Everything here runs without a phone. One command:

```bash
./tool/selftest.sh            # all five stages
./tool/selftest.sh --quick    # no network, no browser — ~40 s
```

Exit code is 0 only when every stage passes, so it is usable as a pre-commit or
CI gate. Colour output, per-stage summary at the end, per-stage log in
`/tmp/ss_*.log`.

## The five stages

| stage | what it proves | needs |
|---|---|---|
| **1 · analyse** | `flutter analyze` (app) and `dart analyze` (engine) are clean — no warnings tolerated | Flutter SDK |
| **2 · unit tests** | the Dart suite: theme, stream picking, client ladder, poToken request shape, Kotlin source invariants, backup, download queue | Flutter SDK |
| **3 · kotlin** | `android/**/*.kt` compiles against `android.jar` + Flutter/AndroidX classpath. Catches the class of bug that only `:app:compileDebugKotlin` would catch, without Gradle | kotlinc + `android.jar` (fetched once into `~/.cache/kt`) |
| **4 · live pipeline** | a real request to YouTube: the ladder answers, URLs are `cpn`-stamped, the CDN serves a byte range, the HLS manifest is real, visitor ids exist per client, the parser stamps `cpn`/`pot`, a bot-walled video is *classified* rather than crashing, and the token path is well formed | network |
| **5 · bench** | `web_probe` starts, `/api/resolve` answers, and a real Chromium loads the page, resolves a video, picks tracks, decodes a frame (`videoWidth > 0`), advances (`currentTime > 0.5`) and range-probes the CDN | network + node (playwright installs on first run) |

## Why the live stage looks the way it does

It asserts *behaviour that must hold whichever client wins* — never "VISIONOS
must answer", because that is the part YouTube moves. When a client version goes
stale, stage 4 is what tells you, and the message names the client and the
status.

Two checks deserve a note:

- **`bot-walled video is classified`** — `fflkpFHrBvc` is refused by every
  token-less client from this machine. The check passes when the failure arrives
  as an `InnertubeException` whose trace names the wall, and also passes if the
  video resolves (meaning the IP is not walled today). What it never tolerates
  is an unclassified throw or a hang.
- **`token path is well formed`** — a junk poToken against an ungated video. The
  request must come back as a normal refusal path, not a crash. It cannot prove
  the *mint* works: BotGuard is Android-only, and that is the one thing only the
  device can answer.

## On the device

`Settings → Diagnostics → Run self-test` runs the same idea on the phone and
leaves a **Copy report** action, so a device failure is one tap away from being
pasteable. The bench cannot replace it: resolution here happens on the bench's
IP, and poToken minting happens on the phone.

## Browser test alone

```bash
cd web_probe
npm i                       # playwright dev dependency
npx playwright install chromium
dart run bin/server.dart &  # port 8099
node test/browser_test.mjs dQw4w9WgXcQ
```
