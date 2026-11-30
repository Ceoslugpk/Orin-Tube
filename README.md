# Orin Tube — builds

Installable source drops for each round. The code itself lives on `main`; this
branch carries only the zips, so `main` stays source-only.

| Round | Version | File | SHA-256 |
|---|---|---|---|
| 29 | `0.1.0+29` | `orin-tube-round29.zip` | `dc4739ca5899569bd4c388bcc8b2773f90e16a4e453c2d31066c2990e84209ad` |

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
