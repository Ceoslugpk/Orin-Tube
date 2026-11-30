/// Background audio and the media notification, from Dart's side.
///
/// The Kotlin half (`OrinMediaSession`) owns the foreground service, the media
/// session, audio focus and the notification. This file is the seam: it turns a
/// player's state into the payload the service shows, and turns the service's
/// button presses and focus events back into something the app can act on.
///
/// Nothing here paints anything, and nothing here touches the player. That is
/// deliberate — the same reason `PlayerEngine` does not know about widgets: the
/// rules are testable without a phone, and the parts that need a phone are the
/// parts that are missing on desktop anyway (a Linux build has no media session,
/// no notion of a metered network, and no lock screen; every call here is a
/// no-op there).
library;

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// What the system asked for.
enum PlaybackCommand {
  play,
  pause,
  toggle,
  next,
  previous,
  stop,

  /// A notification arrived: lower the volume without pausing.
  duck,

  /// The notification is over: come back up.
  unduck;

  /// Which command a channel string means, or null for one this build does not
  /// understand (a newer service, an older app — never a crash).
  static PlaybackCommand? parse(String raw) {
    if (raw.startsWith('seek:')) return null; // handled by [PlaybackEvent]
    for (final c in PlaybackCommand.values) {
      if (c.name == raw) return c;
    }
    return null;
  }
}

/// A command plus its argument, when it has one.
class PlaybackEvent {
  const PlaybackEvent(this.command, {this.seekTo});

  final PlaybackCommand? command;

  /// Set for `seek:<ms>`; [command] is null in that case because a seek is not
  /// one of the verbs the buttons offer.
  final Duration? seekTo;

  static PlaybackEvent? fromChannel(Object? raw) {
    if (raw is! String || raw.isEmpty) return null;
    if (raw.startsWith('seek:')) {
      final ms = int.tryParse(raw.substring(5));
      if (ms == null) return null;
      return PlaybackEvent(null, seekTo: Duration(milliseconds: ms));
    }
    final command = PlaybackCommand.parse(raw);
    return command == null ? null : PlaybackEvent(command);
  }
}

/// The state the notification and lock screen show.
///
/// A value class rather than five arguments, because every field here ends up
/// rendered somewhere the app cannot see, and a wrong one is silent.
@immutable
class MediaCard {
  const MediaCard({
    required this.title,
    required this.artist,
    this.artwork = '',
    this.playing = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.canNext = false,
    this.canPrevious = false,
  });

  final String title;
  final String artist;
  final String artwork;
  final bool playing;
  final Duration position;
  final Duration duration;
  final bool canNext;
  final bool canPrevious;

  /// The exact payload the Kotlin side reads. Kept as a plain map so a test can
  /// assert it without a platform channel.
  Map<String, Object?> toPayload() => {
        'title': title,
        'artist': artist,
        'artwork': artwork,
        'playing': playing,
        'position': position.inMilliseconds,
        'duration': duration.inMilliseconds,
        'canNext': canNext,
        'canPrevious': canPrevious,
      };

  MediaCard copyWith({
    String? title,
    String? artist,
    String? artwork,
    bool? playing,
    Duration? position,
    Duration? duration,
    bool? canNext,
    bool? canPrevious,
  }) =>
      MediaCard(
        title: title ?? this.title,
        artist: artist ?? this.artist,
        artwork: artwork ?? this.artwork,
        playing: playing ?? this.playing,
        position: position ?? this.position,
        duration: duration ?? this.duration,
        canNext: canNext ?? this.canNext,
        canPrevious: canPrevious ?? this.canPrevious,
      );

  /// Whether two cards are the same *card*, ignoring the moving parts.
  ///
  /// The position changes four times a second and the notification does not
  /// need to be rewritten that often — Android redraws it, and on a phone that
  /// is a wake-up. Play/pause, track and metadata do matter.
  bool sameAs(MediaCard other) =>
      title == other.title &&
      artist == other.artist &&
      artwork == other.artwork &&
      playing == other.playing &&
      canNext == other.canNext &&
      canPrevious == other.canPrevious;
}

/// The Dart end of `dev.orin.orintube/playback`.
class BackgroundAudio {
  BackgroundAudio({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('dev.orin.orintube/playback');

  final MethodChannel _channel;

  /// Android only. Everywhere else there is no media session to talk to, and
  /// pretending otherwise would put a dead switch in the settings.
  bool get supported => !kIsWeb && Platform.isAndroid;

  /// Called for every command the service sends. Set once by the player.
  void Function(PlaybackEvent event)? onEvent;

  bool _listening = false;
  MediaCard? _last;

  /// Attaches to the channel. Safe to call twice.
  void listen() {
    if (_listening || !supported) return;
    _listening = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'command') return null;
      final event = PlaybackEvent.fromChannel(call.arguments);
      if (event != null) onEvent?.call(event);
      return null;
    });
  }

  /// Starts the foreground service and posts the card.
  Future<void> start(MediaCard card) async {
    if (!supported) return;
    listen();
    _last = card;
    await _invoke('start', card.toPayload());
  }

  /// Updates the card. Skipped when nothing visible changed, and skipped
  /// entirely when nothing is running — starting a service to say "nothing is
  /// playing" would leave an empty notification in the shade.
  Future<void> update(MediaCard card) async {
    if (!supported || _last == null) return;
    if (_last!.sameAs(card)) {
      _last = card; // keep the position fresh for the next comparison
      return;
    }
    _last = card;
    await _invoke('update', card.toPayload());
  }

  /// Takes the card away and stops the service.
  Future<void> stop() async {
    if (!supported) return;
    _last = null;
    await _invoke('stop', const {});
  }

  /// Keep the screen on while a video is playing. No-op off Android: the desktop
  /// window manager already does this, and a phone is the device that dims.
  Future<void> setKeepAwake(bool on) async {
    if (!supported) return;
    await _invoke('setKeepAwake', {'on': on});
  }

  /// Whether notifications are allowed (Android 13+ asks). False elsewhere.
  Future<bool> canPostNotifications() async {
    if (!supported) return false;
    try {
      return await _channel.invokeMethod<bool>('canPostNotifications') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Asks for the notification permission on Android 13+ and answers whether
  /// the card may be posted.
  ///
  /// Only the first call shows the dialog; later calls report the stored answer,
  /// so the player can call this every time without ever nagging. A denial is
  /// not a failure — the foreground service still runs, which is what keeps the
  /// audio alive; only the card in the shade goes missing.
  Future<bool> requestPostNotifications() async {
    if (!supported) return false;
    try {
      return await _channel.invokeMethod<bool>('requestNotifications') ?? false;
    } catch (_) {
      // An old APK without the verb, or a platform that cannot answer: fall
      // back to asking whether it is already allowed rather than failing.
      return canPostNotifications();
    }
  }

  Future<void> _invoke(String method, Map<String, Object?> args) async {
    try {
      await _channel.invokeMethod<void>(method, args);
    } catch (_) {
      // No bridge (a test, a desktop build, an old APK): background audio is a
      // bonus, not a dependency. Losing it must never stop playback.
    }
  }
}
