# Round 30 — the player that would not play

Reported from the phone, with a screenshot (`docs/shots/round30-player-error.jpg`):

> Cannot play this video
> audio: Option af: dynaudnorm doesn't exist.
> … and I can't use any player features.

Every control was on screen and none of them did anything, because nothing was
playing. The picture was fine; the app had decided it was not.

## Three links in one chain

**1 · A filter the phone does not have.** `PlayerEngine._applyStableVolume()`
sets mpv's `af` property to `dynaudnorm=f=200:g=15`, the loudness levelling
behind Settings · Stable volume. Desktop libmpv has that filter. The **Android and
iOS libmpv builds media_kit bundles are compiled without the lavfi filter set**,
so mpv does not merely ignore the request — it logs, at error level:

```
Option af: dynaudnorm doesn't exist.
```

**2 · Every mpv error was treated as a dead stream.** `_wire()` listens to
`player.stream.error` and did this:

```dart
_error = '$label: $e';   // label == 'audio' here
```

mpv's error stream is not a list of playback failures; it carries anything logged
at error level. So a cosmetic audio-filter complaint became `_error`, and `_error`
on the watch page draws the full-surface card. The `audio:` prefix in the
screenshot is that `$label`.

**3 · The card had one exit, and it was the wrong one.** "Try another client"
re-resolved the stream, reopened both tracks, and called `_applyStableVolume()`
again — same filter, same complaint, same card. There was no way back to a
picture that was working.

## The fix

- **`audioLevelingAvailable`** — false on Android and iOS, true on Linux, macOS
  and Windows. Where it is false, the filter is never requested: not swallowed,
  not attempted. Attempting it is what poisoned the player.
- **`isHarmlessPlayerError()`** — a filter this build lacks (`Option af: …`,
  `audio filter … not found`, `unknown filter`, `no such filter`,
  `dynaudnorm doesn't exist`) is recorded in Settings · Diagnostics and otherwise
  ignored. It also latches `levelsAvailable` off, so a platform that refuses one
  is not asked again. Everything else stays fatal — a 403, a bot wall and a dead
  URL must still say so, and the test asserts both directions.
- **`dismissError()`** and a "Keep watching" action under the card, shown whenever
  there is a picture behind it. Even a real failure should not trap the user in
  the failure.
- **The UI stops lying.** The player menu says `Desktop only` instead of `On/Off`
  where the filter does not exist, and the settings row says the same in its
  subtitle, so a switch that cannot work is not offered as if it does.

## Verified

| Check | Result |
|---|---|
| `test/player_audio_filter_test.dart` | **5/5** — including the verbatim `"audio: Option af: dynaudnorm doesn't exist."` from the screenshot, and five real failures that must stay fatal |
| `flutter analyze lib` | No issues found |
| `player_menu_test`, `player_surface_test`, `player_status_overlays_test`, `player_gestures_test` | 32 passed |
| `player_lifecycle_test`, `player_recovery_test` | fail to compile — **pre-existing**: they call `PlaybackHost.acquire` and `sidebarCollapsedFor`, which are not in the tree at any recent commit. Part of the 33 stale files, not this change |

**Not claimed:** no APK is built here, and I cannot press play on your phone. The
filter is no longer requested on Android, and if any mpv build still complains
about one, the complaint no longer becomes a dead player — that is what the two
tests pin.

## Version

`0.1.0+30`.
