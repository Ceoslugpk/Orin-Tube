# The Orin Tube content pipeline

**Where the videos come from, how they are fetched, and how they get onto disk.**

Status: **verified against live YouTube on 2026-11-27** (Dart 3.14.1, `lt_core` 0.1.0,
Flutter 3.50.1). Everything marked ✓ below was executed, not assumed. Anything marked
⚠ is a known moving target.

The whole project is now analysed and tested for real: `flutter analyze` reports **no issues at all**, and `flutter test` runs **87 tests** in 11 files (parsers, mapping, persistence, theme palettes, deep links, queue, groups, updates and
two widget tests that render Home and Search from canned Innertube JSON).

---

## 1. What this document is for

Orin Tube has no server. There is no Piped instance, no Invidious mirror, no
extractor service, no API key the user has to buy, and no account. The app talks
to `youtube.com`'s own mobile/web endpoints (Innertube) from the device, exactly
the way the YouTube web and VR clients do, and rebuilds the playback URLs itself.

That is the whole of LibreTube's design as well: it does not have a backend
either — its "server" is whatever extractor it is pointed at, and its fallback is
its own bundled extractor code. Upstream, that code is Android-only Kotlin. Orin
owns a Dart port of it, `packages/lt_core`, so the same logic runs on iOS, Linux,
Windows and macOS too.

So the pipeline has three jobs:

1. **Authenticate implicitly.** Get an Innertube key, client version and visitor
   data without a login.
2. **Ask the right client for the right thing.** Browsing questions go to one
   client, playback questions to another, because YouTube gates them differently.
3. **Turn URLs into files, safely.** Range requests, resume, cancel, no re-encode.

### Layer map

```
┌──────────────────────────────────────────────────────────────────┐
│ Orin Tube UI (Flutter, 5 platforms)                              │
│   lib/features/watch, home, search, channel, downloads …          │
├──────────────────────────────────────────────────────────────────┤
│ Playback: media_kit (libmpv)  ── plays video-only + audio-only    │
│ Downloads: StreamDownloader   ── .part file, Range, resume        │
├──────────────────────────────────────────────────────────────────┤
│ packages/lt_core  (pure Dart, zero external dependencies)         │
│   InnertubeBootstrap → YtClients → InnertubeClient                │
│   parse: json_paths · models                                      │
│   enrich: SponsorBlockClient · DeArrowClient · RydClient          │
│   write:  StreamDownloader                                        │
├──────────────────────────────────────────────────────────────────┤
│ www.youtube.com /youtubei/v1/{player,search,browse,next}          │
│ suggestqueries.google.com · sponsor.ajay.app · dearrow-thumb…     │
│ returnyoutubedislikeapi.com · googlevideo.com (CDN)               │
└──────────────────────────────────────────────────────────────────┘
```

`lt_core` deliberately has **no dependencies**: `dart:io`, `dart:convert`, and its
own SHA-256. That keeps it portable to every platform (including web later, where
`HttpTransport` swaps `dart:io` for `package:http`) and keeps the "how do we talk
to YouTube" logic free of Flutter, so `tool/verify.dart` can exercise it headless
in CI.

---

## 2. Bootstrapping: nobody logs in

Every Innertube POST needs three things. None of them require an account.

| Value | Where it comes from | Lifetime |
|---|---|---|
| `INNERTUBE_API_KEY` | embedded in any `watch?v=` HTML page | months |
| `INNERTUBE_CLIENT_VERSION` | same page, `"INNERTUBE_CONTEXT_CLIENT_VERSION"` | ~weeks |
| `visitorData` | same page, `"VISITOR_DATA"` (also returned by `/visitor_id`) | session |

`InnertubeBootstrap.discover()` fetches one watch page, regex-scrapes the three
values, caches them for **6 hours**, and falls back to compiled-in constants if
the scrape fails (YouTube changes the surrounding markup often; the key itself
rarely). `visitorData` is replayed on every POST — without it, some responses
come back with fewer formats and softer rate limits.

Verified values on 2026-11-27:

```
INNERTUBE_API_KEY      AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8
INNERTUBE_CLIENT_VERSION 2.20261125.00.00
VISITOR_DATA           present (scraped)
```

---

## 3. The client matrix — the single most important table here

YouTube identifies the calling app by a `clientName`/`clientVersion`/user-agent
triple in the request context. Different clients get *different* answers, and the
answers changed a lot in 2025–26. This table is why the code looks the way it
does.

| Client | Version used | `/player` result | Browsing (`search`/`browse`/`next`) | Verdict |
|---|---|---|---|---|
| **ANDROID_VR** | 1.60.19, Android 12 / SDK 32, Quest UA | **✓ 23 video + 4 audio formats (27 direct URLs), captions, SABR URL** | not used | **playback client** |
| WEB | 2.20261125.00.00 | ✗ `UNPLAYABLE` — *"The page needs to be reloaded."* (poToken gate) | ✓ fully functional | **browsing client** |
| MWEB | 2.20261125.00.00 | ✗ `UNPLAYABLE` (poToken gate) | ✓ (unused; WEB is enough) | spare |
| IOS | 19.45.4 | ✗ HTTP 400 | — | ladder fallback |
| ANDROID | 19.44.38, SDK 30 | ✗ HTTP 400 | — | ladder fallback |
| TVHTML5_SIMPLY_EMBEDDED_PLAYER | 2.0 | ✗ `ERROR` — *"YouTube is no longer supported in this application or device."* | — | **dead, do not retry** |

Two consequences, both baked into the code:

- **The client is split in two.** `YtClients.web()` for every browsing call,
  `YtClients.androidVr()` for playback. A single "one client does everything"
  design cannot work right now.
- **The ladder is data, not code.** `YtClients.playbackLadder()` is an ordered
  list. When ANDROID_VR dies (it will), editing one list is the entire fix; the
  UI degrades with a normal error instead of a crash because
  `InnertubeClient.lastPlaybackTrace` records why each candidate failed.

### Why ANDROID_VR works and WEB does not

WEB and MWEB playback are gated by **poToken** — a proof-of-origin token minted
by a BotGuard challenge running in a real browser JS environment. Without it,
YouTube deliberately answers `UNPLAYABLE` with a *decoy* reason ("The page needs
to be reloaded"). LibreTube solves this today with a WebView that runs BotGuard
and hands back a token (`PoTokenWebView` upstream).

ANDROID_VR is an Oculus Quest app, so it authenticates with a device-level
attestation path instead and returns plain URLs with no poToken. That is why the
primary playback client is a VR client. It also returns
`serverAbrStreamingUrl` — the SABR/UMP endpoint — which we keep for §6.

### Measured 2026-11-27: the ladder is not enough any more

The table above was measured on an ordinary video. Re-measured against a
*trending music* upload (`fflkpFHrBvc`, one of the videos a device report showed
failing), **every** client answers the same way:

```
ANDROID_VR 1.60.19                       LOGIN_REQUIRED  Sign in to confirm you're not a bot
IOS 21.10.3 / 20.14.4                    LOGIN_REQUIRED  (same)
ANDROID 21.10.38 / 20.14.38              LOGIN_REQUIRED  (same)
TVHTML5 7.20250101.18.00                 LOGIN_REQUIRED  (same)
MWEB 2.20261125.00.00                    LOGIN_REQUIRED  (same)
TVHTML5_SIMPLY_EMBEDDED_PLAYER 2.0       ERROR           YouTube is no longer supported …
WEB_EMBEDDED_PLAYER 1.20261125.00.00     ERROR           This video is unavailable
```

Adding what real clients send — `X-Youtube-Client-Name`,
`X-Youtube-Client-Version`, `X-Goog-Visitor-Id`, and `visitorData` **inside**
`context.client` rather than only at the top level — changed none of it. The
gate is not identity, it is attestation: the request must carry a poToken.

So the answer is a poToken, and Android is the only platform in this project
with a JavaScript runtime to mint one in. `android/…/OrinPoToken.kt` is a port
of LibreTube's `PoTokenWebView` without its coroutine/Retrofit dependencies:

```
po_token.html (BotGuard glue) → /api/jnn/v1/Create → run the program
   → /api/jnn/v1/GenerateIT (integrity token, lasts hours)
   → mint a per-video token  → Dart: serviceIntegrityDimensions.poToken
```

`InnertubeClient.getStreamsWithPoToken()` replays the ladder with that token
attached; `OrinApi.streams()` tries the plain ladder first (it is faster and
works for everything that is not bot-checked), then the token, then the WebView
page-session request. Diagnostics has a **poToken · BotGuard** step so the next
device report says whether the mint worked, separately from whether playback
did.

### What LibreTube and NewPipe actually do (read from their source, 2026-01)

Two forks were read side by side — this repo's `LibreTube/` clone and
`libre-tube/NewPipeExtractor@894ae97` (the fork LibreTube pins in
`gradle/libs.versions.toml`). Three findings changed Orin's ladder.

**1. NewPipe does not use ANDROID_VR at all. Its primary player client is
visionOS.** `YoutubeStreamExtractor.onFetchPage()` calls `fetchVisionOsClient()`
unconditionally and first; IOS is a best-effort second (`fetchIosClient`, where
exceptions are swallowed because "it is not compulsory to play contents");
ANDROID is only used through the poToken path. The identity comes from
`ClientsConstants`: `VISIONOS` / id `101` / version `1.02` /
`RealityDevice14,1` / visionOS `25.6.0.23O471`, with the UA
`com.google.visionos.youtube/1.02(RealityDevice14,1; U; CPU visionOS 25_6_0 like
Mac OS X; US)`.

Measured here: `VISIONOS` on `dQw4w9WgXcQ` → **14 video + 5 audio formats, HLS and
SABR URLs**, and the first URL answers `HTTP 206`. It is now the first client in
`YtClients.playbackLadder()`.

**2. The app clients are on the gapis endpoint, with a query string.** Mobile
clients post to `https://youtubei.googleapis.com/youtubei/v1/player?prettyPrint=false&t=<12
random>&id=<videoId>` with headers `User-Agent: <client UA>` and
`X-Goog-Api-Format-Version: 2`, not to `www.youtube.com/youtubei/v1/player`. The
same request against `www.youtube.com` is what our IOS/ANDROID entries were
getting `HTTP 400` from. Current versions: IOS `21.03.2`, ANDROID `21.03.36`,
WEB `2.20260120.01.00`.

**3. visitorData is per client and must be fetched, not scraped.** NewPipe, in
the comment above every player call: *"We must always pass a valid visitorData to
get valid player responses"* — obtained from `POST /youtubei/v1/visitor_id` **with
the same client context**. Orin used to reuse the desktop visitor id scraped off
a watch page for every client. `InnertubeClient.visitorFor()` now fetches and
caches one per client.

### The two poTokens, and why one is not enough

`PoTokenProvider` in NewPipeExtractor documents what LibreTube's own generator
does not use fully, and it is the reason a single-token attempt looks like it
worked and still fails:

| token | minter value | where it goes | without it |
|---|---|---|---|
| **player** poToken | **video id** | `serviceIntegrityDimensions.poToken` in the `/player` body | the request is refused: `LOGIN_REQUIRED` |
| **streaming** poToken | **visitor id** | `&pot=` on every stream URL | the player response looks perfect, then the CDN answers **HTTP 403** |

Orin v6 minted one token from the video id and sent it in the body only. v7 mints
both (`ExtractorBridge.poToken(identifier)` is called with the video id and with
the visitor id) and appends `pot` to every URL, together with the `&cpn=` content
playback nonce that real clients stamp on their URLs.

⚠ This is the most fragile part of the whole app. It is contained to one file
(`lib/src/clients.dart`) on purpose.

---

## 4. Resolving a video

`InnertubeClient.getStreams(videoId)`:

1. walk `YtClients.playbackLadder()` (ANDROID_VR → IOS → ANDROID → WEB);
2. POST `/youtubei/v1/player` with `{videoId, playbackContext: {contentPlaybackContext: {html5Preference: 'HTML5_PREF_WANTS'}}, contentCheckOk: true, racyCheckOk: true}`;
3. accept the first `playabilityStatus.status == OK` answer;
4. parse `streamingData.adaptiveFormats` + `formats`, merge
   `captions.playerCaptionsTracklistRenderer.captionTracks`, parse chapters out
   of the description timestamps, and read microformat for title/author/views.

Verified against `dQw4w9WgXcQ`:

```
ladder trace     ANDROID_VR: OK (23 video / 4 audio)
title            Rick Astley - Never Gonna Give You Up (Official Video) (4K Remaster)
channel          Rick Astley (UCuAXFkgsw1L7xaCfnd5JJOw)
duration/views   213 s · 1 841 251 946
best video       itag 313 · 2160p · webm · 25 fps · 342 MB
best audio       itag 251 · 136 544 bps · webm (opus) · 3.3 MB
SABR url         present
captions         6 tracks (first: en)
```

Every format carries a **direct `googlevideo.com` URL with a `Range`-friendly
signature** — 0 ciphered stream maps (the old `signatureCipher` + JS
de-obfuscation dance is no longer needed for this client, which is a large
simplification over NewPipe's extractor).

`StreamInfo` keeps video-only and audio-only in separate lists, ordered
best-first, with `bestVideo`, `bestAudio`, and `videoAt('1080p')` accessors so the
quality sheet is a straight map over a list.

---

## 5. Browsing surfaces — and what changed under us

All browsing goes through WEB. Verified 2026-11-27:

| Surface | Call | State |
|---|---|---|
| Search | `POST /search {query}` | ✓ 12–15 `videoRenderer` |
| Search next page | `POST /search {continuation}` | ✓ |
| Suggestions | `GET suggestqueries.google.com/complete/search?client=firefox&ds=yt` | ✓ 10 |
| Channel | `POST /browse {browseId, params: 'EgZ2aWRlb3PyBgQKAjoA'}` | ✓ name, handle, subscribers, 30 videos |
| Comments | `POST /next {videoId}` → token → `POST /next {continuation}` | ✓ 20 threads + next token |
| Trending | `POST /browse {browseId: 'FEtrending'}` | ✗ **HTTP 400** — surface retired |
| Home feed | `POST /browse {browseId: 'FEwhat_to_watch'}` | ✗ 200 but **empty** without watch history |
| Channel Home tab | `POST /browse {browseId}` (no params) | ✓ 6 tabs, 0 videos in them |

**Design consequence:** a logged-out "Home" cannot be a trending feed, because
there is no trending feed to ask for anymore. Orin's Home is built from the
user's own data instead — subscription feed (from the channels they subscribe to
locally, fanned out with `browse`), watch history and resumables, and a
"recommended from a video you watched" shelf via `/next` `watchNext` results.
`FEwhat_to_watch` is only consulted when a visitorData with history exists.

### Parser gotchas (each one cost a silent zero-result bug)

| Symptom | Reality | Fix in code |
|---|---|---|
| Search works, channel returns 0 videos | Channel Videos tab answers in `richItemRenderer → lockupViewModel`, **not** `videoRenderer` | `_videoFromLockup()`; parse both shapes, dedupe by id |
| Channel subscriber count empty | Header is `pageHeaderViewModel`; count lives in `metadata.contentMetadataViewModel.metadataRows[].metadataParts[].text.content` | scan parts for "subscriber" / "videos" / `@handle` |
| Channel name empty in search rows | `ownerText.runs[i]` entries use a bare `text` key, not `simpleText`/`content` | `readText()` handles `text` |
| 20 comment threads, 0 parsed | `commentThreadRenderer.commentViewModel` **contains another** `commentViewModel` | unwrap in a `while` loop |
| Comment text missing | Text is not in the thread renderer at all; it is in `frameworkUpdates.entityBatchUpdate → commentEntityPayload`, keyed by `commentKey` | build an entity map first, merge by key |
| `/browse FEtrending` kills the script | 400, not an empty body | treat non-2xx as "surface unavailable", never as fatal |

Two more that shaped the API surface:

- **Durations moved.** In lockups the duration is
  `thumbnailBottomOverlayViewModel.badges[].thumbnailBadgeViewModel.text`, not
  `lengthText`. `_videoFromLockup` reads badges.
- **Continuations are opaque.** `_nextContinuation` returns the first
  `continuationCommand.token`; `_firstCommentToken` prefers the comments
  engagement panel (`engagement-panel-comments-section`), because the `/next`
  payload has no top-level continuation item for comments.

---

## 6. Downloading

Two providers, matching LibreTube's split:

**a) `RawByteStreamDownloadProvider` → `StreamDownloader` (default, used today).**
Plain HTTP against the direct URL from ANDROID_VR.

- `Range: bytes=<received>-<total-1>` on every request. YouTube throttles
  unbounded GETs; ranging also makes resume free.
- Writes `<path>.part`; **renames only on completion** (and only after checking
  the file exists — a disappeared `.part` used to throw on rename).
- If the server answers `200` instead of `206` *and* we already had bytes, the
  partial file is discarded and the download restarts: appending to a body that
  started at byte 0 is silent corruption.
- 3 retries with backoff; `isCancelled()` polled per chunk and between attempts.
- `DownloadProgress` carries received/total/speed/ETA for the queue UI.

Verified:

```
range request     HTTP 206 · 262 144 bytes of 3 433 755      (video, throttling check)
audio download    itag 249 · 1 174 311 bytes → 1 231 355 B on disk, EBML magic 1a 45 df a3
resume test       seeded .part at 410 451 B → resumed from 435 024 B
                  → final 1 231 355 / 1 231 355 B  ✓ byte-exact, .part removed
cancel test       DownloadCancelled at 426 833 B, .part intact and resumable
```

**b) `SabrDownloadProvider` → transport-layer RPC (Android handoff).**
When `/player` gives `serverAbrStreamingUrl` and no direct URLs (this happens for
some protected or premium content, and will become the norm if the VR client
follows WEB), the bytes arrive over a UMP (UMP = the protobuf-framed
`/videoplayback` streaming protocol, "SABR") duplex stream: request parts, get
`MediaHeader`/`Media`/`MediaEnd` messages back.

Why it is not in `lt_core` yet, and why that is fine:

- The protocol needs the exact protobuf schema YouTube ships (`MediaHeader`,
  `FormatInitializationMetadata`, `NextRequestPolicy`, `BufferedRange`, …). 
  Porting it blind would be guesswork, and it is the one piece where being
  wrong is invisible until playback fails.
- The reference implementation we must match is Kotlin
  (`SabrDownloadProvider.kt`) and is already compiled for Android.

**Decision:** the SABR/UMP path and the poToken WebView both go behind a
platform channel to Android (`MethodChannel('tube.orin/extractor')`), reusing
LibreTube's own Kotlin implementation on that platform. Desktop and iOS are
unaffected because ANDROID_VR direct URLs cover them. If the VR client ever
stops returning URLs, iOS/desktop would need either a Dart UMP port or a
user-supplied extractor — that is a recorded risk, not a surprise (see §9).

### Storage policy: no FFmpeg, ever

The app stores **video-only and audio-only as sibling files** and plays both
tracks simultaneously in media_kit (libmpv syncs them). Consequences:

- no FFmpeg binary to ship, bundle, or license on 5 platforms;
- no re-encode, so quality is bit-exact and a 20-minute 4K video downloads as
  the codec YouTube served;
- instant start: the player streams the same two URLs before any file exists;
- muxing into a single `.mkv` is an **opt-in setting** for people who want one
  file to hand to another app (this is where a bundled FFmpeg or `mkvmerge`
  would be pulled in lazily — nothing depends on it).

Naming matches LibreTube closely enough that a backup restores cleanly:

```
<uploader>/<title> [<videoId>].<container>
e.g. Rick Astley/Rick Astley - Never Gonna Give You Up (Official Video) [dQw4w9WgXcQ].webm
```

---

## 7. Third-party enrichment (all optional, all off-device-minimal)

| Service | Call | Privacy design |
|---|---|---|
| **SponsorBlock** | `GET sponsor.ajay.app/api/skipSegments/<4-hex>?categories=[…]&actionTypes=["skip"]` | Only the **first 4 hex chars of SHA-256(videoId)** leaves the device — `sha256Hex` is implemented in pure Dart so the full id never rides along. A 404 means "no segments", not an error. Segments are then filtered to the exact `videoId` from the bucket (`videoID` field in the response). |
| **DeArrow** | `GET dearrow-thumb.ajay.app/api/branding?videoID=…` | Returns community titles/thumbnails; used only if `hasTitle` and votes pass the threshold. Verified: 1 vote on the test video. |
| **Return YouTube Dislike** | `GET returnyoutubedislikeapi.com/votes?videoId=…` | Aggregate counts only. Verified: 19 520 045 / 522 311. |

Verified SponsorBlock detail worth noting: the legacy `/api/skipSegments/{videoID}`
endpoint is **retired** — requests must go through the hashPrefix bucket route.
A single 4-char bucket returned **227 segments across many videos**, which is
exactly why the response has to be filtered by `videoID` client-side.

Sponsor categories are mapped to the app's own palette so they read as Orin
colours, not SponsorBlock's.

---

## 8. Verification protocol

The pipeline is the part of this app that YouTube can break on a Tuesday. So it
ships with a canary.

```bash
cd packages/lt_core
dart pub get
dart run tool/verify.dart          # 8 sections, 33 assertions, exit code = CI signal
dart run tool/fetch.dart           # real download to /tmp, byte count checked
dart run tool/resume_test.dart     # seeded .part → cancel → resume → byte-exact
dart run tool/dump.dart next '{"videoId":"dQw4w9WgXcQ"}' /tmp/next.json   # raw JSON
```

Last run, 2026-11-27: **33 passed · 0 failed**, and `tool/surfaces_test.dart`
reports **all surfaces OK**. From the app project root:

```bash
flutter analyze          # 0 errors, 0 warnings
flutter test             # 87 tests: parsers, mapping, persistence, palettes, queue, backup, deep links, groups, updates, layout audit
```
 The harness is written to *fail*
on empties, not just on exceptions — a parser that silently returns zero comments
counts as broken, because that is exactly how three of the bugs in §5 hid.

`tool/dump.dart` exists so a future breakage is a 30-second diagnosis: dump the
endpoint, diff the renderer names, patch the parser.

---

## 9. What is ported, what is not

Ported and verified live today (each line is an assertion in `tool/verify.dart` or
`tool/surfaces_test.dart`):

| Surface | Call | Verified result |
|---|---|---|
| Bootstrap | watch page scrape | key + client version + visitorData |
| Playback | `player` (ANDROID_VR) | 23 video / 4 audio / 27 direct URLs |
| Captions, chapters | player + description | 6 tracks, description timestamps |
| Storyboards | `playerStoryboardSpecRenderer` | 3 levels, 48×27 / 80×45 / 160×90 |
| Search | `search` + `params` filters | videos, playlists, channels, live |
| Suggestions | suggestqueries | 10 |
| Channel | `browse` + `pageHeaderViewModel` | name, @handle, 586K subs, 1.2K videos |
| Channel tabs | `tabRenderer` | Home · Videos · Shorts · Live · Playlists · Posts |
| Tab paging | `continuation` | Videos 30 → 30, Live 21, Shorts 48 |
| Playlist page | `browse VL…` | 18 videos, stats, continuation |
| Related / up next | `next` → `secondaryResults` | 20 videos |
| Comments | `next` + `frameworkUpdates` | 20 threads, likes, reply counts |
| Description | `attributedDescription.commandRuns` | 16 links, 5 hashtags, redirect URLs unwrapped |
| RSS / subscription feed | `feeds/videos.xml` | 15 entries with absolute timestamps, merged 30 |
| SponsorBlock / DeArrow / RYD | hashPrefix, branding, votes | 227-in-bucket, 1 vote, 19.5M/522K |
| Download | ranged HTTP | 1 231 355 B byte-exact + resume + cancel |

Still open:

- **SABR/UMP in Dart.** Bound to Android instead (below). If the VR client ever
  stops returning direct URLs, desktop and iOS need either a Dart UMP port or a
  user-supplied extractor — a recorded risk, not a surprise.
- **Mixes / radio (`RD…`).** `browse VL<RD…>` answers
  `alertRenderer: "This playlist type is unviewable."`; the queue now lives in a
  `sheetViewModel` on the watch page. Not wired.
- **Posts tab, transcripts panel, music album (OLAK5uy) treatment.** Panels exist
  in the `/next` payload; parsers not written.
- **poToken minting.** The Android bridge dodges it by making the request from
  inside a real page session. A pure-Dart BotGuard implementation is not planned.

Risk register, honestly:

| Risk | Blast radius | Mitigation |
|---|---|---|
| ANDROID_VR client dies | playback on all platforms | ladder falls back to IOS/ANDROID; then the Android WebView bridge; desktop needs a UMP port. One file to edit. |
| Renderer rename (`videoRenderer` → `lockupViewModel` style churn) | one surface shows nothing | parsers accept both shapes; `verify.dart` fails loudly; `dump.dart` diagnoses in seconds |
| Storyboard sheets 403 from datacenter IPs | scrub previews missing | UI treats a failed sheet as "no preview"; thumbnails are unaffected |
| `INNERTUBE_API_KEY` scrape breaks | nothing (fallback constant) | hard-coded key + version |
| Rate limiting by IP | intermittent failures | visitorData replay, backoff, per-surface caching |
| ToS/legal | distribution | the app is a client, as LibreTube is; About keeps GPL-3.0 attribution to LibreTube and NewPipe's extractor lineage |

---

## 10. The app layer (how the pipeline is consumed)

`lt_core` knows nothing about Flutter. On top of it sit five small pieces:

| File | Job |
|---|---|
| `lib/data/orin_api.dart` | Facade: maps extractor models → UI models, applies the quality cap, caches streams/related/sponsors, shares one `HttpTransport` with SponsorBlock/DeArrow/RYD. Falls back to the Android bridge when the Dart ladder fails. |
| `lib/data/library.dart` | The user's data: subscriptions, history, download queue, settings. One JSON document, atomic write (tmp + rename), corrupt file preserved as `.corrupt` instead of blocking boot. |
| `lib/data/session.dart` | Boots the two long-lived services once, before the first frame. |
| `lib/data/player_engine.dart` | **Two libmpv players**: audio is the clock, video is muted and re-synced every 2 s if it drifts >220 ms. This is how the app plays video-only + audio-only without muxing. Also owns SponsorBlock skipping. |
| `lib/data/extractor_bridge.dart` | Method channel to Android for the two things Dart cannot do (poToken-gated playback, SABR). Inert on iOS/desktop. |

Screen coverage built on that: Home (subscriptions + history + Explore via real
searches), Search (with YouTube's type filters), Channel (six real tabs, paged),
Playlist, Watch (two-player engine, chapter-aware scrub bar, subtitle picker over
the tracks the player response published, sleep timer, auto-advance, SponsorBlock
segments, description links, comments, up next, download with live progress,
share, save), Library (subscriptions / history / saved / downloads), Settings
(appearance, playback, SponsorBlock, community data, storage report), and an
offline player that plays a downloaded pair straight off disk with the same
engine.

### Player and queue, in one paragraph each

The player is two `media_kit` players — a muted video track and an audible audio
track — with the audio as the clock and a 220 ms drift tolerance. Gestures,
shortcuts, chapters, subtitles and the sleep timer all live above that engine and
never touch the network. Picture-in-picture is the one platform call: `enterPip`
on the `tube.orin/window` channel in `MainActivity.kt` (manifest flag
`supportsPictureInPicture`), with the in-app mini player as the fallback, which
re-parents the same `VideoController` into the shell so playback never restarts.

Downloads are a queue, not a button: `lib/data/download_queue.dart` holds at most
one transfer in flight, writes every state change into `library.json`
(`queued → running → done | failed`), and treats cancel as "stop and delete the
`.part` file". Playlist "download all" is the same code path as a single tap.

### Theme: what the content layer does and does not do

Colour is entirely a client concern — nothing about the palette touches the
network. The one content coupling is `StreamInfo.captions` (VTT URLs from
`/player`) and `StreamInfo.chapters` (parsed from the description), which the
player surfaces as the subtitle picker and the scrub-bar ticks. Both are read
from the same response that already had to be fetched, so a theme switch or a
subtitle change costs zero extra requests.

### The Android bridge

`android/app/src/main/kotlin/dev/orin/orintube/OrinExtractor.kt`

- **`webviewPlayer(videoId)`** loads `youtube.com/embed/<id>` in a WebView and has
  the *page itself* POST `/youtubei/v1/player`, reusing `ytcfg`'s
  `INNERTUBE_CONTEXT`. The JSON comes back to Dart and goes through the same
  `parsePlayerJson()` as the VR response — a transport swap, not a second code
  path. This is the escape hatch if the VR client ever dies.
- **`sabrDownload(...)`** is declared with its final contract but currently answers
  `sabr_unavailable` with the reason. The intended implementation is LibreTube's
  own `SabrDownloadProvider` dropped into `dev.orin.orintube.sabr` and delegated
  to: the UMP frame protocol is not something to guess at, because a wrong guess
  shows up as a stuck player rather than an error.

---

## 11. Attribution

The extraction and download logic described here is a **Dart re-implementation of
LibreTube's** (GPL-3.0), which in turn builds on NewPipeExtractor's work
(GPL-3.0). Orin Tube is GPL-3.0 for that reason, and the About screen carries
both attributions. Branding is entirely Orin's; the licence and the lineage are
not negotiable.
