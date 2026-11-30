import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:lt_core/lt_core.dart' as core;

import 'background_audio.dart';
import 'models.dart';
import 'player_engine.dart';
import 'playback_queue.dart';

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

  /// The Android media session, the notification and the lock screen.
  ///
  /// A no-op on every other platform, so nothing here has to be guarded twice.
  final BackgroundAudio audio = BackgroundAudio();

  /// Volume before a duck, so unducking is exact rather than a guess.
  double? _volumeBeforeDuck;

  bool _systemAudioAttached = false;

  PlayerEngine? get engine => _engine;
  core.StreamInfo? get info => _info;
  String get thumbnail => _thumbnail;
  bool get isActive => _engine != null;

  String get title => _info?.title ?? '';
  String get subtitle => _info?.author ?? '';

  /// Wires the system buttons to the engine, once.
  ///
  /// Called from the app's start-up. Every verb the notification or a headset
  /// can send lands here and is translated into a call on the one engine; the
  /// service itself never touches playback.
  void attachSystemAudio() {
    if (_systemAudioAttached) return;
    _systemAudioAttached = true;
    audio.listen();
    audio.onEvent = _onSystemEvent;
  }

  void _onSystemEvent(PlaybackEvent event) {
    final engine = _engine;
    if (engine == null) return;
    final seekTo = event.seekTo;
    if (seekTo != null) {
      unawaited(engine.seek(seekTo));
      return;
    }
    switch (event.command) {
      case PlaybackCommand.play:
        unawaited(engine.play());
      case PlaybackCommand.pause:
        unawaited(engine.pause());
      case PlaybackCommand.toggle:
        unawaited(engine.toggle());
      case PlaybackCommand.next:
        final next = PlaybackQueue.instance.next;
        final play = playNextFromCard;
        if (next != null && play != null) unawaited(play(next));
      case PlaybackCommand.previous:
        final previous = PlaybackQueue.instance.previous;
        final play = playNextFromCard;
        if (previous != null && play != null) unawaited(play(previous));
      case PlaybackCommand.stop:
        unawaited(stop());
      case PlaybackCommand.duck:
        _volumeBeforeDuck ??= engine.volume;
        unawaited(engine.setVolume(_volumeBeforeDuck! * 0.25));
      case PlaybackCommand.unduck:
        final restore = _volumeBeforeDuck;
        _volumeBeforeDuck = null;
        if (restore != null) unawaited(engine.setVolume(restore));
      case null:
        break;
    }
    _publishCard();
  }

  /// Starts a queued video in the same engine, from a notification button.
  ///
  /// Injectable so the card's next/previous do not need to know about the
  /// launcher, the watch page or the router. The shell sets it once.
  Future<void> Function(QueuedVideo video)? playNextFromCard;

  /// Rebuilt on every engine notification: the card is cheap, the wake-up is
  /// not, which is what [MediaCard.sameAs] is for.
  void _publishCard() {
    final engine = _engine;
    final info = _info;
    if (engine == null || info == null) {
      unawaited(audio.stop());
      unawaited(audio.setKeepAwake(false));
      return;
    }
    final card = MediaCard(
      title: info.title,
      artist: info.author,
      artwork: info.thumbnails.isEmpty ? _thumbnail : info.thumbnails.last,
      playing: engine.isPlaying,
      position: engine.position,
      duration: engine.duration,
      canNext: PlaybackQueue.instance.next != null,
      canPrevious: PlaybackQueue.instance.previous != null,
    );
    unawaited(_cardStarted ? audio.update(card) : _startCard(card));
    unawaited(audio.setKeepAwake(engine.isPlaying));
  }

  /// Pushes the current state to the card, and asks for the notification
  /// permission the first time a card is actually needed.
  Future<void> publishCard({bool askPermission = false}) async {
    attachSystemAudio();
    if (_engine == null || _info == null) {
      await audio.stop();
      await audio.setKeepAwake(false);
      return;
    }
    if (askPermission) await audio.requestPostNotifications();
    _cardStarted = true;
    final info = _info!;
    final engine = _engine!;
    await audio.start(
      MediaCard(
        title: info.title,
        artist: info.author,
        artwork: info.thumbnails.isEmpty ? _thumbnail : info.thumbnails.last,
        playing: engine.isPlaying,
        position: engine.position,
        duration: engine.duration,
        canNext: PlaybackQueue.instance.next != null,
        canPrevious: PlaybackQueue.instance.previous != null,
      ),
    );
    await audio.setKeepAwake(engine.isPlaying);
    _engine
      ?..removeListener(_publishCard)
      ..addListener(_publishCard);
  }

  /// True once the service has been started for this playback.
  ///
  /// `update` deliberately does nothing before a `start`: starting a service to
  /// say "nothing is playing" would leave an empty card in the shade.
  bool _cardStarted = false;

  Future<void> _startCard(MediaCard card) async {
    _cardStarted = true;
    await audio.start(card);
  }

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
    unawaited(publishCard());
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
    _engine?.removeListener(_publishCard);
    _info = null;
    _thumbnail = '';
    notifyListeners();
    // The card goes before the audio does: a notification for something that
    // has stopped is worse than no notification.
    _cardStarted = false;
    await audio.stop();
    await audio.setKeepAwake(false);
    await engine?.close();
  }

  void refresh() => notifyListeners();
}
