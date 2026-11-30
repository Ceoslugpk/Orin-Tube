import 'package:flutter/foundation.dart';
import 'package:lt_core/lt_core.dart' as core;

import 'playback_broadcast.dart';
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

  /// The lock-screen/notification mirror. It belongs here because the engine
  /// does: closing the watch page hands playback to the mini player, and a
  /// notification that vanishes at that moment is a notification that was never
  /// really background audio.
  final PlaybackBroadcast broadcast = PlaybackBroadcast();

  PlayerEngine? get engine => _engine;
  core.StreamInfo? get info => _info;
  String get thumbnail => _thumbnail;
  bool get isActive => _engine != null;

  /// Whether there is a card to show: the engine alone is not enough, because a
  /// dismissed card keeps its engine.
  bool get isShowing => _engine != null && _info != null;

  String get title => _info?.title ?? '';
  String get subtitle => _info?.author ?? '';

  /// Takes ownership of a running engine. The previous one (if any) is disposed,
  /// because two videos playing at once is never what the user meant.
  void adopt(
    PlayerEngine engine, {
    core.StreamInfo? info,
    String thumbnail = '',
  }) {
    if (_engine != null && !identical(_engine, engine)) {
      _engine!.dispose();
    }
    _engine = engine;
    _info = info ?? engine.info;
    _thumbnail = thumbnail;
    broadcast.attach(engine);
    notifyListeners();
  }

  /// Gives the engine back (the watch page is re-opening) and forgets it.
  PlayerEngine? release() {
    final engine = _engine;
    // The watch page is taking the engine back: it will re-attach itself, so the
    // broadcast follows the engine rather than the page.
    broadcast.detach();
    _engine = null;
    _info = null;
    _thumbnail = '';
    if (engine != null) notifyListeners();
    return engine;
  }

  /// Takes the card away without stopping the engine.
  ///
  /// Closing the mini player is not "stop the video": the engine is the app's
  /// only video output and is handed to the next watch page. What goes away is
  /// the card, which is what the close button promises — and the audio keeps
  /// playing in the background, which is what background play is.
  void dismiss() {
    if (_info == null && _thumbnail.isEmpty) return;
    _info = null;
    _thumbnail = '';
    notifyListeners();
  }

  /// Stops the mini player and frees the players.
  Future<void> stop() async {
    final engine = _engine;
    await broadcast.shut();
    _engine = null;
    _info = null;
    _thumbnail = '';
    notifyListeners();
    if (engine != null) {
      await engine.close();
      engine.dispose();
    }
  }

  void refresh() => notifyListeners();
}
