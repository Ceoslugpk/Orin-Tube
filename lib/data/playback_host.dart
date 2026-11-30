import 'package:flutter/foundation.dart';
import 'package:lt_core/lt_core.dart' as core;

import 'player_engine.dart';

/// Where playback lives when no watch page is on screen.
///
/// The player is two libmpv instances that do not care which widget renders
/// their video, so leaving the watch page does not have to mean stopping. When
/// the user "minimises" — PiP on Android, the mini player everywhere else — the
/// watch page hands its [PlayerEngine] over to this singleton and pops. The shell
/// then paints the same `VideoController` in a small card, and picking the card
/// back up re-opens the watch page.
///
/// Nothing else in the app owns an engine, so there is at most one entry here.
class PlaybackHost extends ChangeNotifier {
  PlaybackHost._();

  static final PlaybackHost instance = PlaybackHost._();

  PlayerEngine? _engine;
  core.StreamInfo? _info;
  String _thumbnail = '';

  PlayerEngine? get engine => _engine;
  core.StreamInfo? get info => _info;
  String get thumbnail => _thumbnail;
  bool get isActive => _engine != null;

  String get title => _info?.title ?? '';
  String get subtitle => _info?.author ?? '';

  /// The engine this process owns — created on first use and then kept.
  ///
  /// There is exactly one, for the whole app. A second `PlayerEngine` means a
  /// second libmpv video output, and on Linux the second video texture is the
  /// one that comes up empty: the first video plays, the next one shows a flat
  /// colour over the audio. Pages borrow this engine and stop its playback when
  /// they go away; they never dispose it.
  PlayerEngine acquire() {
    final existing = _engine;
    if (existing != null) return existing;
    final created = PlayerEngine();
    _engine = created;
    return created;
  }

  /// Marks the running engine as "playing somewhere outside a watch page" —
  /// the mini player. It is already the one engine, so this records metadata.
  void adopt(
    PlayerEngine engine, {
    core.StreamInfo? info,
    String thumbnail = '',
  }) {
    _engine = engine;
    _info = info ?? engine.info;
    _thumbnail = thumbnail;
    notifyListeners();
  }

  /// Gives the engine back (the watch page is re-opening).
  ///
  /// The engine stays: handing it over used to null this field, so the watch
  /// page that re-opened immediately called [acquire] and built a *second*
  /// engine — a second libmpv video output, and a second video texture that
  /// comes up empty. Only the metadata is cleared.
  PlayerEngine? release() {
    final engine = _engine;
    _info = null;
    _thumbnail = '';
    if (engine != null) notifyListeners();
    return engine;
  }

  /// Stops the mini player. The players stay: they are the app's, not the
  /// card's, and re-creating them is what used to break the next video.
  Future<void> stop() async {
    final engine = _engine;
    _info = null;
    _thumbnail = '';
    notifyListeners();
    await engine?.close();
  }

  void refresh() => notifyListeners();
}
