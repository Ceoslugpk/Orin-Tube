# Audit — LibreTube's accounts, sign-in, and download system vs Orin

Read against a local checkout of `libre-tube/LibreTube` at commit `ee5fa3e`
(2026-11-25) and against this repo's `lib/` on 2026-11-28. Every claim below is
either a file path in that checkout or a file path in `orintube/`; nothing here
is recalled from memory. Where Orin has nothing, the row says **missing** rather
than "partial", because a half-built feature that silently does nothing is worse
than an absent one.

Legend: **✓** at least as capable · **◐** works, narrower or less complete ·
**—** absent · **n/a** does not apply to this platform.

---

## Part 1 — Google sign-in

### 1.1 The premise: LibreTube has no Google sign-in

This is the headline finding, and it is verifiable in four places:

1. **There is no login code for Google at all.** A full-tree grep of the current
   checkout finds no `accounts.google.com`, no `LoginUtils`, no cookie jar, and
   no `SAPISID`/`__Secure-3PAPISID` strings. The only `google.com` matches are
   `com.google.common.*` imports and an `issuetracker.google.com` comment.
2. **`ROADMAP.md` lists it as explicitly not planned**, under "Not planned":
   `- Google/MicroG Login`.
3. **`README.md` line 95** advertises `User Accounts via Piped (optional)` —
   that is the account system, and it is a Piped server account, not a Google one.
4. **`ui/dialogs/LoginDialog.kt`** is a username/password form against the
   configured Piped instance, with a "register" path and a LibreTube-specific
   OIDC "delete my account" URL opened in a browser.

So the question "how does LibreTube use Google sign-in" has the answer *it
doesn't, deliberately*. It used to — LibreTube 1.x had `LoginUtils` with a
WebView on `accounts.google.com`, extracting auth cookies and handing them to the
Piped API so that subscriptions/playlists/history lived on the user's real
YouTube account. That was removed when the account model moved to Piped, and the
roadmap now rules it out. (This paragraph is the only part of this document not
verified from the checkout, because the checkout is a shallow single-commit
clone; the *current* absence is verified above.)

### 1.2 What LibreTube does instead

| Capability | Where | Orin |
|---|---|---|
| Sign in to a Piped instance (username + password) | `ui/dialogs/LoginDialog.kt`, `api/PipedAuthApi.kt`, `repo/PipedUserDataRepository.kt` | **—** |
| Register / delete account (OIDC redirect) | `LoginDialog.kt` → `getOidcDeleteAccountUrl(...)` | **—** |
| Sign in to a LibreTube Sync server | `api/ltsync/*`, `repo/LibreTubeSyncServerUserDataRepository.kt` | **—** |
| Local-only mode (no account) | `repo/LocalUserDataRepository.kt` | **✓** (the only mode) |
| Sync subscriptions, playlists, history, watch positions between devices | `repo/UserDataRepository.kt` + the three implementations | **◐** — file backup/restore only (`data/library_backup.dart`, merge or replace) |
| Subscribe / unsubscribe / create playlist via account | `UserDataRepository.kt` | **◐** — local `library.json` only |
| Import an existing subscription list | `SubscriptionHelper`, `ui/preferences/*` | **✓** — YouTube CSV, NewPipe JSON, FreeTube OPML, plain list (`data/subscription_import.dart`) |
| Export everything to a file | `Dialogs/BackupDialog.kt` | **✓** — versioned `orin-library` JSON (`data/library_backup.dart`) |

**Verdict on Part 1.** Orin is not missing a Google sign-in: LibreTube has none
to copy. Orin is missing *remote accounts* in general — Piped accounts and
LibreTube Sync. Those are data-sync features, not authentication against
YouTube, and they are the only sign-in-shaped things left in the app. Nothing
in Orin's playback path is waiting on them.

**Recommendation (not done, needs a decision).** Adding a Piped account would
mean shipping a third-party server credential flow plus a trust decision about
which instance. Adding LibreTube Sync would mean implementing somebody else's
REST API. Neither is a parity gap for *watching*; both are product decisions.
The honest position in the README should be: "Orin has no accounts on purpose;
your library is a file you own." That is already what `library_backup.dart`'s
doc comment says.

---

## Part 2 — The download system

### 2.1 How LibreTube downloads

Two-stage design, deliberately split so the UI never blocks:

```
DownloadDialog            pick video/audio/subtitle stream, remembers the choice
   ↓ DownloadData (parcelable: videoId + format/quality/language strings)
DownloadService           foreground LifecycleService, START_NOT_STICKY
   ├ storeVideoMetadata   Room insert: title, description, uploader, duration,
   │                      upload date, views, likes, dislikes, thumbnail path
   ├ chapters → Room      DownloadChapter rows
   ├ async: thumbnail file + SponsorBlock segments → Room
   ├ toDownloadItems()    one DownloadItem per selected stream
   └ downloadFile()       per item: append to file, chunked, retry, notify
        ├ RawByteStreamDownloadProvider   HTTP Range on a direct URL
        └ SabrDownloadProvider            SABR segments when there is no URL
   ↓
DownloadDao (Room)        download + downloadItem + chapters + SB segments
DownloadsFragment         list, sort, pause/resume/stop, delete, export
DownloadExportDialog      Media3 Transformer mux → SAF CreateDocument("video/mp4")
```

Facts that matter, with the code that proves them:

- **Storage**: `getExternalFilesDir(null)/{video,audio,subtitle,thumbnail,playlist_thumbnail}`
  (`DownloadHelper.getDownloadDir`). App-specific external storage — no SAF
  permission dance, and the files disappear when the app is uninstalled.
- **Separate files, played together**: video and audio are two `DownloadItem`
  rows; nothing is muxed for playback. Muxing happens only on **Export**.
- **Resume**: `RawByteStreamDownloadProvider` sends
  `Range: bytes=<fileSize>-…` in 512 KiB-capped requests and appends. For SABR it
  persists `currentDownloadPositionMillis` on the `DownloadItem` row after every
  segment, so a SABR download resumes by segment, not by byte.
- **Chunking**: `DOWNLOAD_CHUNK_SIZE = 8 KiB` reads into an Okio sink;
  `MAX_CONCURRENT_DOWNLOADS = 6`; a queue beyond six is inserted as paused.
- **Failure handling**: 5 retries per chunk with a 200 ms delay, then the item is
  paused (not failed-and-forgotten); `403` is logged with the body.
- **Network policy**: `registerNetworkChangedCallback` pauses **all** active
  downloads when the default network becomes metered (`NetworkHelper.isNetworkMetered`).
  Note it pauses on *becoming* metered; it does not auto-resume on Wi-Fi.
- **Notifications**: per-item notification (`Int.MAX_VALUE - id`) with progress,
  plus pause/resume/stop actions via `NotificationReceiver`; a separate
  "enqueueing playlist" foreground notification with progress.
- **Per-download quality**: the dialog lists every video stream and audio stream
  with its formatted size, plus every subtitle; the choice is persisted to
  preferences and restored next time (`restorePreviousSelections`,
  `getStreamSelection` with exact → quality → "next lower" fallback).
- **Audio-only / video-only**: choosing "no video" in the spinner is a supported
  path (`nothing_selected` only when *all three* are empty).
- **Playlist download**: `PlaylistDownloadEnqueueService` walks the playlist in a
  foreground service, with `maxVideoQuality`, `maxAudioQuality`, `captionLanguage`,
  `audioLanguage` passed as intent extras.
- **Offline extras**: chapters and SponsorBlock segments are stored in Room with
  the download, so an offline video still skips sponsors.
- **Export**: `DownloadExportDialog` muxes video+audio with `Media3 Transformer`
  into a user-chosen `CreateDocument("video/mp4")` URI, or copies one file.
  (This contradicts the roadmap's "muxing … not planned", which is stale.)
- **External downloader**: if `EXTERNAL_DOWNLOAD_PROVIDER` is set, LibreTube
  hands a `youtube.com/watch?v=…` `ACTION_VIEW` intent to that package instead of
  downloading at all (`DownloadHelper.startDownloadDialog`).
- **Deletion**: files first, then the Room row; `DownloadItem.path` is unique-indexed.

### 2.2 What Orin has

| # | Capability | Orin | Where / why |
|---|---|---|---|
| 1 | Pick video and audio separately | **✓** | `OrinApi.download` → `pickVideo` + `pickAudio` |
| 2 | Resumable transfer | **✓** | `lt_core/src/download.dart` — `.part` file, `Range` resume, trusts only HTTP 206, 3 retries |
| 3 | Queue with pause / resume / cancel-all | **✓** | `data/download_queue.dart` (`_paused`, `_cancelled`, `retryFailed`) |
| 4 | One transfer at a time | **◐** | deliberate: `_pump()` takes one queued item. LibreTube does 6. Slower, but no bandwidth thrash on a 2 GB device |
| 5 | Play a downloaded video offline | **✓** | `OfflinePlayerPage` opens both local files in the same engine |
| 6 | Persisted queue across restarts | **◐** | state lives in `library.json`; the `.part` file survives, but nothing re-arms the queue on launch — a relaunch leaves rows `queued` until the user retries |
| 7 | Per-download quality / format choice | **—** | one global `maxVideoHeight` + `audioQuality`; no per-download dialog |
| 8 | Audio-only download | **—** | `audioOnly` affects playback only; `download()` always fetches both tracks and throws if either is missing |
| 9 | Subtitle saved with a download | **◐** | `saveCaption` saves one track on demand from the watch page; not tied to a download and not tracked in `DownloadEntry` |
| 10 | Thumbnail saved as a file | **—** | only the URL is stored (`DownloadEntry.thumbnail`), so the offline list shows nothing when the network is gone |
| 11 | Chapters saved with a download | **—** | live lookups only |
| 12 | SponsorBlock segments saved with a download | **—** | fetched per open; offline playback skips nothing |
| 13 | Full metadata stored (description, views, upload date) | **—** | title, channel, container, paths only |
| 14 | Foreground service + progress notification with pause/resume/stop | **—** | no notification infrastructure; the queue runs only while the app is in the foreground. On Android this is the biggest real gap |
| 15 | Metered-network policy | **✓** *(fixed during this audit)* | `data/network_guard.dart` asks the Kotlin bridge (`ConnectivityManager` + `NET_CAPABILITY_NOT_METERED`); `DownloadQueue._pump` refuses to start an item on a metered link, sets `heldByMeter`, and re-checks every 30 s so it restarts on Wi-Fi by itself. Before this audit the switch was rendered and read by nothing |
| 16 | Download a whole playlist | **◐** | `playlist_page.dart` `_downloadAll()` queues every id; no per-item quality caps, no progress sheet |
| 17 | SABR downloads (video with no direct URL) | **—** | `download()` throws `no downloadable pair` — same class of video the player handles via HLS |
| 18 | Export / mux to a user-chosen file | **—** | nothing is muxed anywhere by design (`CONTENT_PIPELINE.md §6`) |
| 19 | External downloader handoff | **—** | no install-intent path |
| 20 | Delete download including files | **✓** | `Session.queue.cancel` deletes `.part` and finished files |
| 21 | Storage location | **◐** | app-support dir via `path_provider`; no user-chosen folder, same as LibreTube, but LibreTube's `getExternalFilesDir` is visible to file managers |

### 2.3 Where the two genuinely differ, in order of user impact

1. **Background downloads (#14).** LibreTube downloads with the screen off; Orin
   stops when the app is killed. This is not polish — it is the difference
   between "download a playlist overnight" and "keep the app open".
2. ~~`downloadsWifiOnly` does nothing (#15).~~ Fixed: it now holds the queue on
   a metered link and resumes on Wi-Fi without user action. The Dart side is
   tested (`test/download_queue_test.dart`, three cases); the Kotlin side
   compiles under `kotlinc` but has never run on a device.
3. **Per-download choice (#7, #8).** LibreTube's dialog is the whole feature:
   a size is shown before you commit, and audio-only is one spinner away.
4. **Offline extras (#10–#12).** Without a thumbnail, chapters, and SB segments,
   the offline experience is a bare video; LibreTube's is the full watch page.
5. **SABR (#17).** Only bites on videos where every URL is ciphered — the same
   videos Orin already can't *play* without the HLS fallback. Low priority until
   the bot-check work resumes.
6. **Export/mux (#18).** Deliberate. `media_kit` + two mpv instances cannot mux;
   adding it means shipping an FFmpeg/Media3 equivalent, which is a platform job
   (Android has Media3; Linux/desktop does not).

### 2.4 Concrete next steps (smallest first)

| Step | Scope | Why first |
|---|---|---|
| ~~A~~ | ~~Enforce `downloadsWifiOnly`~~ | **done** — `NetworkGuard` + held-queue re-check |
| B | Re-arm the queue on launch (`download_queue.dart` constructor / `Session.boot`) | makes #6 a ✓ |
| C | Download thumbnail, chapters and SB segments with the video, store in `DownloadEntry` | biggest offline-quality win per line of code |
| D | A per-download sheet: video quality, audio quality, audio-only, subtitles — mirroring `DownloadDialog` | closes #7 and #8 |
| E | Background downloads: Android foreground service via a small Kotlin plugin | the only item needing native code; must stay unverified here (no SDK) |

---

## Summary

- **Google sign-in: LibreTube does not have it, on purpose** (`ROADMAP.md`), and
  the question is answerable in one line rather than as a parity gap. What
  LibreTube has instead — Piped and LibreTube Sync accounts — Orin lacks
  entirely, but those are sync features, not authentication.
- **Downloads:** Orin has the hard half (resumable ranged transfer, queue,
  cancellation, offline playback) and lacks the shell around it (per-download
  choice, offline metadata, notifications/background, export). Two of those
  (#14, #15) are visible defects rather than missing polish.
- Nothing in this audit was verified by running the app on a device: there is no
  Android SDK or desktop toolchain in this environment. The Kotlin claims come
  from `kotlinc` compiling Orin's own plugin sources, not LibreTube's.
