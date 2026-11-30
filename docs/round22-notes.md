# Round 22 — trending searches, a suggestion you can click, a mini player with a transport

Build **0.1.0+22**. Three reported items, plus four defects found while fixing them.

---

## 1. Trending keywords on the search page

**Asked for:** "if we can add some trending keywords if available in api".

**Where the data actually comes from.** It is not in an InnerTube surface:

| source | answer |
|---|---|
| `suggestqueries.google.com/complete/search?q=` (empty query) | `["",[]]` — the suggest API has nothing to say when there is nothing typed |
| `trends.google.com/trends/api/dailytrends?geo=AE` | **404** since the JSON endpoint was retired |
| `trends.google.com/trending/rss?geo=AE` | RSS 2.0, one `<item>` per term — **this is the source** |

So `packages/lt_core/lib/src/trends.dart` is new: `TrendingKeywords.fetch(transport, geo:, locale:, limit:)`,
a hand-written `parse(body, {limit})`, and `_unescape`. No new dependency — this is an RSS document with
one title per item, and pulling in an XML package for twelve titles would be a worse trade than reading them.
`InnertubeClient.trendingKeywords()` exposes it next to `suggestions()`, and `OrinApi.trendingKeywords()`
adds a **per-region, one-hour cache** (the feed changes once a day; opening search ten times costs one request).

Parsing rules that the tests pin down:
* the channel's own `<title>Daily Search Trends</title>` is never a trend;
* `&amp;` / `&apos;` are unescaped (`rock & roll`, `what's trending`);
* duplicate terms are dropped **case-insensitively** (the feed really does repeat a term in two casings);
* an offline start, a blocked feed, or a parse change returns **`[]`** — never an exception, never a spinner.

**UI.** On an empty search page (the landing state, reached with `/` or the Search row) the page now shows a
**Trending searches · <REGION>** plate above the type chips: a wrapped set of term pills, skeleton pills while
the feed is in flight, and no section at all if it never arrives. Tapping a pill fills the field and runs the
search in one click. Once there are results the block removes itself — a landing block that outlives the
landing state is clutter.

The block is a **plate, not frosted glass**, for the same reason the search field above it is: nothing behind it
moves, so a backdrop pass buys nothing — and on this page the glass panel painted a visible seam under the
software renderer (photographed, then removed).

Deliberately not done: the *header* field's dropdown still shows history + completions rather than trending.
YouTube shows trending there too, but that panel only exists while a query is present, and making it appear on
an empty focus would mean a second trending request per focus — say the word and it is a small follow-up.

## 2. The suggestion row that did nothing

**Reported:** "Search Suggestion is not clickable mean when i try to click not searching".

**Cause.** `TextField.onTapOutside` fires on pointer **down**. Pressing a suggestion therefore unfocused the
field, which tore down the panel (an `OverlayPortal` in the header, a `_focused`-gated `Positioned` on the search
page) before the pointer **up** that completes a tap. The row's `onTap` never ran. Hover highlighting worked,
which is exactly why it read as "not clickable" rather than "broken".

**Fix.** The field and its panel now share one tap identity: `groupId: _tapGroup` on the `TextField` and a
`TapRegion(groupId: _tapGroup, …)` around `SearchSuggestPanel`, in both `lib/app/header_bar.dart` and
`lib/features/search/search_page.dart`. A press on a suggestion is inside the field's region, so the field keeps
focus for the duration of the click; a press on real background still unfocuses, so the panel still closes.

Proven live (screenshot 03): type `guzari`, click the row `guzarish song`, and the results for *guzarish song*
are on screen after one click. Also proven in `test/round22_audit_test.dart`.

## 3. The mini player

**Reported:** "Can we enhance mini player controls" — the card was a thumbnail, a play disc, and a close cross.

What it is now:

* **Transport pill** over the picture: previous, play/pause, next — the same three the watch page has.
  Previous/next move the **queue** (`PlaybackQueue.previous`/`next`), not a recommendation list, and they are
  *disabled* rather than removed when the queue has nowhere to go (a button that vanishes makes the pill jump).
* **Swapping video in place.** Pressing next resolves and opens the new video **in the same engine** — the card
  never leaves the screen and no watch page is involved (`lib/data/playback_launcher.dart`, documented as the
  twin of `WatchPage._load`). A failure keeps the old video and says so in a toast.
* **Scrubbable progress bar** with **elapsed and total** on either side: tap to seek, drag to scrub (18 dp hit
  height around a 3 dp line), with tabular figures so the numbers do not jitter. The total falls back to the
  stream info's `durationSeconds` when mpv reports none — the same precedence the watch page uses.
* **Buffering** shows a spinner in place of play/pause (new `PlayerEngine.isBuffering`, fed by mpv's
  `stream.buffering`), instead of a frozen frame that looks like a hang.
* **Close** (×) top-right, **open player** (⤢) at the end of the title row, and the whole picture still opens
  the watch page with one click.

Not added, deliberately: a volume slider and a queue button. The card is 248–320 dp wide; the watch page is one
click away and already has both.

---

## Defects found in this round

1. **The search page ate the first click on everything.** A full-bleed opaque `GestureDetector` unfocused the
   field whenever the panel was open, which meant the first click on a result, a chip, or the tab bar only
   closed the panel. Removed: the field's own `onTapOutside` already closes it on the same pointer-down.
2. **The mini player was invisible when you minimised on Home.** The "nothing is playing" test sat *outside* the
   `AnimatedBuilder`, so this widget — built once at startup, with no engine — never attached a listener, and
   only appeared if something else happened to rebuild the shell (which is why minimising from a search page and
   navigating back showed it, and minimising from Home did not). The test now lives inside the builder.
3. **A closed mini player left a black rectangle over the feed.** `PlaybackHost.engine` outlives the card on
   purpose, so clearing only the metadata left a 16:9 black box with an empty title until restart. The card now
   also requires `host.info != null`.
4. **The test fixture could not have caught item 2 in the suggestion list.** `FakeTransport` matched
   `path.endsWith('/search')` *before* the `complete/search` branch, so every suggestion request was answered
   with a canned **search** response — suggestions were always empty in tests. Reordered; the suggestion tests are
   what caught it.

---

## Verification

* `flutter analyze lib packages` → **No issues found**.
* `flutter test --exclude-tags live` → **508 passed** (was 485; +23: 14 in `round22_audit_test.dart`,
  9 in `mini_player_test.dart`).
* `flutter build linux --release` → clean.
* `SMOKE=all bash tool/smoke-linux.sh` → **SMOKE PASS — every screen painted content**.
* New fixtures: `test/fixtures/trends_ae.xml` — the real AE feed, captured 2026-11-29, trimmed to three items
  (namespaced elements, escaped entities, channel title).

### Screenshots (in `uploads/`)

| file | what it proves |
|---|---|
| `r22-01-trending-search.png` | empty search page, "Trending searches · US" with ten live terms |
| `r22-02-suggestions-list.png` | `guzari` typed, the real completion list |
| `r22-03-suggestion-click-ran-search.png` | one click on `guzarish song` → results for it |
| `r22-04-miniplayer-playing.png` | the card with a live frame, prev/pause/next, ×, progress, title, ⤢, elapsed advancing (1:30 → 1:57 → 3:10) |
| `r22-05-miniplayer-total-and-play.png` | total **5:18** from the stream info, and play/pause working from the card |

### Limits of this evidence — stated plainly

* **No touch device.** Swipe/tap paths are covered by tests only; everything photographed here is mouse.
* **Videos in this sandbox often finish instantly** — there is no audio device, so mpv's clock is not paced the
  way it is on a real machine. That is why some screenshots show a video at `x / x` or `0:00`: the *player*, not
  the card. Where a long video did play (screenshot 04) the clock advanced normally and the bar filled.
* **The picture in the card is black in some shots** (before the first frame decodes, or after the stream ended).
  That is the software renderer's empty texture, and it is the same thing the report's screenshot showed — it is
  not a new regression; when a frame exists, the card shows it (screenshot 04).
* The suggestion panel's glass still shows a **painterly seam under the software renderer** (visible in
  screenshot 02). It is a renderer artefact of this sandbox, not a layout change: the same panel is unchanged
  since round 21 and is fine on a GPU.
