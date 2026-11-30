Name:           orin-tube
Version:        0.1.0
Release:        31%{?dist}
Summary:        Private, libre YouTube client — no account, no tracking

License:        GPL-3.0-or-later
URL:            https://github.com/orin-tube/orin-tube
# The bundle is built by `flutter build linux --release` and shipped as-is; the
# spec does not run Flutter (an RPM build host has no reason to have a 1.5 GB
# SDK, and a build that needs the network is not a build). Regenerate the tarball
# with packaging/linux/make-bundle.sh.
Source0:        %{name}-%{version}-linux-x64.tar.gz
Source1:        dev.orin.orintube.desktop
Source2:        dev.orin.orintube.metainfo.xml
Source3:        orin-icon-256.png
Source4:        orin-icon-512.png
Source5:        README.md
Source6:        LICENSE

# The payload is a prebuilt Flutter AOT bundle. Stripping libapp.so (the AOT
# snapshot) is not safe, and a debuginfo package for someone else's build is
# noise, so both are switched off.
%global __strip /bin/true
%global debug_package %{nil}
%global __os_install_post %{nil}

ExclusiveArch:  x86_64

# /usr/lib64 is where a 64-bit-only bundle belongs on Fedora/RHEL. Spelled out
# rather than using %%{_libdir}, which on a Debian rpmbuild host expands to
# /usr/lib/x86_64-linux-gnu and would produce a package that installs into the
# wrong tree.
%define bundledir %{_prefix}/lib64/%{name}

# media_kit loads the system libmpv; the plugin links it, so rpmbuild's auto-requires
# will also list libmpv.so.2()(64bit). Stated explicitly because that is the one
# dependency whose absence turns the player into a black rectangle.
Requires:       mpv-libs
# sqlite3 is bundled, not required: the Dart package ships libsqlite3.so as a
# native asset inside the bundle, so the browser-cookie import works on a machine
# with no sqlite runtime installed.

# The Flutter engine's shared library ships inside the bundle, not in a
# ldconfig path, so rpm's auto-requires would otherwise demand a package that
# does not exist and the install would fail with "nothing provides
# libflutter_linux_gtk.so()(64bit)". Declaring the provide makes the package
# self-consistent; nothing outside it links against this soname.
Provides:       libflutter_linux_gtk.so()(64bit)
# GTK 3, GLib, GObject, EGL/GL are picked up automatically from the sonames the
# bundle links; naming them here would only risk going stale.

%description
Orin Tube watches YouTube without a Google account, without ads and without
sending your behaviour anywhere. It reads YouTube the way any other client does —
from the same public Innertube surfaces — and keeps subscriptions, history and
downloads in one local JSON file you can export, edit and restore.

Features: subscriptions with groups and a feed merged by real timestamps;
SponsorBlock skipping with four modes; DeArrow titles; Return YouTube Dislike;
Shorts; live streams with a go-live control; chapters; comments; a download queue
that resumes and honours a metered connection; and a keyboard-first desktop UI.

%prep
# Unpack the bundle into its own directory; there is no source tree to patch.
%setup -q -c -T
mkdir -p bundle
tar xzf %{SOURCE0} -C bundle
cp %{SOURCE5} %{SOURCE6} .

%build
# Nothing to build. The tarball is the output of `flutter build linux --release`;
# see packaging/linux/README.md for the exact command and toolchain versions.

%install
rm -rf %{buildroot}
install -d %{buildroot}%{bundledir}
cp -a bundle/. %{buildroot}%{bundledir}/

# A launcher on PATH rather than a symlink to the binary: the binary resolves its
# data/ and lib/ next to itself, so it must be started through this script, not
# copied out of its directory.
install -d %{buildroot}%{_bindir}
cat > %{buildroot}%{_bindir}/%{name} <<'LAUNCHER'
#!/bin/sh
# Orin Tube launcher. The bundle is relocatable as long as its own directory is
# intact — the binary looks for `lib/` and `data/` beside itself — so this runs
# it in place instead of copying it onto PATH.
BUNDLE="@BUNDLE@"
exec "$BUNDLE/orintube" "$@"
LAUNCHER
# Exactly one placeholder, substituted exactly once. Release 1 had two
# placeholders that both expanded to a path already containing the package name,
# which produced /usr/lib64/orin-tube/orin-tube and a "No such file or directory"
# on every launch.
sed -i "s|@BUNDLE@|%{bundledir}|" %{buildroot}%{_bindir}/%{name}
chmod 0755 %{buildroot}%{_bindir}/%{name}

install -d %{buildroot}%{_datadir}/applications
# The Flatpak entry says `Exec=orintube` because inside a Flatpak that is the
# command; an RPM installs /usr/bin/orin-tube. Rewriting it here keeps one source
# file and stops the app-grid launch from failing on a missing command.
sed 's|^Exec=orintube|Exec=orin-tube|' %{SOURCE1} \
    > %{buildroot}%{_datadir}/applications/dev.orin.orintube.desktop
chmod 0644 %{buildroot}%{_datadir}/applications/dev.orin.orintube.desktop

install -d %{buildroot}%{_datadir}/metainfo
install -m 0644 %{SOURCE2} %{buildroot}%{_datadir}/metainfo/dev.orin.orintube.metainfo.xml

install -d %{buildroot}%{_datadir}/icons/hicolor/256x256/apps
install -m 0644 %{SOURCE3} %{buildroot}%{_datadir}/icons/hicolor/256x256/apps/dev.orin.orintube.png
install -d %{buildroot}%{_datadir}/icons/hicolor/512x512/apps
install -m 0644 %{SOURCE4} %{buildroot}%{_datadir}/icons/hicolor/512x512/apps/dev.orin.orintube.png

%files
%license LICENSE
%doc README.md
%{_bindir}/%{name}
%{bundledir}
%{_datadir}/applications/dev.orin.orintube.desktop
%{_datadir}/metainfo/dev.orin.orintube.metainfo.xml
%{_datadir}/icons/hicolor/256x256/apps/dev.orin.orintube.png
%{_datadir}/icons/hicolor/512x512/apps/dev.orin.orintube.png

%changelog
* Mon Nov 30 2026 Orin Tube <noreply@orin.dev> - 0.1.0-31
- The desktop sidebar is back. Round 26 folded Subscriptions, History, Saved and
  Downloads into the Library tab and cut the rail to four bare words centred in a
  900 px column; the brand moved out of the rail into the page header and every
  hint line was dropped. The rail is again a panel that fills its column: the
  brand at the top, ten rows with a hint under each label (Home/For you,
  History/What you watched, Downloads/Offline, Saved/Watch later, Settings/
  Everything else), dividers between the browse rows and the rest, and Collapse
  to a 74 px icon-only rail. The Library's sections are addressable from the rail
  again, so History, Downloads and Saved each get their own row and the row that
  is lit matches the section on screen. The page header now says the page's name
  on desktop, since the brand is in the rail.

* Mon Nov 30 2026 Orin Tube <noreply@orin.dev> - 0.1.0-30
- The player works on a phone again. Stable volume sets mpv's `af` to
  `dynaudnorm`; desktop libmpv has that filter, the Android and iOS libmpv builds
  media_kit bundles do not, so the request came back as an error-stream line
  ("Option af: dynaudnorm doesn't exist") — and the error handler turned every
  error-stream line into "Cannot play this video", over a picture that was
  playing. The filter is now only requested where it exists, a missing filter is
  a Diagnostics line rather than a dead player, and the card has a way out that
  is not "try another client". No change for this package's libmpv, which has
  the filter: the desktop behaviour is untouched.

* Sun Nov 29 2026 Orin Tube <noreply@orin.dev> - 0.1.0-29
- The Android build compiles again. `0.1.0+27` failed 46 seconds into
  `:app:compileDebugKotlin`: the media notification called
  `setSemanticAction(Notification.Action.SEMANTIC_ACTION_PLAY)`, and that constant
  does not exist at any API level — `Notification.Action` carries the messaging
  semantics (REPLY, MARK_AS_READ, DELETE, MUTE, CALL), never transport. The call
  is gone; transport semantics come from the session's PlaybackState, which was
  already being published. The compact view no longer points at buttons that do
  not exist, and the status-bar icon is a real silhouette instead of the launcher
  disc.
- The brand exists on every platform: one transparent mark, generated by
  `tool/make_icons.py` into the Android legacy/adaptive/monochrome sets, 16 iOS
  icons (opaque — the App Store rejects alpha), the macOS squircle, the Windows
  .ico and the Linux hicolor set. The desktop entries here ship the 256 and 512 px
  renders of it.
- The app has a splash. `main()` used to wait for the library behind a white
  launch window, so a cold start was a white rectangle and then the app. It is now
  the brand background from the first frame, an animated mark, and the boot behind
  it — floored at 900 ms, skipped entirely when the platform asks for reduced
  motion.
- Player: the round-27 spec is implemented — gestures, rotation, the mini player,
  background audio with media controls and audio focus.
- New: `tool/check_kotlin.sh` (compiles the Kotlin against a real `android.jar`),
  `tool/check_android_res.py` (every resource reference), `tool/restore.sh`.

* Sat Nov 28 2026 Orin Tube <noreply@orin.dev> - 0.1.0-7
- Downloads go where downloads go. The folder was the app's own data
  directory, and a `systemTemp` path when no override was given. It is now the
  system Downloads folder (XDG `user-dirs.dirs` on Linux, `%USERPROFILE%\\
  Downloads` on Windows, `~/Downloads` on macOS), changeable in
  Settings · Downloads, with the path shown before you commit to it.
- The download button asks first: a sheet with every video quality the video
  actually offers (with the size of each track) and audio as a separate choice,
  because a 1080p picture with normal audio is a normal thing to want. The
  choice is stored per item, so a queue can hold a 360p podcast and a 1080p film
  at the same time.
- The player chrome is a control bar, not buttons floating on the picture: play,
  rewind/forward, a real volume slider, subtitles, speed (with a sheet), chapters,
  loop, sleep timer, mini player and fullscreen, each with a label and a 36 px
  target. The phone layout keeps the essentials and drops the rest.
- The player surface is measured instead of being left to AspectRatio: on a short
  window it used to shrink its width and sit against the left edge, which is the
  black band down one side of the picture.
- Settings is a two-column layout above 1040 px and a single 760 px column
  below, instead of rows stretched across the whole window.
- The header is a header: the wordmark with a real search field on wide windows,
  and no more "No subscriptions yet" under the app name.

* Sat Nov 28 2026 Orin Tube <noreply@orin.dev> - 0.1.0-6
- Bot wall: the request identity is now first-class.
  · Every player request carries a visitor id; when a mobile client declines to
    issue one (VISIONOS and IOS often do), a WEB-issued one is borrowed, and the
    per-client request is only sent if one of the two exists. Measured on a clean
    network: 1 of 12 videos playable without a visitor id, 12 of 12 with one.
  · The bootstrap fetch accepts the consent cookie (SOCS), so an EU/UK egress IP
    no longer yields an empty scrape.
  · "Bot check" is now decided by the client that saw the status, not by a
    substring search of the trace. A stale client version or a removed video is
    no longer reported as a bot wall, and the message names the identity cause
    instead of sending the user to sign in.
  · Diagnostics: every trace line now says where the visitor id came from
    (visitor=client|web|scrape|none), and a failed resolve logs one line.
  · A resolved answer is re-used for 20 minutes, then fetched again — expired
    CDN URLs were being replayed and read as a bot wall.
- Downloads, offline-complete:
  · thumbnail, chapter list, duration and SponsorBlock ranges are saved with the
    download, so the library renders and the player skips sponsors with no
    network;
  · the offline player applies the same skip mode and chapter list as the watch
    page;
  · a queue interrupted by a kill is re-armed at launch instead of showing an
    item that downloads forever.
- 340 tests pass; analyse clean.

* Sat Nov 28 2026 Orin Tube <noreply@orin.dev> - 0.1.0-5
- One-click sign-in: Settings · Network · Import from browser reads the YouTube
  cookies your own browser already has and saves them as cookies.txt.
  · Firefox (plaintext store) and Chrome/Chromium/Brave/Edge/Vivaldi (AES-128-CBC
    "v10/v11" store, keyring password or the Linux default key).
  · Read-only, offline; only youtube.com/google.com cookies are kept.
  · New dependency: sqlite3 (reads the browser database) and pointycastle
    (decrypts the Chromium store). Both pure client-side.
- Desktop layout, all of it:
  · the sidebar is a 208 dp labelled rail with hover, not an 84 dp phone tab bar
    on its side;
  · the watch page puts title, channel, actions and description under the video,
    with Up next in the sidebar — the sidebar used to hold everything and left
    the area under the player empty;
  · the player had a hard-coded 320 px height ceiling from the phone layout,
    which is why a desktop window showed a small video floating in black. It is
    58%% of the window height now.

* Sat Nov 28 2026 Orin Tube <noreply@orin.dev> - 0.1.0-4
- Bot wall ("Sign in to confirm you're not a bot") is now survivable and
  explainable:
  · the playback ladder is walked twice, and a refused visitor id is discarded
    instead of being reused — a sticky identity was how one refusal turned into
    every later video failing;
  · a cookies.txt exported from a signed-in browser is picked up automatically
    (ORIN_COOKIES, the app data dir, or ~/.config/orin-tube/cookies.txt) and sent
    with every innertube request, which is the fix YouTube itself points at;
  · the failure message now says what to do instead of implying the video is
    broken, and records YouTube's reason rather than a bare LOGIN_REQUIRED.
- Settings gained a Network section: session state, the exact path to save
  cookies.txt at, and a re-check button.
- Desktop watch page: the player is sized from the window height instead of 62%
  of its width (574 → 772 px in a 1180 px window), the action pills wrap instead
  of scrolling out of reach, and "Up next" uses compact 150 dp rows instead of
  390 px cards.

* Sat Nov 28 2026 Orin Tube <noreply@orin.dev> - 0.1.0-3
- Deep links from the command line: `orin-tube orintube://watch?v=ID` (and a
  plain youtube.com URL) now opens that video. `main()` used to ignore argv
  entirely, so the `%U` in the desktop entry silently opened Home — the entry
  was right and the app never read it.
- Responsive video grid: video lists were one full-width column, so on a 1180 px
  window a single thumbnail filled the entire viewport. Now 4 columns at that
  width, 2-3 on a tablet, 1 on a phone.
- Rail labels no longer break mid-word ("Subscription" / "s").
- Settings dropdowns no longer overflow at phone widths (a pre-existing
  `RenderFlex overflowed by 253 pixels` that the layout test had been failing
  on across all three themes).

* Sat Nov 28 2026 Orin Tube <noreply@orin.dev> - 0.1.0-2
- Fix the launcher: release 1 expanded two placeholders into the same path and
  exec'd /usr/lib64/orin-tube/orin-tube/orintube, which does not exist.
- Fix the desktop entry: Exec pointed at `orintube`, but the RPM ships
  /usr/bin/orin-tube, so launching from the app grid would also have failed.
- Verified by installing on a live root and running /usr/bin/orin-tube.

* Sat Nov 28 2026 Orin Tube <noreply@orin.dev> - 0.1.0-1
- First packaged build. Flutter 3.50.1 / Dart 3.14.0, release AOT x86_64.
- Vendored volume_controller stand-in so the app no longer aborts at startup on
  a machine without an ALSA mixer.
