import 'dart:async';
import 'dart:io' show Platform;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:media_kit_video/media_kit_video.dart' as mk;

import '../../data/buffer_range.dart';
import '../../data/models.dart';
import '../../data/player_engine.dart';
import '../../data/captions.dart';
import '../../data/sponsor_skip.dart';
import '../../data/player_surface.dart';
import '../../data/quality_menu.dart';
import '../../data/repeat.dart';
import '../../data/session.dart';
import '../../data/playback_host.dart';
import '../../data/playback_queue.dart';
import '../../data/platform_pip.dart';
import 'download_sheet.dart';
import 'gesture_policy.dart';
import 'chrome_visibility.dart';
import 'rotation_policy.dart';
import 'playback_cluster.dart';
import 'player_chrome_button.dart';
import 'scrub_bar.dart';
import 'player_gestures.dart';
import 'player_insets.dart';
import 'player_menu.dart';
import 'player_status_overlays.dart';
import 'player_shortcuts.dart';
import 'player_sheets.dart';
import 'queue_sheet.dart';
import 'autoplay_overlay.dart';
import '../../design/media_widgets.dart';
import '../../design/skeleton.dart';
import '../../design/orin_glass.dart';
import '../../design/orin_icon.dart';
import '../../design/orin_icons.dart';
import '../../design/tokens.dart';
import '../channel/channel_page.dart';
import '../../data/orin_links.dart' show watchUrl;

/// Watch page.
///
/// Plays the video-only and audio-only DASH tracks side by side (PlayerEngine),
/// overlays SponsorBlock segments on the scrub bar, and keeps the rest of the
/// page — description links, comments, up next — in the same scroll view, like
/// the upstream app.
class WatchPage extends StatefulWidget {
  const WatchPage({
    super.key,
    required this.videoId,
    this.initial,
    this.startAt,
  });

  final String videoId;
  final Video? initial;

  /// Where to start, from a deep link's `?t=`. Overrides the resume position:
  /// if somebody sent you a link to 12:04, that is what they meant.
  final Duration? startAt;

  @override
  State<WatchPage> createState() => _WatchPageState();
}

class _WatchPageState extends State<WatchPage> with WidgetsBindingObserver {
  final _engine = PlayerEngine();

  core.StreamInfo? _info;
  List<core.SponsorSegment> _segments = const [];
  core.VideoDescription? _description;
  List<Video> _related = const [];
  List<core.CommentItem> _comments = const [];
  String? _commentsPage;
  ({int likes, int dislikes, double rating})? _ryd;

  bool _loading = true;
  String? _error;

  /// Touch lock: the picture ignores taps and gestures until it is unlocked.
  /// Runtime only — a lock is per-video, not a preference.
  bool _locked = false;

  /// Where the next open should start, when it is not the usual resume point —
  /// a quality change reopens the stream and must not jump to the start.
  Duration? _pendingStart;
  bool _showChrome = true;
  bool _descriptionExpanded = false;
  bool _commentsOpen = false;
  bool _loadingComments = false;
  bool _fullscreen = false;
  bool _saved = false;
  double _dim = 0;

  /// The rate to come back to after a hold-to-2x, or null when not holding.
  double? _speedBeforeHold;

  /// Autoplay countdown state. [_pendingAdvance] is what runs when the timer
  /// reaches zero; [_countdownLeft] is what the overlay draws.
  Timer? _countdownTimer;
  int? _countdownLeft;
  VoidCallback? _pendingAdvance;
  String _nextTitle = '';
  String _nextChannel = '';

  /// Set when the engine was handed to [PlaybackHost]; dispose must then leave
  /// it alone.
  bool _adopted = false;
  Timer? _hideTimer;
  Timer? _historyTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _engine.addListener(_onEngine);
    _engine.onCompleted = _onCompleted;
    // Whatever is playing is the queue's current item, whether it came from the
    // queue, a link, or a recommendation. setCurrent is a no-op when the id is
    // already current, so this is safe on every open.
    PlaybackQueue.instance.setCurrent(widget.videoId);
    _load();
  }

  /// Background pause. Only `paused`/`hidden` count — `inactive` fires when a
  /// dialog or a notification shade appears, and pausing for that would stop
  /// the video every time the user pulled down the shade.
  /// True when the device turning is what put the player in fullscreen, so
  /// turning it back is allowed to take it out again. A fullscreen the person
  /// asked for stays until they leave it.
  bool _fullscreenByRotation = false;

  @override
  void didChangeMetrics() {
    final view = View.maybeOf(context);
    if (view == null) return;
    final size = view.physicalSize / view.devicePixelRatio;
    final landscape = size.width > size.height;
    // A desktop window is not a phone held sideways: resizing a window must not
    // throw the player into fullscreen.
    if (_desktop) return;
    final action = rotationAction(
      landscape: landscape,
      orientation: Session.library.settings.fullscreenOrientation,
      fullscreen: _fullscreen,
      byRotation: _fullscreenByRotation,
    );
    switch (action) {
      case RotationAction.none:
        return;
      case RotationAction.enterFullscreen:
        _fullscreenByRotation = true;
        _toggleFullscreen();
      case RotationAction.exitFullscreen:
        _fullscreenByRotation = false;
        _toggleFullscreen();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final leaving =
        state == AppLifecycleState.paused || state == AppLifecycleState.hidden;

    if (!Session.library.settings.pauseOnBackground) {
      // Background playback: keep the sound and drop the picture. The video
      // player is a GL surface nobody is looking at, and on a phone it is the
      // difference between an hour of audio and twenty minutes of battery.
      if (leaving && _engine.isPlaying) {
        unawaited(_engine.setAudioOnly(true));
        _audioOnlyForBackground = true;
      } else if (!leaving && _audioOnlyForBackground) {
        _audioOnlyForBackground = false;
        unawaited(_engine.setAudioOnly(false));
      }
      return;
    }

    if (leaving && _engine.isPlaying) _engine.pause();
  }

  /// True when the video track was dropped because the app went away, so coming
  /// back knows to put it back. A user who chose audio-only keeps it.
  bool _audioOnlyForBackground = false;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hideTimer?.cancel();
    _historyTimer?.cancel();
    _countdownTimer?.cancel();
    _engine.removeListener(_onEngine);
    if (!_adopted) {
      // The page is going away for good, so the card goes with it. When playback
      // was handed to the mini player, `_adopted` is true and the host owns the
      // broadcast from here on.
      unawaited(PlaybackHost.instance.broadcast.shut());
      _engine.dispose();
    }
    if (_fullscreen) {
      SystemChrome.setPreferredOrientations(DeviceOrientation.values);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    super.dispose();
  }

  void _onEngine() {
    if (!mounted) return;
    // The screen stays on while something is playing, and goes back to its own
    // timeout the moment it is not — a flag set once at open would keep the
    // display awake through a paused video forever.
    unawaited(
      PlaybackHost.instance.broadcast.audio.setKeepAwake(_engine.isPlaying),
    );
    setState(() {});
    // Persist watch progress every ~10 s of playback, not on every tick.
    _historyTimer ??= Timer(const Duration(seconds: 10), () {
      _historyTimer = null;
      _saveHistory();
    });
  }

  void _saveHistory() {
    final info = _info;
    if (info == null) return;
    Session.library.recordWatch(
      HistoryEntry(
        videoId: info.videoId,
        title: info.title,
        channel: info.author,
        channelId: info.channelId,
        thumbnail: info.thumbnails.isEmpty ? '' : info.thumbnails.last,
        positionSeconds: _engine.position.inSeconds,
        durationSeconds: info.durationSeconds,
        durationText: _clock(Duration(seconds: info.durationSeconds)),
        watchedAt: DateTime.now(),
      ),
      positionSeconds: _engine.position.inSeconds,
    );
  }

  Future<void> _load({bool refresh = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final info = await Session.api.streams(widget.videoId, refresh: refresh);
      final settings = Session.library.settings;
      final segments = settings.skipSponsor
          ? await Session.api.sponsors(
              widget.videoId,
              categories: settings.sponsorCategories,
            )
          : <core.SponsorSegment>[];

      if (!mounted) return;
      _engine.skipMode = settings.skipSponsor
          ? sponsorSkipModeFromId(settings.sponsorSkipMode)
          : SponsorSkipMode.off;
      _info = info;
      _segments = segments;
      _saved = Session.library.isSaved(info.videoId);

      // Asked once per open, and only when the limit could change the answer:
      // the probe is cheap (cached 20 s) but a channel round-trip before the
      // first frame is not free.
      final metered =
          settings.mobileDataLimit ? await Session.net.isMetered() : false;

      final saved = Session.library.history
          .where((h) => h.videoId == widget.videoId)
          .firstOrNull;
      final resume = settings.keepWatchHistory &&
          settings.rememberPositions &&
          saved != null &&
          !saved.isFinished;
      final startAt = _pendingStart ??
          widget.startAt ??
          (resume ? Duration(seconds: saved.positionSeconds) : Duration.zero);
      _pendingStart = null;

      // Two plans: a DASH pair, or one HLS manifest when that is all YouTube
      // offered. The second exists because some sessions return no DASH URLs
      // at all, and mpv plays HLS natively.
      final video = Session.api.pickVideo(
        info,
        effectiveQualityHeight(
          maxVideoHeight: settings.maxVideoHeight,
          dataSaver: settings.dataSaver,
          // The Android bridge already answers this for downloads
          // (`NetworkGuard` over `dev.orin.orintube/network`); the ceiling asks
          // the same question through the same cache. Desktops report
          // unmetered, which is what they are.
          onMobileData: metered && settings.mobileDataLimit,
          mobileDataLimit: settings.mobileDataLimit,
        ),
        codec: settings.codecPreference,
      );
      final audio = Session.api.pickAudio(
        info,
        quality: settings.audioQuality,
      );
      final hls = info.hlsUrl;
      if (video != null && audio != null) {
        await _engine.open(
          info,
          videoFormat: video,
          audioFormat: audio,
          startAt: startAt,
          audioOnly: settings.audioOnly,
          segments: segments,
        );
      } else if (hls != null && hls.isNotEmpty) {
        await _engine.openSingle(
          info,
          url: hls,
          startAt: startAt,
          audioOnly: settings.audioOnly,
          segments: segments,
        );
      } else {
        throw StateError(
          'this response has neither a DASH pair nor an HLS manifest',
        );
      }
      // The setting is applied to every new stream: a filter that only takes
      // effect after someone opens the menu is a filter that looks broken.
      unawaited(_engine.setStableVolume(settings.stableVolume));
      // Background audio follows this engine from now on: the lock screen gets
      // a card, and its buttons come back as commands.
      PlaybackHost.instance.broadcast.attach(_engine);
      setState(() => _loading = false);
      _scheduleHide();

      // The default caption language, if one is set. Applied after the player
      // is open so a failed track cannot stop playback; `setCaption` is the same
      // call the captions sheet uses, so the switch behaves identically.
      final wanted = pickPreferredCaption(
        info.captions,
        settings.defaultCaptionLang,
      );
      if (wanted != null) unawaited(_engine.setCaption(wanted));

      // Secondary surfaces load after playback starts — never block the player.
      unawaited(_loadExtras());
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  // ───────────────────────────────────────────────────────── player sheets ──

  // ────────────────────────────────────────────────────────────── actions ──

  DownloadEntry? get _download => Session.library.downloads
      .where((d) => d.videoId == widget.videoId)
      .firstOrNull;

  String get _downloadState => _download?.state ?? '';

  double get _downloadProgress => _download?.progress ?? 0;

  void _explainNoAccount() {
    showPlayerToast(
      context,
      'Likes need a Google account. Orin has none — counts are read from '
      'Return YouTube Dislike instead.',
      asset: OrinIcons.info,
    );
  }

  Future<void> _share() async {
    // Two links, because they are two different messages: "watch this" and
    // "watch this bit". Sending the timecode form when somebody wanted the
    // video from the start is the kind of small wrongness a share sheet fixes.
    final at = _engine.position;
    final plain = watchUrl(widget.videoId);
    final timed = watchUrl(widget.videoId, at: at);
    String? choice;
    if (at.inSeconds < 5) {
      choice = plain;
    } else {
      choice = await showModalBottomSheet<String>(
        context: context,
        backgroundColor: OrinColor.bg1,
        barrierColor: OrinColor.scrim,
        builder: (sheet) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const OrinIcon(OrinIcons.share, size: 18),
                title: Text(
                  'Copy link from the start',
                  style: OrinType.body.copyWith(fontSize: 13.5),
                ),
                subtitle: Text(
                  plain,
                  style: OrinType.caption.copyWith(fontSize: 10.5),
                ),
                onTap: () => Navigator.of(sheet).pop(plain),
              ),
              ListTile(
                leading: const OrinIcon(OrinIcons.bookmark, size: 18),
                title: Text(
                  'Copy link at ${_clock(at)}',
                  style: OrinType.body.copyWith(fontSize: 13.5),
                ),
                subtitle: Text(
                  timed,
                  style: OrinType.caption.copyWith(fontSize: 10.5),
                ),
                onTap: () => Navigator.of(sheet).pop(timed),
              ),
              const SizedBox(height: OrinSpace.x2),
            ],
          ),
        ),
      );
    }
    if (choice == null || !mounted) return;
    await Clipboard.setData(ClipboardData(text: choice));
    if (!mounted) return;
    showPlayerToast(context, 'Link copied — $choice', asset: OrinIcons.share);
  }

  void _toggleSaved() {
    final info = _info;
    if (info == null) return;
    Session.library.toggleSaved(
      SavedVideo(
        videoId: info.videoId,
        title: info.title,
        channel: info.author,
        savedAt: DateTime.now(),
        thumbnail: info.thumbnails.isEmpty ? '' : info.thumbnails.last,
        durationText: _clock(Duration(seconds: info.durationSeconds)),
      ),
    );
    setState(() => _saved = Session.library.isSaved(info.videoId));
    showPlayerToast(
      context,
      _saved ? 'Saved to your library' : 'Removed from saved',
      asset: OrinIcons.save,
    );
  }

  Future<void> _openSpeed() async {
    final picked = await showSpeedSheet(context, current: _engine.speed);
    if (!mounted || picked == null) return;
    await _engine.setSpeed(picked);
  }

  Future<void> _openCaptions() async {
    final captions = _info?.captions ?? const <core.Caption>[];
    final picked = await showCaptionsSheet(
      context,
      captions: captions,
      current: _engine.caption,
      onDownload: _downloadCaption,
    );
    if (!mounted) return;
    if (captions.isEmpty) return;
    await _engine.setCaption(picked);
    if (!mounted) return;
    showPlayerToast(
      context,
      picked == null ? 'Subtitles off' : 'Subtitles: ${picked.name}',
      asset: OrinIcons.captions,
    );
  }

  Future<void> _openSleep() async {
    final after = await showSleepSheet(
      context,
      remaining: _engine.sleepRemaining,
    );
    if (!mounted || after == null) return;
    if (after.inSeconds <= 1) {
      _engine.setSleepTimer(null);
      showPlayerToast(context, 'Sleep timer cancelled', asset: OrinIcons.sleep);
      return;
    }
    _engine.setSleepTimer(after);
    showPlayerToast(
      context,
      'Pausing in ${after.inMinutes} min',
      asset: OrinIcons.sleep,
    );
  }

  Future<void> _openChapters() async {
    final chapters = _info?.chapters ?? const <core.Chapter>[];
    if (chapters.isEmpty) return;
    final at = await showChaptersSheet(
      context,
      chapters: chapters,
      position: _engine.position,
    );
    if (!mounted || at == null) return;
    await _engine.seek(at);
    if (!mounted) return;
    if (!_showChrome) _toggleChrome();
  }

  /// End of stream. Order matters: the queue is the user's own decision about
  /// what comes next, so it wins; only when the queue runs dry does the app fall
  /// back to the first related video, which is a guess.
  /// off → this video → the queue → off. Persisted, so a repeat survives the
  /// page like every other player's does.
  void _cycleRepeat() {
    final current = loopModeFromId(Session.library.settings.repeatMode);
    final next = nextLoopMode(current);
    Session.library.updateSettings(
      Session.library.settings.copyWith(repeatMode: loopModeId(next)),
    );
    setState(() {});
    _toast(loopModeLabel(next));
  }

  void _onCompleted(Duration position) {
    _saveHistory();
    if (!mounted) return;
    setState(() => _showChrome = true);

    final queue = PlaybackQueue.instance;
    // Marked played first: the decision below reads the queue as it will be,
    // not as it was before this video finished.
    queue.markPlayed(widget.videoId);

    final decision = decideAdvance(
      mode: loopModeFromId(Session.library.settings.repeatMode),
      queueHasNext: queue.next != null,
      queueHasItems: !queue.isEmpty,
    );

    switch (decision) {
      case Advance.replayThis:
        _engine.seek(Duration.zero);
        _engine.play();
        return;
      case Advance.restartQueue:
        final first = queue.first;
        if (first != null) {
          _advanceTo(
            title: first.title,
            channel: '',
            advance: () => _playQueued(first),
          );
          return;
        }
        // A queue that says "restart" but has nothing in it is a stop.
        return;
      case Advance.stop:
        return;
      case Advance.playNext:
        final queued = queue.next;
        if (queued != null) {
          _advanceTo(
            title: queued.title,
            channel: '',
            advance: () => _playQueued(queued),
          );
          return;
        }
        // Nothing queued: the related video is the last resort, exactly as before.
        final next = _related.isNotEmpty ? _related.first : null;
        if (next == null) return;
        _advanceTo(
          title: next.title,
          channel: next.channel,
          advance: () => Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (_) => WatchPage(videoId: next.id, initial: next),
            ),
          ),
        );
    }
  }

  /// Runs [advance] now, or after the countdown when there is one.
  ///
  /// The countdown only ever *delays* a decision that has already been made —
  /// repeat and queue logic are untouched, so a cancelled countdown simply
  /// leaves the player sitting at the end of the finished video.
  void _advanceTo({
    required String title,
    required String channel,
    required VoidCallback advance,
  }) {
    final seconds = Session.library.settings.autoplayCountdown;
    if (seconds <= 0) {
      advance();
      return;
    }
    _countdownTimer?.cancel();
    setState(() {
      _countdownLeft = seconds;
      _pendingAdvance = advance;
      _nextTitle = title;
      _nextChannel = channel;
    });
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      final left = (_countdownLeft ?? 1) - 1;
      if (!mounted) {
        t.cancel();
        return;
      }
      if (left <= 0) {
        t.cancel();
        final go = _pendingAdvance;
        setState(() {
          _countdownLeft = null;
          _pendingAdvance = null;
        });
        go?.call();
      } else {
        setState(() => _countdownLeft = left);
      }
    });
  }

  void _cancelCountdown() {
    _countdownTimer?.cancel();
    _countdownTimer = null;
    setState(() {
      _countdownLeft = null;
      _pendingAdvance = null;
    });
  }

  void _playQueued(QueuedVideo item) {
    PlaybackQueue.instance.setCurrent(item.videoId);
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) =>
            WatchPage(videoId: item.videoId, initial: item.toVideo()),
      ),
    );
  }

  /// Saves one caption track next to the downloads. Deliberately a small,
  /// non-blocking action: a subtitle is a few kilobytes, so it does not need a
  /// progress bar, only an honest result.
  Future<void> _downloadCaption(core.Caption caption) async {
    try {
      final file = await Session.api.saveCaption(widget.videoId, caption);
      if (!mounted) return;
      _toast('Saved ${file.uri.pathSegments.last}');
    } catch (e) {
      if (!mounted) return;
      _toast('Could not save subtitles: $e');
    }
  }

  Future<void> _openQueue() async {
    await showQueueSheet(context, onPlay: _playQueued);
  }

  /// "Add to queue" — the one action every list row and the watch page share.
  /// Play-next when the queue is empty (there is nothing to be *after*), append
  /// otherwise, which is what the same button does upstream.
  void _queueThis(Video v) {
    final next = queueVideo(v);
    _toast(next ? 'Playing next: ${v.title}' : 'Added to queue');
  }

  Future<void> _loadExtras() async {
    final settings = Session.library.settings;
    try {
      final results = await Future.wait([
        Session.api.related(widget.videoId),
        Session.api.description(widget.videoId),
      ]);
      if (!mounted) return;
      setState(() {
        _related = results[0] as List<Video>;
        _description = results[1] as core.VideoDescription;
      });
    } catch (_) {}
    if (settings.showDislikes) {
      final ryd = await Session.api.dislikes(widget.videoId);
      if (mounted) setState(() => _ryd = ryd);
    }
  }

  Future<void> _loadComments() async {
    setState(() {
      _commentsOpen = true;
      _loadingComments = _comments.isEmpty;
    });
    if (_comments.isNotEmpty) {
      setState(() => _loadingComments = false);
      return;
    }
    try {
      final page = await Session.api.raw.comments(
        widget.videoId,
        continuation: _commentsPage,
      );
      if (!mounted) return;
      setState(() {
        _comments = page.items;
        _commentsPage = page.nextPage;
        _loadingComments = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingComments = false);
    }
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    // One decision, in `chrome_visibility.dart`, so each clause has a test:
    // paused, buffering and fullscreen all hold the bar, and so does a pointer
    // resting on it.
    final hold = chromeHold(
      playing: _engine.isPlaying,
      buffering: _engine.isBuffering,
      stalled: _stalledNow,
      fullscreen: _fullscreen,
      inUse: _chromeHovered,
    );
    if (hold != null) return;
    _hideTimer = Timer(chromeIdle, () {
      if (mounted) setState(() => _showChrome = false);
    });
  }

  /// A pointer or a finger on the bar itself: the one case the timer must not
  /// count down through.
  bool _chromeHovered = false;

  void _setChromeHover(bool value) {
    if (_chromeHovered == value) return;
    _chromeHovered = value;
    if (value) {
      _hideTimer?.cancel();
      if (!_showChrome) setState(() => _showChrome = true);
    } else {
      _scheduleHide();
    }
  }

  /// Nothing buffered ahead of the playhead while the player claims to be
  /// playing: the second opinion behind [looksStuck], read against the real
  /// engine rather than a mock.
  bool get _stalledNow => looksStuck(
        position: _engine.position,
        bufferedTo: _engine.bufferedTo,
        total: _engine.duration,
      );

  void _toggleChrome() {
    setState(() => _showChrome = !_showChrome);
    if (_showChrome) _scheduleHide();
  }

  /// PiP where the platform has it (Android), the in-app mini player where it
  /// does not (iOS, desktop, Linux). Either way playback keeps running and the
  /// shell takes over the surface.
  Future<void> _minimise() async {
    if (_info == null) return;
    final pip = await PlatformPip.enter();
    if (!mounted) return;
    if (pip) {
      _toast('Playing in picture-in-picture');
      return;
    }
    _adopted = true;
    PlaybackHost.instance.adopt(
      _engine,
      info: _info,
      thumbnail: _info!.thumbnails.isEmpty ? '' : _info!.thumbnails.last,
    );
    if (!mounted) return;
    Navigator.of(context).maybePop();
    if (!Platform.isAndroid) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Minimised — look for the player card')),
      );
    }
  }

  /// The button, the swipe: the person asked for this, so rotation no longer
  /// owns the state and turning the phone upright will not undo it.
  Future<void> _userToggleFullscreen() {
    _fullscreenByRotation = false;
    return _toggleFullscreen();
  }

  Future<void> _toggleFullscreen() async {
    setState(() => _fullscreen = !_fullscreen);
    if (_fullscreen) {
      final lock = fullscreenOrientationsFor(
        Session.library.settings.fullscreenOrientation,
      );
      // `auto` clears any previous lock instead of forcing one, so a phone that
      // was locked to portrait in the last video does not stay locked.
      await SystemChrome.setPreferredOrientations(
        lock ?? DeviceOrientation.values,
      );
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }

  /// Downloads go through the shared queue now, so a playlist download and a
  /// single-tap download are the same code path — one transfer at a time, with
  /// the same persisted state.
  Future<void> _startDownload() async {
    final info = _info;
    if (info == null) return;
    if (Session.library.downloads.any(
      (d) => d.videoId == info.videoId && (d.isDone || d.state == 'queued'),
    )) {
      _toast(
        Session.library.downloads
                .firstWhere((d) => d.videoId == info.videoId)
                .isDone
            ? 'Already saved for offline'
            : 'Already in the download queue',
      );
      return;
    }
    // The choice comes first. The old one-tap download used the playback
    // ceiling silently — no quality shown, no size, no way to ask for 480p.
    final choice = await showDownloadSheet(
      context,
      info: info,
      title: info.title,
      thumbnail: info.thumbnails.isEmpty ? '' : info.thumbnails.last,
    );
    if (choice == null || !mounted) return;

    Session.queue.add(
      Video(
        id: info.videoId,
        title: info.title,
        channel: info.author,
        views: '',
        when: '',
        duration: _clock(Duration(seconds: info.durationSeconds)),
        h1: .62,
        h2: .38,
        channelId: info.channelId,
        thumbnail: info.thumbnails.isEmpty ? '' : info.thumbnails.last,
      ),
      maxHeight: choice.maxHeight,
      audioQuality: choice.audioQuality,
    );
    _toast(
      'Queued — ${choice.videoLabel}, ${formatBytes(choice.bytes)}',
    );
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: OrinType.caption.copyWith(color: OrinColor.ink),
        ),
        backgroundColor: OrinColor.bg2,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(OrinRadius.md),
        ),
      ),
    );
  }

  String _clock(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(h > 0 ? 2 : 1, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    final initial = widget.initial;
    final title = info?.title ?? initial?.title ?? 'Loading…';
    final thumb = info != null && info.thumbnails.isNotEmpty
        ? info.thumbnails.last
        : (initial?.thumbnail ?? '');

    // Two layouts, one page. Below 900 dp the player sits above a scrolling
    // column (the phone layout); at 900 dp and up the player pins to the left
    // and the info column scrolls beside it, which is how video sites use a
    // desktop window and how this page avoids a 1300 px-wide letterbox.
    final player = _PlayerSurface(
      engine: _engine,
      thumbnail: thumb,
      title: title,
      loading: _loading,
      // The engine's own failures (a decoder rejecting the track, a URL
      // that expired) were invisible before: the page only showed what
      // the page itself had caught, so a black rectangle had no reason.
      error: _error ?? _engine.error,
      segments: _segments,
      fullscreen: _fullscreen,
      showChrome: _showChrome,
      onToggleChrome: _toggleChrome,
      onToggleFullscreen: _userToggleFullscreen,
      onRetry: () => _load(refresh: true),
      onDismissError: _engine.dismissError,
      clock: _clock,
      chapters: _info?.chapters ?? const [],
      isLive: _engine.isLive,
      repeatMode: loopModeFromId(
        Session.library.settings.repeatMode,
      ),
      onRepeat: _cycleRepeat,
      onCaptions: _openCaptions,
      onSpeed: _openSpeed,
      onSleep: _openSleep,
      onChapters: _openChapters,
      onMinimise: _minimise,
      volume: _engine.volume,
      dim: _dim,
      onVolume: _engine.setVolume,
      onDim: (v) => setState(() => _dim = v),
      seekStepSeconds: Session.library.settings.seekStepSeconds,
      doubleTapSeek: Session.library.settings.doubleTapSeek,
      holdToSpeedUp: Session.library.settings.holdToSpeedUp,
      onHoldSpeed: _holdSpeed,
      // Desktop keeps the old edge grammar — a mouse does not swipe up for
      // fullscreen, and a pinch on a trackpad is not this gesture.
      onSwipe: _desktop ? null : _onSwipe,
      onZoom: _desktop ? null : _onZoom,
      onChromeHover: _setChromeHover,
      onSettings: _openPlayerMenu,
      onCast: _sayNoCast,
      onNext: _queueNext == null ? null : _playNext,
      onPrevious: _queuePrevious == null ? null : _playPrevious,
      buffering: _engine.isBuffering,
      stalled: _stalledNow,
      locked: _locked,
      ambient: Session.library.settings.ambientMode,
      onUnlock: () => setState(() {
        _locked = false;
        _showChrome = true;
        _scheduleHide();
      }),
      skipOffer: _engine.offeredSkip,
      onSkipOffer: () {
        final s = _engine.offeredSkip;
        if (s != null) _engine.skipSegment(s);
      },
    );

    // The countdown sits over the player, not over the page: a card floating in
    // the middle of the description column would look like an error.
    final playerWithCountdown = _countdownLeft == null
        ? player
        : Stack(
            children: [
              player,
              AutoplayOverlay(
                title: _nextTitle,
                channel: _nextChannel,
                secondsLeft: _countdownLeft!,
                totalSeconds: Session.library.settings.autoplayCountdown,
                onPlayNow: () {
                  final go = _pendingAdvance;
                  _cancelCountdown();
                  go?.call();
                },
                onCancel: _cancelCountdown,
              ),
            ],
          );

    final metaItems = <Widget>[
      Text(title, style: OrinType.title.copyWith(height: 1.25)),
      const SizedBox(height: 6),
      Text(
        [
          if (info != null) '${_compact(info.viewCount)} views',
          if (info != null && info.uploadDate.isNotEmpty) info.uploadDate,
          if (info?.isLive == true) 'LIVE',
        ].join('  ·  '),
        style: OrinType.caption,
      ),
      const SizedBox(height: OrinSpace.x4),

      // action row
      //
      // A Wrap, not a horizontally scrolling Row: in the desktop
      // sidebar the row is 392 dp wide and eight pills do not fit,
      // so the last two — including Download — sat off-screen
      // behind a scroll nobody could see. Wrapping puts them on a
      // second line where they are still tap targets.
      Wrap(
        spacing: OrinSpace.x2,
        runSpacing: OrinSpace.x2,
        children: [
          _Pill(
            icon: OrinIcons.like,
            label: _ryd == null ? 'Like' : _compact(_ryd!.likes),
            onTap: _explainNoAccount,
          ),
          if (_ryd != null)
            _Pill(
              icon: OrinIcons.dislike,
              label: '${_ryd!.dislikes}',
              onTap: _explainNoAccount,
            ),
          _Pill(
            icon: OrinIcons.share,
            label: 'Share',
            onTap: _share,
          ),
          _Pill(
            icon: OrinIcons.download,
            label: switch (_downloadState) {
              'done' => 'Saved',
              'queued' => 'Queued',
              'running' => '${(_downloadProgress * 100).round()}%',
              _ => 'Download',
            },
            onTap: _startDownload,
          ),
          _Pill(
            icon: OrinIcons.save,
            label: _saved ? 'Saved' : 'Save',
            active: _saved,
            onTap: _toggleSaved,
          ),
          _Pill(
            icon: OrinIcons.queue,
            label: 'Queue',
            onTap: _openQueue,
          ),
          _Pill(
            icon: OrinIcons.plus,
            label: 'Play next',
            onTap: () => _queueThis(
              Video(
                id: info?.videoId ?? widget.videoId,
                title: title,
                channel: info?.author ?? '',
                views: '',
                when: '',
                duration: _info == null
                    ? ''
                    : _clock(
                        Duration(
                          seconds: _info!.durationSeconds,
                        ),
                      ),
                h1: 0,
                h2: 0,
                channelId: info?.channelId ?? '',
                thumbnail: thumb,
              ),
            ),
          ),
        ],
      ),

      const SizedBox(height: OrinSpace.x5),

      // channel row
      if (info != null)
        Row(
          children: [
            ChannelDot(name: info.author, size: 40),
            const SizedBox(width: OrinSpace.x3),
            Expanded(
              child: GestureDetector(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => ChannelPage(
                      channelId: info.channelId,
                      name: info.author,
                    ),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      info.author,
                      style: OrinType.body.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      'View channel',
                      style: OrinType.caption.copyWith(
                        color: OrinColor.brand1,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            GestureDetector(
              onTap: () {
                Session.library.toggleSubscription(
                  Subscription(
                    channelId: info.channelId,
                    name: info.author,
                  ),
                );
                setState(() {});
              },
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(
                    OrinRadius.pill,
                  ),
                  gradient: Session.library.isSubscribed(
                    info.channelId,
                  )
                      ? null
                      : OrinColor.brandGradient,
                  color: Session.library.isSubscribed(info.channelId)
                      ? OrinColor.fillMid
                      : null,
                ),
                child: Text(
                  Session.library.isSubscribed(info.channelId)
                      ? 'Subscribed'
                      : 'Subscribe',
                  style: OrinType.caption.copyWith(
                    fontWeight: FontWeight.w700,
                    color: Session.library.isSubscribed(
                      info.channelId,
                    )
                        ? OrinColor.ink2
                        : OrinColor.onBrand,
                  ),
                ),
              ),
            ),
          ],
        ),

      const SizedBox(height: OrinSpace.x4),

      // description
      if (_description != null)
        OrinGlass(
          tier: OrinGlassTier.sm,
          radius: OrinRadius.md,
          sweep: false,
          padding: const EdgeInsets.all(OrinSpace.x3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _description!.text,
                maxLines: _descriptionExpanded ? 100 : 3,
                overflow: TextOverflow.ellipsis,
                style: OrinType.caption.copyWith(height: 1.5),
              ),
              if (_description!.hashtags.isNotEmpty &&
                  _descriptionExpanded) ...[
                const SizedBox(height: OrinSpace.x2),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final tag in _description!.hashtags)
                      Text(
                        tag,
                        style: OrinType.caption.copyWith(
                          color: OrinColor.brand2,
                        ),
                      ),
                  ],
                ),
              ],
              if (_description!.text.length > 140)
                GestureDetector(
                  onTap: () => setState(
                    () => _descriptionExpanded = !_descriptionExpanded,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      _descriptionExpanded ? 'Show less' : 'Show more',
                      style: OrinType.caption.copyWith(
                        color: OrinColor.brand1,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),

      const SizedBox(height: OrinSpace.x5),
    ];

    final commentsItems = <Widget>[
      // comments
      GestureDetector(
        onTap: _loadComments,
        child: Row(
          children: [
            Text(
              'Comments',
              style: OrinType.headline.copyWith(fontSize: 15),
            ),
            const SizedBox(width: 6),
            OrinIcon(
              OrinIcons.chevD,
              size: 14,
              color: OrinColor.ink3,
            ),
          ],
        ),
      ),
      if (_commentsOpen) ...[
        const SizedBox(height: OrinSpace.x3),
        if (_comments.isEmpty && _loadingComments)
          const SkeletonComments(count: 4),
        for (final c in _comments.take(20))
          Padding(
            padding: const EdgeInsets.only(bottom: OrinSpace.x4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ChannelDot(
                  name: c.author,
                  thumbnail: c.authorThumbnail,
                  size: 30,
                ),
                const SizedBox(width: OrinSpace.x3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            c.author,
                            style: OrinType.caption.copyWith(
                              fontWeight: FontWeight.w600,
                              color: OrinColor.ink2,
                              fontSize: 12,
                            ),
                          ),
                          if (c.isPinned) ...[
                            const SizedBox(width: 6),
                            OrinIcon(
                              OrinIcons.pin,
                              size: 11,
                              color: OrinColor.brand1,
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        c.text,
                        style: OrinType.caption.copyWith(
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        '${_compact(c.likeCount)}  ·  ${c.publishedText}',
                        style: OrinType.caption.copyWith(
                          fontSize: 10.5,
                          color: OrinColor.ink3,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],

      const SizedBox(height: OrinSpace.x4),
    ];

    final upNextItems = <Widget>[
      if (_related.isNotEmpty) ...[
        Text(
          'Up next',
          style: OrinType.headline.copyWith(fontSize: 15),
        ),
        const SizedBox(height: OrinSpace.x4),
        // Compact rows: in this column `VideoCard` renders a
        // 392x220 thumbnail, which is one item per screen and the
        // reason the sidebar looked like a second feed instead of
        // a list of what plays next.
        for (final v in _related.take(12))
          Padding(
            padding: const EdgeInsets.only(bottom: OrinSpace.x3),
            child: UpNextRow(
              video: v,
              onTap: () => Navigator.of(context).pushReplacement(
                MaterialPageRoute(
                  builder: (_) => WatchPage(videoId: v.id, initial: v),
                ),
              ),
              onQueue: () => _queueThis(v),
            ),
          ),
      ],
    ];

    // Two panes for the desktop layout, one scroller for the phone layout.
    //
    // The wide layout used to put *everything* — title, actions, description,
    // comments and Up next — in the 392 dp sidebar, which left the area under the
    // player empty and made the page look like a phone screenshot pasted into a
    // desktop window. Title and description belong under the video, where every
    // video site puts them; the sidebar is for what plays next.
    Widget pane(List<Widget> items) => ListView(
          padding: const EdgeInsets.fromLTRB(
            OrinSpace.x3,
            OrinSpace.x3,
            OrinSpace.x3,
            40,
          ),
          children: items,
        );

    final infoPane = ListView(
      padding: const EdgeInsets.fromLTRB(
        OrinSpace.x4,
        OrinSpace.x4,
        OrinSpace.x4,
        120,
      ),
      children: [
        ...metaItems,
        ...commentsItems,
        ...upNextItems,
      ],
    );

    return Scaffold(
      backgroundColor: OrinColor.bg0,
      body: SafeArea(
        top: !_fullscreen,
        bottom: !_fullscreen,
        // The keyboard map only matters with a hardware keyboard; on a phone
        // this Focus node simply never receives key events.
        child: Focus(
          autofocus: true,
          child: CallbackShortcuts(
            bindings: _shortcuts(),
            child: LayoutBuilder(
              builder: (context, box) {
                final wide = box.maxWidth >= 900 && !_fullscreen;
                if (!wide) {
                  return Column(
                    children: [
                      playerWithCountdown,
                      if (!_fullscreen) Expanded(child: infoPane),
                    ],
                  );
                }
                // Size the player from the *height* it is allowed, not from a
                // fraction of the width. `0.62 * width` is what produced a 574 px
                // player floating in a 1180 px window with 380 px of dead space
                // underneath it: the fraction ignores the one constraint a video
                // actually cares about, which is how tall the window is.
                //
                // The sidebar is reserved first (392 dp, the width the "Up next" rows
                // need), then the player takes the smaller of "whatever is left" and
                // "the height available at 16:9". At 1180x780 those are 772 and 1329,
                // so the player grows from 574 to 772 px wide and the page stops
                // looking like a phone screenshot pasted into a desktop window.
                const sidebar = 392.0;
                final availableWidth = box.maxWidth - sidebar - OrinSpace.x4;
                final availableHeight = box.maxHeight - OrinSpace.x4 * 2;
                final playerWidth = availableWidth < availableHeight * 16 / 9
                    ? availableWidth
                    : availableHeight * 16 / 9;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: playerWidth,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(
                          OrinSpace.x4,
                          OrinSpace.x4,
                          0,
                          0,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ClipRRect(
                              borderRadius:
                                  BorderRadius.circular(OrinRadius.md),
                              child: playerWithCountdown,
                            ),
                            // Title, channel, actions and description directly
                            // under the video, scrolling independently of the
                            // sidebar.
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(
                                  left: OrinSpace.x4,
                                  right: OrinSpace.x4,
                                ),
                                child: pane(metaItems),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SizedBox(
                      width: sidebar,
                      child: pane([...upNextItems, ...commentsItems]),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  /// A mouse is not a thumb: swipe-to-fullscreen and pinch-to-zoom are phone
  /// gestures, and on the desktop the same drag is how a person changes volume
  /// without moving to the slider.
  bool get _desktop =>
      Platform.isLinux || Platform.isWindows || Platform.isMacOS;

  /// Swipe up enters fullscreen, down leaves it — or, windowed, collapses into
  /// the mini player, which is what "swipe down to minimise" means.
  void _onSwipe(SwipeIntent intent) {
    switch (intent) {
      case SwipeIntent.enterFullscreen:
        if (!_fullscreen) unawaited(_userToggleFullscreen());
      case SwipeIntent.exitFullscreen:
        if (_fullscreen) unawaited(_userToggleFullscreen());
      case SwipeIntent.collapse:
        unawaited(_minimise());
      case SwipeIntent.none:
        break;
    }
  }

  /// The queue's neighbours. Null when there is nothing there, which is what
  /// dims the buttons instead of hiding them.
  QueuedVideo? get _queueNext => PlaybackQueue.instance.next;
  QueuedVideo? get _queuePrevious => PlaybackQueue.instance.previous;

  void _playNext() {
    final next = _queueNext;
    if (next != null) _playQueued(next);
  }

  void _playPrevious() {
    final previous = _queuePrevious;
    if (previous != null) _playQueued(previous);
  }

  /// Cast is a hint, not a control: Orin has no receiver, no account and no
  /// device list, so the honest answer is a sentence rather than a spinner that
  /// never finds anything.
  void _sayNoCast() => _toast('Casting needs a Google device — Orin does not '
      'ship one.');

  /// The gear: one card listing every player setting, each row opening the
  /// sheet that already exists for it. The brief's menu, in the app's grammar.
  /// The quality sheet: three named choices a person can reason about, then the
  /// explicit heights. Picking one reopens the stream where it was — a quality
  /// change is a re-open, because Orin resolves one track per open rather than
  /// switching ladders mid-play.
  Future<void> _openQuality() async {
    final settings = Session.library.settings;
    final current = qualityIdFor(
      maxVideoHeight: settings.maxVideoHeight,
      dataSaver: settings.dataSaver,
    );
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: OrinColor.scrim,
      builder: (context) => Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(OrinSpace.x3),
            child: SafeArea(
              top: false,
              child: PlayerMenuCard<String>(
                title: 'Quality',
                note: 'A ceiling, not a promise: a video that tops out lower '
                    'plays lower.',
                items: [
                  for (final id in [qualityAuto, qualityHigher, qualitySaver])
                    PlayerMenuItem<String>(
                      label: qualityLabel(id),
                      value: id,
                      detail: qualityDetail(id),
                      selected: id == current,
                    ),
                  for (final height in qualityHeights)
                    PlayerMenuItem<String>(
                      label: '${height}p',
                      value: 'h$height',
                      selected: current == 'h$height',
                    ),
                ],
                onPick: (id) => Navigator.of(context).pop(id),
              ),
            ),
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    final (height, saver) = settingsForQuality(picked);
    Session.library.updateSettings(
      settings.copyWith(maxVideoHeight: height, dataSaver: saver),
    );
    _reopenAtCurrentPosition();
    _toast('Quality: ${qualityLabel(picked)}');
  }

  /// The audio track, offered only when there is more than one to choose from.
  Future<void> _openAudioTracks() async {
    final tracks = _info?.audioStreams ?? const <core.StreamFormat>[];
    if (tracks.length < 2) return;
    final current = _engine.audioTrack;
    final picked = await showModalBottomSheet<core.StreamFormat>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: OrinColor.scrim,
      builder: (context) => Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(OrinSpace.x3),
            child: SafeArea(
              top: false,
              child: PlayerMenuCard<core.StreamFormat>(
                title: 'Audio track',
                items: [
                  for (final track in tracks)
                    PlayerMenuItem<core.StreamFormat>(
                      label: audioTrackLabel(track),
                      value: track,
                      detail: audioTrackDetail(track),
                      selected: identical(track, current) ||
                          (current != null && current.url == track.url),
                    ),
                ],
                onPick: (track) => Navigator.of(context).pop(track),
              ),
            ),
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    _pendingStart = _engine.position;
    await _engine.switchAudio(picked);
    _toast('Audio: ${audioTrackLabel(picked)}');
  }

  /// Reopens the current stream at the playhead — the quality sheet's commit.
  void _reopenAtCurrentPosition() {
    _pendingStart = _engine.position;
    unawaited(_load());
  }

  /// Writes one setting and, when it has a live effect, applies it.
  void _setSetting(OrinSettings next) {
    Session.library.updateSettings(next);
    setState(() {});
  }

  Future<void> _openPlayerMenu() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: OrinColor.scrim,
      builder: (context) => Align(
        alignment: Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(OrinSpace.x3),
            child: SafeArea(
              top: false,
              child: PlayerMenuCard<String>(
                title: 'Playback',
                items: [
                  PlayerMenuItem<String>(
                    label: 'Quality',
                    value: 'quality',
                    detail: qualityLabel(
                      qualityIdFor(
                        maxVideoHeight: Session.library.settings.maxVideoHeight,
                        dataSaver: Session.library.settings.dataSaver,
                      ),
                    ),
                  ),
                  PlayerMenuItem<String>(
                    label: 'Speed',
                    value: 'speed',
                    detail: _engine.speed == 1 ? 'Normal' : '${_engine.speed}×',
                  ),
                  PlayerMenuItem<String>(
                    label: 'Captions',
                    value: 'captions',
                    detail: _engine.caption?.name ?? 'Off',
                  ),
                  // Only when the video actually offers a choice: a row that
                  // opens a sheet with one entry is a row that wastes a tap.
                  if (_engine.audioTrackCount > 1)
                    PlayerMenuItem<String>(
                      label: 'Audio track',
                      value: 'audio',
                      detail: _engine.audioTrack == null
                          ? null
                          : audioTrackLabel(_engine.audioTrack!),
                    ),
                  if (_info?.chapters.isNotEmpty ?? false)
                    const PlayerMenuItem<String>(
                      label: 'Chapters',
                      value: 'chapters',
                    ),
                  PlayerMenuItem<String>(
                    label: 'Sleep timer',
                    value: 'sleep',
                    detail: _engine.sleepRemaining == null
                        ? 'Off'
                        : _clock(_engine.sleepRemaining!),
                  ),
                  PlayerMenuItem<String>(
                    label: 'Loop',
                    value: 'repeat',
                    detail: loopModeLabel(
                      loopModeFromId(Session.library.settings.repeatMode),
                    ),
                  ),
                  PlayerMenuItem<String>(
                    label: 'Stable volume',
                    value: 'stable',
                    // The phone's libmpv has no audio filters, so saying "On"
                    // there would be a switch that does nothing.
                    detail: !_engine.levelsAvailable
                        ? 'Desktop only'
                        : (Session.library.settings.stableVolume
                            ? 'On'
                            : 'Off'),
                  ),
                  PlayerMenuItem<String>(
                    label: 'Ambient mode',
                    value: 'ambient',
                    detail: Session.library.settings.ambientMode ? 'On' : 'Off',
                  ),
                  PlayerMenuItem<String>(
                    label: 'Picture fit',
                    value: 'fit',
                    detail: Session.library.settings.resizeMode == 'zoom'
                        ? 'Fill the screen'
                        : 'Fit inside',
                  ),
                  const PlayerMenuItem<String>(
                    label: 'Lock screen',
                    value: 'lock',
                    detail: 'Stop accidental taps',
                  ),
                  const PlayerMenuItem<String>(
                    label: 'Mini player',
                    value: 'mini',
                  ),
                ],
                onPick: (picked) {
                  Navigator.of(context).pop();
                  switch (picked) {
                    case 'speed':
                      unawaited(_openSpeed());
                    case 'captions':
                      unawaited(_openCaptions());
                    case 'chapters':
                      unawaited(_openChapters());
                    case 'sleep':
                      unawaited(_openSleep());
                    case 'repeat':
                      _cycleRepeat();
                    case 'fit':
                      _onZoom(
                        Session.library.settings.resizeMode == 'zoom'
                            ? ZoomIntent.fit
                            : ZoomIntent.fill,
                      );
                    case 'quality':
                      unawaited(_openQuality());
                    case 'audio':
                      unawaited(_openAudioTracks());
                    case 'stable':
                      final next = !Session.library.settings.stableVolume;
                      _setSetting(
                        Session.library.settings.copyWith(stableVolume: next),
                      );
                      unawaited(_engine.setStableVolume(next));
                      _toast(next ? 'Stable volume on' : 'Stable volume off');
                    case 'ambient':
                      final next = !Session.library.settings.ambientMode;
                      _setSetting(
                        Session.library.settings.copyWith(ambientMode: next),
                      );
                      _toast(next ? 'Ambient mode on' : 'Ambient mode off');
                    case 'lock':
                      setState(() {
                        _locked = true;
                        _showChrome = false;
                      });
                      _toast('Screen locked — tap the picture to unlock');
                    case 'mini':
                      unawaited(_minimise());
                  }
                },
              ),
            ),
          ),
        ),
      ),
    );
    // The sheet is dismissed by the pick above; the return value only exists so
    // a swipe-down dismissal is not confused with a pick.
    if (action != null) return;
  }

  /// A pinch sets the picture's fit: zoom to fill, or fit inside.
  ///
  /// It writes the same `resizeMode` the settings menu owns rather than a
  /// private flag, so a pinch and Settings → Resize agree, and the choice
  /// survives the next video.
  void _onZoom(ZoomIntent intent) {
    final mode = switch (intent) {
      ZoomIntent.fill => 'zoom',
      ZoomIntent.fit => 'fit',
      ZoomIntent.none => null,
    };
    if (mode == null) return;
    final settings = Session.library.settings;
    if (settings.resizeMode == mode) return;
    Session.library.updateSettings(settings.copyWith(resizeMode: mode));
    if (mounted) setState(() {});
  }

  /// Hold-to-2x. Remembers the rate the user actually chose, so releasing
  /// during a 1.5x video returns to 1.5x rather than to 1x.
  void _holdSpeed(bool held) {
    if (held) {
      if (_speedBeforeHold != null) return;
      _speedBeforeHold = _engine.speed;
      if (_engine.speed < 2) _engine.setSpeed(2);
    } else {
      final back = _speedBeforeHold;
      _speedBeforeHold = null;
      if (back != null) _engine.setSpeed(back);
    }
  }

  /// Desktop / hardware-keyboard bindings. Every one of them is a no-op when
  /// the player has not loaded yet, so mashing keys during a spinner is safe.
  Map<ShortcutActivator, VoidCallback> _shortcuts() {
    void seekBy(int seconds) {
      final target = _engine.position + Duration(seconds: seconds);
      _engine.seek(
        Duration(
          milliseconds: target.inMilliseconds.clamp(
            0,
            _engine.duration.inMilliseconds == 0
                ? 1 << 40
                : _engine.duration.inMilliseconds,
          ),
        ),
      );
    }

    void bumpVolume(double delta) =>
        _engine.setVolume((_engine.volume + delta).clamp(0.0, 1.0));

    // Arrows follow the configured step; j/l stay a fixed 10 s because they are
    // the "jump a chunk" keys, not the fine ones.
    final step = Session.library.settings.seekStepSeconds;
    final bindings = <ShortcutActivator, VoidCallback>{
      for (final a in PlayerKeys.playPause) a: _engine.toggle,
      for (final a in PlayerKeys.back5) a: () => seekBy(-step),
      for (final a in PlayerKeys.forward5) a: () => seekBy(step),
      for (final a in PlayerKeys.back10) a: () => seekBy(-10),
      for (final a in PlayerKeys.forward10) a: () => seekBy(10),
      for (final a in PlayerKeys.volumeUp) a: () => bumpVolume(.05),
      for (final a in PlayerKeys.volumeDown) a: () => bumpVolume(-.05),
      for (final a in PlayerKeys.mute)
        a: () => _engine.setVolume(
              _engine.volume > 0 ? 0 : 1,
            ),
      for (final a in PlayerKeys.fullscreen) a: _toggleFullscreen,
      for (final a in PlayerKeys.captions) a: _openCaptions,
      for (final a in PlayerKeys.sleep) a: _openSleep,
      for (final a in PlayerKeys.theatre) a: _openChapters,
    };
    for (var i = 0; i <= 9; i++) {
      bindings[SingleActivator(
        LogicalKeyboardKey(LogicalKeyboardKey.digit0.keyId + i),
      )] = () {
        final total = _engine.duration.inMilliseconds;
        if (total <= 0) return;
        _engine.seek(Duration(milliseconds: (total * i / 10).round()));
      };
    }
    return bindings;
  }

  static String _compact(int n) {
    if (n >= 1000000) {
      return '${(n / 1000000).toStringAsFixed(n >= 10000000 ? 0 : 1)}M';
    }
    if (n >= 1000) return '${(n / 1000).toStringAsFixed(n >= 10000 ? 0 : 1)}K';
    return '$n';
  }
}

/// The video surface plus its glass chrome. Kept separate so fullscreen and
/// inline share exactly one implementation.
class _PlayerSurface extends StatelessWidget {
  const _PlayerSurface({
    required this.engine,
    required this.thumbnail,
    required this.title,
    required this.loading,
    required this.error,
    required this.segments,
    required this.fullscreen,
    required this.showChrome,
    required this.onToggleChrome,
    required this.onToggleFullscreen,
    required this.onRetry,
    this.onDismissError,
    required this.clock,
    required this.chapters,
    required this.isLive,
    required this.repeatMode,
    required this.onRepeat,
    required this.onCaptions,
    required this.onSpeed,
    required this.onSleep,
    required this.onChapters,
    required this.onMinimise,
    required this.volume,
    required this.dim,
    required this.onVolume,
    required this.onDim,
    this.skipOffer,
    this.onSkipOffer,
    this.seekStepSeconds = 10,
    this.doubleTapSeek = true,
    this.holdToSpeedUp = true,
    this.onHoldSpeed,
    this.onSwipe,
    this.onZoom,
    this.onChromeHover,
    this.onSettings,
    this.onCast,
    this.onNext,
    this.onPrevious,
    this.buffering = false,
    this.stalled = false,
    this.locked = false,
    this.onUnlock,
    this.ambient = false,
  });

  final PlayerEngine engine;
  final String thumbnail;
  final String title;
  final bool loading;
  final String? error;
  final List<core.SponsorSegment> segments;
  final bool fullscreen;
  final bool showChrome;
  final VoidCallback onToggleChrome;
  final VoidCallback onToggleFullscreen;
  final VoidCallback onRetry;

  /// Leave the picture alone: clear a failure the user does not want to act on.
  /// Only offered when there is a picture behind the card.
  final VoidCallback? onDismissError;
  final String Function(Duration) clock;
  final List<core.Chapter> chapters;
  final bool isLive;
  final LoopMode repeatMode;
  final VoidCallback onRepeat;
  final VoidCallback onCaptions;
  final VoidCallback onSpeed;
  final VoidCallback onSleep;
  final VoidCallback onChapters;
  final VoidCallback onMinimise;
  final double volume;
  final double dim;
  final ValueChanged<double> onVolume;
  final ValueChanged<double> onDim;

  final int seekStepSeconds;
  final bool doubleTapSeek;
  final bool holdToSpeedUp;
  final ValueChanged<bool>? onHoldSpeed;

  /// A vertical swipe on the picture, already resolved to an intent.
  final ValueChanged<SwipeIntent>? onSwipe;

  /// A pinch that crossed the fill or fit threshold.
  final ValueChanged<ZoomIntent>? onZoom;

  /// A pointer entering or leaving the chrome itself.
  final ValueChanged<bool>? onChromeHover;

  /// The gear in the top-right corner: the player's own menu.
  final VoidCallback? onSettings;

  /// Cast. Orin has nowhere to cast to, so this is a hint rather than a
  /// control: it says so instead of pretending to search for a device.
  final VoidCallback? onCast;

  /// The next and previous videos of the queue, if the queue has them.
  final VoidCallback? onNext;
  final VoidCallback? onPrevious;

  /// The player is waiting for data, or has run out of what it downloaded.
  final bool buffering;
  final bool stalled;

  /// Touch lock: the picture ignores everything but the unlock pill.
  final bool locked;
  final VoidCallback? onUnlock;

  /// Ambient mode: a soft halo of the brand colour around the picture, the way
  /// a TV backlight spills onto the wall behind it.
  final bool ambient;

  /// Manual SponsorBlock mode: the segment to offer, or null.
  final core.SponsorSegment? skipOffer;
  final VoidCallback? onSkipOffer;

  @override
  Widget build(BuildContext context) {
    final controller = engine.controller;
    final duration = engine.duration.inMilliseconds <= 0
        ? Duration(seconds: engine.info?.durationSeconds ?? 0)
        : engine.duration;

    final surface = PlayerGestureLayer(
      position: engine.position,
      duration: duration,
      volume: volume,
      dim: dim,
      onSeek: engine.seek,
      onVolume: onVolume,
      onDim: onDim,
      onTap: onToggleChrome,
      seekStep: Duration(seconds: seekStepSeconds),
      doubleTapSeek: doubleTapSeek,
      holdToSpeedUp: holdToSpeedUp,
      onHoldSpeed: onHoldSpeed,
      fullscreen: fullscreen,
      onSwipe: onSwipe,
      onZoom: onZoom,
      // The surface is measured here rather than left to AspectRatio inside a
      // Column. AspectRatio keeps 16:9 by shrinking *width* when the height cap
      // binds, and a shrunk box in a stretched row sits against the left edge —
      // which is the black band down one side of the picture that a desktop user
      // sees on a short window. Width follows the space, height follows the
      // width, the cap only decides which of the two wins, and the result is
      // centred.
      child: LayoutBuilder(
        builder: (context, box) {
          final cap = fullscreen
              ? box.maxHeight
              // 320 px was the phone layout's ceiling and it applied to a
              // 1440 px desktop too. A proportion of the window grows with the
              // screen and leaves the phone layout unchanged.
              : MediaQuery.sizeOf(context).height * 0.58;
          final maxWidth = box.maxWidth;
          var width = maxWidth;
          var height = width * 9 / 16;
          if (height > cap) {
            height = cap;
            width = height * 16 / 9;
          }
          return Center(
            child: SizedBox(
              width: width,
              height: height,
              child: ColoredBox(
                color: Colors.black,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (controller != null)
                      mk.Video(
                        controller: controller,
                        controls: null,
                        fit: resizeFitFor(Session.library.settings.resizeMode),
                        // Caption size is a global preference; media_kit scales its
                        // 32 px default by the factor here rather than us re-drawing
                        // the subtitles, which is why the styling stays consistent
                        // between the small player and fullscreen.
                        subtitleViewConfiguration: mk.SubtitleViewConfiguration(
                          style: const TextStyle(
                            height: 1.35,
                            fontSize: 32,
                            color: Color(0xffffffff),
                            fontWeight: FontWeight.w600,
                            backgroundColor: Color(0xcc000000),
                          ),
                          textScaler: TextScaler.linear(
                            captionScaleFor(
                              Session.library.settings.captionSize,
                            ),
                          ),
                        ),
                      )
                    else ...[
                      if (thumbnail.isNotEmpty)
                        Image.network(
                          thumbnail,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => ColoredBox(
                            color: OrinColor.bg1,
                          ),
                        )
                      else
                        const SkeletonGroup(
                          child: SkeletonBox(radius: 0),
                        ),
                      if (loading)
                        Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 26,
                                height: 26,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: OrinColor.brand1,
                                ),
                              ),
                              const SizedBox(height: 10),
                              // Resolving is usually instant, but on a bot-checked
                              // video Orin has to run BotGuard first and that is
                              // seconds, not milliseconds. Saying so is cheaper than
                              // letting it look frozen.
                              Text(
                                'Resolving streams',
                                style: OrinType.caption.copyWith(
                                  fontSize: 11,
                                  color: OrinColor.ink2,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],

                    if (error != null)
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.all(OrinSpace.x5),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Cannot play this video',
                                style: OrinType.body.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                error!,
                                // Four lines of explanation, not three: the bot-check
                                // message is longer than the old one and truncating it
                                // mid-sentence is how a clear answer becomes a riddle.
                                maxLines: 5,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: OrinType.caption.copyWith(fontSize: 11),
                              ),
                              const SizedBox(height: OrinSpace.x3),
                              GestureDetector(
                                onTap: onRetry,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    gradient: OrinColor.brandGradient,
                                    borderRadius: BorderRadius.circular(
                                      OrinRadius.pill,
                                    ),
                                  ),
                                  child: Text(
                                    'Try another client',
                                    style: OrinType.caption.copyWith(
                                      color: OrinColor.onBrand,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                              // One action, and it was "leave": a misreported
                              // complaint over a working picture left the
                              // player with no way back in. When there is a
                              // picture, there is now a way to keep it.
                              if (controller != null &&
                                  onDismissError != null) ...[
                                const SizedBox(height: 10),
                                GestureDetector(
                                  onTap: onDismissError,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    child: Text(
                                      'Keep watching',
                                      style: OrinType.caption.copyWith(
                                        fontSize: 11.5,
                                        color: OrinColor.ink2,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),

                    // The spinner the brief asks for: while the player is
                    // waiting for data, and — worded differently — when it has
                    // run out of what it downloaded, which is the case people
                    // actually complain about.
                    if (buffering || stalled)
                      Center(child: BufferingBadge(stalled: stalled)),

                    // Touch lock: the pill is the only thing left on the
                    // picture, and the only way back.
                    if (locked)
                      Positioned(
                        left: 10,
                        top: 10,
                        child: LockPill(onUnlock: onUnlock),
                      ),

                    // The manual skip button. Outside the fading chrome on purpose:
                    // in manual mode this is the only way past the segment, so it
                    // must survive the controls hiding.
                    if (skipOffer != null)
                      Positioned(
                        right: OrinSpace.x3,
                        bottom: 34,
                        child: GestureDetector(
                          onTap: onSkipOffer,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: sponsorColor(
                                skipOffer!.category,
                              ).withValues(alpha: .92),
                              borderRadius:
                                  BorderRadius.circular(OrinRadius.pill),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Skip ${skipOffer!.category}',
                                  style: OrinType.caption.copyWith(
                                    fontSize: 11.5,
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                const Icon(
                                  Icons.skip_next_rounded,
                                  size: 15,
                                  color: Colors.white,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                    // chrome
                    AnimatedOpacity(
                      duration: OrinMotion.fast,
                      opacity: showChrome ? 1 : 0,
                      child: IgnorePointer(
                        ignoring: !showChrome,
                        child: MouseRegion(
                          onEnter: (_) => onChromeHover?.call(true),
                          onExit: (_) => onChromeHover?.call(false),
                          child: Container(
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Color(0x66000000),
                                  Color(0x00000000),
                                  Color(0x99000000),
                                ],
                                stops: [0, .45, 1],
                              ),
                            ),
                            child: PlayerChromeInsets(
                              fullscreen: fullscreen,
                              child: Column(
                                children: [
                                  // Top row: the way out on the left, the three
                                  // things a phone player puts top-right —
                                  // captions, settings, cast.
                                  Row(
                                    children: [
                                      const SizedBox(width: OrinSpace.x2),
                                      PlayerChromeButton(
                                        icon: OrinIcons.back,
                                        onTap: () =>
                                            Navigator.of(context).maybePop(),
                                      ),
                                      const Spacer(),
                                      PlayerChromeButton(
                                        icon: OrinIcons.captions,
                                        size: 19,
                                        tooltip: 'Subtitles',
                                        active: engine.caption != null,
                                        onTap: onCaptions,
                                      ),
                                      PlayerChromeButton(
                                        icon: OrinIcons.settings,
                                        size: 19,
                                        tooltip: 'Settings',
                                        enabled: onSettings != null,
                                        onTap: onSettings ?? () {},
                                      ),
                                      PlayerChromeButton(
                                        icon: OrinIcons.cast,
                                        size: 18,
                                        tooltip: 'Cast',
                                        color: OrinColor.ink2,
                                        enabled: onCast != null,
                                        onTap: onCast ?? () {},
                                      ),
                                      const SizedBox(width: OrinSpace.x3),
                                    ],
                                  ),
                                  const Spacer(),
                                  // The cluster every phone player puts in the
                                  // middle of the picture.
                                  PlaybackCluster(
                                    playing: engine.isPlaying,
                                    onPlayPause: engine.toggle,
                                    onPrevious: onPrevious,
                                    onNext: onNext,
                                  ),
                                  const Spacer(),
                                  PlayerScrubBar(
                                    position: engine.position,
                                    duration: duration,
                                    segments: segments,
                                    chapters: chapters,
                                    clock: clock,
                                    onSeek: engine.seek,
                                    sleepRemaining: engine.sleepRemaining,
                                    isLive: isLive,
                                    onGoLive: engine.seekToLive,
                                    bufferedTo: engine.bufferedTo,
                                  ),
                                  const SizedBox(height: 2),
                                  // One control bar along the bottom, the way a desktop
                                  // player arranges things. This used to be a
                                  // centre-of-the-picture play cluster plus a strip of
                                  // ten 18 px icons: the buttons sat on top of the video,
                                  // nothing said what it did, and on a 24-inch screen
                                  // every target was the size of a full stop.
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      OrinSpace.x1,
                                      0,
                                      OrinSpace.x2,
                                      OrinSpace.x1,
                                    ),
                                    // A phone player is 360 dp wide and eight
                                    // controls plus a volume slider do not fit in
                                    // it. The bar keeps the essentials at every width
                                    // and adds the rest as room appears.
                                    child: LayoutBuilder(
                                      builder: (context, bar) {
                                        final hasVolume = bar.maxWidth >= 560;
                                        final hasExtras = bar.maxWidth >= 420;
                                        return Row(
                                          children: [
                                            PlayerChromeButton(
                                              icon: engine.isPlaying
                                                  ? OrinIcons.pause
                                                  : OrinIcons.play,
                                              size: 24,
                                              glass: true,
                                              tooltip: engine.isPlaying
                                                  ? 'Pause'
                                                  : 'Play',
                                              onTap: engine.toggle,
                                            ),
                                            const SizedBox(width: 2),
                                            PlayerChromeButton(
                                              icon: OrinIcons.rew10,
                                              size: 20,
                                              tooltip:
                                                  'Back $seekStepSeconds s',
                                              onTap: () => engine.seek(
                                                engine.position -
                                                    Duration(
                                                      seconds: seekStepSeconds,
                                                    ),
                                              ),
                                            ),
                                            PlayerChromeButton(
                                              icon: OrinIcons.fwd10,
                                              size: 20,
                                              tooltip:
                                                  'Forward $seekStepSeconds s',
                                              onTap: () => engine.seek(
                                                engine.position +
                                                    Duration(
                                                      seconds: seekStepSeconds,
                                                    ),
                                              ),
                                            ),
                                            if (hasVolume) ...[
                                              const SizedBox(
                                                width: OrinSpace.x2,
                                              ),
                                              _VolumeControl(
                                                engine: engine,
                                                onVolume: onVolume,
                                              ),
                                            ],
                                            const Spacer(),
                                            PlayerChromeButton(
                                              icon: OrinIcons.captions,
                                              size: 19,
                                              tooltip: 'Subtitles',
                                              active: engine.caption != null,
                                              onTap: onCaptions,
                                            ),
                                            if (hasExtras)
                                              PlayerChromeButton(
                                                icon: OrinIcons.speed,
                                                size: 19,
                                                tooltip: 'Playback speed',
                                                active: engine.speed != 1,
                                                onTap: onSpeed,
                                              ),
                                            if (hasExtras &&
                                                chapters.isNotEmpty)
                                              PlayerChromeButton(
                                                icon: OrinIcons.bookmark,
                                                size: 19,
                                                tooltip: 'Chapters',
                                                onTap: onChapters,
                                              ),
                                            if (hasVolume)
                                              PlayerChromeButton(
                                                icon: OrinIcons.repeat,
                                                size: 19,
                                                tooltip: 'Loop',
                                                active:
                                                    repeatMode != LoopMode.off,
                                                onTap: onRepeat,
                                              ),
                                            if (hasVolume)
                                              PlayerChromeButton(
                                                icon: OrinIcons.sleep,
                                                size: 19,
                                                tooltip: 'Sleep timer',
                                                active: engine.sleepRemaining !=
                                                    null,
                                                onTap: onSleep,
                                              ),
                                            if (hasVolume)
                                              PlayerChromeButton(
                                                icon: OrinIcons.pip,
                                                size: 19,
                                                tooltip: 'Mini player',
                                                onTap: onMinimise,
                                              ),
                                            PlayerChromeButton(
                                              icon: fullscreen
                                                  ? OrinIcons.back
                                                  : OrinIcons.fullscreen,
                                              size: 19,
                                              tooltip: fullscreen
                                                  ? 'Leave fullscreen'
                                                  : 'Fullscreen',
                                              onTap: onToggleFullscreen,
                                            ),
                                            const SizedBox(width: OrinSpace.x1),
                                          ],
                                        );
                                      },
                                    ),
                                  ),
                                  const SizedBox(height: OrinSpace.x1),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );

    if (!ambient) return surface;
    // Ambient mode: the halo is drawn *behind* the picture, so it never dims a
    // frame, and it is a shadow rather than a blur of the video because a blur
    // that has to sample every frame is how a phone loses its frame budget.
    // 28, not 48: DESIGN.md keeps shadows inside the element, and a halo that
    // reaches three tiles away is a glow bleeding into the page.
    return DecoratedBox(
      decoration: BoxDecoration(
        boxShadow: [
          BoxShadow(
            color: OrinColor.brand1.withValues(alpha: .22),
            blurRadius: 28,
            spreadRadius: 4,
          ),
        ],
      ),
      child: surface,
    );
  }
}

/// Speaker icon plus a real volume slider.
///
/// A desktop player that can only be made louder by dragging on the picture is
/// a player with no volume control, which is what this had.
class _VolumeControl extends StatefulWidget {
  const _VolumeControl({required this.engine, required this.onVolume});

  final PlayerEngine engine;
  final ValueChanged<double> onVolume;

  @override
  State<_VolumeControl> createState() => _VolumeControlState();
}

class _VolumeControlState extends State<_VolumeControl> {
  double _lastAudible = 1;

  @override
  Widget build(BuildContext context) {
    final v = widget.engine.volume;
    final muted = v <= 0.001;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        PlayerChromeButton(
          icon: muted ? OrinIcons.audio : OrinIcons.audio,
          size: 18,
          tooltip: muted ? 'Unmute' : 'Mute',
          active: muted,
          onTap: () {
            final target =
                muted ? (_lastAudible <= 0 ? 1.0 : _lastAudible) : 0.0;
            if (!muted) _lastAudible = v;
            widget.onVolume(target);
            widget.engine.setVolume(target);
          },
        ),
        SizedBox(
          width: 84,
          height: 26,
          child: SliderTheme(
            data: SliderThemeData(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 11),
              activeTrackColor: OrinColor.brand1,
              inactiveTrackColor: OrinColor.fillMid,
              thumbColor: OrinColor.ink,
            ),
            child: Slider(
              value: v.clamp(0.0, 1.0),
              onChanged: (next) {
                if (next > 0.001) _lastAudible = next;
                widget.onVolume(next);
                widget.engine.setVolume(next);
              },
            ),
          ),
        ),
        const SizedBox(width: OrinSpace.x2),
      ],
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final String icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: OrinGlass(
        tier: OrinGlassTier.sm,
        radius: OrinRadius.pill,
        sweep: false,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Row(
          // Without this the pill takes the whole line: a Row defaults to
          // MainAxisSize.max, which was invisible while these lived in a
          // horizontally scrolling Row and became a column of full-width bars the
          // moment they moved into a Wrap.
          mainAxisSize: MainAxisSize.min,
          children: [
            OrinIcon(
              icon,
              size: 15,
              color: active ? OrinColor.brand1 : null,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: OrinType.caption.copyWith(
                color: active ? OrinColor.brand1 : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
