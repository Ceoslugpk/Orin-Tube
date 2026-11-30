# 03 · Codemap

Where things live. One line per file, taken from the file's own doc comment, so
this map can be regenerated: every entry below starts with `///` in the source.

Line counts are approximate and only there to tell a 3,000-line page from a
50-line helper.

## lib/ — 91 files, ~33,400 lines

### `lib/main.dart` (75)
Entry point. Boot order is documented in `02-ARCHITECTURE.md` §2 and is
load-bearing: MediaKit → Session.boot → desktop chrome → system audio → `runApp`.

### `lib/app/` — the shell and window-level concerns

| File | Job |
|---|---|
| `orin_app.dart` | `MaterialApp`: theme listener, `navigatorKey`, deep-link handling, `builder` = window chrome → `MediaQuery(disableAnimations)` → `Material` → `SplashGate` → navigator. Also raises the study notice once per process. |
| `shell.dart` | The four tabs, the ≥ 900 dp rail, the tab lens, the direction-aware page transition, the mini player slot. |
| `splash_screen.dart` | `SplashScreen` (mark → halo → wordmark, one controller, 1400 ms) and `SplashGate` (1500 ms minimum, 320 ms fade, reduce-motion aware). |
| `window_chrome.dart` | Desktop title bar: drag area, minimise/maximise/close, platform capability check. |
| `header_bar.dart` | The one header every page shares (search field, theme toggle, gear, account button). |
| `orin_page_transitions.dart` | One push/pop transition for the whole app. |
| `nav_scope.dart` | What the shell offers a tab page (navigate, set tab, mini-player hooks). |
| `deep_links.dart` | Route a parsed link, ignore what the app does not support. |
| `network_banner.dart` | The single line the app says about connectivity. |
| `alert_runner.dart` | Background new-upload check. |
| `shortcuts_sheet.dart` | Every keyboard shortcut, in one sheet. |
| `typing_guard.dart` | Is a text field focused (shortcuts must stay inert). |

### `lib/data/` — state, I/O and the engine

| File | Job |
|---|---|
| `session.dart` | Process-wide singletons: `boot()`, `dataDir`, `library`, `api`, `ready`. |
| `library.dart` | `library.json` — load/save (atomic), subscriptions, history, downloads, saved, groups, searches, queue, ratings, settings; `ChangeNotifier`. |
| `models.dart` | `Video`, `Subscription`, `HistoryEntry`, `DownloadEntry`, `SavedVideo`, `OrinSettings` (50 fields) and their JSON. |
| `orin_api.dart` | The app-side facade over `lt_core`: streams, feeds, channel, comments, downloads, captions, thumbnails, SponsorBlock, DeArrow, RYD, PoToken, cookie loading. |
| `player_engine.dart` | The single engine: two `Player`s (video-only + audio-only DASH), one `VideoController`, drift correction, seek settle, recovery, completion. |
| `playback_host.dart` | Where playback lives with no watch page on screen; `acquire`/`release`/`adopt`; system audio attach. |
| `playback_launcher.dart` | Start a video in an existing engine with no watch page (card tap, deep link, mini player's next). |
| `playback_queue.dart` | What plays after this video; queue sheet's model. |
| `repeat.dart` | Repeat modes and end-of-video decisions. |
| `stream_policy.dart` | Height/bitrate/codec decision from settings + network, pure. |
| `stream_recovery.dart` | Detects the "stale signed URL" failure and allows exactly one retry. |
| `live_edge.dart` | Live playback: how far behind is "behind". |
| `sponsor_skip.dart` | When to cut a sponsored segment, and when to ask. |
| `captions.dart` | Caption defaults: which track, how big the words. |
| `download_queue.dart` | Byte-moving for one download item. |
| `download_locations.dart` | Where a download goes (setting, fallback, one-folder rule). |
| `network_status.dart` | Online? good enough? |
| `network_guard.dart` | "Is this connection metered?" |
| `browser_cookies.dart` | Import cookies from a browser DB on this machine. |
| `diagnostics.dart` | Error ring buffer + Diagnostics page data. |
| `frame_stats.dart` | Build vs raster accounting (`SlowFrames`). |
| `app_dirs.dart` | Data dir without a plugin (XDG / APPDATA fallbacks). |
| `app_icon.dart` | Android launcher-icon aliases (Android only). |
| `autostart.dart` | "Start when I log in". |
| `background_audio.dart` | Dart side of background audio + media notification. |
| `channel_logos.dart` | Channel avatar cache (one key per channel). |
| `extractor_bridge.dart` | The one place Orin talks to a platform (Kotlin) extractor. |
| `feed_filters.dart` | Which feeds hide what (watched / shorts / live). |
| `library_backup.dart` | Backup/restore of `library.json`. |
| `orin_links.dart` | URL building + deep-link parsing, no UI. |
| `platform_pip.dart` | PiP, and the honest fallback where it is impossible. |
| `player_surface.dart` | Fit mode + the orientation a fullscreen phone turns to. |
| `subscription_alerts.dart` | New-upload alerts, DND hours. |
| `subscription_import.dart` | Import someone's subscription list. |
| `updates.dart` | Version constants (`version`, `build`), release feed check. |

### `lib/design/` — tokens, material, glyphs (no feature logic, no `data/` imports)

| File | Job |
|---|---|
| `tokens.dart` | `OrinColor` (palette facade), `OrinRadius`, `OrinSize`, `OrinSpace`, `OrinMotion`, `OrinType`, `OrinGlassTier`, `OrinShadow`, `ThemeController`. |
| `orin_theme.dart` | `OrinThemeMode` (light/dark/night) × `OrinAccent` (8) → `OrinPalette`, `lerp`. |
| `orin_glass.dart` | The one material: blur + tint + rim + specular sweep, 3 tiers. |
| `orin_mark.dart` | The aperture-play mark as a `CustomPainter` (`glyphOnly`, `glow`), plus `OrinLockup`. |
| `orin_icons.dart` / `orin_icon.dart` | 58 glyph path constants (one per SVG on disk) + the renderer (tinted `srcIn`). |
| `aurora.dart` | Four drifting blobs behind everything, reduce-motion aware. |
| `media_widgets.dart` | `VideoCard`, `VideoThumb`, `ContinueCard`, `SkeletonCard`, `EmptyState`, `ErrorState`. |
| `skeleton.dart` | Skeletons used everywhere (same box as the real card). |
| `orin_overlays.dart` | Toasts and the popover shell (always inside a `Material`). |
| `focus_ring.dart` | Visible keyboard focus for non-Material controls. |

### `lib/features/` — one folder per page

| Folder | Files | Page |
|---|---|---|
| `home/` | `home_page`, `subscriptions_page`, `feed_filter_sheet` | For You, Subscriptions |
| `watch/` | 15 files — `watch_page` (~3,300 lines), `mini_player`, `player_gestures`, `player_chrome_button`, `player_menu`, `player_sheets`, `player_shortcuts`, `volume_control`, `queue_sheet`, `autoplay_overlay`, `download_*`, `related_paging`, `mini_player_geometry` | The player |
| `search/` | `search_page`, `suggestion_panel` | Search + suggestions |
| `channel/` | `channel_page` | Channel with six real tabs |
| `library/` | `library_page` | Subscriptions / history / downloads / saved |
| `playlist/` | `playlist_page` | Playlists (not mixes) |
| `shorts/` | `shorts_page` | Shorts, one per screen |
| `trends/` | `trends_page` | Trends by category and country |
| `settings/` | `settings_page`, `diagnostics_page`, `groups_page`, `device_popover`, `network_actions` | Settings (tabbed), Diagnostics, groups, account popover |
| `reminder/` | `reminder_panel`, `reminder_text` | The first-launch notice, 20 languages |

## packages/lt_core — 13 files, pure Dart, zero dependencies

| File | Job |
|---|---|
| `http.dart` | `HttpTransport` + `IoHttpTransport` (injectable, streamed ranges). |
| `clients.dart` | The playback client ladder as **data**: ANDROID_VR → IOS → ANDROID → WEB. |
| `innertube.dart` | Bootstrap, `/player`, search, channel, comments, continuations, PoToken hooks. |
| `surfaces.dart` | Search filters, playlists, related, channel tabs + paging, descriptions, storyboards, RSS. |
| `models.dart` | `Video`, `StreamInfo`, `ChannelInfo`, `VideoDescription`, `CommentItem`, … |
| `json_paths.dart` | Tolerant path helpers for YouTube's shifting JSON. |
| `search_params.dart` | The `sp=` encoder for filters. |
| `sponsorblock.dart` | SponsorBlock API + category/cut rules. |
| `dearrow.dart` | DeArrow titles/thumbnails. |
| `trends.dart` | Trending endpoints. |
| `download.dart` | Range downloader for video+audio with progress. |
| `cookies.dart` | Cookie jar format + header building. |
| `sha256.dart` | Local checksum (used by backups/artefacts). |

## Platform folders

| Path | What matters |
|---|---|
| `android/app/src/main/kotlin/dev/orin/orintube/` | `MainActivity.kt`, `OrinExtractor.kt` (extractor bridge), `OrinMediaSession.kt` (media notification), `OrinPoToken.kt` (PoToken), `OrinIconAlias.kt` (launcher icon switching). |
| `android/app/src/main/AndroidManifest.xml` | `singleTask`, `configChanges`, PiP, share + `VIEW` filters, one `<activity-alias>` per icon with exactly one enabled. |
| `ios/`, `macos/`, `windows/`, `linux/` | Standard Flutter runners. Linux carries the window title and the `.desktop` icon. |
| `packaging/` | `rpm/orin-tube.spec`, `debian/`, `linux/make-*.sh`, `macos/make-dmg.sh`, `flatpak/`, `fastlane/`, `windows/`. |
| `tool/` | Measurement + smoke + gates (see `09-TESTING-AND-VERIFICATION.md`). |
| `assets/icons/*.svg` | 58 glyphs — **each must be listed in `pubspec.yaml` individually**. |
| `docs/` | Research and round notes; `docs/handover/` is this pack. |

## Regenerating this map

```bash
for f in $(find lib -name '*.dart' | sort); do
  printf '%s :: %s\n' "$f" "$(grep -m1 -E '^/// ' "$f" | sed 's|^/// *||' | cut -c1-110)"
done
```
