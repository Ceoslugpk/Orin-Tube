# Orin Tube — v13 status

**Date:** 2026-11-28 · **Version:** `0.1.0+1` · **Package:** `dev.orin.orintube`
**Gate:** `tool/selftest.sh` → **5 of 5 stages PASS** (last run 2026-11-28).

v13 does two things: it finishes the packaging/store leftovers as source, and it
audits Orin against LibreTube's own source, closing the gaps that audit put at
the top.

## Gate record

| Stage | Result |
|---|---|
| 1 · analyse | `flutter analyze` **0 issues** · `dart analyze packages/lt_core` **0 issues** |
| 2 · unit | **23 files / 181 tests, all pass** |
| 3 · kotlin | `kotlinc 2.0.21` over 4 files |
| 4 · live pipeline | **17 of 17** |
| 5 · bench | HTTP surface + **11 of 11** browser checks (itag 137 + 140, 1920×1080, t≈3.8 s, CDN 206) |

New test files: `subscription_import_test` (12), `repeat_test` (8),
`search_history_test` (6). `deep_links_test` is now 20.

## 1 · Packaging: everything a release needs, as source

`orintube/packaging/` — see its `README.md` for the honest status of each row.

| Artefact | File | Built? |
|---|---|---|
| Android signing | `android/app/build.gradle.kts` reads `android/key.properties`, else debug key; `android/key.properties.example`; `.gitignore` | no SDK |
| F-Droid / Play listing | `packaging/fastlane/metadata/android/en-US/{title,short_description,full_description,changelogs/1.txt,images/icon}` | text only |
| Flatpak | `packaging/flatpak/dev.orin.orintube.{yml,desktop,metainfo.xml,svg}` | no flatpak-builder; **YAML and XML both parse** |
| Linux | `packaging/linux/install-local.sh`, `orintube.desktop` | `bash -n` clean |
| Windows | `packaging/windows/orin.iss` (Inno Setup, registers the `orintube:` scheme) | no MSVC / ISCC |
| macOS | `packaging/macos/make-dmg.sh` (sign before packing; notarise when asked) | no Xcode |
| CI | `.github/workflows/build.yml` — verify + android + linux + windows + macos | not run; YAML parses |

The one code change underneath: the release build type now has a real
`signingConfigs.release` and falls back to the debug key when there is no
keystore, so `flutter build apk --release` works on a fresh clone and a
publishable build is one `keytool` run away.

## 2 · The LibreTube audit

`orintube/docs/LIBRETUBE-AUDIT.md`. Built from LibreTube's source, not its
README: **110 preference keys**, 8 preference XML screens, 16 fragments, 28
sheets, 26 dialogs, 9 DAOs, 6 services/workers, and the closed enums
(`ImportFormat`, `WatchHistoryStatus`, `SbSkipOptions`, `ContentFilter`). Each
Orin row was then checked in our own source.

**19 areas · 61 ✓ · 17 ◐ · 12 — · 7 n/a.** Nothing LibreTube does *for watching a
video* is missing. What is missing is options around it (pitch, caption styling,
gesture toggles, data saver, SB skip modes) plus two architectural things
(accounts/sync, background notification polling) and one platform difference
(background audio via a media service).

## 3 · Gaps closed because of the audit

| Gap | Where | Tests |
|---|---|---|
| **Import subscriptions** — YouTube CSV, NewPipe JSON, FreeTube OPML, plain URL/handle list | `data/subscription_import.dart` + Settings → Subscriptions | 12, incl. a title containing `A, B "C"` surviving the round trip |
| **Export subscriptions** — YouTube CSV, NewPipe JSON | same file, sheet to clipboard | round-trips through our own parser |
| **Search history** — chips, clear, remove, remember-switch | `Library.recordSearch` + search screen + Settings → Your data | 6, incl. "off writes nothing at all" |
| **Repeat mode** — off / this video / the queue | `data/repeat.dart`, chrome button, persisted | 8, incl. the end-of-video decision table |
| **Share with timecode** | watch page share sheet, `watchUrl()` | 1, asserting the app can open the links it makes |

Handles (`@name`) needed a round trip to their `UC…` id, so import resolves them
in a batch and counts what it could not resolve instead of dropping it.

## Verified, and not verified

Verified here: the gate, the live probes, and every new parser/decision (they are
pure functions with tests). The flatpak YAML and AppStream XML parse; the shell
scripts are `bash -n` clean; the workflow YAML parses.

**Not verified:**

- **Nothing was built or installed.** No Android SDK, Xcode, MSVC,
  flatpak-builder or Inno Setup in this sandbox, so every artefact above is
  source that has been read, not a binary that has been run.
- **No screen has ever rendered this app.** Same as v12: the Shorts player, the
  import/export sheets, the search-history chips, the repeat button and the
  desktop chrome are type-checked and unit-tested only.
- **The audit is a reading.** LibreTube was read from its source; nobody used it
  side by side with Orin on a phone.
- **120 Hz** is still measured arithmetic on a 60 Hz host.
