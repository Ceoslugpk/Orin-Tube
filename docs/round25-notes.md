# Round 25 — the mini player, the network, and the desktop

Build **25** (`0.1.0+25`). Three groups of work: a desktop mini player that
behaves like a floating player rather than a second window; network states the
app can name honestly; and the system integration a desktop app is expected to
have (alerts, protocol links, start on login).

---

## 1. Desktop mini player

**Enter and exit.** Three ways in: the mini-player button in the player, the `I`
key from the player or the shell, and the back button — which is what people
actually press, and which every player they have used turns into a mini player.
Leaving the page does **not** stop playback: the watch page adopts the live
engine into `PlaybackHost` and the page pops, so the same mpv instance keeps
playing (no re-resolve, no rebuffer, no restart). `X` on the card stops and
removes it. `Esc` does not: it is the player's back, which minimises.

**Expand** pushes the watch page with `initialFullscreen` and the engine's
current position. The page sees a live engine for the same `videoId` and adopts
it (`_adoptRunning`) instead of resolving a stream, so expanding is a widget swap
at the same timestamp.

**Placement** is pure arithmetic in `lib/features/watch/mini_player_geometry.dart`
— no window, no video, no pointer:

| Rule | Value / function |
|---|---|
| width range | `miniMinWidth` 220 … `miniMaxWidth` 520 |
| default | `miniDefaultWidth` 340, bottom-right, `miniMargin` 16 |
| height | `miniHeightFor(w) = w * 9 / 16 + 58` (16:9 picture + caption strip) |
| snap | `snapMiniOffset` — corners and edges within `miniSnapDistance` 64, else stay |
| resize | `resizeMiniRect` — bottom-left grip, aspect locked, opposite corner pinned |
| window shrink | `clampMiniRect` — always fully on screen |
| restore | `miniRestoredRect` — remembered rect, or the default corner; a rect from a bigger display is pulled back on screen |

Position and size are written into `OrinSettings` (`miniLeft`, `miniTop`,
`miniWidth`) on drag/resize release, so they survive videos, tabs and restarts.
`bottomInset` keeps the card above the phone tab bar and the offline banner.

**Controls** are hidden until hover, with a 2 dp progress line that never hides
(and `position / total`, with `--:--` when the length is genuinely unknown).
Clicking the picture toggles play/pause; a press that travels further than
`miniDragSlop` 5 moves the window instead. Buttons sit on their own glass pills
with white glyphs, because the surface under them is a video.

**States.** A finished video shows replay / next / "open the player", with the
autoplay countdown when the queue has a next. Buffering shows a spinner, an
engine error shows a message with Retry (re-opens the same video in the same
engine). Autoplay-next and the title follow the queue.

**The card is opaque.** The glass tier blurs what is *behind* it, which over a
floating video is the page underneath — a blurred copy of the feed was being
painted over the picture. The picture area now has a solid backing; the glass
stays on the chrome.

## 2. Network

* `NetworkStatus` (singleton, `ChangeNotifier`, injectable probe) has three
  states: online, slow, offline. A failure is only "offline" when it *looks* like
  one — socket, timeout, DNS. An HTTP status means the request arrived, so a 403
  is YouTube's answer, not a dead connection; that distinction is what stops the
  app telling you to check your Wi-Fi about a removed video.
* Offline starts a 15 s probe (HEAD `youtube.com/generate_204`) and the banner
  says so, with Retry. When the probe succeeds the banner says "Back online" once
  and leaves.
* Slow = two resolution round-trips over 900 ms, cleared by three fast ones. On a
  slow link the quality cap drops to 480p (`capForNetwork`) unless the user's own
  cap is lower, and the scrub row grows a buffer-health chip: `bufferHealthLabel`
  is silent above 12 s ahead (20 s when slow), names the seconds below that, and
  says `Waiting for data` at zero.

## 3. System integration

* **New-upload alerts.** `UploadAlertService` checks subscriptions every ten
  minutes and once eight seconds after launch. Per-channel switch on the channel
  page (`Subscription.alerts`), a global switch and quiet hours with overnight
  wrap in Settings · Feed · Notifications (`inQuietHours`, `alertsAllowed`), and
  a "send a test notification" row so a desktop that shows nothing can be told
  apart from an app that sends nothing.
* **A first pass seeds silently.** A channel never seen before has its whole back
  catalogue marked as seen and nothing is announced — the alternative is forty
  notifications on the first launch. The ledger is persisted in `library.json`,
  so an upload that landed while the app was closed is still new when it opens.
  A channel whose fetch failed is *not* marked, so it can still tell you later.
* **Protocol links.** `orintube://`, `youtube.com` and `youtu.be` links parse into
  watch/shorts/channel/playlist targets and open in the app; the `.desktop` file
  registers `x-scheme-handler/orintube`, `x-scheme-handler/youtube` and
  `application/x-youtube-link`. Claiming `https` is deliberately left to the user:
  it would take every link in the browser.
* **Start on login** writes `~/.config/autostart/dev.orin.orintube.desktop` and
  nothing else. **Off by default**; turning it off deletes the file; at every
  launch the switch is reconciled against the file, so a hand-deleted entry does
  not leave a switch that lies.

---

## Verified

* `flutter analyze lib` — clean
* `flutter test --exclude-tags live` — **631 tests pass** (69 new)
* `tool/smoke-linux.sh` — PASS, all ten cases painted content
* Live on a 1400×900 X server: the card appears bottom-right with the frame,
  title and clock; playback continues across the page → card transition
  (0:45 → 1:30 observed); the finished overlay with replay; Settings · System and
  Settings · Feed · Notifications render without overflow.

### New tests

| File | Covers |
|---|---|
| `test/mini_player_geometry_test.dart` | default corner, insets, width clamps, corner/edge snap vs. the slop, clamp after a window shrink, aspect-locked resize with a pinned corner, restore + off-screen recovery |
| `test/network_status_test.dart` | socket/DNS/timeout vs. HTTP status, offline → online, slow after two samples and cleared by three, `capForNetwork`, buffer-health thresholds and wording |
| `test/subscription_alerts_test.dart` | quiet hours (day and overnight), the three switches, silent seeding, a new upload announced once, a failed fetch not marking anything, `due` spacing, notification text |
| `test/autostart_test.dart` | the desktop entry written/removed/read back, missing directory created, defaults off, JSON round trip of the new settings and `Subscription.alerts`, old files still loading |

## Known limits

* **Headless capture and the video texture.** In this sandbox (Xvfb, no window
  manager, llvmpipe software GL) the frame pipeline stalls a moment after the
  card starts painting a live mpv texture — the last composited frame stays on
  screen and pointer/keyboard events no longer produce new frames. Every
  behaviour tested above was verified before that point, and by widget tests
  afterwards; it does not reproduce on the real X session the app was smoke
  tested on. Recorded rather than papered over.
* A separate always-on-top window is not used: the card lives inside the main
  window, so "restore to the right display" reduces to "stay on screen", which
  `clampMiniRect` guarantees on any window resize.
* Global shortcuts outside the app window need a portal (`org.freedesktop.portal.GlobalShortcuts`),
  which is not wired up; the `I` key works whenever the app has focus, which on a
  desktop is when the mini player can be seen.
