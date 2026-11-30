# Round 32 — rebase onto R25, keep every feature

**Status: waiting on the round-25 tree.** This is the plan and the tooling, written
while waiting, so the merge is mechanical instead of a guess.

## What is and is not recoverable here

| | |
|---|---|
| R25 source in this repository | **no** — 88 commits, root commit is `79b98bd`, the round-26/27 era |
| R25 source anywhere on this machine | **no** — six archives on disk, oldest is `orin-tube-round27.zip` (`0.1.0+27`); nothing at `+25` |
| R25 screenshots | **yes** — `screenshots/round25/`, four full-window captures |
| R27 tree, extracted and built | **yes** — `/home/user/orin-tube-r27`, built this session |

So R25 has to come from you. Everything below assumes it does.

## What to send, so nothing is guessed

Any one of these works, in order of preference:

1. **A zip of the project root at R25** — `lib/`, `packages/`, `android/`, `ios/`,
   `macos/`, `windows/`, `linux/`, `test/`, `tool/`, `packaging/`, `assets/`,
   `pubspec.yaml`, `pubspec.lock`. Not just `lib/`: half of what has to be kept
   lives in `android/` and `packaging/`.
2. **`git bundle`** of the R25 history, if it still exists: `git bundle create
   r25.bundle --all`. That would let me see R25's own commits, which is better
   than any diff.
3. If the app directory is easier to find than zip: the path to it, and I will
   read it in place.

It has to contain `pubspec.yaml` showing `version: 0.1.0+25` — that is how I will
confirm it is the right tree before touching anything.

## The merge protocol

**Step 0 · Freeze R25 in the repository.** First commit on a branch `r25`, pushed,
before a single line changes. The reason this rebase is needed at all is that R25
exists only on your side; that must not stay true.

**Step 1 · Measure both halves of the delta.** Two inventories, both from
`tool/rebase_inventory.py`, which hashes every file and reports added / changed /
removed per area:

```sh
python3 tool/rebase_inventory.py <r25> <r27-root>    # what rounds 26–27 added
python3 tool/rebase_inventory.py <r27-root> <r31>    # what rounds 28–31 added
```

The second one is already run and works — R27 → R31 is **59 files added, 60
changed, 0 removed**, and it names the files that matter (`shell.dart`,
`player_engine.dart`, `main.dart`, `android/**`). The first one is the half I have
never been able to see, and it is the half where the sidebar lives.

**Step 2 · Port in dependency order**, not screen order, because a screen ported
before its data layer is a screen that will not build:

| Order | Layer | What must survive | Source of truth |
|---|---|---|---|
| 1 | Android | foreground playback service, media session, notification + `POST_NOTIFICATIONS`, `ic_stat_orin`, keep-awake, PiP, poToken/BotGuard, extractor | `docs/phase5-device-checklist.md`, R29/R30 fixes |
| 2 | Data | two-player engine, stable volume (platform-gated), audio-track switch, sponsor skip, DeArrow/RYD, downloads + queue, cookies import, metered probe, feed previews, playback broadcast/host | `lib/data/**`, R30 |
| 3 | Platform art | master PNG, generated icon set (Android adaptive/mono, iOS opaque, macOS, `.ico`, hicolor), launch window, API 31+ splash, the animated splash screen itself | `docs/round28-branding.md` |
| 4 | Screens | home/feed + chips, trends, shorts, search, channel, playlist, watch + player chrome, library (subs/history/saved/downloads), settings (all sections), mini player (bar + card) | `docs/round26-notes.md`, `docs/round27-plan.md` |
| 5 | Shell | the R25 rail (the reason for all of this), page headers, keyboard map, deep links | `docs/round31-desktop-rail.md`, `screenshots/round25/` |
| 6 | Packaging | rpm spec + changelog, deb, flatpak, desktop entries, `make-bundle.sh`, `.sh` mode bits | `packaging/**` |

**Step 3 · Reconcile the one known conflict.** R26 consolidated Subscriptions,
History, Saved and Downloads *into* the Library tab; R25 had them as rail rows.
Round 31 already solved this shape: `librarySectionRequest` /
`librarySectionShown` let the rail own the rows while the Library stays one page
with four sections. So the R25 look and the R26 architecture are not in conflict —
the rail gets ten rows, the Library keeps one instance, and the lit row follows the
section on screen. That is the default unless you say otherwise.

**Step 4 · Gates after every layer.** A rebase that is only checked at the end is a
rebase that cannot tell you where it broke:

```sh
flutter analyze lib                       # must be "No issues found"
python3 tool/check_android_res.py         # every @type/name and R.type.name
tool/check_kotlin.sh ~/.cache/android.jar # the Android half, with a real compiler
flutter test --exclude-tags live -j 2     # baseline: 519 pass / 33 stale
flutter build linux --release             # the desktop app actually builds
tool/smoke-linux.sh                       # screens render, not just compile
```

The 33 failing test files are pre-existing (they call `PlaybackHost.acquire` and
`sidebarCollapsedFor`, which are in neither tree); the gate is **no new failures**,
not "green".

**Step 5 · A feature matrix, checked off.** Every row in Step 2's table becomes
one line in a checklist with three states: *ported*, *ported and verified*,
*not in R25 and therefore new*. Nothing gets to be quietly absent — that is the
whole failure mode this round exists to avoid.

## What I need from you besides the zip

R25's *look* I have. R25's *behaviour* I do not, and behaviour is where a rebase
loses things. Specifically:

1. Which screens or interactions from R25 do you actually miss? A list, or
   screenshots with the part circled.
2. Anything R25 did that the current build cannot — for example: the page header
   layout, the player bar, the search behaviour, settings grouping, the collapse
   behaviour of the rail.

Guessing at those is what produced rounds 26–31's drift in the first place.

## Version

The rebase lands as `0.1.0+32` / package `0.1.0-32`, with R25's UI and every
feature listed above.
