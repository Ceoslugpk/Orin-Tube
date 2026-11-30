# Round 24 — the reminder, one Library, and the player's manners

Build **24** (`0.1.0+24`). Three asks, all done and tested; 562 tests pass,
`flutter analyze lib packages` is clean, and `SMOKE=all` paints every screen.

---

## A. "A Gentle Reminder" at startup

A modal panel opens with the app: the notice about music, built with good
intentions, and whose choice the content is.

* **Title and body** — "A Gentle Reminder" and the text as supplied, kept as one
  paragraph rather than broken into bullets (it is a notice, not a list).
* **Twenty languages**, and the switcher is a **tab strip**, not twenty stacked
  paragraphs: each chip is written in its own script (English, 中文, हिन्दी,
  Español, Français, العربية, বাংলা, Português, Русский, اردو, Bahasa Indonesia,
  Deutsch, 日本語, Kiswahili, मराठी, తెలుగు, Türkçe, தமிழ், Tiếng Việt, 한국어).
  Picking a chip swaps the title, the body, both buttons **and** the footnote
  underneath; Arabic and Urdu switch the paragraph to right-to-left.
* **Continue** closes it and keeps the language you were reading; **Never show me
  this again** closes it, remembers the language, and sets `showReminder: false`.
  The setting lives in the same JSON file as everything else, so it survives a
  restart.
* **Settings · Appearance → "Show the reminder at startup"** turns it back on,
  and says so in one sentence under the switch. The footnote in the panel points
  there, in the reader's language.
* **Shown once per launch.** One guard per process, so navigating around never
  re-opens it and opening the app again does.
* **Scripts the desktop may lack.** Orin ships no fonts, and a script with no
  glyphs renders as empty boxes — exactly what Hindi and Bengali did on a bare
  Linux box. The panel (and the app's text theme) now name Noto's per-script
  families in `fontFamilyFallback`, and the RPM `Recommends:` the matching
  `google-noto-sans-*-fonts` packages. Verified by installing the fonts and
  photographing the panel in all three of English, Arabic and Korean.

Files: `lib/features/reminder/reminder_text.dart` (20 × title/body/buttons/hint),
`lib/features/reminder/reminder_panel.dart`, `lib/data/models.dart`
(`showReminder`, `reminderLanguage`), `lib/app/orin_app.dart`
(`_showReminderOnce`), `lib/features/settings/settings_page.dart`.

## B. One Library screen

Library was two screens: a Subscriptions tab in the nav rail and a Library page
with History / Saved / Downloads. Which one you wanted had no rule, and the two
looked alike. There is one now.

* Four sections — **Subscriptions, History, Saved, Downloads** — with a section
  rail down the left at ≥ 900 dp and a chip strip below it.
* Each row carries its count, so "do I have anything downloaded?" is answerable
  without opening the section.
* The Subscriptions feed is embedded (`SubscriptionsPage(embedded: true)`) and
  drops its own header: one header per screen, the Library's.
* Every entry point lands on the right section — the rail, History, Downloads,
  Saved, and the player's download jump (`initialTab: 3`).
* The standalone Subscriptions page is gone from the shell; the nav rail gained a
  **Subscriptions** shortcut that opens Library at section 0.

## C. The player's manners

| Ask | Now |
|---|---|
| Bar, title and pointer hide after 2–3 s of stillness | 2 s touch, 2.5 s mouse, 3 s fullscreen — and only while playing |
| Paused keeps the controls | `_scheduleHide` returns early when not playing |
| Controls stay while hovering the bar | bar-level `MouseRegion` parks the timer |
| …while a menu is open | `_menu != null` parks the timer |
| …while the seek bar or volume is dragged | pointer-down/up around the page parks it |
| Leaving the player hides quickly | 250 ms, and not at all while paused |
| One click = play/pause | and it *waits out* the double-click window, so it never fires on a double click |
| Double click = fullscreen | on a mouse; a finger keeps the ±10 s double tap |
| Seek hover: tooltip + thumbnail + it grows | preview card with the frame and the exact second, track 4 → 6 dp, knob 13 → 15 |
| Volume hover expands | slider 84 → 124 dp (extracted to `PlayerVolumeControl` so a widget test can prove it) |

The title is back in the top scrim — it fades with the rest of the chrome, which
is the behaviour asked for this round (round 23 had left it to the page header,
which fullscreen does not have).

---

## New and changed files

```
lib/features/reminder/reminder_text.dart     20 languages, 6 strings each
lib/features/reminder/reminder_panel.dart    the panel, the chip strip, RTL
lib/features/watch/volume_control.dart       PlayerVolumeControl (hover-tested)
lib/features/watch/player_chrome_button.dart PlayerChromeButton (extracted)
lib/features/library/library_page.dart       one screen, four sections
lib/features/home/subscriptions_page.dart    embedded mode, no header
lib/app/shell.dart                           three tabs, Library deep links
lib/app/orin_app.dart                        startup hook
lib/design/tokens.dart                       orinFontFallback
test/round24_test.dart                       32 tests
```

## Tests added (32)

* the 20 languages: complete, unique, RTL where expected, region tags resolve
* the panel: title/body/buttons present, one body on screen at a time, tab
  switching, RTL body, reports the chosen language, fits a phone and a desktop
* persistence: default on, JSON round trip, `copyWith`, Settings switch, startup
  guard, the footnote's Settings group
* one Library: four sections, one header, every section opens in place, the shell
  has no Subscriptions page, the feed is embedded
* the player: the 2–3 s window, paused never hides, menu/hold/hover parking, the
  250 ms exit, the hidden cursor, the title in the scrim, the seek preview and
  its growth, the volume slider's 84 ⇄ 124, one click vs double click

## Verified on the desktop target

10 launch-and-photograph passes on a 1400×900 X server: the reminder in English,
Arabic (RTL) and Korean (remembered from the previous launch), the Library with
its section rail, the Library at compact width with its chips, the seek-bar
preview card naming 31:31, and Settings · Appearance with the switch on and
"build 24" in the footer.
