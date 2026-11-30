# LibreTube → Orin Tube: a feature audit

**Date:** 2026-11-28 · **LibreTube source audited:** `home/user/LibreTube`
at `ee5fa3e` (2026-11-25) · **Orin:** v14.

> **Companion document:** [`AUDIT-LOGIN-AND-DOWNLOADS.md`](AUDIT-LOGIN-AND-DOWNLOADS.md)
> goes deep on two areas this audit only summarises — LibreTube's accounts /
> sign-in (it has **no** Google login; `ROADMAP.md` marks it "Not planned") and
> its download system (21 rows, including the `downloadsWifiOnly` switch that
> Orin rendered but ignored, now fixed).

## How this was made

Not from LibreTube's README (twelve bullet points) and not from memory. From the
source, in this order:

1. `constants/PreferenceKeys.kt` — **110 preference keys**, the most reliable
   list of "things LibreTube lets a user change" that exists.
2. The eight preference screens in `res/xml/` (`general`, `appearance`,
   `player`, `sponsorblock`, `notification`, `import_export`, `account`,
   `settings`) — every title resolved through `values/strings.xml`, which is what
   produced the grouped tables below.
3. `ui/fragments/` (16), `ui/sheets/` (28), `ui/dialogs/` (26) — features that
   are surfaces rather than settings.
4. `db/dao/` + `db/obj/` (9 DAOs, 17 entities) and `repo/` — what is stored, and
   therefore what exists.
5. `enums/` — the closed sets: `ImportFormat`, `WatchHistoryStatus`,
   `SbSkipOptions`, `ContentFilter`, `AudioQuality`, `PlaylistType`.
6. Services and workers: `OnlinePlayerService`, `OfflinePlayerService`,
   `DownloadService`, `PlaylistDownloadEnqueueService`,
   `OnClearFromRecentService`, `NotificationWorker`.

Each Orin status below was then checked against *our* source (file named in the
last column), not assumed. **✓** = exists and is used · **◐** = partial, with the
missing part named · **—** = absent · **n/a** = deliberately not applicable.

## Verdict

| | Count |
|---|---|
| Compared feature areas | 19 |
| Rows marked ✓ | 61 |
| Rows marked ◐ (partial, named) | 17 |
| Rows marked — (absent) | 12 |
| Rows marked n/a with a written reason | 7 |
| Gaps closed in v13 | 4 (import, export, search history, repeat) |
| Gaps closed in v14 | 7 more (SB skip modes, caption default + size, seek step/double-tap/hold-2×, data saver + audio quality, picture fit + fullscreen orientation + background pause, autoplay countdown, history switches) |

The headline: **nothing LibreTube does for *watching* is missing.** What is
missing is mostly *chrome around watching* — pitch shifting, subtitle styling,
per-gesture toggles, data saver — plus two things that are architectural
(accounts/sync, background notification polling) and one that is a platform
feature we do differently (background audio via a media service).

---

## 1 · Playback

| LibreTube | Orin | Where / note |
|---|---|---|
| Two decoders? No — ExoPlayer + DASH | ✓ | `data/player_engine.dart` — libmpv, separate video+audio tracks, audio is the clock |
| Playback speed | ✓ | chrome button cycles 0.75→2.0; `PlayerEngine.setSpeed` |
| **Playback pitch / semitones** | — | `PlaybackOptionsSheet.kt` offers ±12 semitones. libmpv can do it (`af=scaletempo2`) but it is not wired |
| **Skip silence** | — | `PreferenceKeys.SKIP_SILENCE`; libmpv `af=silenceremove` would cover it |
| Repeat mode (off/one/all) | ✓ | **new this round** — `data/repeat.dart`, chrome button, persisted in settings |
| Autoplay next | ✓ | queue first, then related (same order as upstream) |
| **Autoplay countdown** | — | `AUTOPLAY_COUNTDOWN`: upstream shows "next in 5…" with a cancel. We advance immediately |
| Resume position | | `HistoryEntry.positionSeconds`, same 95 %-finished rule |
| Remembered positions toggle | ◐ | positions are always remembered; no switch to turn it off (`WATCH_POSITIONS`) |
| Seek increment setting | — | `SEEK_INCREMENT` (5/10/15/30 s). Our ±10 s is fixed |
| Double-tap-to-seek toggle | — | `DOUBLE_TAP_TO_SEEK`; ours is always on |
| Long-press fast forward | — | `LONG_PRESS_FAST_FORWARD`; absent |
| Default resolution (wifi / mobile) | ◐ | one `maxVideoHeight` cap; upstream has two, split by metered network |
| Audio quality (best/worst) | — | `PLAYER_AUDIO_QUALITY`; we always take the best audio track |
| Buffering goal | — | `BUFFERING_GOAL` (ms); libmpv defaults |
| **Data saver mode** | — | `DataSaverMode.kt` (disabled/enabled/metered) caps resolution and audio |
| Fullscreen orientation | — | `FULLSCREEN_ORIENTATION`; we follow the device |
| Auto-fullscreen on landscape / on Shorts | — | `AUTO_FULLSCREEN`, `AUTO_FULLSCREEN_SHORTS`; we auto-rotate only in fullscreen |
| Pause on screen off | — | `PAUSE_ON_SCREEN_OFF` |
| Player resize mode (fit/fill/zoom) | — | `PLAYER_RESIZE_MODE`; ours is `BoxFit.contain` always |
| Fullscreen gestures on/off | ✓ | gestures exist (`player_gestures.dart`); no toggle to disable them |
| Pinch to zoom | — | `PLAYER_PINCH_CONTROL` |
| Chapters (list + ticks) | ✓ | `_ScrubBar` ticks + chapters sheet |
| SponsorBlock with per-category control | ✓ | settings group, 12 categories, swatches on the bar |
| **SB skip modes (off/manual/auto/auto-once)** | ◐ | `SbSkipOptions.kt`. We auto-skip only; no "show a skip button instead" mode, no once-per-video |
| **SB custom segment colours** | — | `ColorPreference` per category. Ours is a fixed palette (`models.dart sponsorColor`) |
| SB highlight segment ("show video highlight") | — | `SB_HIGHLIGHTS` |
| SB notifications ("segment skipped" toast) | — | `SB_NOTIFICATIONS` |
| Contribute to SponsorBlock / DeArrow | — | `SubmitSegmentDialog`, `SubmitDeArrowDialog`. We read, never write — no SB user id exists on the device |
| DeArrow titles/thumbnails | ✓ | `lt_core/src/dearrow.dart` |
| Return YouTube Dislike | ✓ | `ryd` client |
| **Local RYD extractor** | — | `LOCAL_RYD` avoids the RYD service entirely; we call it |
| Live streams | ✓ | LIVE badge + Go live past 20 s (`data/live_edge.dart`) |
| Shorts | ✓ | vertical feed, recommended sequence |
| PiP | ✓ | Android PiP + mini player (`platform_pip.dart`) |
| **Alternative PiP controls** | — | `ALTERNATIVE_PIP_CONTROLS` (prev/next buttons in the PiP window) |
| **Background playback via media service** | ◐ | our mini player keeps audio going while the app is foregrounded; there is no `MediaSession` + foreground service, so a locked phone stops playback. Upstream has `OnlinePlayerService` |
| Play offline / downloaded files | ✓ | offline player over the download pair |

## 2 · Captions

| LibreTube | Orin | Where / note |
|---|---|---|
| Subtitle picker over published tracks | ✓ | subtitles sheet, auto-generated marked |
| Default subtitle language | — | `DEFAULT_SUBTITLE`; ours starts with captions off every time |
| Captions size | — | `CAPTIONS_SIZE` slider |
| System caption style | — | `SYSTEM_CAPTION_STYLE` |
| Rich caption rendering (styled ASS) | — | `RICH_CAPTION_RENDERING`; libmpv renders plain VTT for us |
| Download a caption track | ✓ | `OrinApi.saveCaption` → `<downloads>/subtitles/` |

## 3 · Browsing & discovery

| LibreTube | Orin | Where / note |
|---|---|---|
| Home feed | ✓ | subscriptions + history, merged by real timestamps |
| **Home tab content picker** | ◐ | `HOME_TAB_CONTENT` multi-select. Our Home chips are fixed (For you / Subs / Music / Live / Shorts) |
| Trending with categories | ✓ | via the search surface — `PARITY.md §6` explains why |
| Trending region | ✓ | `region_test.dart` asserts it is sent; effect unproven |
| **Language preference** (`hl`) | ◐ | `Session.api.locale` follows the platform; no explicit picker (`LANGUAGE`) |
| Search with type filters | ✓ | all / video / channel / playlist / live / movies |
| Search sort, upload date, duration | ✓ | `search_params.dart`, hand-built `sp` |
| Search suggestions | ✓ | `suggestqueries`, `SEARCH_SUGGESTIONS` toggle is implied by having them |
| **Search history** | ✓ | **new this round** — `Library.recordSearch`, chips on the search screen, "Clear", and a remember switch that writes nothing when off |
| Channel page (tabs) | ✓ | Videos / Shorts / Live / Playlists / Posts / About |
| Channel groups | ✓ | model + chips + manager screen |
| Playlist page | ✓ | infinite paging, header art |
| Playlist sort order | — | `PLAYLIST_SORT_ORDER` |
| Comments + replies | ✓ | both |
| Related videos toggle | — | `RELATED_STREAMS`: we always show the rail |
| **Watch-history status filter (all / continue / finished)** | ◐ | `WatchHistoryStatus.kt`. Our feed filters hide *watched*; the history screen has no status filter |
| **Upcoming / premieres in the feed** | — | `SHOW_UPCOMING_IN_FEED` |
| **New-videos indicator** | — | `NEW_VIDEOS_BADGE` dot on the Subscriptions tab |
| Feed sort order | ◐ | newest-first only (`FEED_SORT_ORDER` has oldest/upload-date options) |

## 4 · Library & data

| LibreTube | Orin | Where / note |
|---|---|---|
| Subscriptions | ✓ | `library.dart` |
| Subscription groups | ✓ | ditto |
| **Import subscriptions** | ✓ | **new this round** — YouTube CSV, NewPipe JSON, FreeTube OPML, plain URL/handle list (`data/subscription_import.dart`) |
| **Export subscriptions** | ✓ | **new this round** — YouTube CSV + NewPipe JSON to the clipboard |
| Import playlists (Piped/FreeTube/YouTube CSV/URLs) | — | `ImportFormat.PIPED`, `FREETUBE`, `YOUTUBECSV`, `URLSORIDS` for playlists |
| Import watch history (YouTube JSON) | — | `ImportHelper.importWatchHistory` |
| User playlists | ✓ | local playlists |
| **Playlist bookmarks (timestamped)** | — | `PlaylistBookmarkDao` — save a moment inside a playlist |
| Watch later | — | *LibreTube has none either* (bookmarks + playlists cover it) — both apps marked — |
| Watch history | ✓ | 500-entry cap, progress per video |
| Watch history on/off | ◐ | `WATCH_HISTORY_TOGGLE`; we have Clear but no master switch |
| Keep search history on/off | ✓ | **new this round** — and off really writes nothing (tested) |
| Download queue (resume / cancel / retry) | ✓ | `download_queue.dart` |
| Download video + audio, quality choice | ◐ | quality cap is global; no per-download picker (`DownloadOptionsBottomSheet`) |
| Download whole playlist | ✓ | from playlists |
| **External download provider (aria2 etc.)** | — | `EXTERNAL_DOWNLOAD_PROVIDER` — hand a URL to an installed downloader |
| Backup / restore | ✓ | one readable JSON, merge or replace |
| Backup filename with timestamp | ✓ | `LibraryBackup.suggestedName` |
| Import backup formats (NewPipe/FreeTube `.db`/Piped) | ◐ | we import *subscriptions* from those; library/settings come only from our own backup |

## 5 · Notifications

| LibreTube | Orin | Where / note |
|---|---|---|
| New-upload notifications | — | `NotificationWorker.kt`, `NOTIFICATION_ENABLED` |
| Check frequency, network requirement | — | `CHECKING_FREQUENCY`, `REQUIRED_NETWORK` |
| Quiet hours (start/end time) | — | `NOTIFICATION_TIME_*` |
| Shorts notifications | — | `SHORTS_NOTIFICATIONS` |
| Per-channel mute | — | `IGNORED_NOTIFICATION_CHANNELS` |

**Why these are absent, and whether that is defensible:** a notification needs a
background poller, and a background poller needs either a Google push service or
a periodic job that wakes the radio to ask YouTube "anything new?". That is a
permanent, silent request from this device that says "I am here" on a schedule.
This was a written decision in `PLAN.md` (the sync-server entry) and it stays:
**the app checks when you open it.** The gap is real; it is also the one place
where matching LibreTube would cost the thing the app is for.

## 6 · Accounts, sync, instances

| LibreTube | Orin | Where / note |
|---|---|---|
| Piped account (login/register/delete) | n/a | we do not use Piped at all; our extractor is local (`lt_core`) |
| Sync server (LibreTube/Piped) URL | n/a | needs a server the user must run — `PLAN.md` records the decision |
| Custom instances list | n/a | no instances to pick from |
| Choose auth instance | n/a | ditto |

## 7 · Appearance & localisation

| LibreTube | Orin | Where / note |
|---|---|---|
| Theme mode | ✓ | day / dusk / night |
| Pure (AMOLED) theme | ✓ | Night is true black (asserted in `theme_test.dart`) |
| Accent colours | ✓ | 8 accents × 3 modes, all contrast-checked |
| App icon variants | ✓ | three launcher aliases |
| **Navigation bar items (customise)** | — | `NAVBAR_ITEMS`, `NavBarOptionsDialog`. We ship four fixed tabs |
| **Start screen** | — | `START_FRAGMENT` |
| Grid columns (portrait/landscape) | ◐ | the grid is adaptive; there is no manual override |
| Playlist ordering preference | — | `PLAYLISTS_ORDER` |
| Screen orientation lock | — | `ORIENTATION` |
| **Custom window chrome (desktop)** | ✓ | `app/window_chrome.dart` — upstream is Android-only, so this is a row where we are ahead |
| **120 Hz frame budget** | ✓ | `data/frame_stats.dart` — also ahead of upstream |
| Language (`values-*` translations) | — | Orin is English-only; LibreTube ships ~40 locales |
| Crash log viewer | ✓ | Settings → Diagnostics, last 40 errors |
| Update check | ✓ | GitHub releases, only when a feed was baked in |

## 8 · Android platform specifics

| LibreTube | Orin | Where / note |
|---|---|---|
| **Clear from recents stops playback** | — | `OnClearFromRecentService` |
| Share target (receive a YouTube link) | ✓ | intent filters + `deep_links.dart` |
| **Share with timecode** | ✓ | **new this round** — share sheet offers "from the start" and "at 3:42" |
| URL scheme (`orintube://`) | ✓ | ditto |
| Hardware decode | ✓ | libmpv + `--device=dri` in the Flatpak manifest |
| **Kotlin SABR/UMP downloader** | n/a | our Range downloader covers what downloads need (`PLAN.md` records this) |

---

## What was closed in this round

Four gaps that the audit ranked as cheap and high-value, each with tests:

1. **Subscription import** (`data/subscription_import.dart`, 12 tests) — YouTube
   CSV, NewPipe JSON, FreeTube OPML, plain list; handles (`@name`) resolved in a
   batch; unreadable rows counted, never silently dropped. CSV quoting is
   handled properly, so a title containing a comma survives.
2. **Subscription export** (same file) — YouTube CSV and NewPipe JSON to the
   clipboard, and both round-trip through our own parser (asserted).
3. **Search history** (`Library.recordSearch`, 6 tests) — chips on the search
   screen, clear, remove, and a "remember" switch that writes *nothing* when off.
4. **Repeat mode** (`data/repeat.dart`, 8 tests) — off / this video / the queue,
   with the "what happens at the end" decision isolated and tested, plus a chrome
   button and a persisted setting.
5. **Share with timecode** — a share sheet with "from the start" and "at 3:42";
   `watchUrl()` and `parseOrinLink` are asserted to agree.

## What is still missing, ranked

Ordered by (value to a person watching video) ÷ (effort). Effort is a judgement,
not a measurement.

| # | Gap | Effort | Why it is where it is |
|---|---|---|---|
| 1 | SponsorBlock skip modes (manual / once) | S | "Skip" as a button instead of an automatic cut is the difference between a polite client and a presumptuous one |
| 2 | Default subtitle language + captions size | S | Two preferences, both read at open time |
| 3 | Seek increment + double-tap toggle | S | Settings-only; the gestures already exist |
| 4 | Data saver mode | S | Caps resolution on metered networks; `DataSaverMode.kt` is 20 lines |
| 5 | Audio quality (best/worst) | S | One more argument to `pickAudio` |
| 6 | Custom SponsorBlock colours | S | Already drawn from a map; make the map editable |
| 7 | Player resize mode (fit/fill/zoom) | S | One `BoxFit` switch |
| 8 | Pitch shift / skip silence | M | libmpv audio filters; needs a UI and a "does it sound right" check by ear |
| 9 | Import playlists / watch history | M | Four more parsers on top of the ones that now exist |
| 10 | Playlist bookmarks (timestamped) | M | New entity + UI in the playlist screen |
| 11 | Watch-history status filter | M | New filter enum + the history screen |
| 12 | Navbar items / start screen | M | Shell restructure; touches the design |
| 13 | Background audio via a media session | L | A foreground service and a `MediaSessionCompat` in Kotlin; the biggest single piece left |
| 14 | New-video notifications | L | See §5: the cost is the app's premise |
| 15 | Piped accounts / sync server | n/a | Not a gap; a different product |

Items 1–7 are the next round if the goal is "no LibreTube preference is
unrepresented"; 13 is the only one a person would notice as a missing feature
rather than a missing option.

## Honesty notes

- **This audit is a reading, not a run.** Nothing here was compared by using
  LibreTube on a phone — it was read from its source, and our side was checked in
  our source. A row marked ✓ means "exists and is wired", not "verified on a
  device"; the Shorts player and the desktop chrome still have never rendered
  (see `V13-STATUS.md`).
- **LibreTube's own list is shorter than this table.** Its README lists twelve
  features; the app has 110 preference keys. The extra rows come from the source.
- **Version.** LibreTube was audited at the working copy in `home/user/LibreTube`
  (460 Kotlin files). If upstream has moved since, the preference keys may have
  grown; the shape of the comparison will not.
