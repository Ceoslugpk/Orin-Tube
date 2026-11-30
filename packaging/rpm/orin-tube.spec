Name:           orin-tube
Version:        0.1.0
Release:        34%{?dist}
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

# The startup reminder is translated into the twenty most-spoken languages, and
# Orin ships no fonts — the platform's are used. CJK and Arabic are covered by
# what a desktop already has; Devanagari, Bengali, Telugu and Tamil often are
# not, and a script with no glyphs renders as empty boxes. Recommended rather
# than required: the app is fully usable without them, and on a system that has
# its own Indic fonts these are simply never pulled in.
Recommends:     google-noto-sans-devanagari-fonts
Recommends:     google-noto-sans-bengali-fonts
Recommends:     google-noto-sans-telugu-fonts
Recommends:     google-noto-sans-tamil-fonts
Recommends:     google-noto-sans-arabic-fonts
Recommends:     google-noto-sans-cjk-fonts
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

# The payload has to be the payload this release claims.
#
# This check exists because it was needed: for a dozen releases the RPM was
# built from a %{SOURCE0} tarball that nobody had regenerated, so every RPM
# shipped the same months-old binary while the .deb - which packages the live
# build directory - was current. The result was the worst kind of bug report:
# "I installed it and nothing changed", which is true and looks like a lie.
# make-bundle.sh writes build-info (e.g. `0.1.0+17`) into the bundle, and the
# build stops here if it does not match %%{version}+%%{release}.
BUILDINFO="$(cat bundle/build-info 2>/dev/null || echo '<missing>')"
EXPECTED="%{version}+%{release}"
if [ "$BUILDINFO" != "$EXPECTED" ]; then
  echo "ERROR: bundle is $BUILDINFO, this release is $EXPECTED." >&2
  echo "       The tarball in SOURCES is stale: rerun" >&2
  echo "       packaging/linux/make-bundle.sh %{version}" >&2
  exit 1
fi
echo "bundle build: $BUILDINFO" 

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
* Sun Nov 29 2026 Orin Tube <noreply@orin.dev> - 0.1.0-34
- The mobile player, built on the recovered R25 tree. This release is the
  `r25` branch: round 25 restored verbatim, then round 33 and round 34 on top.
  It is *not* the old 0.1.0+31 line and does not contain its Library or sidebar
  work.
- Background audio (Android). A foreground service of the mediaPlayback type with
  a platform MediaSession: the media card, the lock-screen controls, a headset's
  buttons, audio focus in all four cases (a call pauses, a notification ducks,
  focus back resumes), the pause when headphones are unplugged, and a partial
  wake lock held while playing so a locked screen cannot starve the decoder. The
  card is posted when the app is backgrounded, and Android 13's notification
  permission is asked for at that moment rather than at launch.
- Pinch on the picture: out to go fullscreen, in to drop to the mini player. And
  touch lock, so a phone in a pocket cannot seek twenty minutes or turn the
  volume to nothing.
- Fullscreen when the phone turns (off by default, because a phone held sideways
  to read a feed should not hand over the screen).
- Quality: a 720p ceiling on metered connections, one ordered policy shared by
  the watch page and the mini player, and an exact pick — 1080p in the menu now
  plays 1080p or says it cannot, instead of quietly playing 720p.
- A stale googlevideo link is retried with a freshly resolved stream before the
  error card is drawn, once per surface, with "Reconnecting with a fresh link".
- The desktop title bar is the system's again; the app no longer draws a second
  header under it. One grey placeholder for every thumbnail, and the ring only
  when there is no picture coming.
* Sat Nov 28 2026 Orin Tube <noreply@orin.dev> - 0.1.0-24
- A gentle reminder at startup. The app opens with a short notice — that many
  Muslim scholars hold listening to music to be haram, that this app was built
  with good intentions, and that what you watch is your own choice and
  responsibility — and it is translated into the twenty most-spoken languages.
  · the language is a tab strip, not twenty paragraphs stacked in one scroller:
    each chip is in its own script, the paragraph swaps underneath it, and
    Arabic and Urdu read right to left;
  · "Continue" keeps the notice, "Never show me this again" turns it off and
    remembers that across restarts; Settings · Appearance can switch it back on;
  · the footnote that says where the switch is, is translated too, and the
    package recommends the Noto Indic/Arabic font packages so a script the
    desktop lacks does not render as empty boxes.
- One Library screen. Subscriptions, History, Saved and Downloads used to be two
  screens — a Subscriptions tab of its own and a Library with three tabs — with
  no rule for which one you wanted. They are one screen now, with a section rail
  down the left on a window and a chip strip on a phone; the standalone
  Subscriptions page is gone, and every entry point (rail, History, Downloads,
  Saved, the player's "downloads" jump) lands on the matching section.
- The player chrome, to spec: the bar, the title in the top scrim and the mouse
  pointer all hide together after 2–3 s of stillness, and only while playing;
  paused keeps them. The bar stays put while the pointer is over it, while a menu
  is open, and while the timeline or the volume is being dragged. Leaving the
  player hides it in a quarter of a second rather than two and a half. Hovering
  the timeline grows it and shows a preview card with the frame and the exact
  second; hovering the speaker widens the volume slider from 84 to 124 dp. One
  click on the picture is play/pause and it waits out the double-click window
  first, so a double click is fullscreen and not also a pause.
* Sat Nov 28 2026 Orin Tube <noreply@orin.dev> - 0.1.0-9
- Channel logos are fetched. They were never missing from YouTube's answers:
  every `videoRenderer` ships a `channelThumbnailSupportedRenderers` block
  (19/19 on a live search), every up-next `lockupViewModel` a
  `decoratedAvatarViewModel`, and /next a `videoOwnerRenderer` with the watched
  channel's logo. None of it was parsed, so every card drew a coloured circle
  with a letter in it. Verified live after the change: search 27/27, up-next
  20/20, watch page owner logo, channel page logo and banner.
- Up-next lockups also carry the channel id, which was hard-coded empty, so a
  row could not be traced back to its channel.
- A logo learned anywhere is remembered, keyed by channel id and by name, and
  saved with the library. The subscription feed comes from RSS, which has no
  avatars at all; those rows now show the real logo of a channel seen anywhere
  else, and subscriptions keep the logo they were created with.
- Lockup metadata is read by meaning, not by position. On a channel's own
  Videos tab there is no channel name in the row, so the first text ("14K
  views") was taken as the name and the avatar showed "1".
- YouTube's `/a/default-user` placeholder is treated as "no logo" instead of
  being painted as a generic blue person.
- A channel that answers with an `alertRenderer` ERROR — "This channel does not
  exist." — is now an error with that message, not a blank page that says
  "Nothing in this tab" while showing a default avatar.
- The channel page reads `c4TabbedHeaderRenderer`, which is what a live /browse
  with the Videos tab still returns; the header was only looking for two newer
  shapes, so the avatar came back empty on every channel page.
* Sat Nov 28 2026 Orin Tube <noreply@orin.dev> - 0.1.0-8
- Light mode was a grey wash. It is rebuilt as ink on paper:
  · the accent is re-derived for light surfaces instead of being reused from
    the dark theme. Mono — the default — is now a graphite-to-ink ramp, so a
    primary button is near-black with white on it and every brand-coloured
    icon, tick and progress fill is legible rather than a pastel smear.
  · the page is a cool canvas (`#EDEDF2`) and raised surfaces are opaque white
    paper with a hairline border. Cards used to be a 10 % white film over a
    near-white page, which is a grey smudge with no edge, not a card.
  · no backdrop blur or travelling specular sweep in light mode; both were
    painting a dirty diagonal streak across every panel.
  · body text now clears 4.5:1 on the canvas (it was 4.2:1 at caption sizes),
    and the aurora that lifted the page to near-white is a hint instead.
  · the caption "Try it" sample is painted on the player plate instead of on
    the page, and the accent swatch tick picks its colour from the swatch.
- New tests pin the invariants: contrast of the ink ramp, the accent ramp
  still being a gradient, accents darkened for light, cards opaque, aurora
  quiet.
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
