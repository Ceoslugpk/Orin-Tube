# Building and packaging Orin Tube for Linux

Two things live here: how to produce the bundle from source, and how the RPM is
made from it. Both were actually run — see "What was verified" at the bottom,
which lists exactly what was proven and what was not.

## 0 · One command, in the right order

```bash
packaging/linux/make-release.sh
```

It builds the bundle, stamps it with the `pubspec.yaml` version, makes the tarball,
builds the RPM *and* the .deb, and checksums the installers. Use it.

**Why it exists.** The RPM packages a prebuilt tarball
(`~/rpmbuild/SOURCES/orin-tube-<version>-linux-x64.tar.gz`) while the .deb packages
the live `build/linux/x64/release/bundle` directory. If the tarball is not
regenerated — `make-bundle.sh` is the only step that does it — `rpmbuild` happily
ships whatever was in `SOURCES`, however old. That happened here: for a dozen
releases the RPM carried the same months-old binary while the .deb was current,
and the bug report was "I installed it and nothing changed", which was true.

Three things now make that unshippable:

1. `make-bundle.sh` writes `build-info` (`0.1.0+17`) into the bundle from
   `pubspec.yaml`.
2. The spec's `%prep` compares it with `%{version}+%{release}` and aborts with
   "the tarball in SOURCES is stale".
3. `make-deb.sh` compares it with the `.deb`'s version and aborts the same way.

## 1 · The bundle

```bash
# toolchain (Debian/Ubuntu names; Fedora equivalents in brackets)
sudo apt-get install -y clang cmake ninja-build pkg-config \
     libgtk-3-dev liblzma-dev libstdc++-14-dev libmpv-dev
#                                                    [clang cmake ninja-build
#                                                     gtk3-devel mpv-libs-devel
#                                                     libstdc++-devel lzma-devel]

cd orintube
flutter config --enable-linux-desktop
flutter pub get
flutter build linux --release
# → build/linux/x64/release/bundle/{orintube,lib/,data/}   (~27 MB)
```

`media_kit` needs the **system** libmpv at runtime (`libmpv.so.2`). It is not
bundled: [`libmpv-dev`] for the build, `mpv-libs` (Fedora) / `libmpv2` (Debian)
to run.

On a machine with 2 GB of RAM the AOT compile can be OOM-killed. Two things help,
both used here: `CMAKE_BUILD_PARALLEL_LEVEL=2`, and 3 GB of swap
(`fallocate -l 3G /swapfile && mkswap && swapon`).

## 2 · The RPM

```bash
# one-off: sources into the rpm tree
mkdir -p ~/rpmbuild/{SOURCES,SPECS}
tar czf ~/rpmbuild/SOURCES/orin-tube-0.1.0-linux-x64.tar.gz \
    -C orintube/build/linux/x64/release/bundle .
cp orintube/packaging/rpm/orin-tube.spec ~/rpmbuild/SPECS/
cp orintube/packaging/rpm/{dev.orin.orintube.desktop,dev.orin.orintube.metainfo.xml,orin-icon-256.png,orin-icon-512.png} \
   ~/rpmbuild/SOURCES/
cp orintube/{README.md,LICENSE} ~/rpmbuild/SOURCES/

rpmbuild -bb --define "_topdir $HOME/rpmbuild" ~/rpmbuild/SPECS/orin-tube.spec
# → ~/rpmbuild/RPMS/x86_64/orin-tube-0.1.0-9.x86_64.rpm
```

Install with `sudo dnf install ./orin-tube-0.1.0-9.x86_64.rpm`, then `orin-tube`,
or find it in the app grid as **Orin Tube**.

Debian/Ubuntu the same way, from the same bundle:

```bash
packaging/linux/make-deb.sh            # → release/orin-tube_0.1.0-9_amd64.deb
sudo apt install ./orin-tube_0.1.0-9_amd64.deb
```

The `.deb` differs from the `.rpm` in exactly three ways, all forced by the
platform: the payload lives in `/usr/lib/orin-tube` (Debian has no `/usr/lib64`),
the dependency names are the t64 alternatives (`libgtk-3-0t64 | libgtk-3-0`)
because Debian 13 and Ubuntu 24.04 renamed them while Debian 12 kept the old
names, and the postinst refreshes the desktop and icon caches.

### What the package installs

| Path | Why |
|---|---|
| `/usr/lib64/orin-tube/` | the whole Flutter bundle: the binary, `lib/`, `data/flutter_assets/`. The binary resolves both from its own directory, so it must stay together |
| `/usr/bin/orin-tube` | a two-line launcher that execs the bundle in place; never copy the binary out of its directory |
| `/usr/share/applications/dev.orin.orintube.desktop` | app-grid entry, `x-scheme-handler/orintube` for `orintube://watch?v=…` |
| `/usr/share/metainfo/dev.orin.orintube.metainfo.xml` | AppStream data (same file the Flatpak uses) |
| `/usr/share/icons/hicolor/{256x256,512x512}/apps/dev.orin.orintube.png` | icon |
| `/usr/share/licenses/orin-tube-0.1.0/LICENSE` | GPL-3.0-or-later |

### Packaging details that are easy to get wrong

- **`Provides: libflutter_linux_gtk.so()(64bit)`.** The Flutter engine library
  ships inside the bundle instead of a ldconfig path, so rpm's auto-requires
  would otherwise demand a provider that no package supplies and every install
  would fail with `nothing provides libflutter_linux_gtk.so()(64bit)`. Declaring
  the provide is what makes the package self-consistent.
- **`Requires: mpv-libs`** is stated by hand *and* appears as
  `libmpv.so.2()(64bit)` from the sonames. Both are kept: the soname is what
  rpm checks, the name is what a person reads when the install fails.
- **`%global __strip /bin/true` and no debuginfo.** Stripping `libapp.so` — the
  AOT snapshot — is not safe, and a debuginfo package for a build made elsewhere
  is noise.
- **`/usr/lib64`, spelled out** rather than `%{_libdir}`: on a Debian rpmbuild
  host `%{_libdir}` is `/usr/lib/x86_64-linux-gnu`, which would install into the
  wrong tree while looking correct in the spec.

## 3 · The smoke harness

`tool/smoke-linux.sh` boots the real binary on a private `Xvfb` display, waits for
the window to map, walks the screens, and fails if a screen is blank or uniform.
It exists because of a specific blind spot: `flutter test` runs widget tests in a
headless binding where a page can render *nothing* and still pass — no exception,
no overflow, an empty charcoal rectangle. That looks like success to the suite and
like a broken app to a person.

```bash
tool/smoke-linux.sh                                   # the dev bundle
BIN=/usr/bin/orin-tube tool/smoke-linux.sh            # the installed launcher
BUNDLE=/usr/lib64/orin-tube tool/smoke-linux.sh       # the installed payload
SMOKE=watch,settings tool/smoke-linux.sh              # some cases only
```

Nine cases: `home`, `watch` (opened from a `youtube.com/watch?v=…` argument, so it
also tests argv deep links), `search`, `channel`, `playlist`, `shorts`, and three
that click for real — `nav-trends`, `nav-library`, `settings` — moving the pointer
with XTEST and asserting the frame actually changed afterwards.

Three checks per case, and each one caught something:

| Check | What it caught the first time it ran |
|---|---|
| process alive + window mapped | nothing yet; it is the baseline |
| frame is not flat (greyscale stddev ≥ 0.02) | nothing yet; a rendered page sits around 0.15–0.28 |
| **clicks changed the frame** (RMSE > 0.01) | the harness's own bug: `xdotool click --window` sends an `XSendEvent`, GTK never delivers it, and the run photographed a screen it had never clicked. Uses XTEST now |
| log has no `abort`/`segmentation`/`Fatal` | guards the class of bug that shipped once already (the ALSA `volume_controller` abort) |

What it found in the app, on the first honest run, with every unit test green:

1. **Every video list was one full-width column.** On a 1180 px window a single
   thumbnail filled the entire viewport, so Home showed exactly one video and the
   rest of the feed was below the fold. `VideoCard` was already grid-shaped — the
   bug was purely the layout — so this became `VideoGrid` (`lib/design/
   media_widgets.dart`): 4 columns at 1180 px, 2–3 on a tablet, 1 on a phone,
   unit-tested in `test/video_grid_test.dart`.
2. **The rail label broke mid-word** — "Subscription" / "s", because 13 characters
   at 8.5 px do not fit a 60 dp tile and nothing said `maxLines: 1`. Now the tile
   is 68 dp and the label scales down rather than wrapping, so a longer label
   added later cannot break the rail again.
3. It also confirmed the pre-existing `settings` overflow (see below) on a real
   window, not just in the layout test.

Deterministic limits, stated so nobody over-trusts it: no window manager, no GPU
(`media_kit` reports `Using H/W rendering`, then `Failed to open VDPAU backend`,
so the player surface stays a flat blue rectangle — the app is fine, Xvfb has no
hardware decoder), and it needs the network for the pages to fill.

## 4 · What was verified (2026-11-28)

Run in a Debian 13 container with Flutter 3.50.1 / Dart 3.14.0, clang 19,
CMake 3.31.6, ninja 1.12.1, GTK 3.24.49, libmpv 2.5.0, rpm 4.20.1.

| Check | Result |
|---|---|
| `flutter build linux --release` | **built** — 27 MB bundle, ELF x86-64 PIE, 243 shared-library dependencies resolved, 0 missing |
| Launches under `Xvfb` (software GL, Impeller GLES) | **yes** — engine initialised, session booted (`~/.local/share/dev.orin.orintube`), frames rendered |
| Screenshot of the running window | `screenshots/orin-linux.png` — real trending thumbnail loaded over the network |
| `rpmbuild -bb` | **built**, 94 files, 28 MB installed size |
| `rpm -K` payload digest | `digests OK` |
| Auto-requires captured | `libmpv.so.2`, `libgtk-3.so.0`, `libgdk-3.so.0`, `libepoxy.so.0`, `libwayland-*`, glibc symbol versions |
| Installed into a fake root (`rpm --root`) | **installed**, `rpm -q` lists it, file digests verify clean |
| The **installed** copy launched (release 1) | **yes** — `screenshots/orin-rpm-installed.png`, different live video, so it is not a cached frame |
| `/usr/bin/orin-tube` launcher, release 2, installed on a **live root** | **yes** — `screenshots/orin-rpm2-launcher.png`; the process shows as `/usr/lib64/orin-tube/orintube` |
| `desktop-file-validate` on the installed entry | OK (one hint: two main categories) |
| **All 9 smoke cases against `/usr/bin/orin-tube`, release 3, live root** | **pass** — `SMOKE PASS`, shots in `screenshots/smoke-rpm3/` |
| Deep link from the command line, release 3 | **yes** — `/usr/bin/orin-tube https://www.youtube.com/watch?v=dQw4w9WgXcQ` opened the watch page for that video (`screenshots/smoke-rpm3/watch.png`) |
| Clicking through the UI, release 3 | **yes** — Trends and Library reached by clicking the rail, Settings by clicking the gear |
| All 9 smoke cases against `/usr/bin/orin-tube`, release 4 | **pass** — `SMOKE PASS`, shots in `screenshots/smoke-rpm4/` |
| Bot wall, release 4 | **partly** — the retry round and the cookie jar are unit-tested (`test/bot_wall_test.dart`, `test/cookies_test.dart`), but a *signed-in* jar could not be tested here: that needs the user's own cookies.txt |
| All 9 smoke cases against `/usr/bin/orin-tube`, release 5 | **pass** — `SMOKE PASS`, shots in `screenshots/smoke-rpm5/` |
| Browser cookie import, release 5 | **tested against real formats** — a SQLite database with Firefox's `moz_cookies` schema, one with Chromium's `cookies` schema holding an AES-128-CBC blob; the written file is read back through the loader the app uses (`test/browser_cookies_test.dart`) |
| `libsqlite3.so` | **bundled** as a native asset in the package — no sqlite runtime needed on the target |
| All 9 smoke cases against `/usr/bin/orin-tube`, release 6 | **pass** — `SMOKE PASS`, shots in `screenshots/smoke-rpm6/` |
| The bot wall, measured instead of guessed (release 6) | **12/12 videos resolve anonymously**, no account and no cookie: 1/12 with no visitor id, 12/12 with one. Raw probes in `pot_probe/`, live run of the real resolve path in `test/live_visitor_test.dart` (tag `live`). Analysis in `docs/ANON-YOUTUBE.md` |
| Client-identity changes do not move the wall | **confirmed** — four client shapes (our visionOS identity, yt-dlp's, user-agent only, device ids only) produced identical outcomes on the same six videos |
| `.deb` build, release 6 | **built** — `dpkg-deb`, 9.2 MB, 96 files, `/usr/lib/orin-tube` payload + launcher |
| `.deb` installed on a live root | **yes** — `dpkg -i`, dependencies resolved by dpkg itself (no `--force-depends`), status `install ok installed`, menu and icon caches refreshed by the triggers |
| All 9 smoke cases against `/usr/bin/orin-tube` from the `.deb`, release 6 | **pass** — `SMOKE PASS`, shots in `screenshots/smoke-deb6/` |
| Channel logos (release 9) | **live, against YouTube**: search 27/27 rows carried a logo, up-next 20/20, the watch page's owner block and the channel page's avatar and banner — after the parsers that read them were added. `test/channel_avatar_test.dart` covers the parsers, the cache and the error answers |
| All 9 smoke cases against `/usr/bin/orin-tube`, release 9 | **pass** — `SMOKE PASS`, shots in `screenshots/smoke-r9/`; the channel page renders header, tabs and grid |
| All 9 smoke cases against `/usr/bin/orin-tube`, release 8, **light mode** | **pass** — `SMOKE PASS`, shots in `screenshots/light-r8/` |
| Light-mode palette (release 8) | **unit-tested, not eyeballed only** — `test/theme_test.dart` asserts body text ≥ 4.5:1 on the canvas, the mono accent ≥ 7:1 on white and still a gradient, colour accents darkened for light, card fills opaque, aurora under 10 % |
| Dark mode after the light-mode rewrite (release 8) | 9/9 smoke still pass, shots in `screenshots/dark-r8/` — dark keeps its frosted glass and specular sweep, which light mode no longer uses |
| All 9 smoke cases against `/usr/bin/orin-tube`, release 7 | **pass** — `SMOKE PASS`, shots in `screenshots/smoke-rpm7/` |
| The player chrome, photographed (release 7) | `tool/shot-chrome.sh` parks the pointer over the video so the auto-hiding chrome is in the picture — `screenshots/chrome-rpm7.png` |
| Downloads folder (release 7) | **the system folder, not the app's** — `~/Downloads` on Linux via XDG `user-dirs.dirs`, `%USERPROFILE%\\Downloads` on Windows, `~/Downloads` on macOS; unit-tested with an injected environment, shown in Settings · Downloads with a Change action |
| Download quality sheet (release 7) | **rendered in tests** — every height the video offers with its own size, audio as a separate row, and the chosen pair reaches the transfer (`test/download_sheet_test.dart`, `test/download_quality_test.dart`) |
| `.deb`, release 7 | **installed on a live root** (`dpkg -i`, `0.1.0-7`), launcher smoke pass in `screenshots/smoke-deb7/` |
| Downloads, offline completeness (release 6) | **verified live** — `test/live_download_test.dart` resolved a video, pulled 309 KB of video and 309 KB of audio, saved a 10.7 KB thumbnail to disk, and re-read it from disk on the second call; chapters, sponsors, duration and picture survive a restart (`test/download_offline_test.dart`) |

### Found and fixed during this build

**Release 1 shipped a broken launcher, and my verification missed it.** The
launcher template had two placeholders that both expanded to a path already
containing the package name, so it exec'd
`/usr/lib64/orin-tube/orin-tube/orintube` — a path that does not exist. Every
launch failed with `No such file or directory`, and the app-grid entry pointed at
`orintube`, a command the RPM does not install. I had tested the *payload* by
running the binary directly and never ran the launcher or the desktop entry,
which is exactly the gap that produced the report. Release 2 fixes both (one
`@BUNDLE@` placeholder; `Exec=orin-tube`), and the verification row above now
runs `/usr/bin/orin-tube` on a live root rather than a fake one.


**The layout test had been failing, for every theme at every phone width.**
`settings` overflowed a `RenderFlex` by 253 px at 430 dp: a `DropdownButton`
inside a `Flexible` still lays its inner `Row` out with `mainAxisSize: min`, so it
ignores the ceiling it is given and overflows anyway — the comment above it said
the label would truncate, and it did not. `isExpanded: true` plus an ellipsis on
the items is what actually truncates. Fixed in release 3; `flutter test
test/layout_test.dart` is green again.

**The app aborted at startup on any machine without an ALSA mixer.** The crash
was not in Orin: `volume_controller` (a transitive dependency of
`media_kit_video`) throws `std::runtime_error` from `AudioController::open_mixer`
*inside its GObject constructor*, so the process dies before Dart's `main` runs
and no Dart-side try/catch could ever see it. Containers, VMs without a sound
card, and headless sessions all hit it. A backtrace pinned it
(`volume_controller_plugin_init → AudioController::AudioController →
AudioController::open_mixer`).

Orin draws its own player chrome and drives volume through libmpv, so it never
used that plugin. The fix is `packages/volume_controller/`: a Dart-only package
with the same API and **no platform implementations**, wired in through
`dependency_overrides`. The native library is no longer compiled or registered.

### Not verified

- **The `.deb` was installed on a Debian 13 container, not on Ubuntu.** The t64
  alternatives in `Depends:` are there for that reason, but an Ubuntu install has
  not been run.
- **No installation on a real Fedora/RHEL system.** The fake-root install proves
  the package structure and payload; it does not prove that Fedora's `gtk3` and
  `mpv-libs` satisfy every soname. The requires were generated from the actual
  binaries, so they should.
- **No dependency resolution against a real repository** — the fake root has no
  other packages, so the install used `--nodeps`.
- **No audio playback tested.** The container has no sound card; everything above
  ran with a null ALSA device.
- **No video decoded under Xvfb.** `media_kit` reports `Using H/W rendering` and
  then fails to open a VDPAU backend, so the player surface is a flat placeholder
  in every screenshot. Anything that depends on a real decoded frame — the
  picture's own aspect, how a 4:3 video sits inside the 16:9 surface — has *not*
  been seen here; the surface geometry is asserted in layout tests instead.
- **A bot wall has never been reproduced on the user's machine.** Release 6
  fixes the three ways a request can leave without a visitor id, but the failure
  reported from real use happened on an earlier build and from a network this
  container does not share. The trace now records `visitor=…` on every attempt,
  so the next occurrence is identifiable from the error text alone.
- **No window manager.** Xvfb has none, so window-manager integration
  (maximise, tiling, `window_manager`'s WM hints) is untested; the custom title
  bar drew correctly because Orin draws it itself.
- **Package is unsigned.** `rpm --checksig` says `digests OK`, not `signatures OK`.
  Sign it with your own key before shipping it to anyone.
