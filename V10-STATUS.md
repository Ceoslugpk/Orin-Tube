# v10 verification record

Everything here was executed in this workspace on 2026-11-27, after the last code
change. Anything not verified is labelled as such.

## Gate (final run, code frozen)

```
1 · analyse      flutter analyze (app) + dart analyze (engine)          PASS   0 issues
2 · unit tests   11 files / 87 tests                                    PASS
3 · kotlin       kotlinc 2.0.21 over android/**/*.kt                    PASS
4 · live         real YouTube requests                                  PASS   14/14
5 · bench        Chromium end-to-end                                    PASS   11/11
```

Test files and counts: theme 5 · stream_pick 7 · client_ladder 5 · potoken 4 ·
kotlin_source 8 · backup 5 · download_queue 7 · deep_links 18 ·
playback_queue 10 · groups 7 · updates 11.

Live checks: ladder resolves an ordinary video (`VISIONOS · 14 video / 5 audio`) ·
cpn stamped on 19/19 URLs · codecs known 19/19 · CDN serves video (`206`) · CDN
serves audio (`206`) · HLS manifest (`#EXTM3U`) · visitor ids distinct per client ·
parser stamps cpn+pot · parser reads codecs · bot-walled video classified
(`LOGIN_REQUIRED`) · token path well formed · trending all · trending gaming ·
trending page 2 (20 videos, 0 repeats).

## What this round added, and what it proves

| Slice | Files | Proof |
|---|---|---|
| Trending tab | `lt_core/src/{surfaces,models,innertube}.dart`, `data/orin_api.dart`, `features/trends/trends_page.dart`, `tool/probe_trending.dart` | live probe + 3 selftest checks |
| Playback queue | `data/playback_queue.dart`, `features/watch/queue_sheet.dart`, `data/{models,library}.dart`, `watch_page.dart`, `media_widgets.dart` | 10 unit tests incl. save/load |
| Deep links | `data/orin_links.dart` (parser), `app/deep_links.dart` (router), `app/orin_app.dart`, `AndroidManifest.xml` | 18 unit tests |
| Subscription groups | `data/{models,library}.dart`, `features/home/subscriptions_page.dart`, `features/settings/groups_page.dart` | 7 unit tests |
| Update check | `data/updates.dart`, `features/settings/settings_page.dart` | 11 unit tests |
| Parity record | `docs/PARITY.md` | the matrix itself |

## Not verified (and why)

- **Install + playback on a device.** No Android SDK / no emulator in this
  sandbox; `flutter build apk` is impossible here. The gate proves the pipeline
  and the Dart code, not the APK.
- **Trending region switching.** Implemented (`gl` in the request context, 15
  regions), but a US vs DE probe returned the same first video. Effect unproven.
- **Deep links on a real Android intent.** The parser is unit-tested and the
  manifest carries the filters; the OS hand-off was not exercised without a
  device.
- **Dynamic app icon, subtitle download, codec preference, search sort/date/
  duration filters, shorts feed** — not implemented; see `docs/PARITY.md §7`.
- YouTube's bot check on some videos is deferred by your instruction and is out
  of scope for this round.

## Source drop

`/home/user/orin-tube-src.zip` — v10, 296 files, 1.9 MB, integrity-checked
(`unzip -t` OK). It is rebuilt from this tree after the gate, and excludes
`build/`, `.dart_tool/`, `node_modules/`, `.idea/` and the platform
`flutter/ephemeral` directories.
