# Packaging

Every store artefact the app needs, as source. **Nothing here has been built or
signed in this workspace** — there is no Android SDK, no Xcode, no MSVC, no
flatpak-builder and no ISCC in the sandbox, and GitHub Actions is not reachable
from it. What *was* done is written next to each item.

| Target | File | Built here? | Checked how |
|---|---|---|---|
| Android APK / AAB | `.github/workflows/build.yml` (job `android`), `android/key.properties.example` | **No** — no Android SDK | `flutter analyze` plus `tool/check_kotlin.sh`; the signing block is Kotlin-DSL that Gradle parses the same way the rest of the file is parsed |
| Android store listing | `fastlane/metadata/android/en-US/*` | **No** | text only; F-Droid and Play both read this layout |
| Flatpak | `flatpak/dev.orin.orintube.yml`, `.desktop`, `.metainfo.xml`, `.svg` | **No** — no flatpak-builder, no Flutter SDK module | YAML parses; metainfo is valid XML; the `.desktop` keys are the ones `desktop-file-validate` checks |
| Linux tarball / local install | `linux/install-local.sh`, `linux/orintube.desktop` | **No** | `bash -n` |
| Windows installer | `windows/orin.iss` (Inno Setup) | **No** | script reviewed against Inno's directives; every path matches `flutter build windows` output |
| macOS DMG | `macos/make-dmg.sh` | **No** — no Xcode | `bash -n`; the `hdiutil`/`codesign`/`notarytool` calls are the standard ones |
| iOS / TestFlight | — | **No** | nothing to write yet: it needs an Apple team id and a provisioning profile, which are account secrets, not source |

## What is honest to say about each

- **Android.** `android/app/build.gradle.kts` now reads `android/key.properties`
  when it exists and falls back to the debug key when it does not. That means a
  local `flutter build apk --release` works today, and a publishable build is one
  `keytool` run away. The APK has still never been installed on a phone.
- **Flatpak.** The manifest pins Flutter 3.50.1 as a build module and installs
  the bundle into `/app`. The `sha256` is a placeholder on purpose — filling it
  in from a tarball you did not download is worse than leaving it obvious.
- **Windows.** Inno Setup, not MSIX: MSIX wants a certificate and a package
  identity that only exist in a store account. The `.iss` also registers the
  `orintube:` URL scheme, because a Windows build without it cannot receive deep
  links.
- **macOS.** The DMG script signs *before* packing (a bundle signed after its
  disk image is built is unsigned as far as Gatekeeper is concerned) and staples
  the notarisation ticket when `NOTARY_PROFILE` is set.
- **F-Droid.** The fastlane layout is what F-Droid reads; the app also needs to
  be reproducible-build friendly, which is a build-flag question, not a file.
