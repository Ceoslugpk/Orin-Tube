import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'buffer_range.dart' as buffer;
import 'diagnostics.dart' as diag;

import 'live_edge.dart';
import 'sponsor_skip.dart';

export 'live_edge.dart' show kLiveEdgeThreshold, isBehindLiveEdgeAt;

/// Whether this platform's libmpv has the audio filter chain Orin asks for.
///
/// The Android and iOS libmpv builds that media_kit bundles are compiled without
/// the lavfi filter set, so `af=dynaudnorm` is not merely ignored there — mpv
/// logs `Option af: dynaudnorm doesn't exist` at error level. Desktop libmpv
/// (the system one on Linux, the bundled one on Windows and macOS) has it.
bool get audioLevelingAvailable =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.windows);

/// mpv's error stream is not a list of playback failures.
///
/// It carries everything logged at error level, and one of the things it carries
/// on a phone is an audio filter that build of libmpv does not have. `0.1.0+29`
/// turned each of those lines into a full-surface "Cannot play this video" over
/// a picture that was playing perfectly well — the player looked broken, seek
/// and fullscreen did nothing anyone could see, and the only offered action was
/// "Try another client", which retried the same filter and failed the same way.
///
/// So: a filter the build lacks is a line in Diagnostics, not a dead player.
/// Everything else stays fatal, because a dead stream deserves to say so.
bool isHarmlessPlayerError(String message) {
  final text = message.toLowerCase();
  // `af` is the audio filter chain; the property is the only thing Orin sets.
  if (text.contains('option af')) return true;
  if (text.contains('audio filter') &&
      (text.contains("doesn't exist") ||
          text.contains('does not exist') ||
          text.contains('not found'))) {
    return true;
  }
  if (text.contains('unknown filter') || text.contains('no such filter')) {
    return true;
  }
  // Some mpv builds drop the "Option af:" prefix and name the filter instead:
  // "dynaudnorm doesn't exist". Matching the missing filter by name is worth it —
  // a false negative here is a dead player, which is the bug this exists for.
  if (text.contains('dynaudnorm') &&
      (text.contains("doesn't exist") || text.contains('does not exist'))) {
    return true;
  }
  return false;
}

/// Plays a YouTube video without downloading or muxing it: the video-only and
/// audio-only DASH streams are opened in two libmpv instances at the same time,
/// the audio one is the audible clock and the video one is muted.
///
/// Why two players: merging a video track and an audio track into one playback
/// session needs a muxer (FFmpeg/ExoPlayer's MergingMediaSource). Shipping
/// FFmpeg on five platforms is a licence and binary-size problem we do not want,
/// so we do the sync ourselves and keep the app FFmpeg-free.
///
/// Sync policy: the audio track is authoritative (people notice audio dropouts,
/// not 120 ms of video drift). Every [syncInterval] we compare positions and
/// seek the video track if it drifts past [driftTolerance].
class PlayerEngine extends ChangeNotifier {
  // The live-edge rule lives in live_edge.dart so a test can reach it without
  // loading media_kit; re-exported here because that is where callers look.
  static const liveEdgeThreshold = kLiveEdgeThreshold;

  PlayerEngine({this.driftTolerance = const Duration(milliseconds: 220)});

  final Duration driftTolerance;
  static const syncInterval = Duration(seconds: 2);

  Player? _video;
  Player? _audio;
  VideoController? _controller;
  Timer? _sync;

  core.StreamInfo? _info;
  List<core.SponsorSegment> _segments = const [];
  final Set<String> _skipped = {};

  bool _ready = false;
  bool _playing = false;
  bool _completed = false;

  /// How far the download has reached. mpv reports a single "buffered up to
  /// here" time, so that is what is kept; the arithmetic lives in
  /// `buffer_range.dart` rather than in the widgets that read it.
  Duration _bufferedTo = Duration.zero;

  /// True while the player says it is waiting for data.
  bool _buffering = false;
  core.Caption? _caption;
  Duration? _sleepRemaining;
  Timer? _sleepTick;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  double _speed = 1;
  double _volume = 1;
  String? _error;

  /// Which audio track is open, so the audio-track row can tick it and a switch
  /// can be undone.
  core.StreamFormat? _audioFormat;

  /// Even out loud and quiet passages (mpv's `dynaudnorm`). On by default: a
  /// video mixed for a cinema should not need the volume ridden by hand on a
  /// phone speaker.
  bool _stableVolume = true;

  /// Whether asking for a filter is worth attempting. False on Android and iOS
  /// (their libmpv has no filter set), and false for the rest of the session
  /// once a platform has refused one — trying again every time a track opens
  /// would just repeat the same error into the log.
  bool _levelsAvailable = audioLevelingAvailable;

  /// True when playback runs off one URL (an HLS manifest) instead of the
  /// two DASH tracks. Some player responses offer only that.
  bool _single = false;

  final List<StreamSubscription<dynamic>> _subs = [];

  VideoController? get controller => _controller;
  bool get isReady => _ready;
  bool get isPlaying => _playing;
  Duration get position => _position;
  Duration get duration => _duration;

  /// True for a live broadcast. Comes from the extractor (`isLive` on the
  /// stream info), not from the duration: a DVR window can give a live stream a
  /// duration, and a video with a broken duration must not be mistaken for one.
  bool get isLive => _info?.isLive ?? false;

  /// Seconds behind the live edge, or null when not live / unknown.
  ///
  /// mpv reports the DVR window as the duration, so "how far behind am I" is
  /// simply the distance to the end. Small numbers are noise from the manifest
  /// refreshing; the caller decides what counts as behind.
  Duration? get liveLatency {
    if (!isLive || _duration == Duration.zero) return null;
    final behind = _duration - _position;
    return behind.isNegative ? Duration.zero : behind;
  }

  /// Whether the player is far enough behind the live edge for a "Go live"
  /// affordance to be useful.
  bool get isBehindLiveEdge =>
      isLive && isBehindLiveEdgeAt(_position, _duration);

  /// Jump to the live edge. Same call the scrub bar makes when you drag to the
  /// end; named for what it is so the button reads correctly.
  Future<void> seekToLive() async {
    if (!isLive) return;
    await seek(_duration);
  }

  double get speed => _speed;
  double get volume => _volume;

  /// The audio track in use, and how many the video offers.
  core.StreamFormat? get audioTrack => _audioFormat;
  int get audioTrackCount => _info?.audioStreams.length ?? 0;
  bool get stableVolume => _stableVolume;

  /// False when this platform's player has no audio filters, so the settings
  /// switch can say "desktop only" instead of pretending to work.
  bool get levelsAvailable => _levelsAvailable;

  String? get error => _error;

  /// Clear a failure the user has decided not to care about.
  ///
  /// The card covers the picture and offers one action; if the picture is
  /// actually fine — which is what a misreported audio-filter complaint looks
  /// like — the way out must not be "leave the video".
  void dismissError() {
    if (_error == null) return;
    _error = null;
    notifyListeners();
  }

  /// One URL carrying both tracks (HLS) rather than the usual pair.
  bool get isSingleStream => _single;
  core.StreamInfo? get info => _info;

  /// Sets the stream info without opening a stream, for tests that only need the
  /// metadata (a lock screen card, a title). Opening a real stream needs libmpv,
  /// which a unit test does not have.
  @visibleForTesting
  void debugSetInfo(core.StreamInfo info) {
    _info = info;
    notifyListeners();
  }

  List<core.SponsorSegment> get segments => _segments;

  /// True once the audio track reports end-of-stream. The page uses this to
  /// auto-advance; it is reset by the next [open].
  bool get isCompleted => _completed;

  /// The end of the downloaded window.
  Duration get bufferedTo => _bufferedTo;

  /// Whether the player is waiting for data right now.
  bool get isBuffering => _buffering;

  /// How far ahead of the playhead the buffer runs — the number the seek bar
  /// draws and the spinner consults.
  Duration get bufferedAhead => buffer.bufferedAhead(_position, _bufferedTo);

  /// The active subtitle track, if any.
  core.Caption? get caption => _caption;

  /// Time left on the sleep timer, `null` when no timer is set.
  Duration? get sleepRemaining => _sleepRemaining;

  double get aspectRatio {
    final v = _info?.bestVideo;
    final label = v?.qualityLabel ?? '';
    final m = RegExp(r'(\d+)p').firstMatch(label);
    if (m == null) return 16 / 9;
    return switch (m.group(1)) {
      '144' || '2160' => 16 / 9,
      _ => 16 / 9,
    };
  }

  /// Opens a resolved video. [startAt] resumes from history; [audioOnly] skips
  /// the video track entirely (background playback / music).
  Future<void> open(
    core.StreamInfo info, {
    required core.StreamFormat videoFormat,
    required core.StreamFormat? audioFormat,
    Duration startAt = Duration.zero,
    bool audioOnly = false,
    List<core.SponsorSegment> segments = const [],
  }) async {
    await close();
    _info = info;
    _segments = segments;
    _error = null;
    _completed = false;
    _caption = null;

    try {
      if (audioFormat == null) {
        throw StateError('stream has no audio track');
      }

      _audioFormat = audioFormat;
      _audio = Player();
      await _audio!.open(Media(audioFormat.url), play: false);
      await _audio!.setVolume(_volume * 100);
      await _audio!.setRate(_speed);
      await _applyStableVolume();

      if (!audioOnly) {
        _video = Player();
        _controller = VideoController(_video!);
        await _video!.setVolume(0); // audio comes from the other player
        await _video!.open(Media(videoFormat.url), play: false);
      }

      _wire(_audio!, label: 'audio');

      final video = _video;
      if (video != null) _wire(video, label: 'video', clock: false);

      if (startAt > Duration.zero) await seek(startAt);
      await play();

      _sync = Timer.periodic(syncInterval, (_) => _resync());
      _ready = true;
      notifyListeners();
    } catch (e) {
      _error = '$e';
      notifyListeners();
    }
  }

  /// Attaches the listeners that drive the UI. [clock] marks the track whose
  /// position and duration are authoritative — the audio track normally, the
  /// single HLS stream when there is only one.
  void _wire(Player player, {required String label, bool clock = true}) {
    if (clock) {
      _subs.add(
        player.stream.position.listen((p) {
          _position = p;
          _maybeSkipSponsor(p);
          notifyListeners();
        }),
      );
      _subs.add(
        player.stream.duration.listen((d) {
          if (d > Duration.zero) {
            _duration = d;
            notifyListeners();
          }
        }),
      );
      _subs.add(
        player.stream.playing.listen((p) {
          _playing = p;
          notifyListeners();
        }),
      );
      _subs.add(
        player.stream.buffer.listen((reached) {
          // "Buffered up to this time". A stream with no seekable cache simply
          // never advances it, which draws an empty band rather than an error.
          if (reached == _bufferedTo) return;
          _bufferedTo = reached;
          notifyListeners();
        }),
      );
      _subs.add(
        player.stream.buffering.listen((waiting) {
          _buffering = waiting;
          notifyListeners();
        }),
      );
      _subs.add(
        player.stream.completed.listen((done) {
          if (!done) return;
          _completed = true;
          _saveHistory?.call(_position);
          notifyListeners();
        }),
      );
    }
    _subs.add(
      player.stream.error.listen((e) {
        final String message = e;
        if (isHarmlessPlayerError(message)) {
          // Keep the line (Settings · Diagnostics is where it belongs) and
          // abandon the filter that caused it, so it cannot recur.
          _levelsAvailable = false;
          diag.Diagnostics.record('$label track (ignored)', message);
          return;
        }
        _error = '$label: $message';
        diag.Diagnostics.record('$label track', _error);
        notifyListeners();
      }),
    );
  }

  /// Plays one URL that carries both tracks — an HLS manifest.
  ///
  /// Some player responses come back with no DASH URLs at all and only
  /// `hlsManifestUrl`. mpv understand HLS natively, so instead of failing the
  /// video we play the manifest: one player, no sync, nothing to mux.
  Future<void> openSingle(
    core.StreamInfo info, {
    required String url,
    Duration startAt = Duration.zero,
    bool audioOnly = false,
    List<core.SponsorSegment> segments = const [],
  }) async {
    await close();
    _info = info;
    _segments = segments;
    _error = null;
    _completed = false;
    _caption = null;
    _single = true;

    try {
      final player = Player();
      _video = player;
      if (!audioOnly) _controller = VideoController(player);
      await player.setVolume(_volume * 100);
      await player.setRate(_speed);
      _audioFormat = null;
      _wire(player, label: 'hls');
      await player.open(Media(url), play: false);

      if (startAt > Duration.zero) await seek(startAt);
      await play();
      _ready = true;
      notifyListeners();
    } catch (e) {
      _error = '$e';
      diag.Diagnostics.record('hls open', e);
      notifyListeners();
    }
  }

  /// Keep the video player near the audio clock.
  Future<void> _resync() async {
    if (_single) return; // nothing to keep in sync
    final v = _video;
    if (v == null || !_playing) return;
    try {
      final audioPos = _audio?.state.position ?? Duration.zero;
      final videoPos = v.state.position;
      if ((audioPos - videoPos).abs() > driftTolerance) {
        await v.seek(audioPos);
        if (_playing) await v.play();
      }
    } catch (_) {}
  }

  /// How to treat segments. Set by the watch page from settings on open; the
  /// engine keeps the mechanics, the page keeps the preference.
  SponsorSkipMode skipMode = SponsorSkipMode.auto;

  /// The segment the "Skip sponsor" button should offer (manual mode only).
  core.SponsorSegment? get offeredSkip => skipMode == SponsorSkipMode.manual
      ? offeredSegment(_segments, _position)
      : null;

  /// Moves past [segment] and marks it handled.
  Future<void> skipSegment(core.SponsorSegment segment) async {
    _skipped.add(segment.uuid);
    await seek(Duration(milliseconds: (segment.endSeconds * 1000).round()));
    notifyListeners();
  }

  void _maybeSkipSponsor(Duration p) {
    final action = decideSponsorSkip(
      mode: skipMode,
      position: p,
      segments: _segments,
      handled: _skipped,
    );
    switch (action) {
      case SkipNow(:final uuid, :final endSeconds):
        // `manual` never reaches here; `once`/`auto` do, and the handled set is
        // what makes `once` one-shot.
        if (_skipped.contains(uuid) && skipMode == SponsorSkipMode.once) return;
        _skipped.add(uuid);
        seek(Duration(milliseconds: (endSeconds * 1000).round()));
      case SkipOffer():
      case SkipNothing():
        // Manual mode is handled by the page: the engine must not move the
        // playhead on its own when the user asked to be asked.
        break;
    }
  }

  Future<void> play() async {
    await _audio?.play();
    // Unconditionally, not `if (_playing)`: on the first call -- the one `open`
    // makes -- `_playing` is still false, so guarding on it left the picture
    // paused on frame zero while the audio played. That is a black rectangle,
    // not an error, which is exactly how it was reported from a device.
    await _video?.play();
    _playing = true;
    notifyListeners();
  }

  Future<void> pause() async {
    await _audio?.pause();
    await _video?.pause();
    _playing = false;
    notifyListeners();
  }

  Future<void> toggle() => _playing ? pause() : play();

  Future<void> seek(Duration to) async {
    await _audio?.seek(to);
    await _video?.seek(to);
    _position = to;
    notifyListeners();
  }

  Future<void> seekSeconds(int seconds) =>
      seek(Duration(milliseconds: seconds * 1000));

  Future<void> setSpeed(double rate) async {
    _speed = rate;
    await _audio?.setRate(rate);
    await _video?.setRate(rate);
    notifyListeners();
  }

  Future<void> setVolume(double v) async {
    _volume = v.clamp(0.0, 1.0);
    await _audio?.setVolume(_volume * 100);
    notifyListeners();
  }

  /// Even out the mix, or stop doing that.
  ///
  /// media_kit exposes no filter API, but mpv does, so this sets the `af`
  /// property through the platform player. It is the one place in the engine
  /// that reaches under the wrapper, hence the guard: on a platform where the
  /// property cannot be set, playback continues with the original mix rather
  /// than failing.
  Future<void> setStableVolume(bool on) async {
    _stableVolume = on;
    await _applyStableVolume();
    notifyListeners();
  }

  Future<void> _applyStableVolume() async {
    final audio = _audio;
    if (audio == null) return;
    // On a platform with no filter set this is not a nicety to attempt and
    // swallow: the attempt itself is what poisoned the player. Skip it.
    if (!_levelsAvailable) {
      if (!_stableVolume) await _clearFilter(audio);
      return;
    }
    try {
      // `dynaudnorm` with a 200 ms window: fast enough to catch a spoken
      // sentence, slow enough not to pump on music.
      final filter = _stableVolume ? 'dynaudnorm=f=200:g=15' : '';
      await (audio.platform as dynamic).setProperty('af', filter);
    } catch (e) {
      // Whichever way it failed, stop asking. Playback continues with the
      // original mix, which is a mix, not a dead player.
      _levelsAvailable = false;
      diag.Diagnostics.record('stable volume', e);
    }
  }

  /// Drop any filter that is set, for the platforms that can hold one.
  Future<void> _clearFilter(Player audio) async {
    try {
      await (audio.platform as dynamic).setProperty('af', '');
    } catch (_) {
      // Nothing to undo, or nothing that can be undone. Either way, not fatal.
    }
  }

  /// Switch to another audio track without losing the place.
  ///
  /// Orin plays the audio track in its own player, so "switching language" is
  /// opening the other URL at the same position — no muxing, no gap beyond the
  /// time it takes the new track to start.
  Future<void> switchAudio(core.StreamFormat format) async {
    final old = _audio;
    if (old == null) return;
    final at = _position;
    final wasPlaying = _playing;
    try {
      final next = Player();
      await next.setVolume(_volume * 100);
      await next.setRate(_speed);
      await next.open(Media(format.url), play: false);
      _wire(next, label: 'audio');
      _audio = next;
      _audioFormat = format;
      await _applyStableVolume();
      if (at > Duration.zero) await next.seek(at);
      if (wasPlaying) await next.play();
      await old.dispose();
    } catch (e) {
      _error = '$e';
      diag.Diagnostics.record('audio switch', e);
    }
    notifyListeners();
  }

  /// Background playback: drop the video renderer, keep audio running.
  Future<void> setAudioOnly(bool audioOnly) async {
    if (_audio == null) return;
    final at = _position;
    final wasPlaying = _playing;
    if (audioOnly) {
      await _video?.dispose();
      _video = null;
      _controller = null;
    } else if (_info != null) {
      final fmt = _info!.bestVideo;
      if (fmt != null) {
        _video = Player();
        _controller = VideoController(_video!);
        await _video!.setVolume(0);
        await _video!.open(Media(fmt.url), play: false);
        await _video!.seek(at);
        if (wasPlaying) await _video!.play();
      }
    }
    notifyListeners();
  }

  /// Called when the stream ends, with the final position — the watch page
  /// persists history from it so a finished video is not resumed at the end.
  void Function(Duration position)? _saveHistory;
  set onCompleted(void Function(Duration position)? handler) =>
      _saveHistory = handler;

  /// Attach an external subtitle track (`null` turns subtitles off).
  ///
  /// media_kit renders VTT itself, so nothing is downloaded or parsed here —
  /// YouTube's `timedtext` endpoint already speaks WebVTT.
  Future<void> setCaption(core.Caption? caption) async {
    _caption = caption;
    final v = _video;
    if (v != null) {
      await v.setSubtitleTrack(
        caption == null
            ? SubtitleTrack.no()
            : SubtitleTrack.uri(caption.vttUrl, title: caption.name),
      );
    }
    notifyListeners();
  }

  /// Pause playback after [after]. Passing `null` cancels the timer.
  void setSleepTimer(Duration? after) {
    _sleepTick?.cancel();
    _sleepTick = null;
    if (after == null) {
      _sleepRemaining = null;
      notifyListeners();
      return;
    }
    _sleepRemaining = after;
    _sleepTick = Timer.periodic(const Duration(seconds: 1), (timer) {
      final left = _sleepRemaining;
      if (left == null) return timer.cancel();
      final next = left - const Duration(seconds: 1);
      if (next <= Duration.zero) {
        timer.cancel();
        _sleepTick = null;
        _sleepRemaining = null;
        unawaited(pause());
      } else {
        _sleepRemaining = next;
      }
      notifyListeners();
    });
    notifyListeners();
  }

  Future<void> close() async {
    _sync?.cancel();
    _sync = null;
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    await _video?.dispose();
    await _audio?.dispose();
    _video = null;
    _audio = null;
    _controller = null;
    _audioFormat = null;
    _single = false;
    _ready = false;
    _playing = false;
    _position = Duration.zero;
    _duration = Duration.zero;
    _skipped.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    _sync?.cancel();
    _sleepTick?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _video?.dispose();
    _audio?.dispose();
    super.dispose();
  }
}
