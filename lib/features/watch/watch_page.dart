import 'dart:async';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'dart:io' show Platform;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:lt_core/lt_core.dart' as core;
import 'package:media_kit_video/media_kit_video.dart' as mk;
import 'package:window_manager/window_manager.dart';

import '../../app/typing_guard.dart';
import '../../data/channel_logos.dart';
import '../../data/diagnostics.dart';
import '../../data/models.dart';
import '../../data/network_guard.dart';
import '../../data/network_status.dart';
import '../../design/focus_ring.dart';
import '../../data/player_engine.dart';
import '../../data/captions.dart';
import '../../data/sponsor_skip.dart';
import '../../data/player_surface.dart';
import '../../data/stream_policy.dart';
import '../../data/repeat.dart';
import '../../data/stream_recovery.dart';
import '../../data/orin_api.dart';
import '../../data/session.dart';
import '../../data/playback_host.dart';
import '../../data/playback_queue.dart';
import '../../data/platform_pip.dart';
import 'download_activity.dart';
import 'download_sheet.dart';
import 'player_chrome_button.dart';
import 'player_gestures.dart';
import 'volume_control.dart';
import 'related_paging.dart';
import 'player_shortcuts.dart';
import 'download_pill.dart';
import 'player_menu.dart';
import 'player_sheets.dart';
import 'queue_sheet.dart';
import 'autoplay_overlay.dart';
import '../../app/header_bar.dart';
import '../../app/shortcuts_sheet.dart';
import '../../app/shell.dart';
import '../../design/media_widgets.dart';
import '../../design/skeleton.dart';
import '../../design/orin_glass.dart';
import '../../design/orin_icon.dart';
import '../../design/orin_icons.dart';
import '../../design/tokens.dart';
import '../library/library_page.dart';
import '../channel/channel_page.dart';
import '../../design/orin_overlays.dart';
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
    this.initialFullscreen = false,
  });

  final String videoId;
  final Video? initial;

  /// Where to start, from a deep link's `?t=`. Overrides the resume position:
  /// if somebody sent you a link to 12:04, that is what they meant.
  final Duration? startAt;

  /// Open straight into fullscreen — what the mini player's fullscreen button
  /// means. Entering fullscreen there expands the *video*, not just the window.
  final bool initialFullscreen;

  @override
  State<WatchPage> createState() => _WatchPageState();
}

class _WatchPageState extends State<WatchPage> with WidgetsBindingObserver {
  /// The app's single engine — never created here, never disposed here.
  late final PlayerEngine _engine = PlaybackHost.instance.acquire()
    ..setVideoOutput(Session.library.settings.videoOutput);

  core.StreamInfo? _info;
  List<core.SponsorSegment> _segments = const [];
  core.VideoDescription? _description;
  List<Video> _related = const [];

  /// The token for the next page of the up-next shelf, or null when YouTube has
  /// none left. The shelf used to be `_related.take(12)` — twelve rows and a
  /// dead end, in a sidebar built to be scrolled.
  String? _relatedNext;
  bool _loadingRelated = false;
  final ScrollController _upNextScroll = ScrollController();

  /// The watched video's channel logo, from the same /next response that fills
  /// "Up next". It used to be a coloured circle with a letter in it.
  String _ownerAvatar = '';
  List<core.CommentItem> _comments = const [];
  String? _commentsPage;
  ({int likes, int dislikes, double rating})? _ryd;

  /// Community title/thumbnail for this video, when the DeArrow setting is on.
  core.DeArrowResult? _deArrow;

  bool _loading = true;
  String? _error;

  /// One automatic re-resolve per page, for the stale-link case only.
  ///
  /// A signed googlevideo URL that expired between being resolved and being
  /// opened is not a broken video; it is a URL with a birthday. See
  /// `isStaleStreamLink` — one retry, then the error card is honest.
  bool _freshLinkRetried = false;

  /// Touch lock: the picture ignores every gesture until it is turned off.
  ///
  /// Not a setting — it is a mode you enter for one video, because the reason to
  /// lock the controls (a phone in a pocket, a child holding it) ends when the
  /// video does.
  bool _locked = false;
  bool _showChrome = true;
  bool _descriptionExpanded = false;
  bool _commentsOpen = false;
  bool _loadingComments = false;
  bool _fullscreen = false;
  bool _saved = false;

  /// Anchors for the floating player menus: the control bar is what a keyboard
  /// shortcut anchors to, since there is no pressed button to use.
  final GlobalKey _barKey = GlobalKey();

  /// The page's own box, so an anchor's global position can be turned into a
  /// position inside this page.
  final GlobalKey _bodyKey = GlobalKey();

  /// The open player menu, if any.
  _OpenMenu? _menu;
  Completer<Object?>? _menuCompleter;

  /// Shows a floating card above [anchor] and completes with the pick.
  ///
  /// Deliberately a widget in this page rather than an `OverlayEntry`: an entry
  /// inserted from this route built, laid out, and then painted nothing at all
  /// in the release build, while the same entry inserted from the shell painted
  /// fine. A card parented to the page has no such failure mode, keeps the
  /// picture behind it live, and closes with the page.
  Future<T?> _showMenu<T>(
    BuildContext anchor, {
    required String title,
    required List<PlayerMenuItem<T>> items,
    String? note,
    double width = 264,
  }) {
    final host = _bodyKey.currentContext?.findRenderObject() as RenderBox?;
    final box = anchor.findRenderObject() as RenderBox?;
    if (host == null || box == null || !box.hasSize) {
      return Future<T?>.value();
    }

    final anchorRect = Rect.fromPoints(
      box.localToGlobal(Offset.zero),
      box.localToGlobal(box.size.bottomRight(Offset.zero)),
    ).shift(-host.localToGlobal(Offset.zero));

    _closeMenu(null);
    final completer = Completer<Object?>();
    _menuCompleter = completer;

    // Always upwards. See `placePlayerMenu`: the rule lives in one place so a
    // test can hold it to account.
    final spot = placePlayerMenu(
      anchor: anchorRect,
      host: host.size,
      preferredWidth: width,
    );
    final card = PlayerMenuCard<T>(
      title: title,
      note: note,
      items: items,
      width: spot.width,
      maxHeight: spot.maxHeight,
      onPick: (v) => _closeMenu(v),
    );
    setState(() {
      _menu = _OpenMenu(card: card, left: spot.left, bottom: spot.bottom);
    });
    return completer.future.then((v) => v as T?);
  }

  void _closeMenu([Object? value]) {
    final completer = _menuCompleter;
    _menuCompleter = null;
    if (completer != null && !completer.isCompleted) completer.complete(value);
    if (_menu != null && mounted) setState(() => _menu = null);
  }

  /// Quality the user picked in the player, or null for "auto". Kept on the page
  /// so the menu can tick the right row and so a reload keeps the choice.
  int? _qualityOverride;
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
  String _nextThumb = '';
  int _nextQueued = 0;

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
    // The action pills are all *readings of the library*: Saved, the download
    // label and its percentage. Without these two listeners the page only
    // repainted when the player ticked, so a download that finished while you
    // were watching kept saying "Queued" until you left the page — the stale
    // label in the bug report.
    Session.library.addListener(_onLibrary);
    _engine.onCompleted = _onCompleted;
    HardwareKeyboard.instance.addHandler(_onKeyEvent);
    _upNextScroll.addListener(_maybeLoadRelated);
    // Whatever is playing is the queue's current item, whether it came from the
    // queue, a link, or a recommendation. setCurrent is a no-op when the id is
    // already current, so this is safe on every open.
    PlaybackQueue.instance.setCurrent(widget.videoId);
    // This page now owns the playback. The mini player is metadata over the
    // shared engine, and if it is not cleared here it keeps announcing the
    // *previous* video — which is the report: play in the mini player, search,
    // play something else, close it, and the card is still there with the old
    // video. Clearing is metadata only; the engine is untouched.
    if (PlaybackHost.instance.info?.videoId != widget.videoId) {
      PlaybackHost.instance.release();
    }
    // Coming back from the mini player: the engine is already playing this very
    // video, at this very second. Resolving the stream again would stop it,
    // buffer, and start over — the opposite of what expanding means. So the page
    // adopts what is running and only fetches the surfaces around it.
    // ...and the engine has not already failed. Adopting a dead engine was the
    // other half of the stale-link bug: the page showed its error and no retry
    // could clear it, because the failure belonged to the engine it inherited.
    final inherited = PlaybackHost.instance.engine;
    final running = PlaybackHost.instance.info?.videoId == widget.videoId &&
        inherited != null &&
        _engine.hasStream &&
        _engine.error == null &&
        !_engine.isCompleted;
    if (running) {
      _adoptRunning();
    } else {
      _load();
    }
    if (widget.initialFullscreen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_fullscreen) _toggleFullscreen();
      });
    }
  }

  /// Take over a playback that is already running in the shared engine.
  void _adoptRunning() {
    final host = PlaybackHost.instance;
    final info = host.info;
    _info = info;
    _adopted = true;
    _loading = false;
    _saved = info != null && Session.library.isSaved(info.videoId);
    // The page keeps the engine; nothing else may "release" it out from under
    // us while we are the ones painting it.
    host.release();
    host.adopt(_engine, info: info, thumbnail: host.thumbnail);
    setState(() {});
    unawaited(_loadExtras());
    _scheduleHide();
  }

  /// Background pause. Only `paused`/`hidden` count — `inactive` fires when a
  /// dialog or a notification shade appears, and pausing for that would stop
  /// the video every time the user pulled down the shade.
  /// Turning the phone sideways is the oldest way of asking for fullscreen.
  ///
  /// `didChangeMetrics` fires for every window metric change (keyboard, split
  /// screen, desktop resize), so the actual decision is made after the frame,
  /// from the orientation the *page* ended up with — and only on a phone, where
  /// the window is the screen.
  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    if (!Session.library.settings.autoFullscreen) return;
    if (kIsWeb) return;
    final mobile = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    if (!mobile) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final landscape =
          MediaQuery.maybeOrientationOf(context) == Orientation.landscape;
      if (landscape && !_fullscreen) _toggleFullscreen();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final background =
        state == AppLifecycleState.paused || state == AppLifecycleState.hidden;
    // Leaving the app is when the media card earns its keep: Android should not
    // show a notification for a video the user is already looking at, but the
    // moment the app is backgrounded the card is the only way back to the
    // player. The notification permission (Android 13+) is asked for then, not
    // at launch.
    if (background && _engine.hasStream && !_engine.isCompleted) {
      unawaited(PlaybackHost.instance.publishCard(askPermission: true));
    }
    if (!Session.library.settings.pauseOnBackground) return;
    if (background) {
      if (_engine.isPlaying) _engine.pause();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hideTimer?.cancel();
    _historyTimer?.cancel();
    _countdownTimer?.cancel();
    _upNextScroll.dispose();
    HardwareKeyboard.instance.removeHandler(_onKeyEvent);
    _engine.removeListener(_onEngine);
    Session.library.removeListener(_onLibrary);
    // The engine outlives the page; only its *playback* is ours to end.
    _engine.onCompleted = null;
    if (!_adopted) unawaited(_engine.close());
    if (_fullscreen) {
      SystemChrome.setPreferredOrientations(DeviceOrientation.values);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    super.dispose();
  }

  /// Back from the player: out of fullscreen first, then *into the mini player*.
  ///
  /// Leaving the page used to stop playback, so the only way to keep listening
  /// while you look at the feed was the small picture-in-picture button. Back is
  /// what people actually press, and every player they have used — YouTube on
  /// the web, every phone app — turns that into the mini player. Stopping is
  /// still one click away: the card's ×.
  void _goBack() {
    if (_fullscreen) {
      _toggleFullscreen();
      return;
    }
    if (_info != null) {
      unawaited(_minimise());
      return;
    }
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
      return;
    }
    // Nothing to pop: the player is the first route (a deep link at launch, or a
    // queue that replaced the shell). `maybePop` did nothing in that case, which
    // is why the back button looked broken. Leave for Home explicitly.
    nav.pushReplacement(
      MaterialPageRoute<void>(builder: (_) => const OrinShell()),
    );
  }

  void _onEngine() {
    if (!mounted) return;
    _retryStaleLink();
    setState(() {});
    // Persist watch progress every ~10 s of playback, not on every tick.
    _historyTimer ??= Timer(const Duration(seconds: 10), () {
      _historyTimer = null;
      _saveHistory();
    });
  }

  /// The failure that is a retry, not an error.
  ///
  /// `PlayerEngine` surfaces mpv's own words — `video: Failed to open
  /// https://rr2---sn-….googlevideo.com/videoplayback?expire=…` — and this page
  /// used to paint that string in the error card, raw, over a black picture.
  /// It reaches the listener asynchronously, so it cannot be caught by the
  /// `await _engine.open(...)` above: this is the only place that sees it in
  /// time to do something better than apologise.
  ///
  /// What it does: asks for a freshly resolved stream and re-opens, and says so
  /// in a toast. Once. A second failure is a real failure and gets the card.
  void _retryStaleLink() {
    if (_freshLinkRetried || _loading || !mounted) return;
    final message = _engine.error;
    if (!isStaleStreamLink(message)) return;
    _freshLinkRetried = true;
    recordStaleLinkRetry(where: 'watch', error: message);
    _toast(staleLinkToast);
    unawaited(_load(refresh: true));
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
      // Timed, not guessed: the resolution round-trip is the app's best sample
      // of how fast this connection actually is right now.
      final startedAt = DateTime.now();
      final info = await Session.api.streams(widget.videoId, refresh: refresh);
      NetworkStatus.instance.reportSuccess(
        latency: DateTime.now().difference(startedAt),
      );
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
      // Warm the thumbnail: it is the cover art the player falls back to when
      // there is no decoded frame (start of a new stream, end of the last one).
      // Fetching it at that moment is what made the fallback arrive late, after a
      // visible black gap.
      final warm = info.thumbnails.isEmpty ? '' : info.thumbnails.last;
      if (warm.isNotEmpty && mounted) {
        unawaited(
          precacheImage(NetworkImage(warm), context).catchError((_) {}),
        );
      }
      _saved = Session.library.isSaved(info.videoId);

      final saved = Session.library.history
          .where((h) => h.videoId == widget.videoId)
          .firstOrNull;
      // `canResume`, not `!isFinished`: see HistoryEntry.canResume — the old
      // test resumed videos at their very last second and the player then sat at
      // EOF looking broken.
      final resume = settings.keepWatchHistory &&
          settings.rememberPositions &&
          saved != null &&
          saved.canResume;
      final startAt = widget.startAt ??
          (resume ? Duration(seconds: saved.positionSeconds) : Duration.zero);

      // Two plans: a DASH pair, or one HLS manifest when that is all YouTube
      // offered. The second exists because some sessions return no DASH URLs
      // at all, and mpv plays HLS natively.
      final video = Session.api.pickVideo(
        info,
        // A connection that has been slow all session does not get handed the
        // 1080p it will not sustain; the user's own cap still wins when lower.
        resolveMaxHeight(
          setting: settings.maxVideoHeight,
          dataSaver: settings.dataSaver,
          slow: NetworkStatus.instance.slow,
          // Asked of the platform, cached for 20 s: a phone on mobile data gets
          // 720p unless the user's own cap is lower.
          metered: await NetworkGuard.shared.isMetered(),
        ),
        codec: settings.codecPreference,
      );
      final audio = Session.api.pickAudio(
        info,
        quality: settings.audioQuality,
      );
      final hls = info.hlsUrl;
      // The remembered speed, applied before the stream opens so the very first
      // frame is already at it (the engine sets the rate on both players).
      if (settings.playbackSpeed > 0) _engine.setSpeed(settings.playbackSpeed);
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
      // A failure that is connectivity, not YouTube, is the one case where the
      // app can say what is actually wrong — and start watching for recovery.
      NetworkStatus.instance.reportFailure(e);
      if (!mounted) return;
      setState(() {
        _error = NetworkStatus.instance.offline
            ? 'No connection — the video will play when the network is back'
            : '$e';
        _loading = false;
      });
    }
  }

  void _onLibrary() {
    if (mounted) setState(() {});
  }

  // ───────────────────────────────────────────────────────── player sheets ──

  // ────────────────────────────────────────────────────────────── actions ──

  DownloadEntry? get _download => Session.library.downloads
      .where((d) => d.videoId == widget.videoId)
      .firstOrNull;

  String get _downloadState => _download?.state ?? '';

  double get _downloadProgress => _download?.progress ?? 0;

  /// The height of the video track on screen, or null while it is still the
  /// automatic pick.
  int? get _currentVideoHeight => _qualityOverride;

  /// The verdict, as this device remembers it.
  int? get _rating => Session.library.ratingOf(widget.videoId);

  /// A like is a local fact, not a request to Google.
  ///
  /// These two buttons used to open a toast explaining that the app has no
  /// account — honest, but it meant a row of visible controls where two did
  /// nothing. The count stays the community's (Return YouTube Dislike); the
  /// thumb records *your* opinion on this device, shows in the pill, and is
  /// cleared by tapping it again.
  void _rate(int score) {
    final next = Session.library.setRating(widget.videoId, score);
    setState(() {});
    showPlayerToast(
      context,
      switch (next) {
        1 => 'Liked — kept on this device (no account, nothing sent)',
        -1 => 'Disliked — kept on this device (no account, nothing sent)',
        _ => 'Rating cleared',
      },
      asset: score > 0 ? OrinIcons.like : OrinIcons.dislike,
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
      choice = await showOrinSheet<String>(
        context: context,
        maxWidth: 520,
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

  /// Speed, from a floating menu anchored to the speed button.
  Future<void> _openSpeed(BuildContext anchor) async {
    final picked = await _showMenu<double>(
      anchor,
      title: 'Playback speed',
      note: 'Applies to this video. Settings → Playback sets the speed new '
          'videos start at.',
      items: [
        for (final v in const [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.5])
          PlayerMenuItem<double>(
            label: v == 1 ? 'Normal' : '${v % 1 == 0 ? v.toInt() : v}×',
            detail: v == 1 ? '1× — the speed it was made at' : null,
            value: v,
            selected: (_engine.speed - v).abs() < 0.01,
          ),
      ],
    );
    if (!mounted || picked == null) return;
    await _engine.setSpeed(picked);
  }

  /// Captions, from a floating menu — not a sheet over the picture.
  Future<void> _openCaptions(BuildContext anchor) async {
    final captions = _info?.captions ?? const <core.Caption>[];
    final current = _engine.caption;
    final picked = await _showMenu<String>(
      anchor,
      title: 'Subtitles',
      note: captions.isEmpty
          ? 'This video has no caption tracks.'
          : 'Tracks come from the player response — nothing is re-downloaded.',
      width: 300,
      items: [
        PlayerMenuItem<String>(
          label: 'Off',
          value: '',
          selected: current == null,
          icon: OrinIcons.x,
        ),
        for (final c in captions)
          PlayerMenuItem<String>(
            label: c.name.isEmpty ? c.languageCode : c.name,
            detail: c.isAutoGenerated ? 'Auto-generated' : null,
            value: c.languageCode,
            selected: current?.languageCode == c.languageCode,
            icon: OrinIcons.captions,
          ),
        if (current != null)
          const PlayerMenuItem<String>(
            label: 'Save this track as a file',
            detail: 'Writes .vtt next to your other downloads',
            value: '~download',
            icon: OrinIcons.download,
          ),
      ],
    );
    if (!mounted) return;
    if (picked == '~download') {
      await _downloadCaption(current!);
      return;
    }
    final caption = captions.where((c) => c.languageCode == picked).firstOrNull;
    await _engine.setCaption(picked == '' ? null : caption);
    if (!mounted) return;
    showPlayerToast(
      context,
      caption == null ? 'Subtitles off' : 'Subtitles: ${caption.name}',
      asset: OrinIcons.captions,
    );
  }

  /// Sleep timer, from a floating menu.
  Future<void> _openSleep(BuildContext anchor) async {
    final remaining = _engine.sleepRemaining;
    final after = await _showMenu<Duration>(
      anchor,
      title: 'Sleep timer',
      note: remaining == null
          ? 'Pauses playback when the time is up — the app stays open.'
          : '${remaining.inMinutes} min left. Pick a new time to replace it.',
      items: [
        if (remaining != null)
          const PlayerMenuItem<Duration>(
            label: 'Cancel timer',
            value: Duration.zero,
            icon: OrinIcons.x,
          ),
        for (final m in const [5, 10, 15, 30, 45, 60, 90, 120])
          PlayerMenuItem<Duration>(
            label: m >= 60
                ? '${m ~/ 60} h${m % 60 == 0 ? '' : ' ${m % 60} min'}'
                : '$m minutes',
            value: Duration(minutes: m),
            icon: OrinIcons.sleep,
          ),
        PlayerMenuItem<Duration>(
          label: 'End of this video',
          detail: 'Whatever is left of the runtime',
          value: _engine.duration > _engine.position
              ? _engine.duration - _engine.position
              : const Duration(minutes: 1),
          icon: OrinIcons.sleep,
        ),
      ],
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
      'Sleeping in ${after.inMinutes} min',
      asset: OrinIcons.sleep,
    );
  }

  /// Chapters, from a floating menu.
  Future<void> _openChapters(BuildContext anchor) async {
    final chapters = _info?.chapters ?? const <core.Chapter>[];
    if (chapters.isEmpty) {
      showPlayerToast(context, 'This video has no chapters');
      return;
    }
    final at = await _showMenu<Duration>(
      anchor,
      title: 'Chapters',
      width: 320,
      items: [
        for (final c in chapters)
          PlayerMenuItem<Duration>(
            label: c.title.isEmpty ? 'Chapter' : c.title,
            detail: _clock(Duration(seconds: c.startSeconds)),
            value: Duration(seconds: c.startSeconds),
            selected: _engine.position.inSeconds >= c.startSeconds &&
                _engine.position.inSeconds <
                    (chapters.indexOf(c) + 1 < chapters.length
                        ? chapters[chapters.indexOf(c) + 1].startSeconds
                        : _engine.duration.inSeconds),
          ),
      ],
    );
    if (!mounted || at == null) return;
    await _engine.seek(at);
    if (!mounted) return;
    if (!_showChrome) _toggleChrome();
  }

  /// Quality, inside the player.
  ///
  /// Re-opening the whole stream for a resolution change would drop the audio
  /// for a second and restart the picture; only the video track is swapped, at
  /// the position the audio clock is already at, so the audio never stops.
  Future<void> _openQuality(BuildContext anchor) async {
    final info = _info;
    if (info == null) return;
    final heights = <int>{};
    for (final f in info.videoStreams) {
      final h = int.tryParse(
        (f.qualityLabel ?? '').replaceAll(RegExp(r'[^0-9]'), ''),
      );
      if (h != null && h > 0) heights.add(h);
    }
    if (heights.isEmpty) {
      showPlayerToast(context, 'This video offers one quality only');
      return;
    }
    final sorted = heights.toList()..sort((a, b) => b.compareTo(a));
    final current = _currentVideoHeight;
    final picked = await _showMenu<int>(
      anchor,
      title: 'Quality',
      note: 'A higher track costs more data, not more frames. The audio track '
          'does not change, so there is no gap.',
      items: [
        PlayerMenuItem<int>(
          label: 'Auto',
          detail:
              'Best at or below ${Session.library.settings.maxVideoHeight}p',
          value: -1,
          selected: current == null,
        ),
        for (final h in sorted)
          PlayerMenuItem<int>(
            label: '${h}p',
            detail: _heightNote(h, info),
            value: h,
            selected: current == h,
          ),
      ],
    );
    if (!mounted || picked == null) return;
    // A dismissed menu is not a choice. Without this guard `null` (the value a
    // dismiss produces) fell through to "Auto" and swapped the video track at
    // the current position — which is the report: press the quality button a
    // second time, the menu closes, and the picture restarts and then stalls.
    final choice = picked == -1 ? null : picked;
    final cap = choice ?? Session.library.settings.maxVideoHeight;
    // Picking 1080p on a video that offers 720p and 1440p used to play 720p and
    // say 1080p. If the exact height exists, cap to it; otherwise the old
    // "best up to" behaviour is the honest fallback.
    final exact = choice == null ? null : exactHeight(sorted, choice);
    final format = Session.api.pickVideo(
      info,
      exact ?? cap,
      codec: Session.library.settings.codecPreference,
    );
    if (format == null) {
      showPlayerToast(context, 'That quality is not available');
      return;
    }
    setState(() => _qualityOverride = choice);
    final ok = await _engine.switchVideo(format);
    if (!mounted) return;
    showPlayerToast(
      context,
      ok
          ? 'Quality: ${format.qualityLabel ?? 'Auto'}'
          : 'Could not switch quality',
      asset: OrinIcons.sliders,
    );
  }

  String _heightNote(int height, core.StreamInfo info) {
    final f = info.videoStreams.where((s) {
      final h = int.tryParse(
        (s.qualityLabel ?? '').replaceAll(RegExp(r'[^0-9]'), ''),
      );
      return h == height;
    });
    if (f.isEmpty) return '';
    final mb = f.first.megabytes;
    return mb > 0 ? '≈ ${mb.round()} MB' : '';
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

    // An end that arrives seconds after the open is not an end, it is a broken
    // player (see PlayerEngine.endedImmediately). No countdown, no next video:
    // say so in Diagnostics and leave the user on the poster with working
    // controls, which is a much better place to be than in a queue that ends
    // every video after two seconds.
    if (_engine.endedImmediately) {
      Diagnostics.record(
        'playback',
        'ended ${_engine.duration.inSeconds}s of video within seconds of '
            'opening (${widget.videoId}) — audio device or stream failure',
      );
      return;
    }

    // "Do not play the next one" is a setting, not a secret handshake: without
    // it, a finished video silently started the next and the only way out was
    // the countdown.
    if (!Session.library.settings.autoplayNext) return;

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
            channel: first.channel,
            thumbnail: first.thumbnail,
            queued: (PlaybackQueue.instance.items.length - 1).clamp(0, 99),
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
            channel: queued.channel,
            thumbnail: queued.thumbnail,
            queued: (PlaybackQueue.instance.items.length - 1).clamp(0, 99),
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
          thumbnail: next.thumbnail,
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
    String thumbnail = '',
    int queued = 0,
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
      _nextThumb = thumbnail;
      _nextQueued = queued;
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
        Session.api.relatedFeed(widget.videoId),
        Session.api.description(widget.videoId),
      ]);
      if (!mounted) return;
      final bundle = results[0] as RelatedBundle;
      setState(() {
        _related = bundle.videos;
        _relatedNext = bundle.nextPage;
        _ownerAvatar = bundle.ownerAvatar;
        _description = results[1] as core.VideoDescription;
      });
    } catch (_) {}
    if (settings.showDislikes) {
      final ryd = await Session.api.dislikes(widget.videoId);
      if (mounted) setState(() => _ryd = ryd);
    }
    // DeArrow is fetched here, not in _load: the player must not wait on a
    // community vote count to start playing.
    if (settings.useDeArrow) {
      final branding = await Session.api.dearrow(widget.videoId);
      if (mounted && (branding.hasTitle || branding.hasThumbnail)) {
        setState(() => _deArrow = branding);
      }
    }
  }

  /// Pulls the next page of recommendations.
  ///
  /// Triggered from the sidebar's scroll position (see [_maybeLoadRelated]) and
  /// from the footer button in the single-column layout, where there is no
  /// sidebar to watch.
  Future<void> _loadMoreRelated() async {
    final token = _relatedNext;
    if (token == null || _loadingRelated) return;
    setState(() => _loadingRelated = true);
    try {
      final bundle = await Session.api.relatedMore(widget.videoId, token);
      if (!mounted) return;
      setState(() {
        _related = mergeRelated(_related, bundle.videos);
        _relatedNext = bundle.nextPage;
        _loadingRelated = false;
      });
    } catch (_) {
      // A failed page stops the paging rather than offering a button that can
      // only fail again; the list already on screen is untouched.
      if (mounted) {
        setState(() {
          _relatedNext = null;
          _loadingRelated = false;
        });
      }
    }
  }

  void _maybeLoadRelated() {
    if (!_upNextScroll.hasClients) return;
    if (_upNextScroll.position.extentAfter > 480) return;
    unawaited(_loadMoreRelated());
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

  /// The last thing that touched the app: a finger or a mouse.
  ///
  /// It decides how long the chrome stays up, because the two inputs disagree.
  /// A mouse can summon the controls by moving, so 3 s is generous; a finger has
  /// to tap, so every second the bar covers the picture is a second the picture
  /// is partly hidden — mobile players settle on 2 s, and so does this.
  bool _touchInput = false;

  void _scheduleHide() {
    _hideTimer?.cancel();
    // Never hide under the user's hands. A paused video stays revealed (nothing
    // is moving, so there is nothing to protect the picture from), an open menu
    // needs its anchor, and a drag is a gesture in progress — hiding the bar
    // mid-scrub takes the thing being dragged away from the pointer.
    if (!_engine.isPlaying) return;
    if (_menu != null || _pointerHeld || _barHover) return;
    // Two to three seconds of stillness, and never more: a mouse can summon the
    // bar by moving, a finger has to tap, so the mouse gets the longer end of
    // that window and fullscreen the longest because the pointer has a whole
    // screen to cross to reach a button.
    final mouseDelay = _fullscreen ? 3000 : 2500;
    final delay = Duration(milliseconds: _touchInput ? 2000 : mouseDelay);
    _hideTimer = Timer(delay, () {
      if (mounted) setState(() => _showChrome = false);
    });
  }

  void _rememberInput(PointerDeviceKind kind) {
    final touch =
        kind == PointerDeviceKind.touch || kind == PointerDeviceKind.stylus;
    if (touch == _touchInput) return;
    setState(() => _touchInput = touch);
  }

  void _toggleChrome() {
    setState(() => _showChrome = !_showChrome);
    if (_showChrome) _scheduleHide();
  }

  /// Shows the chrome without toggling it — hover and keyboard use this, so
  /// waving the mouse over a paused video cannot hide the controls.
  void _showChromeNow() {
    if (!_showChrome) setState(() => _showChrome = true);
    // Mouse moves arrive dozens of times a second; re-arming the 3 s timer on
    // every one of them is a timer churn for no gain.
    final now = DateTime.now();
    if (now.difference(_lastHoverArm) < const Duration(milliseconds: 500)) {
      return;
    }
    _lastHoverArm = now;
    _scheduleHide();
  }

  DateTime _lastHoverArm = DateTime.fromMillisecondsSinceEpoch(0);

  /// True where a mouse is the pointer: no picture drags there.
  ///
  /// "Desktop media player don't need brightness adjustment … and not any other
  /// mouse gestures" — and it is right: dimming the picture by dragging across
  /// it is a phone idiom (the phone has no other way to change brightness), and
  /// on a desktop the same drag is what you do when you miss a control. Volume
  /// lives on the arrow keys here, exactly as it does in every desktop player.
  static bool get _desktopGestures =>
      Platform.isLinux || Platform.isWindows || Platform.isMacOS;

  /// True while the pointer is over the control bar itself.
  ///
  /// The bar is a sibling of the gesture layer, so pointer moves that land on a
  /// button never reached the code that re-arms the hide timer: aim at pause,
  /// take a second, and the bar quietly faded out from under the pointer. That
  /// is "the controls are not responsive and they hide" — the control was never
  /// unreachable, it just left.
  bool _barHover = false;

  void _setBarHover(bool value) {
    if (_barHover == value) return;
    _barHover = value;
    if (value) {
      _hideTimer?.cancel();
      _showChromeNow();
    } else {
      _scheduleHide();
    }
  }

  /// The pointer left the player entirely.
  ///
  /// A quarter of a second, not the full two-and-a-half: once the mouse is off
  /// the picture the bar is covering something the user is no longer pointing at,
  /// and waiting only makes it look stuck. Paused still means "stay" — there is
  /// nothing moving to protect, and the controls are the only way to start again.
  void _hideChromeSoon() {
    _hideTimer?.cancel();
    if (!mounted || !_engine.isPlaying) return;
    if (_menu != null || _pointerHeld || _barHover) return;
    _hideTimer = Timer(const Duration(milliseconds: 250), () {
      if (mounted && !_barHover && _menu == null) {
        setState(() => _showChrome = false);
      }
    });
  }

  /// A hidden cursor goes with hidden chrome: a pointer sitting over a playing
  /// video with no controls visible is the one thing that makes a fullscreen
  /// player feel like a web page.
  bool get _hideCursor => !_showChrome && _engine.isPlaying;

  /// True while a pointer is pressed on the player — a drag or a held button.
  bool _pointerHeld = false;

  void _holdChrome() {
    _pointerHeld = true;
    _hideTimer?.cancel();
  }

  void _releaseChrome() {
    _pointerHeld = false;
    _scheduleHide();
  }

  /// A click or tap on the picture itself.
  ///
  /// One rule for every device: **one click is play/pause**. That is what a
  /// click on a video means on a desktop (YouTube, VLC, mpv, every browser
  /// player) and it is what was asked for here in as many words — *"click on
  /// media player once also have pause and play feature"*.
  ///
  /// The tap also *reveals* the chrome and never hides it, so a single tap can
  /// not both pause the video and take the controls away from you at the same
  /// time. On a touch screen the chrome hides itself again two seconds after
  /// playback resumes; while paused it stays, because nothing is moving and
  /// there is nothing to protect the picture from.
  void _onSurfaceTap(PointerDeviceKind kind) {
    _rememberInput(kind);
    _showChromeNow();
    unawaited(_engine.toggle());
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
    // Before the pop: the overlay lookup needs a context that is still mounted.
    if (!Platform.isAndroid) {
      showOrinToast(context, 'Playing in the mini player');
    }
    Navigator.of(context).maybePop();
  }

  Future<void> _toggleFullscreen() async {
    setState(() => _fullscreen = !_fullscreen);
    // On a desktop the "screen" is the window, and `SystemChrome` cannot make a
    // window bigger: the layout went fullscreen inside a 1180x780 window and
    // the picture stayed that size, which is exactly what was reported. The
    // window manager is the only thing that can actually fill the screen.
    if (Platform.isLinux || Platform.isWindows || Platform.isMacOS) {
      try {
        await windowManager.setFullScreen(_fullscreen);
      } catch (_) {
        // No window manager (a headless session): the layout still goes
        // fullscreen, which is the best that can be done there.
      }
    }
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
    final existing = _download;
    if (existing != null) {
      switch (existing.state) {
        // Downloading or waiting: the pill is a status control now, so tapping
        // it opens the status sheet — progress, speed, and the cancel button.
        // It used to open the quality sheet again, which queued the very item
        // that was already downloading.
        case 'running':
        case 'queued':
          await _openDownloadActivity();
          return;
        case 'done':
          _toast('Saved for offline — opening Downloads');
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const LibraryPage(initialTab: 3),
            ),
          );
          return;
        // A failed row is one tap from another go, not a sheet away.
        case 'failed'
            when existing.maxHeight > 0 || existing.audioQuality.isNotEmpty:
          Session.queue.retry(existing.videoId);
          _toast('Retrying the download');
          return;
      }
    }
    // The choice comes first. The old one-tap download used the playback
    // ceiling silently — no quality shown, no size, no way to ask for 480p.
    if (!mounted) return;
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

  /// Opens the status sheet for this video's download, and does what it asks.
  Future<void> _openDownloadActivity() async {
    final action = await showDownloadActivitySheet(
      context,
      videoId: widget.videoId,
    );
    if (!mounted || action == null) return;
    final entry = _download;
    if (entry == null) return;
    switch (action) {
      case DownloadAction.cancel:
      case DownloadAction.delete:
        _cancelDownload(entry);
      case DownloadAction.openDownloads:
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const LibraryPage(initialTab: 3),
          ),
        );
    }
  }

  /// Stops a download from the player, and makes the stop undoable.
  ///
  /// The undo is not politeness: cancelling is destructive (the `.part` bytes
  /// go) and one click away from a label that looks like a status readout, so a
  /// mis-tap has to be recoverable without re-picking the quality.
  void _cancelDownload(DownloadEntry entry) {
    final wasRunning = Session.queue.cancel(entry.videoId);
    setState(() {});
    showPlayerToast(
      context,
      wasRunning ? 'Download cancelled' : 'Removed from the queue',
      asset: OrinIcons.x,
      action: 'Undo',
      onAction: () {
        Session.queue.restore(entry);
        _toast('Back in the queue');
      },
    );
  }

  void _toast(String message) => showPlayerToast(context, message);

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
    final originalTitle = info?.title ?? initial?.title ?? 'Loading…';

    // The DeArrow switch was stored and never read; now it decides whether the
    // community title and thumbnail replace YouTube's. The badge below says so,
    // and its tooltip carries the real title, so nothing is lost.
    final branding = Session.library.settings.useDeArrow ? _deArrow : null;
    final title =
        branding != null && branding.hasTitle ? branding.title! : originalTitle;
    final originalThumb = info != null && info.thumbnails.isNotEmpty
        ? info.thumbnails.last
        : (initial?.thumbnail ?? '');
    final thumb = branding != null && branding.hasThumbnail
        ? branding.thumbnailUrl!
        : originalThumb;

    // Two layouts, one page. Below 900 dp the player sits above a scrolling
    // column (the phone layout); at 900 dp and up the player pins to the left
    // and the info column scrolls beside it, which is how video sites use a
    // desktop window and how this page avoids a 1300 px-wide letterbox.
    final player = _PlayerSurface(
      dragGestures: !_desktopGestures,
      hideCursor: _hideCursor,
      onLeave: _hideChromeSoon,
      engine: _engine,
      thumbnail: thumb,
      title: title,
      channel: _info?.author ?? '',
      loading: _loading,
      // The engine's own failures (a decoder rejecting the track, a URL
      // that expired) were invisible before: the page only showed what
      // the page itself had caught, so a black rectangle had no reason.
      // While a stale-link retry is in flight the engine still carries the old
      // failure; painting it would show the very URL this is replacing.
      error: _loading || (_freshLinkRetried && _error == null)
          ? _error
          : (_error ?? _engine.error),
      segments: _segments,
      fullscreen: _fullscreen,
      showChrome: _showChrome,
      onToggleChrome: _toggleChrome,
      onHover: _showChromeNow,
      onBarHover: _setBarHover,
      onSurfaceTap: _onSurfaceTap,
      onDoubleTapFullscreen: _toggleFullscreen,
      onToggleFullscreen: _toggleFullscreen,
      onRetry: () => _load(refresh: true),
      clock: _clock,
      chapters: _info?.chapters ?? const [],
      isLive: _engine.isLive,
      repeatMode: loopModeFromId(
        Session.library.settings.repeatMode,
      ),
      onRepeat: _cycleRepeat,
      // Keyboard shortcuts open the same menus without a button to anchor to,
      // so they hand over the control bar's context.
      onCaptions: (ctx) => _openCaptions(ctx),
      onSpeed: (ctx) => _openSpeed(ctx),
      onSleep: (ctx) => _openSleep(ctx),
      onChapters: (ctx) => _openChapters(ctx),
      onQuality: (ctx) => _openQuality(ctx),
      barKey: _barKey,
      onMinimise: _minimise,
      locked: _locked,
      onToggleLock: () {
        setState(() => _locked = !_locked);
        _toast(_locked ? 'Controls locked' : 'Controls unlocked');
      },
      pinchGestures: Session.library.settings.pinchGestures,
      onPinchOut: () {
        if (!_fullscreen) _toggleFullscreen();
      },
      onPinchIn: _minimise,
      onBack: _goBack,
      audioOnly: Session.library.settings.audioOnly,
      volume: _engine.volume,
      dim: _dim,
      onVolume: _engine.setVolume,
      onDim: (v) => setState(() => _dim = v),
      seekStepSeconds: Session.library.settings.seekStepSeconds,
      doubleTapSeek: Session.library.settings.doubleTapSeek,
      holdToSpeedUp: Session.library.settings.holdToSpeedUp,
      onHoldSpeed: _holdSpeed,
      skipOffer: _engine.offeredSkip,
      onSkipOffer: () {
        final s = _engine.offeredSkip;
        if (s != null) _engine.skipSegment(s);
      },
    );

    // The countdown sits over the player, not over the page: a card floating in
    // the middle of the description column would look like an error. It is
    // anchored bottom-right, so it must not be clipped by the player's own
    // rounded corners — the Stack is inside them, which is fine at this inset.
    final playerWithCountdown = _countdownLeft == null
        ? player
        : LayoutBuilder(
            builder: (context, box) => Stack(
              children: [
                player,
                AutoplayOverlay(
                  width: box.maxWidth,
                  title: _nextTitle,
                  channel: _nextChannel,
                  thumbnail: _nextThumb,
                  nextUpCount: _nextQueued,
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
            ),
          );

    final metaItems = <Widget>[
      Text(title, style: OrinType.title.copyWith(height: 1.25)),
      if (branding != null && branding.hasTitle) ...[
        const SizedBox(height: 6),
        Tooltip(
          message: 'Original title: $originalTitle',
          child: Text(
            'Title by DeArrow · ${branding.titleVotes} votes',
            style: OrinType.caption.copyWith(
              color: OrinColor.brand2,
            ),
          ),
        ),
      ],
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
            active: _rating == 1,
            onTap: () => _rate(1),
          ),
          if (_ryd != null)
            _Pill(
              icon: OrinIcons.dislike,
              label: '${_ryd!.dislikes}',
              active: _rating == -1,
              onTap: () => _rate(-1),
            ),
          _Pill(
            icon: OrinIcons.share,
            label: 'Share',
            onTap: _share,
          ),
          // The download pill is a *progress* control, not a label: once a
          // download is running the icon becomes a ring that fills with it, and
          // the number beside it is the percentage. A button that only says
          // "Queued" tells you nothing about whether anything is happening.
          DownloadPill(
            state: _downloadState,
            progress: _downloadProgress,
            onTap: _startDownload,
            onCancel:
                _download == null ? null : () => _cancelDownload(_download!),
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
        ],
      ),

      const SizedBox(height: OrinSpace.x5),

      // channel row
      if (info != null)
        Row(
          children: [
            ChannelDot(
              name: info.author,
              thumbnail: _ownerAvatar.isNotEmpty
                  ? _ownerAvatar
                  : ChannelLogos.of(info.channelId, info.author),
              size: 40,
            ),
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
                    // Keep the logo with the subscription: the RSS feed the
                    // home page reads has no avatars, so this is the only copy.
                    avatar: _ownerAvatar.isNotEmpty
                        ? _ownerAvatar
                        : ChannelLogos.of(info.channelId, info.author),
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

      // description.
      //
      // A flat plate, not OrinGlass: a backdrop blur under a static block of
      // text over a static page has nothing to blur, and on this build the blur
      // layer painted as a lighter smear across the left two-thirds of the
      // card with a diagonal seam down the middle of the text. Same failure,
      // same fix as the search field.
      if (_description != null)
        Container(
          decoration: BoxDecoration(
            color: OrinColor.fillSoft,
            borderRadius: BorderRadius.circular(OrinRadius.md),
            border: Border.all(color: OrinColor.glassEdge),
          ),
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
              const SizedBox(height: 4),
              // Show more on the left, copy on the right: the two things anyone
              // does with a description. The copy button is deliberately small —
              // it is a utility, not part of the action row above.
              Row(
                children: [
                  if (_description!.text.length > 140)
                    GestureDetector(
                      onTap: () => setState(
                        () => _descriptionExpanded = !_descriptionExpanded,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(
                          _descriptionExpanded ? 'Show less' : 'Show more',
                          style: OrinType.caption.copyWith(
                            color: OrinColor.brand1,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  const Spacer(),
                  _CopyDescriptionButton(
                    text: [
                      _description!.text,
                      if (_description!.hashtags.isNotEmpty)
                        _description!.hashtags.join(' '),
                    ].where((e) => e.trim().isNotEmpty).join('\n\n'),
                  ),
                ],
              ),
            ],
          ),
        ),

      const SizedBox(height: OrinSpace.x5),
    ];

    final commentsItems = <Widget>[
      // Comments: a section of the page, not a fold. It used to be a collapsed
      // header you had to find (and it lived in the sidebar on desktop); the
      // list now loads on its own and pages with "Load more".
      Row(
        children: [
          Text(
            'Comments',
            style: OrinType.headline.copyWith(fontSize: 15),
          ),
          if (_comments.isNotEmpty) ...[
            const SizedBox(width: 8),
            Text(
              '${_comments.length}${_commentsPage != null ? '+' : ''}',
              style: OrinType.caption.copyWith(
                fontSize: 11.5,
                color: OrinColor.ink3,
              ),
            ),
          ],
          const Spacer(),
          if (!_commentsOpen)
            GestureDetector(
              onTap: _loadComments,
              child: Text(
                'Load comments',
                style: OrinType.caption.copyWith(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: OrinColor.brand1,
                ),
              ),
            ),
        ],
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
        // Load more, when YouTube offered another page of comments. The old
        // build cut the list at twenty and gave no way past it.
        if (_commentsPage != null)
          Center(
            child: TextButton(
              onPressed: _loadingComments ? null : _loadComments,
              child: Text(
                _loadingComments ? 'Loading…' : 'Load more comments',
                style: OrinType.caption.copyWith(
                  color: OrinColor.brand1,
                  fontWeight: FontWeight.w600,
                ),
              ),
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
        for (final v in _related)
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
        if (_relatedNext != null)
          Center(
            child: TextButton(
              onPressed: _loadingRelated ? null : _loadMoreRelated,
              child: Text(
                _loadingRelated ? 'Loading…' : 'More suggestions',
                style: OrinType.caption.copyWith(
                  color: OrinColor.brand1,
                  fontWeight: FontWeight.w600,
                ),
              ),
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
    Widget pane(List<Widget> items, {ScrollController? controller}) => ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(
            OrinSpace.x3,
            OrinSpace.x3,
            OrinSpace.x3,
            40,
          ),
          children: items,
        );

    // The app header stays on the player page.
    //
    // It used to disappear here, alone among the pages: opening a video took the
    // search field and the settings/account buttons off screen, and closing it
    // put them back in a different place. Every desktop video app the user has
    // seen — YouTube's masthead, Netflix's top bar — keeps its chrome across the
    // player, and the page heading is the one line that changes. Hidden in
    // fullscreen, where the picture is the whole point.
    final header = OrinHeaderBar(
      dense: true,
      // The video, not the app: this header's job is to tell you where you are
      // and to keep the app's doors open, and the title is what distinguishes
      // one watch page from the next.
      title: _info?.title ?? 'Watching',
      subtitle: _info?.author,
      showFilters: false,
      // The chevron is the back button people actually press, and it used to pop
      // the route on its own: the picture stopped and the mini player never
      // appeared, while the *other* back paths (Escape, the player's own button)
      // minimised. One destination for all of them.
      onBack: _goBack,
      actions: [
        OrinHeaderAction(
          asset: _saved ? OrinIcons.bookmark : OrinIcons.save,
          tooltip: _saved ? 'Remove from Saved' : 'Save to watch later',
          highlight: _saved,
          onTap: _toggleSaved,
        ),
      ],
    );

    final scaffold = Scaffold(
      backgroundColor: OrinColor.bg0,
      body: SafeArea(
        top: !_fullscreen,
        bottom: !_fullscreen,
        // The keyboard map only matters with a hardware keyboard; on a phone
        // this Focus node simply never receives key events.
        child: Focus(
          // Still autofocused, for arrow keys inside lists; the player's own
          // keys no longer depend on it (see _onKeyEvent).
          autofocus: true,
          child: Builder(
            builder: (context) => Column(
              children: [
                if (!_fullscreen) header,
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final wide = box.maxWidth >= 900 && !_fullscreen;
                      if (!wide) {
                        // One scroller for the whole page, player included.
                        //
                        // The picture used to be pinned above a scrolling column,
                        // so on a short window it took three quarters of the height
                        // and the title, the actions and the comments underneath it
                        // were not merely below the fold — they were unreachable,
                        // because the only thing that scrolled was the strip left
                        // over. Scrolling the player away is what every video site
                        // does the moment you read the description.
                        return ListView(
                          padding: EdgeInsets.zero,
                          children: [
                            playerWithCountdown,
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                OrinSpace.x4,
                                OrinSpace.x4,
                                OrinSpace.x4,
                                120,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  ...metaItems,
                                  const SizedBox(height: OrinSpace.x5),
                                  ...commentsItems,
                                  const SizedBox(height: OrinSpace.x5),
                                  ...upNextItems,
                                ],
                              ),
                            ),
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
                      // The player takes every pixel the sidebar does not need. It
                      // used to be capped at `availableHeight * 16 / 9` as well, which
                      // on a wide window handed the player two thirds of the width and
                      // left a black band between it and "Up next" — the thing that
                      // reads as "the video is not using the page".
                      const sidebar = 360.0;
                      final playerWidth =
                          box.maxWidth - sidebar - OrinSpace.x4 - OrinSpace.x2;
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
                              // Player, title, actions, description and comments
                              // all live in one scroll view, so the picture scrolls
                              // away instead of covering the page.
                              child: pane(
                                [
                                  ClipRRect(
                                    borderRadius:
                                        BorderRadius.circular(OrinRadius.md),
                                    child: playerWithCountdown,
                                  ),
                                  const SizedBox(height: OrinSpace.x4),
                                  ...metaItems,
                                  const SizedBox(height: OrinSpace.x5),
                                  ...commentsItems,
                                ],
                              ),
                            ),
                          ),
                          SizedBox(
                            width: sidebar,
                            // The controller is what makes "Up next" infinite
                            // rather than a dozen rows: reaching the end of the
                            // list asks the API for the next page.
                            child: pane(
                              upNextItems,
                              controller: _upNextScroll,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    // The player card is a child of the page, painted last, so it floats over
    // the picture without any overlay involved.
    // Pointer-down/up around the page: while a pointer is held anywhere on the
    // player, the auto-hide timer is parked (see _scheduleHide).
    return Listener(
      onPointerDown: (_) => _holdChrome(),
      onPointerUp: (_) => _releaseChrome(),
      onPointerCancel: (_) => _releaseChrome(),
      child: Stack(
        key: _bodyKey,
        fit: StackFit.expand,
        children: [
          scaffold,
          if (_menu != null)
            Positioned.fill(
              child: _PlayerMenuLayer(
                menu: _menu!,
                onDismiss: () => _closeMenu(null),
              ),
            ),
        ],
      ),
    );
  }

  /// Where a keyboard-opened menu points: the control bar, so the card lands
  /// where the button would have been.
  BuildContext get _menuAnchor => _barKey.currentContext ?? context;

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

  /// Every key the player answers, handled from `HardwareKeyboard`.
  ///
  /// These used to be `CallbackShortcuts` under a `Focus(autofocus: true)`. That
  /// works only while that node holds focus, and on a desktop it rarely does:
  /// the first click on any control, the search field, a dialog or the sidebar
  /// moves focus away and the keyboard goes dead for the rest of the video —
  /// which is exactly what "space bar does nothing" means.
  ///
  /// A raw hardware handler is not competing for focus, so the keys work while
  /// the pointer is anywhere in the app. The two cases where they must *not*
  /// fire are handled explicitly: a text field is being typed into, and another
  /// route (a sheet, a dialog) is on top.
  bool _onKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    // Typing in the search field must type.
    if (orinIsTyping()) {
      return false;
    }
    // No `ModalRoute.isCurrent` guard here. It used to be one, and it made the
    // back key do nothing whenever a route had been stacked on top of the player
    // (which the autoplay chain does): the player's own menus are already
    // handled below, and no other page in the app takes these keys.

    final key = event.logicalKey;
    // While a player menu is open only Escape is ours (the card closes it).
    if (_menu != null && key != LogicalKeyboardKey.escape) return false;

    void seekBy(int seconds) {
      final total = _engine.duration;
      final target = _engine.position + Duration(seconds: seconds);
      _engine.seek(
        Duration(
          milliseconds: target.inMilliseconds.clamp(
            0,
            total.inMilliseconds == 0 ? 1 << 40 : total.inMilliseconds,
          ),
        ),
      );
      _showChromeNow();
    }

    if (PlayerKeys.playPause.any(_accepts(event))) {
      unawaited(_engine.toggle());
      _showChromeNow();
      return true;
    }
    // ← / → are the *fine* step and J / L the coarse one, exactly as YouTube
    // splits them: arrows 5 s, J/L 10 s. This page used to make both 10 s, which
    // left no keyboard way to back up a few seconds — and the key map in
    // player_shortcuts.dart already claimed 5 s, so the documentation and the
    // behaviour disagreed.
    if (PlayerKeys.back10.any(_accepts(event))) {
      seekBy(-10);
      return true;
    }
    if (PlayerKeys.forward10.any(_accepts(event))) {
      seekBy(10);
      return true;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      seekBy(-5);
      return true;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      seekBy(5);
      return true;
    }
    if (key == LogicalKeyboardKey.arrowUp ||
        PlayerKeys.volumeUp.any(_accepts(event))) {
      _engine.setVolume((_engine.volume + .05).clamp(0.0, 1.0));
      _showChromeNow();
      return true;
    }
    if (key == LogicalKeyboardKey.arrowDown ||
        PlayerKeys.volumeDown.any(_accepts(event))) {
      _engine.setVolume((_engine.volume - .05).clamp(0.0, 1.0));
      _showChromeNow();
      return true;
    }
    if (PlayerKeys.mute.any(_accepts(event))) {
      _engine.setVolume(_engine.volume > 0 ? 0 : 1);
      _showChromeNow();
      return true;
    }
    if (PlayerKeys.fullscreen.any(_accepts(event))) {
      _toggleFullscreen();
      return true;
    }
    if (PlayerKeys.captions.any(_accepts(event))) {
      unawaited(_openCaptions(_menuAnchor));
      return true;
    }
    if (PlayerKeys.sleep.any(_accepts(event))) {
      unawaited(_openSleep(_menuAnchor));
      return true;
    }
    if (PlayerKeys.theatre.any(_accepts(event))) {
      unawaited(_openChapters(_menuAnchor));
      return true;
    }
    // Home / End: the two keys YouTube puts at the ends of the seek bar. Home is
    // 0:00; End is the last few seconds rather than the very end, because
    // landing exactly on the end immediately completes the video.
    if (key == LogicalKeyboardKey.home) {
      unawaited(_engine.seek(Duration.zero));
      _showChromeNow();
      return true;
    }
    if (key == LogicalKeyboardKey.end) {
      final total = _engine.duration;
      if (total > const Duration(seconds: 6)) {
        unawaited(_engine.seek(total - const Duration(seconds: 5)));
        _showChromeNow();
      }
      return true;
    }
    // Shift + ? — the cheat sheet, in the app as well as the shell. `question` as
    // well as `slash + shift`: see the note in `shell.dart`.
    if (isShortcutSheetChord(event)) {
      unawaited(showShortcutsSheet(context));
      return true;
    }
    if (key == LogicalKeyboardKey.escape) {
      if (_menu != null) {
        _closeMenu(null);
        return true;
      }
      _goBack();
      return true;
    }
    // Shift + . / Shift + , step the rate, like YouTube's `>` and `<`.
    if (PlayerKeys.speedUp.any(_accepts(event))) {
      _stepSpeed(1);
      return true;
    }
    if (PlayerKeys.speedDown.any(_accepts(event))) {
      _stepSpeed(-1);
      return true;
    }
    // `i` opens the mini player, the one desktop key this player was missing
    // from YouTube's set. It works the way the back chevron does — the engine
    // keeps playing and the shell shows the floating card — because pop is what
    // "minimise" means here (`PlaybackHost` owns the engine, not the route).
    if (PlayerKeys.miniPlayer.any(_accepts(event))) {
      _goBack();
      return true;
    }
    // 0–9 jump to a tenth of the video, as every player's do.
    for (var i = 0; i <= 9; i++) {
      if (key.keyId == LogicalKeyboardKey.digit0.keyId + i ||
          key.keyId == LogicalKeyboardKey.numpad0.keyId + i) {
        final total = _engine.duration.inMilliseconds;
        if (total <= 0) return false;
        unawaited(
          _engine.seek(Duration(milliseconds: (total * i / 10).round())),
        );
        return true;
      }
    }
    return false;
  }

  /// The steps YouTube offers, in the order `Shift + .` walks them.
  static const _speedSteps = <double>[
    .25,
    .5,
    .75,
    1,
    1.25,
    1.5,
    1.75,
    2,
  ];

  /// One step up or down the rate list. Stops at the ends instead of wrapping:
  /// wrapping from 2× back to 0.25× is never what someone pressing "faster"
  /// wanted.
  void _stepSpeed(int direction) {
    final now = _engine.speed;
    var index = _speedSteps.indexWhere((v) => (v - now).abs() < .01);
    if (index < 0) {
      // A rate set from the menu that is not on the ladder (2.5×): start from
      // the nearest rung rather than refusing to move.
      index = _speedSteps.indexWhere((v) => v > now);
      if (index < 0) index = _speedSteps.length - 1;
      if (direction < 0) index = (index - 1).clamp(0, _speedSteps.length - 1);
    } else {
      index = (index + direction).clamp(0, _speedSteps.length - 1);
    }
    final next = _speedSteps[index];
    unawaited(_engine.setSpeed(next));
    showPlayerToast(context, '${next % 1 == 0 ? next.toInt() : next}× speed');
  }

  /// Does a [ShortcutActivator] describe this key event? Delegates to the
  /// activator itself, so `SingleActivator(ctrl: true)` and friends keep their
  /// modifier rules instead of me re-implementing them.
  static bool Function(ShortcutActivator) _accepts(KeyEvent event) =>
      (a) => a.accepts(event, HardwareKeyboard.instance);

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
    required this.onHover,
    required this.onBarHover,
    required this.onSurfaceTap,
    required this.onDoubleTapFullscreen,
    required this.onToggleFullscreen,
    required this.onRetry,
    required this.clock,
    required this.chapters,
    required this.isLive,
    required this.repeatMode,
    required this.onRepeat,
    required this.onCaptions,
    required this.onSpeed,
    required this.onSleep,
    required this.onChapters,
    required this.onQuality,
    required this.barKey,
    required this.onMinimise,
    required this.locked,
    required this.onToggleLock,
    required this.pinchGestures,
    required this.onPinchOut,
    required this.onPinchIn,
    required this.onBack,
    required this.audioOnly,
    required this.volume,
    required this.dim,
    required this.onVolume,
    required this.onDim,
    this.dragGestures = true,
    this.channel = '',
    this.hideCursor = false,
    this.onLeave,
    this.skipOffer,
    this.onSkipOffer,
    this.seekStepSeconds = 10,
    this.doubleTapSeek = true,
    this.holdToSpeedUp = true,
    this.onHoldSpeed,
  });

  final PlayerEngine engine;
  final GlobalKey barKey;
  final String thumbnail;
  final String title;
  final String channel;
  final bool loading;
  final String? error;
  final List<core.SponsorSegment> segments;
  final bool fullscreen;
  final bool showChrome;
  final VoidCallback onToggleChrome;

  /// Pointer entered the picture: on a desktop the chrome comes back without a
  /// click, which is the behaviour every video player has and this one did not.
  final VoidCallback onHover;

  /// Pointer entered / left the control bar. While it is over the bar the
  /// auto-hide timer is parked, so the bar cannot vanish under a click.
  final ValueChanged<bool> onBarHover;

  /// A click or tap on the picture, with the device that made it.
  final ValueChanged<PointerDeviceKind> onSurfaceTap;

  /// Double click / double tap on the picture.
  final VoidCallback onDoubleTapFullscreen;

  final VoidCallback onToggleFullscreen;
  final VoidCallback onRetry;
  final String Function(Duration) clock;
  final List<core.Chapter> chapters;
  final bool isLive;
  final LoopMode repeatMode;
  final VoidCallback onRepeat;

  /// Player menus are anchored to the button that opened them, so every one of
  /// these takes that button's context — a floating menu needs to know where to
  /// float.
  final void Function(BuildContext) onCaptions;
  final void Function(BuildContext) onSpeed;
  final void Function(BuildContext) onSleep;
  final void Function(BuildContext) onChapters;
  final void Function(BuildContext) onQuality;
  final VoidCallback onMinimise;

  /// Touch lock, and the button that turns it off again.
  final bool locked;
  final VoidCallback onToggleLock;

  /// Pinch out → fullscreen, pinch in → the mini player.
  final bool pinchGestures;
  final VoidCallback onPinchOut;
  final VoidCallback onPinchIn;

  /// Leave the player: out of fullscreen first, then off the page.
  final VoidCallback onBack;

  /// Audio-only mode has no picture by design, so a missing frame is not news.
  final bool audioOnly;
  final double volume;
  final double dim;
  final ValueChanged<double> onVolume;
  final ValueChanged<double> onDim;

  /// Drag gestures (brightness, volume, scrubbing by dragging the picture).
  ///
  /// False on a desktop: a mouse drag across a video is how you select text or
  /// miss a button, and every desktop player — YouTube, VLC, mpv — uses the
  /// keyboard for volume instead. The player there answers clicks only, plus
  /// arrow up/down for volume.
  final bool dragGestures;

  /// Hide the pointer: true while the chrome is down and the video is playing.
  final bool hideCursor;

  /// The pointer left the player box.
  final VoidCallback? onLeave;

  final int seekStepSeconds;
  final bool doubleTapSeek;
  final bool holdToSpeedUp;
  final ValueChanged<bool>? onHoldSpeed;

  /// Manual SponsorBlock mode: the segment to offer, or null.
  final core.SponsorSegment? skipOffer;
  final VoidCallback? onSkipOffer;

  @override
  Widget build(BuildContext context) {
    final controller = engine.controller;
    final duration = engine.duration.inMilliseconds <= 0
        ? Duration(seconds: engine.info?.durationSeconds ?? 0)
        : engine.duration;

    return LayoutBuilder(
      builder: (context, box) {
        final cap = fullscreen
            ? box.maxHeight
            // 320 px was the phone layout's ceiling and it applied to a
            // 1440 px desktop too. A proportion of the window grows with the
            // screen and leaves the phone layout unchanged. 58 % left an
            // obvious band of empty page under a 16:9 picture on a desktop
            // window; 72 % is the largest ratio that still leaves the title,
            // the actions and the first row of "Up next" above the fold.
            : MediaQuery.sizeOf(context).height * 0.72;
        // The picture's own shape, not an assumed 16:9: a 4:3 upload in a
        // 16:9 box is the other half of "the video does not fill the width".
        final aspect = engine.aspectRatio.clamp(0.75, 2.4);
        final maxWidth = box.maxWidth;
        var width = maxWidth;
        var height = width / aspect;
        if (height > cap) {
          height = cap;
          width = height * aspect;
        }
        return Center(
          child: MouseRegion(
            // The pointer is part of the chrome: while the video plays with the
            // bar down, an arrow floating over the picture is the one thing that
            // still says "web page". Buttons and the bar declare their own
            // cursors, so they win whenever they are on screen.
            cursor:
                hideCursor ? SystemMouseCursors.none : SystemMouseCursors.basic,
            onExit: (_) => onLeave?.call(),
            child: SizedBox(
              width: width,
              height: height,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // The gesture surface wraps the picture only; the chrome is a
                  // sibling above it. A full-size gesture layer that *contained*
                  // the control bar took every press meant for a button — tapping
                  // pause toggled the chrome instead of pausing, which is exactly
                  // what "the controls don't work" looks like.
                  PlayerGestureLayer(
                    dragGestures: dragGestures,
                    position: engine.position,
                    duration: duration,
                    volume: volume,
                    dim: dim,
                    onSeek: engine.seek,
                    onVolume: onVolume,
                    onDim: onDim,
                    onTap: onToggleChrome,
                    onSurfaceTap: onSurfaceTap,
                    onDoubleTapFullscreen: onDoubleTapFullscreen,
                    isPlaying: engine.isPlaying,
                    systemGestureInsets:
                        MediaQuery.maybeSystemGestureInsetsOf(context) ??
                            EdgeInsets.zero,
                    onHover: onHover,
                    seekStep: Duration(seconds: seekStepSeconds),
                    doubleTapSeek: doubleTapSeek,
                    holdToSpeedUp: holdToSpeedUp,
                    onHoldSpeed: onHoldSpeed,
                    locked: locked,
                    onLockedTap: onToggleLock,
                    pinchGestures: pinchGestures,
                    onPinchOut: onPinchOut,
                    onPinchIn: onPinchIn,
                    child: ColoredBox(
                      color: Colors.black,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          // Unmounting the video at the end threw the last
                          // frame away and painted the thumbnail instead: a
                          // visible black gap between "finished" and "next
                          // video", which is the report. mpv holds the last
                          // frame, so the widget stays mounted and the next
                          // video simply replaces what it is showing.
                          if (controller != null)
                            mk.Video(
                              // Keyed by the controller: the CPU fallback replaces it,
                              // and without a new key the element keeps the old
                              // (broken) video output and the picture never returns.
                              key: ObjectKey(controller),
                              controller: controller,
                              controls: null,
                              fit: resizeFitFor(
                                Session.library.settings.resizeMode,
                              ),
                              // Caption size is a global preference; media_kit scales its
                              // 32 px default by the factor here rather than us re-drawing
                              // the subtitles, which is why the styling stays consistent
                              // between the small player and fullscreen.
                              subtitleViewConfiguration:
                                  mk.SubtitleViewConfiguration(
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

                          // No decoded frame yet — the stream just opened, or
                          // it ended and mpv let go of the last one. The video
                          // texture paints black in that window, and that is the
                          // "black screen for a few seconds" in the report; the
                          // thumbnail covers it until a frame arrives, and goes
                          // away the moment the engine reports one.
                          if (thumbnail.isNotEmpty && !engine.hasPicture)
                            IgnorePointer(
                              child: Image.network(
                                thumbnail,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) =>
                                    const SizedBox.shrink(),
                              ),
                            ),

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
                                      style: OrinType.caption
                                          .copyWith(fontSize: 11),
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
                                  ],
                                ),
                              ),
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

                          // The video track produced no frame. Silence is not an
                          // answer: say what happened and offer the two things that
                          // can help.
                          if (engine.videoStalled && !audioOnly)
                            Positioned(
                              left: 0,
                              right: 0,
                              top: 0,
                              child: Center(
                                child: Container(
                                  margin: const EdgeInsets.only(top: 52),
                                  padding:
                                      const EdgeInsets.fromLTRB(14, 10, 10, 10),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: .72),
                                    borderRadius:
                                        BorderRadius.circular(OrinRadius.pill),
                                    border: Border.all(color: Colors.white24),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.info_outline_rounded,
                                        size: 16,
                                        color: Colors.white,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        'Playing audio — the picture did not start',
                                        style: OrinType.caption.copyWith(
                                          color: Colors.white,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      _PlayerRoundButton(
                                        glyph: Icons.refresh_rounded,
                                        tooltip: 'Try the picture again',
                                        size: 26,
                                        onTap: onRetry,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  // chrome: fades and lifts a few pixels rather than blinking
                  // out — the blink is what reads as "the bar disappeared"
                  AnimatedSlide(
                    duration: OrinMotion.base,
                    curve: OrinMotion.out,
                    offset: showChrome ? Offset.zero : const Offset(0, .03),
                    child: AnimatedOpacity(
                      duration: OrinMotion.base,
                      curve: OrinMotion.out,
                      opacity: showChrome ? 1 : 0,
                      child: IgnorePointer(
                        ignoring: !showChrome,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            // The scrim is decoration, not a surface: painted
                            // with a DecoratedBox inside an IgnorePointer so the
                            // gradient cannot swallow a click. A BoxDecoration's
                            // hitTest answers "yes, inside me", so a plain
                            // Container here made the whole picture a dead zone
                            // for as long as the chrome was up — which, on a
                            // desktop, is as long as the pointer is over it.
                            const IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Color(0xA6000000),
                                      Color(0x00000000),
                                      Color(0x00000000),
                                      Color(0xB3000000),
                                      Color(0xF0000000),
                                    ],
                                    stops: [0, .22, .55, .84, 1],
                                  ),
                                ),
                              ),
                            ),
                            // The bar's own hover region: see _setBarHover.
                            MouseRegion(
                              onEnter: (_) => onBarHover(true),
                              onExit: (_) => onBarHover(false),
                              child: Column(
                                children: [
                                  // The name rides in the top scrim and fades with
                                  // everything else. Windowed, the page header also
                                  // carries it; fullscreen, the header is gone and this
                                  // is the only place the video is identified — which is
                                  // why it belongs to the chrome rather than to the
                                  // picture.
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      OrinSpace.x4,
                                      OrinSpace.x3,
                                      OrinSpace.x4,
                                      0,
                                    ),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              // Fullscreen only. Inline,
                                              // the page already shows this
                                              // title directly under the
                                              // picture, and the copy of it
                                              // inside the player was the
                                              // duplicate in the report — two
                                              // identical headings, one black
                                              // and one over the video.
                                              if (fullscreen)
                                                Text(
                                                  title,
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style:
                                                      OrinType.title.copyWith(
                                                    fontSize: 17,
                                                    fontWeight:
                                                        FontWeight.w700,
                                                    color: Colors.white,
                                                  ),
                                                ),
                                              if (channel.isNotEmpty)
                                                Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                    top: 2,
                                                  ),
                                                  child: Text(
                                                    channel,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: OrinType.caption
                                                        .copyWith(
                                                      fontSize: 12,
                                                      color: Colors.white
                                                          .withValues(
                                                        alpha: .78,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const Spacer(),
                                  _ScrubBar(
                                    previewImage: thumbnail,
                                    bufferAhead: engine.bufferAhead,
                                    position: engine.position,
                                    duration: duration,
                                    segments: segments,
                                    chapters: chapters,
                                    clock: clock,
                                    onSeek: engine.seek,
                                    sleepRemaining: engine.sleepRemaining,
                                    isLive: isLive,
                                    onGoLive: engine.seekToLive,
                                  ),
                                  const SizedBox(height: 4),
                                  Padding(
                                    key: barKey,
                                    padding: const EdgeInsets.fromLTRB(
                                      OrinSpace.x2,
                                      0,
                                      OrinSpace.x1,
                                      OrinSpace.x1,
                                    ),
                                    child: LayoutBuilder(
                                      builder: (context, bar) {
                                        final hasVolume = bar.maxWidth >= 560;
                                        final hasExtras = bar.maxWidth >= 420;
                                        return Row(
                                          children: [
                                            _PlayerRoundButton(
                                              icon: engine.isPlaying
                                                  ? OrinIcons.pause
                                                  : OrinIcons.play,
                                              tooltip: engine.isPlaying
                                                  ? 'Pause'
                                                  : 'Play',
                                              size: 22,
                                              emphasis: true,
                                              onTap: engine.toggle,
                                            ),
                                            const SizedBox(width: OrinSpace.x1),
                                            PlayerChromeButton(
                                              icon: OrinIcons.rew10,
                                              size: 22,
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
                                              size: 22,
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
                                              PlayerVolumeControl(
                                                value: engine.volume,
                                                onVolume: (v) {
                                                  onVolume(v);
                                                  engine.setVolume(v);
                                                },
                                              ),
                                            ],
                                            const Spacer(),
                                            Builder(
                                              builder: (ctx) =>
                                                  PlayerChromeButton(
                                                icon: OrinIcons.captions,
                                                size: 21,
                                                tooltip: 'Subtitles',
                                                active: engine.caption != null,
                                                onTap: () => onCaptions(ctx),
                                              ),
                                            ),
                                            // Quality belongs where people look
                                            // for it: in the player, next to the
                                            // other things that change the picture.
                                            if (hasExtras)
                                              Builder(
                                                builder: (ctx) =>
                                                    PlayerChromeButton(
                                                  icon: OrinIcons.sliders,
                                                  size: 21,
                                                  tooltip: 'Quality',
                                                  onTap: () => onQuality(ctx),
                                                ),
                                              ),
                                            if (hasExtras)
                                              Builder(
                                                builder: (ctx) =>
                                                    PlayerChromeButton(
                                                  icon: OrinIcons.speed,
                                                  size: 21,
                                                  tooltip: 'Playback speed',
                                                  active: engine.speed != 1,
                                                  onTap: () => onSpeed(ctx),
                                                ),
                                              ),
                                            if (hasExtras &&
                                                chapters.isNotEmpty)
                                              Builder(
                                                builder: (ctx) =>
                                                    PlayerChromeButton(
                                                  icon: OrinIcons.bookmark,
                                                  size: 21,
                                                  tooltip: 'Chapters',
                                                  onTap: () => onChapters(ctx),
                                                ),
                                              ),
                                            if (hasVolume)
                                              PlayerChromeButton(
                                                icon: OrinIcons.repeat,
                                                size: 21,
                                                tooltip: 'Loop',
                                                active:
                                                    repeatMode != LoopMode.off,
                                                onTap: onRepeat,
                                              ),
                                            if (hasVolume)
                                              Builder(
                                                builder: (ctx) =>
                                                    PlayerChromeButton(
                                                  icon: OrinIcons.sleep,
                                                  size: 21,
                                                  tooltip: 'Sleep timer',
                                                  active:
                                                      engine.sleepRemaining !=
                                                          null,
                                                  onTap: () => onSleep(ctx),
                                                ),
                                              ),
                                            if (hasVolume)
                                              PlayerChromeButton(
                                                icon: OrinIcons.lock,
                                                tooltip: locked
                                                    ? 'Unlock the controls'
                                                    : 'Lock the controls',
                                                active: locked,
                                                onTap: onToggleLock,
                                              ),
                                            PlayerChromeButton(
                                              icon: OrinIcons.pip,
                                              size: 21,
                                              tooltip: 'Mini player',
                                              onTap: onMinimise,
                                            ),
                                            PlayerChromeButton(
                                              icon: fullscreen
                                                  ? OrinIcons.fullscreen
                                                  : OrinIcons.fullscreen,
                                              size: 21,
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
                                ],
                              ),
                            ),
                          ],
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
    );
  }
}

class _ScrubBar extends StatefulWidget {
  const _ScrubBar({
    this.bufferAhead = Duration.zero,
    required this.position,
    required this.duration,
    required this.segments,
    required this.chapters,
    required this.clock,
    required this.onSeek,
    this.previewImage = '',
    this.sleepRemaining,
    this.isLive = false,
    this.onGoLive,
  });

  final Duration position;
  final Duration duration;
  final List<core.SponsorSegment> segments;
  final List<core.Chapter> chapters;
  final String Function(Duration) clock;
  final ValueChanged<Duration> onSeek;

  /// The frame shown in the hover preview. There is no storyboard here, so the
  /// video's own poster stands in: it is the right picture, just not the frame
  /// under the pointer, and a preview card that names the exact second is still
  /// worth more than a bare number.
  final String previewImage;

  /// How much media is buffered ahead of the playhead, for the health chip.
  final Duration bufferAhead;

  final Duration? sleepRemaining;
  final bool isLive;
  final Future<void> Function()? onGoLive;

  @override
  State<_ScrubBar> createState() => _ScrubBarState();
}

class _ScrubBarState extends State<_ScrubBar> {
  /// Pointer position across the track, or null when it is not over the bar.
  double? _hoverX;

  String? get _chapterTitle {
    if (widget.chapters.isEmpty) return null;
    final at = widget.position.inSeconds;
    var current = widget.chapters.first;
    for (final c in widget.chapters) {
      if (c.startSeconds <= at) current = c;
    }
    return current.title;
  }

  @override
  Widget build(BuildContext context) {
    final duration = widget.duration;
    final total = duration.inMilliseconds == 0 ? 1 : duration.inMilliseconds;
    double frac(int ms) => (ms / total).clamp(0.0, 1.0);
    final chapter = _chapterTitle;
    final hover = _hoverX;
    final grow = hover != null;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: OrinSpace.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (chapter != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 3, left: 2),
              child: Text(
                chapter,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: OrinType.caption.copyWith(
                  fontSize: 11,
                  color: Colors.white.withValues(alpha: .86),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          LayoutBuilder(
            builder: (context, box) {
              final width = box.maxWidth;
              void seekTo(Offset local) {
                final f = (local.dx / width).clamp(0.0, 1.0);
                widget.onSeek(Duration(milliseconds: (f * total).round()));
              }

              final hoverFrac =
                  hover == null ? null : (hover / width).clamp(0.0, 1.0);
              final hoverAt = hoverFrac == null
                  ? null
                  : Duration(milliseconds: (hoverFrac * total).round());
              // The card is 132 dp wide and must not hang off either end of the
              // bar, so it is clamped rather than centred blindly.
              const cardWidth = 132.0;
              final cardLeft = hover == null
                  ? 0.0
                  : (hover - cardWidth / 2)
                      .clamp(0.0, (width - cardWidth).clamp(0.0, double.infinity));

              return MouseRegion(
                onHover: (e) => setState(() => _hoverX = e.localPosition.dx),
                onExit: (_) => setState(() => _hoverX = null),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => seekTo(d.localPosition),
                  onHorizontalDragUpdate: (d) => seekTo(d.localPosition),
                  child: SizedBox(
                    // Fixed height whatever the hover state: the bar sits on top
                    // of a Spacer, so growing the box itself would shunt the
                    // controls up and down as the pointer crosses it.
                    height: 26,
                    child: Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.centerLeft,
                      children: [
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            AnimatedContainer(
                              duration: OrinMotion.fast,
                              curve: OrinMotion.out,
                              height: grow ? 6 : 4,
                              width: width,
                              decoration: BoxDecoration(
                                // White at a fifth, not a theme fill: the track
                                // has to be visible over a bright frame and a
                                // dark one.
                                color: Colors.white.withValues(alpha: .22),
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          ],
                        ),
                        // chapter boundaries — the same tick marks a "chapters"
                        // thumb strip would show, minus the thumbnails
                        for (final c in widget.chapters.skip(1))
                          Positioned(
                            left: frac(c.startSeconds * 1000) * width - .5,
                            child: Container(
                              width: 1,
                              height: 8,
                              color: Colors.white.withValues(alpha: .55),
                            ),
                          ),
                        // sponsor segments, drawn on the track
                        for (final s in widget.segments)
                          Positioned(
                            left: frac((s.startSeconds * 1000).round()) * width,
                            child: Container(
                              height: 3,
                              width: ((s.endSeconds - s.startSeconds) *
                                          1000 /
                                          total)
                                      .clamp(0.0, 1.0) *
                                  width,
                              color: sponsorColor(
                                s.category,
                              ).withValues(alpha: .85),
                            ),
                          ),
                        // buffered-independent played portion
                        FractionallySizedBox(
                          widthFactor: frac(widget.position.inMilliseconds),
                          child: AnimatedContainer(
                            duration: OrinMotion.fast,
                            curve: OrinMotion.out,
                            height: grow ? 6 : 4,
                            decoration: BoxDecoration(
                              gradient: OrinColor.brandGradient,
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                        // knob
                        Align(
                          alignment: Alignment(
                            frac(widget.position.inMilliseconds) * 2 - 1,
                            0,
                          ),
                          child: AnimatedContainer(
                            duration: OrinMotion.fast,
                            curve: OrinMotion.out,
                            width: grow ? 15 : 13,
                            height: grow ? 15 : 13,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: .45),
                                  blurRadius: 8,
                                  spreadRadius: -1,
                                ),
                              ],
                            ),
                          ),
                        ),
                        // where a click would land
                        if (hoverFrac != null)
                          Positioned(
                            left: hoverFrac * width - .75,
                            top: 0,
                            bottom: 0,
                            child: Container(
                              width: 1.5,
                              color: Colors.white.withValues(alpha: .75),
                            ),
                          ),
                        if (hoverFrac != null && hoverAt != null)
                          Positioned(
                            left: cardLeft,
                            bottom: 26,
                            child: IgnorePointer(
                              child: _ScrubPreview(
                                width: cardWidth,
                                image: widget.previewImage,
                                label: widget.clock(hoverAt),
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
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Row(
              children: [
                // A live stream's "duration" is the DVR window, which is not a
                // length anyone wants to read: the LIVE badge replaces both
                // numbers instead of showing 0:00 / 2:00:00 and looking broken.
                if (!widget.isLive) ...[
                  Text(
                    widget.clock(widget.position),
                    style: OrinType.numeric.copyWith(
                      fontSize: 11.5,
                      color: Colors.white.withValues(alpha: .92),
                    ),
                  ),
                  Text(
                    '  /  ${widget.clock(duration)}',
                    style: OrinType.numeric.copyWith(
                      fontSize: 11.5,
                      color: Colors.white.withValues(alpha: .55),
                    ),
                  ),
                ],
                if (widget.isLive)
                  _LiveBadge(
                    behind: widget.duration - widget.position,
                  ),
                // Buffer health: only worth saying when it is running thin.
                // "8 s ahead" on a fast link is noise; "2 s ahead" on a train is
                // the reason the picture is about to stop.
                if (bufferHealthLabel(
                      widget.bufferAhead,
                      slow: NetworkStatus.instance.slow,
                    ) !=
                    null)
                  Padding(
                    padding: const EdgeInsets.only(left: 10),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        OrinIcon(
                          OrinIcons.shield,
                          size: 10,
                          color: OrinColor.brand1.withValues(alpha: .9),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          bufferHealthLabel(
                            widget.bufferAhead,
                            slow: NetworkStatus.instance.slow,
                          )!,
                          style: OrinType.numeric.copyWith(
                            fontSize: 10,
                            color: Colors.white.withValues(alpha: .72),
                          ),
                        ),
                      ],
                    ),
                  ),
                const Spacer(),
                if (widget.sleepRemaining != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Row(
                      children: [
                        OrinIcon(
                          OrinIcons.sleep,
                          size: 11,
                          color: OrinColor.brand1,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          widget.clock(widget.sleepRemaining!),
                          style: OrinType.numeric.copyWith(
                            fontSize: 10,
                            color: OrinColor.brand1,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (widget.segments.isNotEmpty)
                  Row(
                    children: [
                      OrinIcon(
                        OrinIcons.shield,
                        size: 11,
                        color: Colors.white.withValues(alpha: .8),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '${widget.segments.length} segments hidden',
                        style: OrinType.caption.copyWith(
                          fontSize: 10.5,
                          color: Colors.white.withValues(alpha: .8),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The card that follows the pointer along the seek bar.
///
/// A poster frame with the second under it, dark enough to read at a glance and
/// pointer-transparent so it cannot eat the click that was meant for the track.
class _ScrubPreview extends StatelessWidget {
  const _ScrubPreview({
    required this.width,
    required this.image,
    required this.label,
  });

  final double width;
  final String image;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      decoration: BoxDecoration(
        color: const Color(0xE6101012),
        borderRadius: BorderRadius.circular(OrinRadius.sm),
        border: Border.all(color: Colors.white.withValues(alpha: .18)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .45),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: image.isEmpty
                ? const ColoredBox(color: Color(0xFF1B1B1F))
                : Image.network(
                    image,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) =>
                        const ColoredBox(color: Color(0xFF1B1B1F)),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: OrinType.numeric.copyWith(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: Colors.white.withValues(alpha: .94),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A round, always-legible control for the picture itself.
///
/// The chrome buttons are icon-only and inherit the app's ink; on top of a video
/// that is white-on-white half the time. These carry their own dark disc and a
/// white glyph, so they read on any frame, in either theme.
class _PlayerRoundButton extends StatefulWidget {
  const _PlayerRoundButton({
    required this.onTap,
    this.icon,
    this.glyph,
    this.tooltip,
    this.size = 20,
    this.emphasis = false,
  }) : assert(icon != null || glyph != null, 'one glyph, please');

  final VoidCallback onTap;
  final String? icon;
  final IconData? glyph;
  final String? tooltip;
  final double size;

  /// The play/pause button: filled, because it is the one you reach for.
  final bool emphasis;

  @override
  State<_PlayerRoundButton> createState() => _PlayerRoundButtonState();
}

class _PlayerRoundButtonState extends State<_PlayerRoundButton> {
  bool _hover = false;
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final diameter = widget.size + (widget.emphasis ? 20 : 16);
    final ink = widget.emphasis ? Colors.black : Colors.white;
    final shape = widget.glyph != null
        ? Icon(widget.glyph, size: widget.size, color: ink)
        : OrinIcon(widget.icon!, size: widget.size, color: ink);

    final button = Semantics(
      button: true,
      label: widget.tooltip,
      child: Tooltip(
        message: widget.tooltip ?? '',
        waitDuration: const Duration(milliseconds: 400),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() {
            _hover = false;
            _down = false;
          }),
          // Tab reaches these now, and Enter/Space activates them: the player
          // controls were pointer-only, which is a WCAG 2.1.1 failure. See
          // `OrinFocusRing`.
          child: OrinFocusRing(
            onActivate: widget.onTap,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (_) => setState(() => _down = true),
              onTapCancel: () => setState(() => _down = false),
              onTapUp: (_) => setState(() => _down = false),
              onTap: widget.onTap,
              child: AnimatedScale(
                duration: OrinMotion.fast,
                curve: OrinMotion.out,
                scale: _down ? .92 : (_hover ? 1.04 : 1),
                child: AnimatedContainer(
                  duration: OrinMotion.fast,
                  curve: OrinMotion.out,
                  width: diameter,
                  height: diameter,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: widget.emphasis
                        ? Colors.white.withValues(alpha: _hover ? 1 : .92)
                        : Colors.black.withValues(alpha: _hover ? .56 : .38),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: _hover ? .34 : .18),
                    ),
                  ),
                  // The glyph cross-fades instead of swapping: play -> pause is
                  // the change people look at, and it used to happen between two
                  // frames.
                  child: AnimatedSwitcher(
                    duration: OrinMotion.fast,
                    child: KeyedSubtree(
                      key: ValueKey('${widget.icon}-${widget.glyph}'),
                      child: shape,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return button;
  }
}

/// The description's copy button.
///
/// Small on purpose: the description is read far more often than it is copied,
/// so this sits at the end of the block as a 28 dp glyph rather than another
/// pill competing with Share and Save above.
class _CopyDescriptionButton extends StatelessWidget {
  const _CopyDescriptionButton({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Copy description',
      child: GestureDetector(
        onTap: text.isEmpty
            ? null
            : () {
                Clipboard.setData(ClipboardData(text: text));
                showOrinToast(context, 'Description copied');
              },
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: 28,
          height: 28,
          child: Center(
            child: OrinIcon(
              OrinIcons.copy,
              size: 14,
              color: OrinColor.ink3,
            ),
          ),
        ),
      ),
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
    return OrinFocusRing(
      onActivate: onTap,
      shape: BoxShape.rectangle,
      borderRadius: BorderRadius.circular(OrinRadius.pill),
      child: GestureDetector(
        onTap: onTap,
        child: OrinGlass(
          tier: OrinGlassTier.sm,
          radius: OrinRadius.pill,
          sweep: false,
          // An "on" pill is filled, not merely tinted. The mono accent's brand is
          // #F7F7F7 and its ink is #F7F4F8 — a tinted label is invisible in the
          // default theme, so a like that had been recorded still looked like a
          // dead button.
          fill: active ? OrinColor.brandGradient : null,
          // Height, not vertical padding: see OrinSize.actionPill — the Download
          // pill next to this one carries a 20 dp progress ring, and padding is
          // what made the two neighbours disagree by two pixels.
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: SizedBox(
            height: OrinSize.actionPill,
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
                  color: active ? OrinColor.onBrand : null,
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: OrinType.caption.copyWith(
                    color: active ? OrinColor.onBrand : null,
                    fontWeight: active ? FontWeight.w600 : null,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The live indicator and the way back to the edge.
///
/// A live stream is not a video with a duration you can trust: the end keeps
/// moving. So the chrome shows "LIVE" instead of elapsed/total, and — only when
/// you are actually behind the edge — a button that jumps there. Behind by less
/// than the manifest refresh interval is not "behind", it is normal playback.
class _LiveBadge extends StatelessWidget {
  const _LiveBadge({required this.behind}) : onGoLive = null;

  final Duration behind;
  final Future<void> Function()? onGoLive;

  @override
  Widget build(BuildContext context) {
    // Same rule as the engine's: 20 s of normal manifest jitter is not "behind".
    final isBehind = behind > kLiveEdgeThreshold;
    return Row(
      children: [
        Container(
          margin: const EdgeInsets.only(left: 8),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: OrinColor.danger,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            'LIVE',
            style: OrinType.caption.copyWith(
              fontSize: 9,
              letterSpacing: .8,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
        ),
        if (isBehind && onGoLive != null)
          GestureDetector(
            onTap: onGoLive,
            child: Padding(
              padding: const EdgeInsets.only(left: 10),
              child: Row(
                children: [
                  OrinIcon(OrinIcons.next, size: 11, color: OrinColor.brand1),
                  const SizedBox(width: 3),
                  Text(
                    'Go live',
                    style: OrinType.caption.copyWith(
                      fontSize: 10,
                      color: OrinColor.brand1,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// A player menu, positioned in page coordinates.
class _OpenMenu {
  const _OpenMenu({
    required this.card,
    required this.left,
    required this.bottom,
  });

  final Widget card;
  final double left;

  /// Distance from the bottom of the player: the card is anchored by its bottom
  /// edge so it grows upwards, away from the control bar that opened it.
  final double bottom;
}

/// Paints an [_OpenMenu]: the card, a transparent tap-catcher behind it, and
/// Escape to dismiss.
///
/// Not a scrim: the video keeps playing at full brightness behind the card.
class _PlayerMenuLayer extends StatefulWidget {
  const _PlayerMenuLayer({required this.menu, required this.onDismiss});

  final _OpenMenu menu;
  final VoidCallback onDismiss;

  @override
  State<_PlayerMenuLayer> createState() => _PlayerMenuLayerState();
}

class _PlayerMenuLayerState extends State<_PlayerMenuLayer> {
  /// Flipped one frame after the card appears: AnimatedSlide/AnimatedOpacity
  /// animate to their target, and once they land on 1 Flutter stops paying for
  /// a saveLayer over the video.
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _shown = true);
    });
    // Escape closes it. A hardware handler rather than a Focus/Shortcuts pair:
    // the card never asks for focus, so nothing can steal the space bar from the
    // player while a menu is open.
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      widget.onDismiss();
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onDismiss,
          ),
        ),
        Positioned(
          left: widget.menu.left,
          bottom: widget.menu.bottom,
          child: AnimatedSlide(
            duration: OrinMotion.base,
            curve: OrinMotion.out,
            offset: _shown ? Offset.zero : const Offset(0, .04),
            child: AnimatedOpacity(
              duration: OrinMotion.base,
              curve: OrinMotion.out,
              opacity: _shown ? 1 : 0,
              child: widget.menu.card,
            ),
          ),
        ),
      ],
    );
  }
}
