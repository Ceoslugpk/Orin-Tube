/// Muted previews in the feeds: the rule for when to play one, and the one
/// player they share.
///
/// A feed preview is a promise with a cost: it downloads video for a card you
/// may only be passing over. So it is off by default, it waits before it starts,
/// it plays exactly one at a time, it is always silent, and it never starts while
/// something else is already playing — two videos at once is never what anyone
/// meant.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:lt_core/lt_core.dart' as core;

import 'player_engine.dart';

/// How long a card must be under the pointer before it starts.
///
/// Long enough that sweeping the mouse across a grid of twenty cards starts
/// nothing; short enough that deliberately resting on one feels instant.
const feedPreviewDwell = Duration(milliseconds: 620);

/// Why a preview is not playing. Only used for tests and diagnostics — the UI
/// says nothing, because a card that explains itself is noise.
enum PreviewBlock {
  /// The setting is off.
  disabled,

  /// Nothing is hovered.
  idle,

  /// The pointer is on it, but not yet for long enough.
  dwelling,

  /// A live stream: its manifest is expensive and its length is unbounded.
  live,

  /// Something else is already playing, or a download is saturating the link.
  busy,

  /// The system asked for less motion.
  reducedMotion,
}

/// Whether a card at [videoId] should be playing a preview right now.
///
/// Pure, so every clause has a test: the setting, the hover, the dwell, live
/// streams, something else already playing, and the accessibility switch.
PreviewBlock? previewBlock({
  required bool enabled,
  required bool hovering,
  required bool dwelling,
  required bool isLive,
  required bool somethingPlaying,
  required bool reducedMotion,
}) {
  if (!enabled) return PreviewBlock.disabled;
  if (reducedMotion) return PreviewBlock.reducedMotion;
  if (!hovering) return PreviewBlock.idle;
  if (isLive) return PreviewBlock.live;
  if (somethingPlaying) return PreviewBlock.busy;
  if (!dwelling) return PreviewBlock.dwelling;
  return null;
}

/// The single player the feed's previews borrow.
///
/// One engine, reused: creating a player per hover would open and close libmpv
/// instances as fast as the pointer moves, and the audio track is never opened
/// at all — a preview is silent, so downloading its soundtrack is waste.
class FeedPreviewController extends ChangeNotifier {
  FeedPreviewController({
    PlayerEngine Function()? engineFactory,
    Future<core.StreamInfo> Function(String videoId)? resolve,
    Future<void> Function(PlayerEngine engine, core.StreamInfo info)? open,
  })  : _engineFactory = engineFactory ?? PlayerEngine.new,
        _resolve = resolve ?? _defaultResolve,
        _open = open ?? _defaultOpen;

  final PlayerEngine Function() _engineFactory;
  final Future<core.StreamInfo> Function(String) _resolve;
  final Future<void> Function(PlayerEngine, core.StreamInfo) _open;

  PlayerEngine? _engine;

  /// The card being previewed, so a second hover cannot start a second video.
  String? _videoId;
  String? get videoId => _videoId;
  PlayerEngine? get engine => _engine;
  bool get isActive => _videoId != null;

  /// Guard against two rapid hovers racing: only the newest request may open.
  int _generation = 0;

  Future<void> open(String videoId) async {
    if (_videoId == videoId) return;
    // Close first, *then* take the generation: closing bumps it, so taking it
    // before would make every request look superseded and nothing would play.
    await close();
    final generation = ++_generation;

    final engine = _engine ??= _engineFactory();
    _videoId = videoId;
    notifyListeners();

    try {
      final info = await _resolve(videoId);
      // A newer hover arrived while the streams were resolving: drop this one
      // rather than starting a video nobody is pointing at.
      if (generation != _generation) return;
      await _open(engine, info);
      if (generation != _generation) return;
      engine.setVolume(0); // silent, and stays silent
    } catch (e) {
      debugPrint('feed preview: $e');
      if (generation == _generation) {
        _videoId = null;
        notifyListeners();
      }
    }
  }

  Future<void> close() async {
    _generation++;
    if (_videoId == null && _engine == null) return;
    _videoId = null;
    notifyListeners();
    try {
      await _engine?.close();
    } catch (_) {
      // A preview that fails to close must not take the feed down with it.
    }
  }

  @override
  void dispose() {
    _videoId = null;
    _engine?.dispose();
    _engine = null;
    super.dispose();
  }

  static Future<core.StreamInfo> _defaultResolve(String videoId) =>
      SessionStreams.resolve(videoId);

  static Future<void> _defaultOpen(PlayerEngine engine, core.StreamInfo info) {
    return SessionStreams.open(engine, info);
  }
}

/// Indirection so this file does not import the session (which touches files,
/// cookies and the network at boot) just to resolve a preview.
class SessionStreams {
  /// Injected once at boot by `main.dart`; null in tests.
  static Future<core.StreamInfo> Function(String videoId)? resolveHook;
  static Future<void> Function(PlayerEngine engine, core.StreamInfo info)?
      openHook;

  static Future<core.StreamInfo> resolve(String videoId) async {
    final hook = resolveHook;
    if (hook == null) throw StateError('feed previews are not wired');
    return hook(videoId);
  }

  static Future<void> open(PlayerEngine engine, core.StreamInfo info) async {
    final hook = openHook;
    if (hook == null) throw StateError('feed previews are not wired');
    return hook(engine, info);
  }
}
