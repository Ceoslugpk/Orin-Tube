# Orin Tube — builds

Installable source drops for each round. The code itself lives on `main`; this
branch carries only the zips, so `main` stays source-only.

| Round | Version | File | What it is |
|---|---|---|---|
| 29 | `0.1.0+29` | `orin-tube-round29.zip` | full source, 641 files, 16 MB |
| 29 | `0.1.0-29` | `orin-tube-0.1.0-29.x86_64.rpm` | Fedora/RHEL/openSUSE x86_64 package, 14 MB |

```
orin-tube-round29.zip               dc4739ca5899569bd4c388bcc8b2773f90e16a4e453c2d31066c2990e84209ad
orin-tube-0.1.0-29.x86_64.rpm       f776f4dbf591139f44bcb7ffc4e3baa1ec5c9132eb9e16a9c4bdc65c996d8213
```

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
