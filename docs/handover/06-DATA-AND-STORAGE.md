# 06 · Data and storage

There is no server and no account. Everything the user owns is a file on their
disk, written atomically, and readable by a human. This document is the schema.

## 1 · Where the data lives

| Platform | Root | Set by |
|---|---|---|
| Linux | `~/.local/share/dev.orin.orintube/` | `AppDirs.resolve()` (XDG); falls back if `path_provider` is missing |
| Android/iOS | app support dir from `path_provider` | `main.dart` → `Session.boot(dataOverride:)` |
| Windows | `%APPDATA%\dev.orin.orintube\` | `AppDirs` |
| macOS | `~/Library/Application Support/dev.orin.orintube/` | `AppDirs` |

Inside it: `library.json` (the whole app state) and, when the user has not chosen a
download folder, `downloads/`.

**Downloads do not live here by default.** `DownloadLocations.resolve()` prefers
the OS Downloads folder (XDG `user-dirs.dirs`, `~/Downloads`, `%USERPROFILE%/Downloads`,
`~/Downloads` on macOS), because a file the user asked for should survive an
uninstall and be where every other downloader puts things. A value stored in
Settings always wins.

## 2 · `library.json`

One file. One atomic write (`write to temp → rename`). Loaded **before the first
frame** so the shell never flashes empty and corrects itself.

```jsonc
{
  "version": 1,                    // schema version — bump on a breaking change
  "subscriptions": [ {…} ],        // Subscription: channelId, title, avatar, …
  "history":       [ {…} ],        // HistoryEntry: videoId, title, seconds, at
  "downloads":     [ {…} ],        // DownloadEntry: id, state, path, bytes…
  "saved":         [ {…} ],        // SavedVideo
  "groups":        [ {…} ],        // SubscriptionGroup: name, channelIds
  "searches":      [ "…" ],        // recent search strings (respects keepSearchHistory)
  "queue":         [ {…} ],        // QueuedVideo — the playback queue
  "queueCurrent":  "videoId",      // what the queue thinks is playing
  "ratings":       { "videoId": "like|dislike|none" },  // RYD-backed
  "logos":         { "channelId": "https://…" },        // channel avatar cache (hundreds of keys)
  "alertSeen":     { "channelId": "videoId" },          // new-upload alert dedupe
  "settings":      { …50 fields… }
}
```

Sizes from a real install: ~46 KB with 297 cached channel logos and one history
entry. That is the point of the design — the file stays small enough to parse on
every launch.

### Ownership

`Library` (`lib/data/library.dart`) is the only writer. It is a `ChangeNotifier`;
pages listen. **No page keeps its own copy** of subscriptions/history/downloads —
that is how the two drifted apart in round 10.

### Versioning and migration

`version: 1`. A reader must tolerate missing keys (every `fromJson` has a
default), so an older file always loads. When the shape changes in a way that
cannot be defaulted: bump `version`, and migrate in `Library.load()`, never in a
widget.

## 3 · Settings — 50 fields, one `copyWith`

`OrinSettings` in `lib/data/models.dart`. Defaults below are what an absent key
means (i.e. what a fresh install or an old file gets).

| Group | Field | Default | Read by |
|---|---|---|---|
| Playback | `maxVideoHeight` | 1080 | `stream_policy.dart` |
| | `audioQuality` | `normal` | `stream_policy.dart` |
| | `codecPreference` | `auto` | `stream_policy.dart` |
| | `videoOutput` | `auto` (`software` on Linux) | `player_engine.dart` |
| | `resizeMode` | `fit` | `player_surface.dart` |
| | `fullscreenOrientation` | `landscape` | `player_surface.dart` |
| | `playbackSpeed` | 1.0 | watch page |
| | `repeatMode` | `off` | `repeat.dart` |
| | `autoplayNext` / `autoplayCountdown` | true / 5 | `autoplay_overlay.dart` |
| | `rememberPositions` | true | watch page |
| | `pauseOnBackground` | true | `player_engine.dart` |
| | `audioOnly` | false | watch page |
| Gestures | `doubleTapSeek` | true | `player_gestures.dart` |
| | `seekStepSeconds` | 10 | `player_gestures.dart` |
| | `holdToSpeedUp` | true | `player_gestures.dart` |
| | `pinchGestures` | true | `player_gestures.dart` |
| | `autoFullscreen` | false | watch page |
| Captions | `defaultCaptionLang` | `''` (off) | `captions.dart` |
| | `captionSize` | `normal` | `captions.dart` |
| SponsorBlock | `skipSponsor` | true | `sponsor_skip.dart` |
| | `sponsorSkipMode` | `auto` | `sponsor_skip.dart` |
| | `sponsorCategories` | see source | `sponsor_skip.dart` |
| Network | `dataSaver` | false | `stream_policy.dart`, `network_guard.dart` |
| Downloads | `downloadsWifiOnly` | true | `download_queue.dart` |
| | `downloadDir` | `''` = OS Downloads | `download_locations.dart` |
| | `downloadVideoHeight` | 0 = use `maxVideoHeight` | `download_quality` |
| | `downloadAudioQuality` | `''` = setting | idem |
| Feeds | `feedHideWatched`, `feedHideShorts`, `feedHideLive` | false | `feed_filters.dart` |
| | `keepSearchHistory` | true | search page |
| Library | `keepWatchHistory` | true | library page / history |
| | `useDeArrow` | false | `orin_api.dart` |
| | `showDislikes` | true | watch page (RYD) |
| Appearance | `themeMode` | `dark` | `ThemeController` |
| | `accent` | `mono` (stored value wins) | `ThemeController` |
| | `reduceMotion` | false | `OrinMotion.reduce` |
| | `sidebarCollapsed`, `sidebarAuto` | false / true | shell |
| | `appIcon` | `default` | `app_icon.dart` (Android only) |
| Reminder | `showReminder` | true | `OrinApp._showReminderOnce` |
| | `reminderLanguage` | `''` = follow the system | `reminder_text.dart` |
| Alerts | `alertOnNewUploads` | true | `subscription_alerts.dart` |
| | `dndStartHour`, `dndEndHour` | −1 / −1 (off) | idem |
| Window | `miniLeft`, `miniTop`, `miniWidth` | −1 / −1 / 0 (unset) | mini player |
| | `startOnLogin` | false | `autostart.dart` |

> Note: `OrinSettings.fromJson` defaults `accent` to `'aurora'`, while every
> install in this sandbox stores `mono` and `Design.md` calls Mono *the* default.
> If you touch either default, make them agree and update this table.

**Every setting must have a consumer.** A field with no read site is a bug (DeArrow
sat dead for four rounds). When adding one: add the field, add its read site, add a
test, add a row here — in the same change.

## 4 · Downloads on disk

```
<download folder>/
  <one flat folder>                ← deliberately not per-channel any more
    "Title [videoId].mp4"
    "Title [videoId].m4a"          ← audio-only downloads
```

- **One folder.** Two rounds ago downloads were filed per uploader
  (`<folder>/<uploader>/<title> [id].mp4`); it made the folder impossible to scan
  and split a channel across a rename. `consolidateChannelFolders()` migrates old
  trees on first run.
- Names are sanitised: a hostile title cannot escape the folder (tested in
  `test/audit_r19_test.dart`, "downloads land in one folder").
- The extension is the container actually written (mp4/m4a/webm).
- The `.json` entry is the index; if a file is deleted outside the app, the entry
  becomes a stale row and must offer **re-download**, not a broken play button.

## 5 · Cookies — the YouTube session

- Stored via `packages/lt_core/lib/src/cookies.dart`; loaded in
  `Session.boot()` → `api.loadCookies()` **before anything resolves**, because the
  cookie jar is what decides whether YouTube treats the machine as a person.
- Import paths: paste a `Cookie:` header, or import from a browser DB found on this
  machine (`browser_cookies.dart`). One implementation, in
  `lib/features/settings/network_actions.dart`, called from both Settings and the
  account popover — a second copy is how they drifted apart before.
- Never log cookies, never write them into `library.json`, never put them in a bug
  report. Settings → Diagnostics must not include them.

## 6 · Backup and restore

`lib/data/library_backup.dart`, format `orin-library` v1, human-readable JSON:

```jsonc
{ "format": "orin-library", "version": 1, "exportedAt": "…",
  "counts": {…}, "subscriptions": […], "history": […], "saved": […],
  "downloads": […], "settings": {…} }
```

- **Merge** (default): add what is missing, keep the newer copy of anything shared.
  It can never lose a subscription.
- **Replace**: wipe and take the backup as gospel — guarded by a confirm in the UI.
- Validation on the way in is mandatory: a truncated file must fail cleanly and
  change nothing (`test/backup_test.dart`).

## 7 · Privacy rules that are data rules

- Nothing leaves the device except requests to YouTube/SponsorBlock/DeArrow/RYD.
- No account, no login, no device id, no analytics, no crash upload.
- History can be switched off (`keepWatchHistory`) and cleared; watch positions are
  only stored when `rememberPositions` is on.
- Diagnostics is a local ring buffer; it is shown in the app, never sent.
