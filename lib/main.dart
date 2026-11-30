import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';

import 'app/orin_app.dart';
import 'app/window_chrome.dart';
import 'data/diagnostics.dart';
import 'features/home/feed_preview_host.dart' show wireFeedPreviews;
import 'data/frame_stats.dart';
import 'data/orin_links.dart';
import 'data/session.dart';

/// Orin Tube.
///
/// Boot order matters: libmpv has to be initialised before any player exists,
/// and the local library has to be loaded before the shell is worth showing.
///
/// What has changed with the splash: only the first half runs before the first
/// frame. `Session.boot` and the rest are slow — a cold disk, a settings file, a
/// library database — and running them in front of `runApp` meant the phone sat
/// on the bare launch window for their duration, with no logo and no motion.
/// They now run behind `SplashGate`, which holds the shell until they finish and
/// cross-fades from an animated mark.
Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  // Before anything else that can throw: an uncaught error should end up on the
  // screen and in Settings → Diagnostics, not in a console nobody reads.
  Diagnostics.install();
  // Slow frames are reported with the thread that missed the budget: a slow
  // build and a slow raster need opposite fixes and there is no way to tell
  // them apart from the outside.
  SlowFrames.install();
  MediaKit.ensureInitialized();

  // A desktop launch can carry a URL (`orin-tube orintube://watch?v=…`, which is
  // what the .desktop file's `%U` produces). Read here, opened after the first
  // frame, so the link lands on top of a built shell instead of racing it.
  runApp(
    OrinApp(
      initialLink: launchLinkFrom(args),
      boot: _boot(),
    ),
  );
}

/// What the splash is waiting for: the library, the feed-preview hooks, the
/// desktop title bar. Its failures are `SplashGate`'s to record and survive —
/// an app that refuses to open because its settings file is corrupt is worse
/// than an app that opens with defaults.
Future<void> _boot() async {
  String? dataDir;
  try {
    final dir = await getApplicationSupportDirectory();
    dataDir = dir.path;
  } catch (_) {
    // Desktop and any platform without the plugin: AppDirs falls back to the
    // XDG/APPDATA location for this user.
    dataDir = null;
  }

  await Session.boot(dataOverride: dataDir);

  // Feed previews borrow the real API and the real player, but only when the
  // setting is on — wiring the hooks costs nothing until a card is pointed at.
  wireFeedPreviews();

  // Desktop only, and non-fatal: a window manager that refuses loses its custom
  // title bar, not the app.
  await installDesktopChrome();
}
