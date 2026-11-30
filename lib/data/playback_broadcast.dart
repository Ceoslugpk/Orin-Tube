/// Mirrors a running [PlayerEngine] onto the system's media card.
///
/// The engine plays; this tells the lock screen and the notification what to
/// show, and applies what the buttons ask for. It lives next to the engine
/// rather than inside the watch page for one reason: minimising to the mini
/// player keeps the same engine, so the notification has to survive the page
/// going away.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:lt_core/lt_core.dart' as core;

import 'background_audio.dart';
import 'playback_queue.dart';
import 'player_engine.dart';

/// What the card should show for a given engine. Pure, so the mapping can be
/// tested without a player.
MediaCard cardFor(
  PlayerEngine engine, {
  required int queueNext,
  required int queuePrevious,
}) {
  final info = engine.info;
  final duration = engine.duration > Duration.zero
      ? engine.duration
      : Duration(seconds: info?.durationSeconds ?? 0);
  return MediaCard(
    title: info?.title ?? '',
    artist: info?.author ?? '',
    artwork: info?.thumbnails.isEmpty ?? true ? '' : info!.thumbnails.last,
    playing: engine.isPlaying,
    position: engine.position,
    duration: duration,
    canNext: queueNext > 0,
    canPrevious: queuePrevious > 0,
  );
}

class PlaybackBroadcast {
  PlaybackBroadcast({BackgroundAudio? audio})
      : audio = audio ?? BackgroundAudio();

  final BackgroundAudio audio;

  PlayerEngine? _engine;
  bool _started = false;

  /// The volume to come back to after a notification ducks the audio.
  double? _volumeBeforeDuck;

  /// Whether the notification permission has been asked for this run. Android
  /// only draws the dialog once, so this is about not spending a channel round
  /// trip (and a log line) on every video.
  bool _askedNotifications = false;

  /// Follows [engine]'s state and answers its system commands.
  void attach(PlayerEngine engine) {
    if (identical(_engine, engine) && _started) return;
    detach();
    _engine = engine;
    audio.listen();
    audio.onEvent = _handle;
    engine.addListener(_push);
    // The card is the first thing a lock screen would need, and on Android 13+
    // the permission has to be granted before it can be drawn. Asking here
    // means asking when the player opens, which is the only moment a dialog is
    // not an interruption — and it is fire-and-forget, because a denial must
    // never hold up the video.
    unawaited(_askNotifications());
    _push();
  }

  /// Asks for the notification permission once per run. Never awaited by
  /// anything that plays.
  Future<void> _askNotifications() async {
    if (_askedNotifications) return;
    _askedNotifications = true;
    await audio.requestPostNotifications();
  }

  void detach() {
    final engine = _engine;
    engine?.removeListener(_push);
    _engine = null;
    audio.onEvent = null;
  }

  /// Takes the card away and stops the service. Called when playback really
  /// ends — not when the page is closed, because the audio keeps playing then.
  Future<void> shut() async {
    detach();
    _started = false;
    await audio.stop();
  }

  void _push() {
    final engine = _engine;
    if (engine == null) return;
    final card = cardFor(
      engine,
      queueNext: PlaybackQueue.instance.next == null ? 0 : 1,
      queuePrevious: PlaybackQueue.instance.previous == null ? 0 : 1,
    );
    // Nothing playing and nothing known: there is nothing to put on a lock
    // screen, and an empty card is worse than none.
    if (card.title.isEmpty && !card.playing) return;

    if (!_started && card.playing) {
      _started = true;
      audio.start(card);
    } else if (_started) {
      audio.update(card);
    }
  }

  Future<void> _handle(PlaybackEvent event) async {
    final engine = _engine;
    if (engine == null) return;
    if (event.seekTo case final at?) {
      await engine.seek(at);
      return;
    }
    switch (event.command) {
      case PlaybackCommand.play:
        await engine.play();
      case PlaybackCommand.pause:
        await engine.pause();
      case PlaybackCommand.toggle:
        await engine.toggle();
      case PlaybackCommand.stop:
        await engine.pause();
        await shut();
      case PlaybackCommand.next:
        _step(forward: true);
      case PlaybackCommand.previous:
        _step(forward: false);
      case PlaybackCommand.duck:
        // A notification, not a call: drop to a quarter and come back. Percent
        // rather than zero so the words are still audible under the ping.
        _volumeBeforeDuck ??= engine.volume;
        await engine.setVolume(engine.volume * .25);
      case PlaybackCommand.unduck:
        final restore = _volumeBeforeDuck;
        _volumeBeforeDuck = null;
        if (restore != null) await engine.setVolume(restore);
      case null:
        break;
    }
  }

  /// Previous and next are the queue's, and only when it has one.
  void _step({required bool forward}) {
    final queue = PlaybackQueue.instance;
    final node = forward ? queue.next : queue.previous;
    if (node == null) return;
    queue.setCurrent(node.videoId);
    _push();
  }

  /// Feeds a command straight in, for tests: the real path is the method
  /// channel, which a unit test has no phone to answer on.
  @visibleForTesting
  Future<void> handleForTest(PlaybackEvent event) => _handle(event);

  /// The watch page reports the video it opened, which is what the card shows
  /// even before the engine has a position of its own.
  core.StreamInfo? get showing => _engine?.info;
}
