# Round 33 — three R26 items, put back on R25

The base is the recovered R25 tree (`0.1.0+25`, branch `r25`, commit `e1704ba`).
Nothing here is a rebuild from the current line; each item was checked for in R25
first, found absent, and then implemented.

## 1 · "Failed to open … googlevideo.com" is retried before it is shown

**Not in R25.** R25 surfaces the engine's error string verbatim in the player's
error card, over a black picture, with a manual "Try again". `PlayerEngine.open`
catches the failure and stores it — it never throws — so the watch page cannot
catch it around the `await`, and mpv reports it asynchronously anyway.

What is there now:

* `lib/data/stream_recovery.dart` — `isStaleStreamLink()`: the rule, in one
  place, with the markers that mean *the link* (`googlevideo.com`, `failed to
  open`, `403 forbidden`, `expire=`) and nothing that means *the video* (a
  missing audio filter, no DASH pair, no HLS manifest — re-resolving those
  changes nothing and would hide what happened).
* `WatchPage._retryStaleLink()` — called from the engine listener, so it sees the
  failure the moment it lands. One re-resolve (`Session.api.streams(refresh:
  true)`), a toast ("Reconnecting with a fresh link"), a re-open. One retry: a
  second failure gets the card.
* The error card suppresses the message while a retry is in flight, so the raw
  URL is never painted.
* Adoption now requires a healthy engine (`error == null && !isCompleted`).
  Adopting a failed engine was the other half of this bug: no retry on the page
  could clear a failure that belonged to the engine it inherited.
* `launchInEngine(refresh: true)` and `capForNetwork` in the launcher, so the
  mini player's retry asks for a fresh stream and does not come back at 1080p on
  a link that has been slow all session.
* The mini player retries itself, once per video, instead of showing mpv's raw
  words in its overlay; its own Retry asks for a fresh stream too.

Verified: `flutter analyze` clean; `test/stream_recovery_test.dart` (5 cases,
including the exact string from the report); the app builds and every screen
paints. **Not verified end-to-end**: an actually expired URL cannot be produced
here, so the retry path itself has not been watched working against a live
googlevideo failure.

## 2 · The window manager draws the header

**Not in R25.** R25 hides the system title bar (`TitleBarStyle.hidden`) and
paints its own 36 px strip — dot, "Orin", and three hand-drawn window buttons —
above every route, *under* which each page draws its own header. Two headers, and
the fake one owns the drag region.

Now: `TitleBarStyle.normal` on every desktop platform, `_WindowChrome` no longer
inserts the bar, `DesktopTitleBar` draws nothing (kept so callers compile), the
hand-drawn buttons are deleted, and `hasDesktopWindow()` carries the rule the
plugin call actually needs. `docs/shots/round33-home.png` is the app afterwards:
the window starts with the page header.

Under Xvfb there is no window manager, so no system bar appears in the
screenshot — on a real desktop the bar comes from the desktop. That is the point.

## 3 · One grey placeholder

**Not in R25.** `Video.art` hashes the video id into a hue pair, so an unarrived
feed is a colour chart of unrelated gradients, each with a decorative ring, all
of them about to be replaced by a photograph.

Now: `Video.art` is one neutral gradient (`fillSoft` → `fillMid`) for every card;
the ring appears only when there is genuinely no thumbnail to load, not over one
that is merely late; and the wait is `SkeletonBox`'s shared shimmer in that same
grey instead of a third shade of it.

## Test suite

`flutter test`: **640 pass, 1 fails** —
`test/live_download_test.dart: a real download leaves a usable set of files`,
which is a network test and fails identically on the untouched R25 tree. Not
caused by this round.
