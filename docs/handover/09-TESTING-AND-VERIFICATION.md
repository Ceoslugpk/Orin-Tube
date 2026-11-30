# 09 · Testing and verification

The rule this project lives by: **a bug the user can see is a verification gap on
our side.** Tests exist to make that gap smaller, not to make a checkmark.

## 1 · The gate — run all five before you say "done"

```bash
export PATH=/home/user/.cache/flutter/bin:$PATH
export PUB_CACHE=/home/user/.cache/pub

flutter analyze lib                              # must print "No issues found!"
flutter test                                     # whole suite
CMAKE_BUILD_PARALLEL_LEVEL=2 flutter build linux --release
bash tool/smoke-linux.sh                         # real binary, scripted screens
bash tool/check_kotlin.sh                        # the one gate analyze cannot do
```

`tool/selftest.sh` runs the analysable parts in one command. `tool/test.sh` runs
the suite one file at a time (useful when a single suite hangs the runner).

State at round 35 (`b983210`):

```text
flutter analyze lib    → No issues found!
flutter test           → 649 passed · 1 failed
                         (test/live_download_test.dart — needs network; pre-existing)
flutter build linux    → ✓ built
tool/smoke-linux.sh    → SMOKE PASS — every screen painted content
```

`flutter analyze test` is **not** clean (~30 lints, mostly `require_trailing_commas`).
Pre-existing, not a gate.

## 2 · The suite — 68 files, ~650 tests

Grouped by what they protect. A test that pins a *visible* behaviour names the
round it came from; keep that convention.

| Area | Files |
|---|---|
| Player | `player_lifecycle_test`, `player_gestures_test`, `player_surface_test`, `player_menu_test`, `player_recovery_test`, `player_shortcuts` (inside round audits), `mini_player_test`, `mini_player_geometry_test`, `volume` (round audits), `autoplay_overlay_test`, `repeat_test`, `live_edge_test`, `queue` (`playback_queue_test`) |
| Streams & network | `stream_policy_test`, `stream_pick_test`, `stream_recovery_test`, `client_ladder_test`, `bot_wall_test`, `visitor_fallback_test`, `region_test`, `network_status_test`, `cookies_test`, `browser_cookies_test`, `live_visitor_test`, `potoken_test` |
| Content pipeline | `captions_test`, `caption_download_test`, `sponsor_skip_test`, `dearrow_branding_test`, `search_filters_test`, `search_history_test`, `shorts_feed_test`, `feed_filters_test`, `channel_avatar_test` |
| Library & data | `backup_test`, `download_queue_test`, `download_quality_test`, `download_offline_test`, `download_sheet_test`, `download_pill_test`, `history_privacy_test`, `library_rating_test`, `groups_test`, `subscription_import_test`, `subscription_alerts_test`, `feed_filters_test` |
| Design system | `design_invariants_test`, `theme_test`, `skeleton_test`, `placeholder_grey_test`, `video_grid_test`, `header_bar_test`, `window_chrome_test`, `app_icon_test`, `device_popover_test` |
| Shell & UX | `layout_test` (light/dark/night × widths), `app_test`, `mobile_ux_test`, `deep_links_test`, `frame_stats_test`, `updates_test`, `autostart_test` |
| Round audits | `round20_audit_test`, `round21_audit_test`, `round22_audit_test`, `round23_test`, `round24_test`, `audit_r18_test`, `audit_r19_test` |
| Platform | `kotlin_source_test` (Kotlin source checks that need no SDK) |

### Two styles, both intentional

1. **Behavioural** — pump widgets, drive state, assert on what a user would see.
2. **Source-text assertions** — read the file and assert a string, e.g.
   `expect(flat('lib/features/watch/watch_page.dart'), contains('if (fullscreen) Text( title,'))`.
   These exist because the regression was a *structural* one (a widget mounted when
   it should not be). They are legitimate, but **they must be updated when the
   behaviour intentionally changes**, never deleted. Two of them were updated in
   round 35 for exactly that reason (round 23 and round 24 asserted the bugs).

## 3 · What widget tests cannot see

Widget tests do not rasterise. They cannot see:

- a black video texture, a missing SVG asset bit (the padlock of round 35 was an
  undeclared asset — invisible to every test, visible in one screenshot),
- a yellow double underline from an inherited `TextStyle` decoration,
- jank, frame times, or a window that does not resize on fullscreen.

Anything in that list needs the **release** binary under Xvfb, plus an image.

## 4 · The harnesses

| Script | What it proves |
|---|---|
| `tool/smoke-linux.sh` | Starts the release binary under Xvfb, visits screens (`SMOKE=home,watch`), screenshots each, and fails if a screen painted nothing ("SMOKE PASS — every screen painted content"). |
| `tool/shot-chrome.sh` | Screenshots the player **with the control bar visible** — the state a test can never reach. |
| `tool/measure-interaction.sh` | Clicks the theme toggle and the gear in the release binary and reports the timings the app itself measured. |
| `tool/check_kotlin.sh` | Checks the Android sources for the API misuse that `flutter analyze` cannot see (no Android SDK here). |
| `tool/bench_settings.dart` | Settings-page build/raster benchmark. |
| `pot_probe/*.py` | Live probes of which Innertube clients need a PoToken. |

Screenshot recipe used in round 35 (works with no GPU):

```bash
Xvfb :94 -screen 0 1400x900x24 &
DISPLAY=:94 build/linux/x64/release/bundle/orintube &
sleep 2.6 ; for i in $(seq 1 14); do import -window root /tmp/q-$i.png; sleep 0.5; done
```

Two traps: the window only paints ~2.5–3 s after launch under software raster, and
a frame can take 700–900 ms — so a 1.4 s animation is only ever caught in one or
two frames. To photograph a splash, temporarily raise `SplashGate.minimumVisible`
(for example to 9000 ms), shoot, then revert **before** committing.

## 5 · Writing a test for a visible bug

1. Reproduce it in the smallest harness that can show it (function > widget > Xvfb).
2. Assert the *fixed* behaviour, and add a comment naming the round and the user's
   words.
3. If the bug was structural, a source-text assertion is acceptable — say what
   structure must not come back.
4. Run the whole suite, not just the new file: the 220 ms drift window and the
   splash's 1.5 s timer have broken unrelated suites before.
5. If it cannot be tested here, add it to `14-KNOWN-ISSUES.md` instead of pretending.

## 6 · Platform claims and how to hedge them

| Claim | Needs |
|---|---|
| "plays on a phone" | a real device; say `APK_EXIT` and let the user test |
| "fullscreen works" | X11 verified here; **Wayland unverified** |
| "background audio works" | a phone, and honesty about the activity-owned engine |
| "it is fast" | numbers from `measure-interaction.sh`, build and raster separated |

Never write "should work". Write what ran, on what, and what did not run.
