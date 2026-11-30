# Orin Tube — builds

Installable source drops for each round. The code itself lives on `main`; this
branch carries only the zips, so `main` stays source-only.

| Round | Version | File | What it is |
|---|---|---|---|
| **R34** | `0.1.0+34` / `0.1.0-34` | `orin-tube-round34.zip`, `orin-tube-0.1.0-34.x86_64.rpm` | **the `r25` branch built** — R25 restored, then rounds 33–34: background audio, pinch, touch lock, metered quality |
| **R25** | `0.1.0+25` / `0.1.0-25` | `orin-tube-r25.zip`, `orin-tube-0.1.0-25.x86_64.rpm` | **the recovered R25 tree, built** — the sidebar and player you asked for |
| R31 | `0.1.0+31` | `orin-tube-round31.zip`, `orin-tube-0.1.0-31.x86_64.rpm` | the current line |
| 31 | `0.1.0+31` | `orin-tube-round31.zip` | full source, 649 files — **the desktop sidebar restored** |
| 31 | `0.1.0-31` | `orin-tube-0.1.0-31.x86_64.rpm` | Fedora/RHEL/openSUSE x86_64, 14 MB |
| 30 | `0.1.0+30` | `orin-tube-round30.zip` | the player fix (superseded by 31) |
| 30 | `0.1.0-30` | `orin-tube-0.1.0-30.x86_64.rpm` | Fedora/RHEL/openSUSE x86_64, 14 MB |
| 29 | `0.1.0+29` | `orin-tube-round29.zip` | the build fix (superseded by 30) |
| 29 | `0.1.0-29` | `orin-tube-0.1.0-29.x86_64.rpm` | superseded by 30 |

**Install 31.** It has the player fix *and* the round-25 desktop sidebar.

## Round 31 — the desktop sidebar is back

Round 26 folded Subscriptions, History, Saved and Downloads into the Library tab
and cut the rail to four bare words centred in a 900 px column, no hints and no
brand. It is a panel that fills its column again: wordmark at the top, ten rows
each with a hint under the label, dividers, and Collapse to a 74 px icon rail.
`round25-sidebar-reference.png` is the round-25 screenshot it was rebuilt from.

**R25's source is not recoverable** — the repository history begins at the
round-26/27 root commit, and the four-item rail is already in the round-27 zip.
The rebuild is from the screenshots, on top of the current code.

**Install 30, not 29.** 29 compiles but its player puts "Cannot play this video"
over every video on a phone.

```
orin-tube-round30.zip               19056641…  (see below)
orin-tube-0.1.0-30.x86_64.rpm       ba1cdf895707eb0423831d000c557a2149775f982e9c6074f6c84d55423bd705
```

## Round 30 — the player works on a phone again

Stable volume sets mpv's `af` to `dynaudnorm`. Desktop libmpv has that filter; the
libmpv media_kit bundles for Android and iOS do not, so mpv logged
`Option af: dynaudnorm doesn't exist` — and every line on mpv's error stream was
being turned into "Cannot play this video", over a picture that was playing. The
only button on that card re-opened the streams and asked for the same filter
again.

Now: the filter is only requested where it exists, a missing filter is a
Diagnostics line instead of a dead player, the error card can be dismissed, and
the settings say "Desktop only" where levelling cannot work. Full write-up:
`main:docs/round30-player-fix.md`.

## The RPM

```sh
sudo dnf install orin-tube-0.1.0-29.x86_64.rpm     # or: rpm -i, zypper in
orin-tube                                          # installs /usr/bin/orin-tube
```

Installs to `/usr/lib64/orin-tube` with a launcher on PATH, the desktop entry
(`Exec=orin-tube`), the AppStream metainfo and the 256/512 px icons. Requires the
system libmpv (`mpv-libs` on Fedora, `libmpv2` on Debian) — media_kit loads it, so
without it the player is a black rectangle. Built here with clang 19 / GTK 3.24.49
/ rpmbuild 4.20 from the same tree as the zip; the payload was unpacked and
started on a headless X server, and six screens rendered real content before it
was published.

## Round 29 — the build fix

`0.1.0+27` did not compile: `OrinMediaSession.kt` called
`Notification.Action.SEMANTIC_ACTION_PLAY`, a constant that does not exist at any
API level. It is gone (media transport is `PlaybackState`, which the session
already publishes), the notification's action list is built from what exists, and
the small icon is a real silhouette. Round 28's icons and animated splash are
included — `+27` never had them.

```sh
unzip orin-tube-round29.zip -d orin-tube && cd orin-tube
flutter pub get && flutter build apk --release
```

Verified on this tree with `tool/check_kotlin.sh` (kotlinc + `android.jar` API 36),
`tool/check_android_res.py`, `flutter analyze` and the splash/Kotlin guard tests.
The APK itself is not built here — Gradle, R8 and the manifest are yours to run.

Full write-up: `main:docs/round29-build-fix.md`.


---

## R25 recovered (this round)

The R25 tree arrived as `orin-tube-src-r25.txt` (a zip with the wrong extension),
`version: 0.1.0+25`, 3075 entries. It is now committed **verbatim** on the branch
`r25` in this repository — commit `e1704ba` — so it can be diffed against and
restored from rather than remembered.

- `orin-tube-r25.zip` — the tree exactly as supplied
- `orin-tube-0.1.0-25.x86_64.rpm` — built here from that tree: `flutter build linux
  --release` → `packaging/linux/make-bundle.sh` (which writes `build-info`
  `0.1.0+25`, verified inside the payload) → `rpmbuild`. 12 MB, 101 files.
- `r25-home.png`, `r25-settings.png` — the built binary, screenshotted

`tool/smoke-linux.sh` on this build: **SMOKE PASS — every screen painted
content**, including the four click-driven cases (Trends, Library, Settings,
account popover) that fail on the `+31` build. That is worth chasing: on `+31`,
`xdotool` reports the pointer is not over the app window at all.

One line of the spec had to change to build on rpm 4.20: the `0.1.0-24`
changelog entry was dated `Thu Nov 27 2026` and the next entry `Sat Nov 28 2026`,
which newer rpm rejects as out of order. Nothing else was touched.


---

## R34 — the mobile player, built on the recovered R25 base

Branch **`r25`**, commit `805184d`, version `0.1.0+34`. This is the R25 tree with
rounds 33 and 34 on top — **not** the old `0.1.0+31` line, and it does not contain
that line's Library or sidebar work.

    orin-tube-0.1.0-34.x86_64.rpm   12 MB   desktop build, 0.1.0-34
    orin-tube-round34.zip          2.8 MB   the full source tree, 575 files

What is in it:

* **Background audio (Android)** — a `mediaPlayback` foreground service with a
  platform `MediaSession`: media card, lock-screen controls, headset buttons,
  audio focus in all four cases, the unplug-your-headphones pause, and a partial
  wake lock held while playing. The card is posted when the app is backgrounded;
  Android 13's notification permission is asked for then.
* **Pinch** on the picture (out → fullscreen, in → mini player) and **touch lock**.
* **Fullscreen when the phone turns**, off by default.
* **Quality**: 720p ceiling on metered connections, one ordered policy shared by
  the page and the mini player, and an exact pick — 1080p now means 1080p.
* A **stale googlevideo link** is retried with a freshly resolved stream before
  the error card is drawn.
* Desktop: the **system title bar** is the header again, and every thumbnail
  waits in **one grey**.

Verified here: `flutter analyze` clean, 649 tests pass (1 network test fails
identically on untouched R25), Kotlin compiles against `android.jar` 36, Linux
build and smoke pass. **Not verified:** anything that needs a phone.
