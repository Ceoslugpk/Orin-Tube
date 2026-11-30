# 08 · Network and API

There is no server, no Piped instance, no Invidious mirror, no API key. The app
talks to YouTube's own Innertube endpoints from the device and rebuilds playback
URLs itself. Everything in this document lives in `packages/lt_core/lib/src/`,
called through the app-side facade `lib/data/orin_api.dart`.

The long version, with the verification runs, is `docs/CONTENT_PIPELINE.md`.
`docs/ANON-YOUTUBE.md` covers the anonymous (no-cookie) path.

## 1 · The client ladder — the one place that decides

`packages/lt_core/lib/src/clients.dart`.

```dart
static List<YtClient> playbackLadder(String webVersion) => [
      visionOs,      // VISIONOS
      ios,           // IOS
      android,       // ANDROID
      androidVr,     // ANDROID_VR
      web(webVersion) // WEB — playback needs a poToken
    ];

static List<YtClient> tokenLadder(String webVersion) => [android, web(webVersion)];
```

Verified against live YouTube on 2026-11-27 (recorded in the source header):

| Client | Result then |
|---|---|
| `WEB` / `MWEB` | `playabilityStatus: UNPLAYABLE` — needs a poToken |
| `ANDROID` / `IOS` | HTTP 400 — client version rejected |
| `TVHTML5_SIMPLY_EMBEDDED_PLAYER` | "no longer supported in this application or device" |
| `ANDROID_VR` | OK — 27 direct URLs, SABR URL, captions present |

**First success wins; failures are logged per client**, so a broken ladder is
visible in the field rather than only in a crash report. When YouTube changes
something, **only this file changes** — everything above it is client-agnostic.
Never scatter retries or per-call client choices through `orin_api.dart`.

## 2 · Endpoints actually used

| Host | Used for |
|---|---|
| `youtubei.googleapis.com/youtubei/v1/…` | player, browse, next, search, guide for app clients ("gapis") |
| `www.youtube.com/youtubei/v1/…` | the same for WEB |
| `www.youtube.com/feeds/videos.xml` | channel RSS (new-upload alerts, cheap) |
| `www.youtube.com/watch`, `/hashtag/…` | link building and hashtag pages |
| `suggestqueries.google.com/complete/search` | search suggestions |
| `sponsor.ajay.app` | SponsorBlock segments |
| `dearrow.ajay.app`, `dearrow-thumb.ajay.app` | DeArrow titles and thumbnails |
| `returnyoutubedislikeapi.com` | RYD like/dislike counts |
| `trends.google.com/trending/rss` | Trends |

## 3 · What `OrinApi` (app side) offers

`lib/data/orin_api.dart` is the only thing pages call. Grouped:

- **Feeds** `relatedFeed`, `relatedMore`, `subscriptionVideos`, `trending`,
  `trendingFeed`, `trendingKeywords`, `shortsFeed`, `shortsSequence`, `shortsMore`
- **Search** `search`, `searchBundle`, `suggestions`
- **Channel** `channel`, `channelTabs`, `channelTabVideos`, `channelFeed` (RSS)
- **Video** `streams`, `probePlayback`, `description`, `sponsors`, `dearrow`,
  `saveCaption`, `saveThumbnail`
- **Downloads** `setDownloadRoot`, `consolidateChannelFolders`, plus the queue
- **Session** cookie load/import, PoToken wiring, visitor data

Rules:

- A page never constructs a URL. Link building is `lib/data/orin_links.dart`.
- A page never parses JSON. Parsing is `lt_core`, tested there.
- Caching is in `lt_core`/`data`, not in widgets.

## 4 · PoToken and visitor data

- `OrinPoToken.kt` (Android) and `lib/data/extractor_bridge.dart` provide a token
  when a client needs one; `pot_probe/` in the repo root holds the probe scripts
  (`matrix.py`, `stress.py`, `visitor.py`, `ab.py`) used to characterise which
  clients need a token.
- `visitorData` is requested once and reused; it is not an identity and must never
  be treated as one in the UI.
- WEB playback requires a token; the ladder therefore reaches WEB last.

## 5 · Bot walls, 403, 429

- Symptoms: `playabilityStatus` UNPLAYABLE, `LOGIN_REQUIRED`, "Sign in to confirm
  you're not a bot", HTTP 403 on a media URL, HTTP 429.
- Response: the ladder moves to the next client **once**; `stream_recovery.dart`
  allows one re-resolve for an expired signed URL; then the UI says so with a
  retry. `test/bot_wall_test.dart` and `test/client_ladder_test.dart` pin this.
- Do not add "try again" loops in the UI. Two retries stacked on a ladder that
  already retries is how the app ends up hammering YouTube.

## 6 · Cookies (the user's own session)

- Imported by the user, stored locally, loaded before any request
  (`06-DATA-AND-STORAGE.md` §5). They are the difference between "a machine" and
  "a person" to YouTube.
- Never log, never export in diagnostics, never send anywhere but YouTube.
- Cookie-*less* operation must always remain possible: the anonymous path is the
  default and the whole reason the app exists.

## 7 · Network awareness

| File | Question | Consumers |
|---|---|---|
| `lib/data/network_status.dart` | online? good enough? | the banner, retries, stream policy |
| `lib/data/network_guard.dart` | metered? | quality cap, download queue |
| `lib/data/stream_policy.dart` | which height/bitrate/codec? | player, downloads |
| `lib/data/feed_filters.dart` | what to hide? | feeds |

`stream_policy.dart` is **pure**: settings + network in, a height/bitrate out. Test
it as a function; do not reach for a widget.

Both the watch page and `launchInEngine` must apply the same policy — the launcher
(the path a card or a deep link takes) used to skip the metered check, which was
fixed in round 35 (`lib/data/playback_launcher.dart`).

## 8 · Third-party services, and their policy

- **SponsorBlock** — segments fetched per video, cut on seek. Mode and categories
  are settings; "off" means no request at all.
- **DeArrow** — community titles/thumbnails, `useDeArrow` default **false** (opt-in,
  because it changes what the video is called).
- **RYD** — like/dislike counts; `showDislikes` default true.
- All three are optional and their failure must never break playback. If a service
  is down, the video still plays; the UI shows the platform's own numbers or none.

## 9 · Timeouts, retries and the honesty rule

- Every request has a timeout; a hung fetch shows the error card, not a spinner
  forever.
- Retry budget: one, and only where the failure is known-transient (stale signed
  URL). Everything else surfaces the reason.
- **A black player with no message is a bug.** A feed that silently shows nothing is
  a bug. Say why, in one sentence, with a retry.
