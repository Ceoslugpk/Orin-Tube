import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:lt_core/lt_core.dart' as core;

import '../design/tokens.dart';
import 'app_dirs.dart';
import 'download_locations.dart';
import 'app_icon.dart';
import 'channel_logos.dart';
import 'download_queue.dart';
import 'library.dart';
import 'orin_api.dart';
import 'playback_queue.dart';

/// Process-wide services, initialised once in `main()` before the first frame.
///
/// Deliberately not a dependency-injection framework: there are two objects, both
/// long-lived, and the widget tree reads them directly. Tests and the headless
/// tools construct `OrinApi` themselves.
class Session {
  // Not `final`: tests (and a future sign-out / profile switch) re-boot the
  // session, and a `late final` would throw on the second assignment.
  static late OrinApi api;
  static late Library library;
  static late DownloadQueue queue;
  static String dataDir = '';
  static bool ready = false;

  static Future<void> boot({
    String? dataOverride,
    core.InnertubeClient? client,
  }) async {
    if (ready) return;
    dataDir = AppDirs.resolve(override: dataOverride);
    final root = Directory(dataDir);
    await root.create(recursive: true);

    // The library has to load before the API is built: the download folder is a
    // setting, and the folder is needed to build the API. The old order put
    // every download in the app's own data directory and ignored the setting.
    library =
        Library(File('${root.path}${Platform.pathSeparator}library.json'));
    await library.load();

    final downloads = Directory(
      DownloadLocations.resolve(
        override: library.settings.downloadDir,
        fallback: '${root.path}${Platform.pathSeparator}downloads',
      ),
    );
    await downloads.create(recursive: true);

    api = OrinApi(client: client, downloadRoot: downloads);
    // Before anything resolves: a signed-in cookie jar is what decides whether
    // YouTube treats this machine as a person.
    api.loadCookies(dataDir: dataDir);

    // Theme is part of the library file, not a separate store: one atomic write,
    // one thing to back up, and the choice travels with the rest of the data.
    final settings = library.settings;
    ThemeController.instance.hydrate(
      mode: settings.themeMode,
      accent: settings.accent,
    );
    ThemeController.instance.onChanged((mode, accent) {
      library.updateSettings(
        library.settings.copyWith(themeMode: mode.name, accent: accent.name),
      );
    });

    // Seed the logo cache from subscriptions (they store their own avatar) and
    // persist anything new with the library, so a row fetched from RSS — which
    // carries no avatars at all — can still show the channel's real logo.
    for (final s in library.subscriptions) {
      ChannelLogos.rememberChannel(s.channelId, s.name, s.avatar);
    }
    ChannelLogos.onChanged = () {
      unawaited(library.saveLogos());
    };

    queue = productionDownloadQueue(api, library);

    // A queue that was mid-transfer when the process died has rows stuck in
    // `running`. Nothing else will ever clear them, so the library would show an
    // item that is downloading forever and never finishes. Re-arm once, here.
    queue.resumeOnLaunch();

    // The playback queue is restored from the same file, then kept in sync by
    // PlaybackQueue itself.
    PlaybackQueue.instance.attach(library);

    // Re-assert the launcher icon. A package update (or a user who cleared the
    // launcher's cache) can leave every alias disabled, which removes the icon
    // from the home screen entirely — the worst failure mode of this feature, and
    // one line to prevent. Fire-and-forget: boot must not wait on a launcher.
    final wantedIcon = library.settings.appIcon;
    if (wantedIcon != 'default') {
      AppIcon.set(wantedIcon);
    }

    ready = true;
    debugPrint('session: data at $dataDir');
  }

  /// Moves the download folder without a restart: the setting is stored, the
  /// directory is created, and the API writes there from the next item on.
  static Future<void> pointDownloadsAt(String path) async {
    await Session.api.setDownloadRoot(
      DownloadLocations.resolve(
        override: path,
        fallback: Session.api.downloadRoot.path,
      ),
    );
  }
}
