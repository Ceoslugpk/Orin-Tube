# Round 31 — the desktop sidebar, back

## What the report said, and what was true

> You have fucked up everything. Desktop UI looks shit. Recover R25.

Two separate claims, and one of them I have to be plain about.

**R25 cannot be recovered from source, because it is not here.** The git history
on `Ceoslugpk/Orin-Tube` is 88 commits and its **root commit is the round-26/27
era** (`79b98bd`, "Quality: a pure menu policy…"). There is no round-25 tree in
it, no tag, no branch, and no other copy on this machine — the only artefacts
older than R27 are `orin-tube-src-r13/r14.zip`, which predate it by a year's worth
of rounds.

**But the design could be recovered, and it was.** `screenshots/round25/` still
holds four full-window captures of the desktop UI
(`docs/shots/round25-reference-sidebar.png` is one of them), so the sidebar was
not a guess — it was a picture to match.

## What actually changed, and when

The sidebar did not break in rounds 28–30. `docs/shots/round27-rail-home.png` is
the **round-27 build, compiled from `orin-tube-round27.zip` this round**, and it
already shows the four-item rail. So the regression is round 26's "one Library"
work: Subscriptions, History, Saved and Downloads were folded into the Library
tab, the rail was cut to Home / Trends / Subscriptions / Library, every hint line
was dropped, the brand moved out of the rail into the page header, and the rail
became a short column of four words floating in the vertical middle of the window
instead of a panel that fills it.

That is a legitimate design decision to argue about; what is not arguable is that
it left a 900 px column with four items and no sign of where anything else is.

## What round 31 does

`lib/app/shell.dart` — the rail restored to the round-25 shape, wired to the
current app:

| Row | Hint | Goes to |
|---|---|---|
| Home | For you | shell tab |
| Trends | Right now | shell tab |
| Library | Subscriptions, history, offline | shell tab |
| ─ | | |
| Shorts | Vertical feed | `ShortsPage` |
| Subscriptions | Channels you follow | shell tab |
| History | What you watched | Library · History |
| Downloads | Offline | Library · Downloads |
| Saved | Watch later | Library · Saved |
| ─ | | |
| Search | Find anything | `SearchPage` |
| Settings | Everything else | `SettingsPage` |

- **The brand is back at the top of the rail** (mark + "Orin Tube"), which is why
  the header is now the page's own name — "Home" — instead of the app's name. On a
  phone there is no rail, so the lockup stays in the header there.
- **Hints under every label**, 10.5 px `ink3`, the way round 25 had them: a rail
  of bare words asks the reader to guess what "Saved" means.
- **The panel fills the rail** — glass, rounded, inset from the window edge —
  instead of four rows centred in a tall empty column.
- **Collapse** folds it to a 74 px icon-only rail with tooltips, and back.
- **Library sections are addressable from outside.** `librarySectionRequest` /
  `librarySectionShown` in `library_page.dart`: the Library is a tab in an
  `IndexedStack`, mounted once and kept alive, so a constructor argument cannot
  carry "open History" on the second visit. The rail sets the request, the page
  takes it, clears it and publishes which section is on screen — which is also
  what stops "History" staying lit while Saved is showing.

## Verified

| Check | Result |
|---|---|
| `flutter analyze lib` | No issues found |
| `flutter build linux --release` | built |
| `tool/smoke-linux.sh`, home + watch | both render (`docs/shots/round31-rail-home.png`) |
| Round-27 build, same harness | renders, four-item rail — the before picture |

**Not verified:** anything click-driven. Synthetic pointer events do not reach the
Flutter window in this sandbox (documented in `docs/round29-build-fix.md`), so the
Collapse toggle and every rail row are unclicked — they compile and they are plain
`GestureDetector`s over the same pattern the rest of the shell uses.

## Version

`0.1.0+31` / package `0.1.0-31`.
