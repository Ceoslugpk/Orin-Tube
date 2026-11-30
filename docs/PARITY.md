# LibreTube parity

**What LibreTube does, what Orin does, and which gaps are real.**

Status: **2026-11-27**, against LibreTube `main` as cloned in `/home/user/LibreTube`.
Every "✓" below is implemented in this tree and either covered by a test or
exercised by `tool/selftest.dart`; every "—" is a named gap with a plan entry.
Nothing here is aspirational: if a line says ✓ it means the code path exists and
compiles, not that it was watched on a phone.

Legend: **✓** done · **◐** partial · **—** missing · **n/a** not applicable by design

---

## 1. Why this file exists

Orin is a Flutter reimplementation of LibreTube's idea: no server, no account, no
proxy, the app talks to YouTube directly. Parity is therefore a meaningful target
— it is the list of things a user coming from LibreTube will reach for. This
document is that list, kept honest about the difference between "the code is
there" and "I saw it work".

Two structural differences are deliberate and are not gaps:

| Difference | LibreTube | Orin | Why |
|---|---|---|---|
| Extraction | Kotlin, Android only | Dart (`packages/lt_core`) | one codebase for all five platforms |
| Backend | optional Piped instance | none | the endpoint is `youtube.com` itself |

---

## 2. Playback

| Feature | LibreTube | Orin | Where / note |
|---|---|---|---|
| DASH video+audio, two streams | ✓ | ✓ | `PlayerEngine.open` — video-only + audio-only, synced by mpv |
| HLS fallback | ✓ | ✓ | `PlayerEngine.openSingle` when the response has no DASH pair |
| Gestures: seek / volume / brightness | ✓ | ✓ | `features/watch/player_gestures.dart` |
| Double-tap to seek | ✓ | ✓ | `player_gestures.dart` |
| Speed control (0.25×–3×) | ✓ | ✓ | chrome button + `setSpeed` |
| Captions with style options | ✓ | ✓ | `player_sheets.dart` (size, background, edge) |
| Audio-only mode | ✓ | ✓ | `OrinSettings.audioOnly`, piped into the engine |
| Background / PiP | ✓ | ✓ | `data/platform_pip.dart`, `PlaybackHost` keeps the engine alive |
| Sleep timer | ✓ | ✓ | `player_sheets.dart` |
| SponsorBlock (all categories) | ✓ | ✓ | `lt_core/src/sponsorblock.dart`, category set in Settings |
| DeArrow titles/thumbnails | ✓ | ✓ | `lt_core/src/dearrow.dart` |
| Return YouTube Dislike | ✓ | ✓ | `lt_core/src/rid.dart`-equivalent + `_ryd` |
| Chapters (list + ticks) | ✓ | ✓ | `showChaptersSheet`, `_ScrubBar` |
| Seek to comments/chapter timestamps | ✓ | ✓ | description + comment timestamp handling |
| Resume position | ✓ | ✓ | `HistoryEntry.positionSeconds` |
| Autoplay next | ✓ | ✓ | queue first, then first related (see §3) |
| Repeat mode (off / one / queue) | ✓ | ✓ | `data/repeat.dart` — chrome button, persisted; the end-of-video decision is a tested pure function |
| **Playback queue** (reorder, play next, clear) | ✓ | ✓ | `data/playback_queue.dart`, `features/watch/queue_sheet.dart`, `_onCompleted` |
| Live streams | ✓ | ✓ | `isLive` from the extractor → a LIVE badge instead of the elapsed/total clock, and a "Go live" button once you are more than 20 s behind the edge (`data/live_edge.dart`). DVR scrubbing is whatever the manifest offers — the scrub bar stays draggable |
| Subtitle download | ✓ | ✓ | download glyph in the subtitles sheet → `OrinApi.saveCaption` (WebVTT to `<downloads>/subtitles/`) |
| Video quality preference | ✓ | ✓ | `OrinSettings.maxVideoHeight` + `pickVideo` |
| Codec preference | ✓ | ✓ | Settings → Video codec; `pickVideo(codec:)`, also honoured by the download queue |
| Player control layout editor | ✓ | — | not planned; the chrome is one design |

## 3. Queue

LibreTube's queue is a first-class object. Orin previously faked it: at end of
stream the player jumped to the **first related video**, i.e. the app picked from
a recommendation list. That is now replaced by a real queue:

- `PlaybackQueue` — add, add-all, play-next, remove, move (reorder), clear.
- Persisted in `library.json` (`queue`, `queueCurrent`), restored during boot, so
  a restart resumes the same position in the same queue.
- `queue_sheet.dart` — drag to reorder, tap to jump, × to remove, Clear.
- "Play next" / "Queue" actions on the watch page; `+` on every `VideoCard` in
  Up next.
- `_onCompleted` order: **queue → related list → stop**. The queue is the user's
  decision; the related fallback stays for when the queue is empty.

## 4. Browsing

| Feature | LibreTube | Orin | Where / note |
|---|---|---|---|
| Home feed | ✓ | ✓ | `features/home/home_page.dart` |
| Subscriptions feed | ✓ | ✓ | `home/subscriptions_page.dart` |
| Trending with categories | ✓ | ✓ | `features/trends/trends_page.dart` — **via search, see §6** |
| Search + type filter | ✓ | ✓ | `search_page.dart` (all / video / channel / playlist) |
| Search sort, upload date, duration filters | ✓ | ✓ | `lt_core/src/search_params.dart` (hand-built `sp` protobuf) + a filter sheet in `search_page.dart` |
| Search suggestions | ✓ | ✓ | `suggestqueries` |
| Channel page (videos/live/playlists/about) | ✓ | ✓ | `channel_page.dart` |
| Playlist page | ✓ | ✓ | `playlist_page.dart` |
| Comments + replies | ✓ | ✓ | `_loadComments`, `_loadReplies` |
| Shorts | ✓ | ✓ | vertical swipe feed in `features/shorts/shorts_page.dart`; `/shorts/ID` opens it at that video. Source: the recommended `reel_watch_sequence` (needs the entry's `sequenceParams` — the body key `params` answers 400), falling back to the Shorts tabs of your channels, round-robin. **No global Shorts recommendation surface exists for a logged-out client** — the sequence is seeded from a channel you follow |

## 5. Library and data

| Feature | LibreTube | Orin | Where / note |
|---|---|---|---|
| Subscriptions | ✓ | ✓ | `library.dart` |
| Subscription **groups** | ✓ | ✓ | `library.dart` groups + chips on the Subscriptions tab + `settings/groups_page.dart` |
| Feed filters (hide watched / Shorts / live) | ✓ | ✓ | `data/feed_filters.dart` + `features/home/feed_filter_sheet.dart`; applied to Home (every chip), Subscriptions and the Shorts feed; buttons tint when a filter is on. An unparsable duration is never hidden |
| History | ✓ | ✓ | `recordWatch`, 500-entry cap |
| Search history | ✓ | ✓ | `Library.recordSearch` + chips on the search screen; the "remember" switch writes nothing when off (tested) |
| Import subscriptions | ✓ | ✓ | `data/subscription_import.dart` — YouTube CSV, NewPipe JSON, FreeTube OPML, plain URL/handle list; handles resolved in a batch |
| Export subscriptions | ✓ | ✓ | same file — YouTube CSV and NewPipe JSON, both round-tripping through our own parser |
| Playlists / bookmarks | ✓ | ✓ | `SavedVideo` + playlists |
| Watch later | ✓ | — | not modelled separately (Save covers the intent) |
| Downloads (video/audio, resume, cancel) | ✓ | ✓ | `download_queue.dart`, `lt_core/src/download.dart` |
| Download all / batch | ✓ | ✓ | download entry points from playlists |
| Import/export subscriptions | ✓ | ✓ | `library_backup.dart` (JSON; NewPipe/Google formats not claimed) |
| Settings backup/restore | ✓ | ✓ | `library_backup.dart` |
| **Deep links** | ✓ | ✓ | `app/deep_links.dart` — `orintube://`, `youtu.be/`, `youtube.com/watch`, `/shorts`, `/live`, `/embed`, `/@handle`, `/channel`, `/playlist`; share produces these same URLs with or without a timecode |
| **Update check** | ✓ | ✓ | `data/updates.dart` — GitHub releases, feed set with `--dart-define=ORIN_RELEASE_FEED` |
| **Dynamic app icon** | ✓ | ✓ | three launcher `activity-alias` variants (Orin / Mono / Light), `OrinIconAlias.kt` + `data/app_icon.dart` |
| Statistics / watch time | ✓ | — | not planned |
| Language + region | ✓ | ✓ | Settings; 15 regions in Trends |
| Theme / accent | ✓ | ✓ | 5 modes, 8 accents, 420 ms lerp |

## 6. Trending: the one place we had to diverge

Upstream LibreTube asks Innertube's browse surface for `FEtrending` with
`params=4gIOGgxtb3N0X3BvcHVsYXI=` (the "most popular" tab). **That surface is
gone for logged-out clients.** Measured 2026-11-27:

```
POST /youtubei/v1/browse {"browseId":"FEtrending","params":"4gIOGgxtb3N0X3BvcHVsYXI="}
  WEB / ANDROID / IOS / VISIONOS → HTTP 400 INVALID_ARGUMENT
  (also with NewPipeExtractor's params, percent-encoded or not, with signatureTimestamp)
FEexplore, FEtrending_music, FEshorts → same 400
GET /feed/trending → HTTP 200, 935 792 B of HTML, ytInitialData present,
                     0 videoRenderer, 0 lockupViewModel, 0 chipCloudChipRenderer
```

So trending is fetched from the **search surface sorted by view count**:

```
POST /youtubei/v1/search {"query":"<category query>","params":"CAMSBAgCEAE"}
  CAMSBAgCEAE = sort:3 (view count) + type:2 (video)
```

Category queries: All `viral` · Music `music video` · Gaming `gaming` ·
Movies `movie trailer` · Podcasts `podcast` · News `news`.
Probe: `packages/lt_core/tool/probe_trending.dart` → 20/24/20/25/12/20 results,
continuation non-empty for every category.

Consequence to be honest about: this is "popular right now" by view count, not
YouTube's editorial trending list. It is ranked, it is region-scoped, and it is
stable — but it is not the same list the YouTube app shows.

**Region:** the request context carries `gl` (15 codes in `trends_page.dart`) and
`test/region_test.dart` asserts it reaches the request body, on the bootstrap page
and on both the trending and filtered-search calls. What remains unverified is the
*effect*: switching US→DE in the live probe returned an identical first video, so
the ranking may simply be global for this surface. The picker is honest — it sends
the country — but nobody should expect a different list until a probe shows one.

**Sort by upload date does not work.** The `sp` protobuf accepts `sort = 1`
(rating) and `sort = 2` (upload date) and YouTube answers HTTP 200 for both with
the relevance order unchanged — measured by sweeping raw tokens 1..5 on
2026-11-28 (`lt_core/tool/probe_search_filters.dart`). Only `sort = 3` (view
count) changes the order, so the UI offers exactly Relevance and View count, and
recency is served by the upload-date *filter* instead, which does work.

## 7. Shorts: there is no global feed, so there is a sequence

Measured 2026-11-27, logged out, all clients:

```
POST /youtubei/v1/reel/reel_watch_sequence {"videoId":ID}                        → 400
POST /youtubei/v1/reel/reel_watch_sequence {"videoId":ID,"params":…}             → 400
POST /youtubei/v1/reel/reel_watch_sequence {"videoId":ID,"sequenceParams":…}     → 200 ✓
POST /youtubei/v1/reel/reel_item_watch     {"videoId":ID}                        → telemetry only
```

The body key is the whole trick: `sequenceParams` comes off any
`reelWatchEndpoint` — a field of every Short in a channel's Shorts tab, which
answers fine (`params=EgZzaG9ydHPyBgUKA5oBAA%3D%3D`, 48 items + continuation,
verified on two channels). The response holds 9–11 entries with their own
`continuationEndpoint`, so the feed is genuinely infinite.

What that means for the app:

1. `InnertubeSurfaces.shortsSequenceFrom(channelId)` takes the first Short of a
   channel and asks for its sequence — a real recommendation queue.
2. If no channel seeds it, `shortsFeed(...)` composes the Shorts tabs of up to
   eight subscribed channels round-robin, so one prolific channel cannot fill
   the first screen.
3. Entries carry only the *first* video's metadata (a prefetched player
   response); the rest are ids + posters. The page fills in title, channel and
   duration as each one is opened.

Two parsing traps found the hard way, both now covered by tests: Shorts lockups
sometimes have no top-level `thumbnail` (the poster lives inside
`onTap.reelWatchEndpoint.thumbnail`), and their image list is `sources`, not
`thumbnails`.

## 8. Still missing (ordered)

The deeper, row-by-row comparison against LibreTube's own source — 19 areas,
110 preference keys — lives in **`docs/LIBRETUBE-AUDIT.md`**. What is left there
is options rather than features: pitch shift, subtitle styling, per-gesture
toggles, data saver, SponsorBlock skip modes, background audio via a media
session. Accounts, sync and background notifications are marked n/a or deferred
with reasons, not forgotten.

| # | Gap | Size | Notes |
|---|---|---|---|
| — | *(none)* | — | Every feature row above is now ✓ or explicitly not planned (see §2, §5) |

What is *not* claimed:
- **Shorts UI has never been seen running.** The sequence, the parsing and the
  playability of a Short are verified live (`tool/selftest.dart` checks 13–16);
  the swipe page itself is verified by `flutter analyze` and unit tests only —
  no emulator or device exists in this sandbox.
- **Desktop window chrome** is wired and type-checked, but no desktop build was
  run here (`flutter build linux` needs GTK headers and libmpv).
- **120 Hz** is measured, not promised: Settings → Frame timing reports the
  display's refresh-rate budget and the p99 frame cost. On a 60 Hz host the
  budget it prints is 16.7 ms; nobody has run it on a 120 Hz panel yet.

Everything above is a *feature* gap. The one *blocking* gap is not on this list:
YouTube's bot check on unsigned playback URLs (`LOGIN_REQUIRED` on some videos).
That is deferred by decision and tracked in `PLAN.md`, not here.

## 9. How this table is kept honest

- `flutter analyze` → no issues, no ignores outside documented ones.
- `flutter test` → **23 files / 181 tests**, including `deep_links_test.dart`
  (19), `stream_pick_test.dart` (14, codec preference), `feed_filters_test.dart`
  (11), `updates_test.dart` (11), `playback_queue_test.dart` (10),
  `search_filters_test.dart` (10), `kotlin_source_test.dart` (9, manifest +
  alias invariants), `shorts_feed_test.dart` (9), `groups_test.dart` (7),
  `download_queue_test.dart` (7), `caption_download_test.dart` (6),
  `live_edge_test.dart` (6), `frame_stats_test.dart` (6),
  `subscription_import_test.dart` (12), `repeat_test.dart` (8),
  `search_history_test.dart` (6), `app_icon_test.dart`
  (5), `backup_test.dart` (5), `client_ladder_test.dart` (5), `theme_test.dart`
  (5), `potoken_test.dart` (4), `region_test.dart` (3), `window_chrome_test.dart` (2).
- `tool/selftest.sh` → analyse, unit, Kotlin, live network, browser bench.
- Any row that cannot be checked headlessly is marked ◐ or noted as unverified
  rather than claimed. Specifically: no line in this file says a video *played*,
  because this sandbox cannot build the APK.
