# 02 · Architecture

The shape of the app, the rules that keep it that shape, and the one thing
(libmpv) that punishes anyone who breaks them.

## 1 · Layers

```
┌──────────────────────────────────────────────────────────────────────┐
│ lib/app/            shell, routes, window chrome, splash, shortcuts  │
├──────────────────────────────────────────────────────────────────────┤
│ lib/features/       one folder per page. Widgets + page state only.  │
├──────────────────────────────────────────────────────────────────────┤
│ lib/design/         tokens · theme · glass · icons · mark · widgets  │
├──────────────────────────────────────────────────────────────────────┤
│ lib/data/           Session · OrinApi · Library · PlayerEngine ·      │
│                     downloads · cookies · network · diagnostics      │
├──────────────────────────────────────────────────────────────────────┤
│ packages/lt_core/   pure Dart: Innertube clients, parsers, HTTP,     │
│                     SponsorBlock, DeArrow, RYD, downloader, sha256   │
└──────────────────────────────────────────────────────────────────────┘
       no Flutter below this line ────────────────────────────────────┘
```

**Dependency rule, in both directions:**

- `lt_core` must not import Flutter, ever, and has no external packages. It is
  testable with `dart test`-style plain tests and is where all parsing and
  decision logic lives.
- `design/` must not import `data/` or `features/`. It exposes tokens, widgets and
  the `OrinColor` palette facade.
- `features/` may import `design/` and `data/`. A feature must not import another
  feature; shared behaviour moves down into `data/` or `design/`.
- `app/` wires features together and owns window-level concerns.

## 2 · Boot sequence (`lib/main.dart`)

Order is load-bearing; each step explains itself in the code.

```
WidgetsFlutterBinding.ensureInitialized()
Diagnostics.install()        // uncaught errors → on-screen + Settings → Diagnostics
SlowFrames.install()         // "frame: build X ms · raster Y ms"
MediaKit.ensureInitialized() // libmpv, before any Player can exist
getApplicationSupportDirectory() → Session.boot(dataOverride: …)
installDesktopChrome()       // window_manager: custom title bar (desktop only)
PlaybackHost.instance.attachSystemAudio()      // system buttons → the one engine
runApp(OrinApp(initialLink: launchLinkFrom(args)))
```

`Session.boot()` in turn: resolve the data dir → **load the library first** (the
download folder is a setting, and the folder is needed to build the API) → create
the downloads dir → build `OrinApi` → load cookies → hydrate `ThemeController`
from the library and subscribe it back into the library → rest.

`Session.ready` is the flag everything else reads; `Session.library` and
`Session.api` are nothing before it.

## 3 · The three singletons

| Singleton | Owns | Lifetime |
|---|---|---|
| `Session` (`lib/data/session.dart`) | data dir, `Library`, `OrinApi` | process |
| `Library` (`lib/data/library.dart`) | `library.json`: subscriptions, history, downloads, saved, groups, searches, queue, ratings, channel logos, settings | process, written on change |
| `PlaybackHost` (`lib/data/playback_host.dart`) | the single `PlayerEngine`, the mini-player's metadata | process |

`Library` is a `ChangeNotifier`. Pages listen and rebuild; there is no second
store and no per-page copy of library state. If you find yourself caching a list
of subscriptions in a page, you are creating the next desync bug.

## 4 · The player is one engine, for the life of the process

This is the single most fragile invariant in the codebase.

```
PlaybackHost.instance.acquire() ─► PlayerEngine (one audio Player, one video Player,
                                    one VideoController, one video texture)
        ▲                                     │
        │                                     ├── watch page (owner while it is open)
   mini player (metadata only)                └── background audio / system buttons
```

Rules:

1. **Never construct a second `Player` or `VideoController`.** On Linux a second
   video texture comes up empty: mpv decodes, audio plays, the screen shows a flat
   colour. `test/player_lifecycle_test.dart` fails if a third `Player()` appears or
   if `open()`/`close()` dispose anything.
2. A page calls `engine.close()` on the way out and **never** `dispose()`.
   `PlaybackHost.release()` only drops metadata.
3. The mini player is metadata over the same engine. `PlaybackHost.acquire()`
   returns the running engine; expanding from the mini player **adopts** it rather
   than re-resolving the stream.
4. Two tracks play side by side — video-only DASH + audio-only DASH — instead of
   muxing, which is why no FFmpeg binary ships. `07-PLAYBACK.md` has the details.
5. `Session.library.settings.videoOutput` (`auto` / `software` / `hardware`)
   selects the mpv surface. `auto` means software on Linux.

## 5 · Data flow for the three journeys that matter

**A. Feed → watch**

```
home_page ──► OrinApi.relatedFeed / subscriptionVideos ──► lt_core.Innertube
                                                             │ (client ladder)
                                                             ▼
                                                        YouTube
   Video models ──► design/media_widgets.VideoCard ──► tap ──► openOrinLink(context, watchUrl(id))
                                                                    │
                              WatchPage(videoId) ──► OrinApi.streams ──► PlayerEngine.open(tracks)
```

**B. Watch → mini player → back**

`WatchPage` hands the engine to `PlaybackHost` when it is popped without stopping
(`release()`/`adopt()`), the shell draws `MiniPlayer` from `PlaybackHost.info`, and
re-opening the same id adopts the running engine, so playback does not restart.

**C. Cache-warm and cold start**

`Session.boot()` loads `library.json` before the first frame. The shell therefore
paints real subscriptions and history immediately, and the network fills the rest
underneath. Skeletons are only for data that has not arrived yet — never for data
that failed (see `Agent.md` §5).

## 6 · Routing

- `lib/data/orin_links.dart` — one URL builder and one parser
  (`watchUrl`, `openOrinLink`, deep-link intents). Every link inside the app goes
  through it; no page concatenates a URL.
- `lib/app/shell.dart` — the four tabs, the rail (≥ 900 dp), the tab transition
  (direction-aware 200 ms fade + 10 px travel since round 35) and the mini player.
- `lib/app/orin_page_transitions.dart` — one page push/pop transition.
- Desktop window chrome wraps the **navigator** (`MaterialApp.builder`), so the
  drag area and min/close buttons survive a pushed route. The splash wraps the
  same navigator, one layer inside the chrome.

## 7 · Failure policy

- A fetch that fails says why, in one sentence, with a retry. A black player with
  no message is a bug.
- Bot walls / 403 / 429: handled **once**, in the client ladder
  (`packages/lt_core/lib/src/clients.dart`), never scattered per call site.
- Uncaught errors go to `Diagnostics` (Settings → Diagnostics), not to a console.
- `Diagnostics` and `SlowFrames` are always installed, in release too; they are
  cheap and they are how a user bug report becomes an actionable one.

## 8 · What deliberately does not exist

- No state-management package (no provider/riverpod/bloc). `ChangeNotifier` +
  `setState` + singletons, on purpose: one less thing between a bug and its cause.
- No code generation, no build_runner, no freezed, no json_serializable. Models are
  hand-written `fromJson`/`toJson`.
- No database for the library. One JSON file, atomically written. Downloads are
  files on disk, indexed by that JSON.
- No telemetry, no analytics, no crash reporter that phones home.
- No remote config. Feature decisions are settings or build flags.
