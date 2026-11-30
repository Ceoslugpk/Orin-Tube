import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';

import 'app/orin_app.dart';
import 'app/window_chrome.dart';
import 'data/diagnostics.dart';
import 'data/frame_stats.dart';
import 'data/orin_links.dart';
import 'data/playback_host.dart';
import 'data/playback_launcher.dart';
import 'data/session.dart';

/// Orin Tube.
///
/// Boot order matters: libmpv has to be initialised before any player exists,
/// and the local library has to be loaded before the first frame so the shell
/// does not flash an empty state and then correct itself.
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

  // Desktop only, and non-fatal: a window manager that refuses loses its custom
  // title bar, not the app.
  await installDesktopChrome();

  // Background audio's two halves, joined once: the system's buttons to the one
  // engine, and the card's next/previous back into the launcher. On a desktop
  // both are no-ops, which is the point of keeping them here rather than in the
  // player.
  final host = PlaybackHost.instance;
  host.attachSystemAudio();
  host.playNextFromCard = (video) async {
    final engine = host.acquire();
    final info = await launchInEngine(engine, video.videoId);
    if (info == null) return;
    host.adopt(engine, info: info, thumbnail: video.thumbnail);
  };

  // A desktop launch can carry a URL (`orin-tube orintube://watch?v=…`, which is
  // what the .desktop file's `%U` produces). Read here, opened after the first
  // frame, so the link lands on top of a built shell instead of racing it.
  runApp(OrinApp(initialLink: launchLinkFrom(args)));
}
