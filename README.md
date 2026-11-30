# Orin Tube — builds

Installable source drops for each round. The code itself lives on `main`; this
branch carries only the zips, so `main` stays source-only.

| Round | Version | File | What it is |
|---|---|---|---|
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
