import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'diagnostics.dart' as diag;

import 'live_edge.dart';
import 'sponsor_skip.dart';

export 'live_edge.dart' show kLiveEdgeThreshold, isBehindLiveEdgeAt;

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

  /// `auto` | `hardware` | `software` — see [OrinSettings.videoOutput]. The
  /// watch page pushes the stored choice in before it opens a stream.
  String _videoOutput = 'auto';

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

  /// When the current stream was opened, for [endedImmediately].
  DateTime? _openedAt;
  core.Caption? _caption;
  Duration? _sleepRemaining;
  Timer? _sleepTick;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  double _speed = 1;
  double _volume = 1;
  String? _error;

  /// mpv's cache state, as it reports it. False until told otherwise.
  bool _buffering = false;

  /// True when playback runs off one URL (an HLS manifest) instead of the
  /// two DASH tracks. Some player responses offer only that.
  bool _single = false;

  /// The picture, as mpv reports it. Zero until the first frame is decoded.
  ///
  /// This exists because "audio is playing and the screen is a rectangle" is a
  /// failure mode that no error stream reports: the audio track opens fine, mpv
  /// has nothing to say, and the user sees a colour. Watching for a frame and
  /// saying so is the difference between a bug and a mystery.
  int _videoWidth = 0;
  int _videoHeight = 0;
  bool _videoStalled = false;
  Timer? _stallTimer;

  /// The video URL currently open, so a stalled picture can be re-opened.
  String? _lastVideoUrl;

  /// True once the video output has been rebuilt on the CPU path for this
  /// video. It is a one-shot: if software rendering also produces no frame,
  /// the answer is a message, not a third attempt.
  bool _usingSoftwareOutput = false;

  /// How long a video track may take to produce a frame before we call it.
  static const stallTimeout = Duration(seconds: 6);

  final List<StreamSubscription<dynamic>> _subs = [];

  VideoController? get controller => _controller;

  /// True once this player has produced a picture for the current video.
  bool get hasPicture => _videoWidth > 0 && _videoHeight > 0;

  /// True when the video track has produced nothing for [stallTimeout] while
  /// audio is running. The page turns this into a sentence and a button.
  bool get videoStalled => _videoStalled;

  /// mpv's own idea of the frame size, for the aspect ratio and for the
  /// diagnostics line.
  ({int width, int height})? get frameSize =>
      hasPicture ? (width: _videoWidth, height: _videoHeight) : null;

  /// True while mpv is filling its cache: the player is alive, but there is
  /// nothing to show yet. Small surfaces (the mini player) paint a spinner for
  /// it instead of a frozen frame that looks like a hang.
  bool get isBuffering => _buffering;

  bool get isReady => _ready;

  /// True when this engine has a stream open (it was opened and not closed).
  ///
  /// The watch page asks this before deciding whether expanding from the mini
  /// player has to resolve a stream again — and the answer must be about the
  /// engine, not about the widget that is painting it.
  bool get hasStream => _openedAt != null && _info != null;

  /// Seconds of media buffered ahead of the playhead, for the player's buffer
  /// health chip. media_kit reports the demuxer cache; zero when nothing is open.
  Duration get bufferAhead {
    final b = _audio?.state.buffer ?? _video?.state.buffer;
    return b ?? Duration.zero;
  }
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
  String? get error => _error;

  /// One URL carrying both tracks (HLS) rather than the usual pair.
  bool get isSingleStream => _single;
  core.StreamInfo? get info => _info;
  List<core.SponsorSegment> get segments => _segments;

  /// True once the audio track reports end-of-stream. The page uses this to
  /// auto-advance; it is reset by the next [open].
  bool get isCompleted => _completed;

  /// The active subtitle track, if any.
  core.Caption? get caption => _caption;

  /// Time left on the sleep timer, `null` when no timer is set.
  Duration? get sleepRemaining => _sleepRemaining;

  double get aspectRatio {
    final size = frameSize;
    if (size != null) return size.width / size.height;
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
    await _endPlayback();
    _info = info;
    _segments = segments;
    _error = null;
    _completed = false;
    _openedAt = DateTime.now();
    _caption = null;
    _single = false;

    try {
      if (audioFormat == null) {
        throw StateError('stream has no audio track');
      }

      final audio = _audioPlayer();
      await audio.setVolume(_volume * 100);
      await audio.setRate(_speed);
      await audio.open(Media(audioFormat.url), play: false);

      if (!audioOnly) {
        _lastVideoUrl = videoFormat.url;
        _usingSoftwareOutput = false;
        final video = _videoPlayer();
        await video.setVolume(0); // audio comes from the other player
        await video.setRate(_speed);
        await video.open(Media(videoFormat.url), play: false);
        _armStallWatch();
      }

      _wire(audio, label: 'audio');

      final video = _video;
      if (video != null && !audioOnly) {
        _wire(video, label: 'video', clock: false);
        _watchPicture(video);
      }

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

  /// The audio player, created once and kept.
  ///
  /// The old code built a fresh `Player` (and a fresh `VideoController`, which
  /// owns a libmpv video texture) for every video and disposed the old pair.
  /// On Linux the *second* texture is the one that comes up empty: the first
  /// video plays, every video after it paints a flat colour with the audio
  /// running. One video output for the process, re-opened with new media, is how
  /// mpv is meant to be driven, and it is what every video app does.
  Player _audioPlayer() {
    final existing = _audio;
    if (existing != null) return existing;
    return _audio = Player();
  }

  Player _videoPlayer() {
    final existing = _video;
    if (existing != null) return existing;
    return _createVideoPlayer(software: _softwareOutput);
  }

  /// Sets how frames reach the window. Takes effect on the next video, because
  /// the video output is built with the player.
  void setVideoOutput(String mode) => _videoOutput = mode;

  /// `auto` means software on Linux: the GL interop path there is the one that
  /// shows a flat colour while the audio plays, and a correct picture beats a
  /// faster wrong one.
  bool get _softwareOutput => switch (_videoOutput) {
        'software' => true,
        'hardware' => false,
        _ => !kIsWeb && defaultTargetPlatform == TargetPlatform.linux,
      };

  Player _createVideoPlayer({required bool software}) {
    final player = Player();
    _video = player;
    // Hardware interop (GL texture sharing) is the fast path and the one that
    // fails silently: mpv decodes, the texture exists, and the screen shows a
    // flat colour. `enableHardwareAcceleration: false` makes mpv hand over
    // frames on the CPU, which costs some efficiency and always draws.
    _controller = VideoController(
      player,
      configuration: VideoControllerConfiguration(
        enableHardwareAcceleration: !software,
      ),
    );
    return player;
  }

  /// Watches for the first decoded frame of the current video.
  void _watchPicture(Player player) {
    _subs.add(
      player.stream.videoParams.listen((params) {
        final w = params.w ?? 0;
        final h = params.h ?? 0;
        if (w <= 0 || h <= 0) return;
        if (_videoWidth == w && _videoHeight == h && !_videoStalled) return;
        _videoWidth = w;
        _videoHeight = h;
        _videoStalled = false;
        _stallTimer?.cancel();
        notifyListeners();
      }),
    );
  }

  /// Starts the clock on "does this video track actually produce a picture".
  void _armStallWatch() {
    _stallTimer?.cancel();
    _videoWidth = 0;
    _videoHeight = 0;
    _videoStalled = false;
    _stallTimer = Timer(stallTimeout, () async {
      if (hasPicture || !_ready) return;
      diag.Diagnostics.record(
        'video track',
        'no frame after ${stallTimeout.inSeconds}s '
            '(${_info?.videoId ?? '?'} ${_info?.bestVideo?.qualityLabel ?? ''})',
      );
      if (!_usingSoftwareOutput) {
        // One silent retry on the CPU path before telling the user anything:
        // a broken hardware-interop path is the common cause of "audio plays,
        // picture is a colour", and it costs one re-open to rule out.
        _usingSoftwareOutput = true;
        await _reopenPictureOnCpu();
        return;
      }
      _videoStalled = true;
      notifyListeners();
    });
  }

  /// Swaps only the video track, at the position the audio is already at.
  ///
  /// The player used to answer a quality change by re-opening the whole stream —
  /// which means re-opening the audio too, and a second of silence while both
  /// tracks re-buffer. The audio player *is* the clock here, so it keeps running
  /// and the new video track is seeked onto it; the sync loop corrects the last
  /// few milliseconds.
  ///
  /// Returns false when there is nothing to switch to (audio-only playback, or a
  /// single-track HLS stream).
  Future<bool> switchVideo(core.StreamFormat format) async {
    final player = _video;
    if (player == null || _single) return false;
    final at = _audio?.state.position ?? _position;
    try {
      diag.Diagnostics.record(
        'quality',
        'switch to ${format.qualityLabel ?? format.itag} at ${at.inSeconds}s',
      );
      await player.open(Media(format.url), play: false);
      await player.seek(at);
      // The video player is muted and it was playing before the swap only if the
      // session is; `play()` here would start a video-only stream at 1× while the
      // audio is paused.
      if (_playing) await player.play();
      _lastVideoUrl = format.url;
      _videoWidth = 0;
      _videoHeight = 0;
      _armStallWatch();
      notifyListeners();
      return true;
    } catch (e) {
      diag.Diagnostics.record('quality', 'switch failed: $e');
      return false;
    }
  }

  /// Rebuilds the video output without hardware interop and resumes in place.
  ///
  /// Only the *video* player is rebuilt; the audio player keeps running, so the
  /// user hears no gap and the clock does not jump.
  Future<void> _reopenPictureOnCpu() async {
    final url = _lastVideoUrl;
    if (url == null) return;
    final at = _playing ? (_audio?.state.position ?? _position) : _position;
    try {
      await _video?.dispose();
      final player = _createVideoPlayer(software: true);
      await player.setVolume(0);
      await player.setRate(_speed);
      _watchPicture(player);
      await player.open(Media(url), play: false);
      await player.seek(at);
      if (_playing) await player.play();
      diag.Diagnostics.record(
        'video track',
        're-opened on the CPU output after ${stallTimeout.inSeconds}s '
            'without a frame',
      );
      _armStallWatch();
      notifyListeners();
    } catch (e) {
      _videoStalled = true;
      diag.Diagnostics.record('video track', 'CPU output failed: $e');
      notifyListeners();
    }
  }

  /// Plays one URL that carries both tracks — an HLS manifest.
  ///
  /// Some player responses come back with no DASH URLs at all and only
  /// `hlsManifestUrl`. mpv understands HLS natively, so instead of failing the
  /// video we play the manifest: one player, no sync, nothing to mux.
  Future<void> openSingle(
    core.StreamInfo info, {
    required String url,
    Duration startAt = Duration.zero,
    bool audioOnly = false,
    List<core.SponsorSegment> segments = const [],
  }) async {
    await _endPlayback();
    _info = info;
    _segments = segments;
    _error = null;
    _completed = false;
    _caption = null;
    _single = true;

    try {
      // The audio player is not used for a single stream: one manifest carries
      // both. Stop it so it cannot play over the picture.
      await _audio?.stop();
      final player = _videoPlayer();
      await player.setVolume(_volume * 100);
      await player.setRate(_speed);
      _wire(player, label: 'hls');
      _watchPicture(player);
      await player.open(Media(url), play: false);
      _armStallWatch();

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
        player.stream.buffering.listen((b) {
          if (_buffering == b) return;
          _buffering = b;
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
        _error = '$label: $e';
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
  /// Keep the video player near the audio clock.
  Future<void> _resync() async {
    if (_single) return; // nothing to keep in sync
    if (_seeking) return; // a seek is already saying where to be
    final settled = _settledAt;
    if (settled != null &&
        DateTime.now().difference(settled) < _settleWindow) {
      return;
    }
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
    // Same rule for every caller, not just the button: a play() at EOF restarts
    // rather than silently doing nothing.
    if (atEnd && _duration > Duration.zero) await seek(Duration.zero);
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

  /// True when the playhead is at (or within half a second of) the end, or the
  /// stream has reported completion.
  ///
  /// This is the state the player used to get stuck in: a video that opened on
  /// its last second — a resume from history, a `?t=` link, a stream that hit
  /// EOF early — left `play()` doing nothing at all, because mpv at EOF has no
  /// frame to resume. Every control then looked dead: play did nothing, seeking
  /// right did nothing, and the picture was black. "Restart from the beginning"
  /// is the only sane meaning of *play* at EOF.
  /// Did the stream report its end within a few seconds of opening?
  ///
  /// A three-minute video cannot finish three seconds after it starts. When it
  /// does, the *player* failed — no audio output device is the usual cause, and
  /// mpv answers that by ending the stream at once. Treating that as "watched to
  /// the end" is what turns a device problem into a broken app: the picture stops
  /// on a black frame, playing again does nothing, and the autoplay chain starts
  /// counting down to the next video, which ends the same way.
  bool get endedImmediately {
    final opened = _openedAt;
    if (opened == null || !_completed) return false;
    final elapsed = DateTime.now().difference(opened);
    return elapsed < const Duration(seconds: 3) &&
        _duration > const Duration(seconds: 30);
  }

  bool get atEnd {
    if (_completed) return true;
    if (_duration <= Duration.zero) return false;
    return _position >= _duration - const Duration(milliseconds: 500);
  }

  Future<void> toggle() async {
    if (!_playing && atEnd) {
      // Play from the end means "watch it again", not "sit there".
      await seek(Duration.zero);
      await play();
      return;
    }
    return _playing ? pause() : play();
  }

  /// True while a seek is being applied to both players.
  ///
  /// The sync loop used to keep running during a seek: it saw the audio land
  /// first, decided the video was behind by more than the tolerance, and seeked
  /// the video *again* — then again on the next tick. On a long seek that is a
  /// burst of video re-opens, which is exactly the "picture breaks up and half
  /// the video is skipped" report. Nothing corrects the drift faster than the
  /// seek that is already in flight.
  bool _seeking = false;

  /// A short quiet window after a seek, before drift correction resumes.
  ///
  /// mpv needs a moment to decode from the new position; measuring drift inside
  /// that window measures the seek, not the sync.
  DateTime? _settledAt;

  static const _settleWindow = Duration(milliseconds: 600);

  Future<void> seek(Duration to) async {
    _seeking = true;
    try {
      await _audio?.seek(to);
      await _video?.seek(to);
    } finally {
      _seeking = false;
      _settledAt = DateTime.now();
    }
    _position = to;
    // Seeking is an explicit "I want to be here", so the completed flag has to
    // clear — otherwise a single backwards seek after the end leaves the player
    // convinced it is finished and the autoplay card stays up.
    _completed = false;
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

  /// Background playback: keep the audio running, let the picture go.
  ///
  /// This used to dispose the video `Player` and build a new one when the user
  /// came back, which is the same texture churn that broke the second video.
  /// The player stays; only its media stops.
  Future<void> setAudioOnly(bool audioOnly) async {
    if (_audio == null) return;
    final at = _position;
    final wasPlaying = _playing;
    if (audioOnly) {
      await _video?.stop();
      _stallTimer?.cancel();
      _videoWidth = 0;
      _videoHeight = 0;
      _videoStalled = false;
    } else {
      final fmt = _info?.bestVideo;
      if (fmt != null) {
        final video = _videoPlayer();
        await video.setVolume(0);
        await video.open(Media(fmt.url), play: false);
        await video.seek(at);
        if (wasPlaying) await video.play();
        _armStallWatch();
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

  /// Stops playback and forgets the video, but **keeps the players**.
  ///
  /// Playback is a service, not a per-page object: one audio player and one
  /// video player for the life of the process. Everything that used to dispose
  /// them here (leaving the watch page, opening the next video) is what made the
  /// second video come up with no picture.
  Future<void> close() async {
    await _endPlayback();
    await _audio?.stop();
    await _video?.stop();
    _info = null;
    notifyListeners();
  }

  /// The per-video half of [close]: timers, listeners, clocks.
  Future<void> _endPlayback() async {
    _sync?.cancel();
    _sync = null;
    _stallTimer?.cancel();
    _stallTimer = null;
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    _single = false;
    _ready = false;
    _playing = false;
    _position = Duration.zero;
    _duration = Duration.zero;
    _videoWidth = 0;
    _videoHeight = 0;
    _videoStalled = false;
    _usingSoftwareOutput = false;
    _lastVideoUrl = null;
    _skipped.clear();
  }

  @override
  void dispose() {
    _sync?.cancel();
    _sleepTick?.cancel();
    _stallTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    _video?.dispose();
    _audio?.dispose();
    _video = null;
    _audio = null;
    _controller = null;
    super.dispose();
  }
}
