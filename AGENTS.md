# AGENTS.md — Orin Tube

Instructions for a coding agent working in this repository. Read this first, then
follow the pointers. `docs/handover/00-INDEX.md` is the full handover pack;
`Agent.md` and `Design.md` are normative and are not repeated here.

**Product:** a private, no-account, no-tracking YouTube client. Flutter 3.50.1,
desktop-first, with a phone UI. Version `0.1.0+35`. Repo `Ceoslugpk/Orin-Tube`.

## Commands

```bash
export PATH=/home/user/.cache/flutter/bin:$PATH
export PUB_CACHE=/home/user/.cache/pub

flutter analyze lib                              # must print "No issues found!"
flutter test                                     # ~650 tests; 1 known network failure
flutter build linux --release                    # CMAKE_BUILD_PARALLEL_LEVEL=2 on a 2 GB box
bash tool/smoke-linux.sh                         # real binary under Xvfb; must print SMOKE PASS
bash tool/check_kotlin.sh                        # Kotlin source gate (no Android SDK here)
packaging/linux/make-release.sh                  # RPM + deb + zip, in the only safe order
```

One test file: `flutter test test/round24_test.dart`.
`tool/selftest.sh` runs the analysable parts in one command.

## Map

```
lib/main.dart        boot order (MediaKit → Session.boot → chrome → runApp)
lib/app/             shell, routes, window chrome, splash, header, shortcuts
lib/design/          tokens, theme, glass, icons, mark — no feature logic
lib/data/            Session · OrinApi · Library · PlayerEngine · downloads · diagnostics
lib/features/        one folder per page (home, watch, search, channel, library, …)
packages/lt_core/    pure Dart: Innertube clients, parsers, HTTP, SponsorBlock/DeArrow/RYD
tool/                measurement, smoke, gates · packaging/ · android/ · assets/icons/
docs/handover/       the handover pack — 01 state, 02 architecture, 03 codemap, …
```

## Hard rules

**Never:**
- construct a second `Player` or `VideoController` (`lib/data/player_engine.dart` owns the only ones)
- `dispose()` the engine from a page — call `close()`
- run drift correction during a seek (600 ms settle window exists for this)
- gate the video widget on `isCompleted` (it throws away mpv's last frame)
- unlist an asset: every SVG must be declared individually in `pubspec.yaml`
- put a second copy of behaviour in a page — move it to `data/` or `design/`
- hard-code a colour, radius, gap, duration or shadow — use `lib/design/tokens.dart`
- redesign. **Round 25's desktop UI is the target**; recover and port.
- ship an icon master or change `OrinMark` before the user approves a logo
- claim anything you did not run. "Unverified" is a required word, not a weakness.

**Always:**
- `flutter analyze lib` clean and the suite at baseline before you report done
- verify anything visual on the **release** binary under Xvfb (widget tests cannot see paint)
- one commit per file change, imperative subject, and *why* in the body
- fix the handover doc in the same commit that makes it false
- add a line to `docs/handover/14-KNOWN-ISSUES.md` for anything unverified
- state what still needs a phone, a GPU or a Wayland session

## Style anchors

`lib/design/tokens.dart` (values) · `lib/features/watch/watch_page.dart` (page shape)
· `packages/lt_core/lib/src/clients.dart` (network) · `test/round24_test.dart` (tests).
Files start with a `///` comment saying what the file is *for*; match that tone.

Imports: `package:material_ui/material_ui.dart`, never `package:flutter/material.dart`.

## Reporting format (the user reads this literally)

```
e: <item> — <what changed, one line>
e: flutter analyze lib → No issues found!
e: flutter test → NNN passed, N failed (names)
e: version: 0.1.0+35 · RPM sha256 <hash> · zip sha256 <hash>
e: not verified here: <list>
```

`BUILD FAILED` / `APK_EXIT <code>` / `PUB_EXIT <code>` for command outcomes. SHA-256
for every artefact, plus a GitHub link.

## Git

Work on `r25` — one commit per file, pushed individually. At the end of the round
mirror the tree to `main` (procedure: `docs/handover/10-BUILD-AND-RELEASE.md` §6;
`main` and `r25` have unrelated histories, so a naive merge is wrong).
Artefacts go to the `releases` branch, never code. Never delete `archive/r31-main`.

```bash
export GIT_SSH_COMMAND="ssh -i $HOME/.ssh/orin_github -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new"
```

## Current open work

1. The user must approve a logo (variant 1 presented, variant 2 held) — everything
   about icons and splash keys off that decision.
2. Then: icon masters, RPM `orin-tube-0.1.0-35`, round-35 zip, links, report.
3. Unverifiable here: background audio on a phone, the splash on a phone, Wayland
   fullscreen, real-GPU timings, any APK. Say so every time.

Details: `docs/handover/01-PROJECT-STATE.md` §4–§7.
