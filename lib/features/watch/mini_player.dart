import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:media_kit_video/media_kit_video.dart' as mk;

import '../../data/session.dart';
import '../../data/playback_host.dart';
import '../../data/playback_launcher.dart';
import '../../data/stream_recovery.dart';
import '../../data/player_engine.dart';
import '../../data/playback_queue.dart';
import '../../design/orin_glass.dart';
import '../../design/orin_icon.dart';
import '../../design/orin_icons.dart';
import '../../design/orin_overlays.dart';
import '../../design/tokens.dart';
import 'mini_player_geometry.dart';
import 'watch_page.dart';

/// The mini player: the same `PlayerEngine` the watch page was using, painted in
/// a small glass card that floats over the app.
///
/// It is deliberately *not* a second player. The engine keeps running, so audio
/// never stutters when the page is dismissed, and expanding reopens the watch
/// page **on the same engine, at the same position** — nothing is resolved,
/// nothing buffers, nothing restarts.
///
/// The card behaves like a desktop floating player rather than a widget:
///
/// * **position** — dropped anywhere, snapped to the nearest corner or edge on
///   release, remembered across videos and restarts, and pulled back inside the
///   window when the window shrinks;
/// * **size** — resized from the bottom-left grip with the 16:9 locked, within a
///   minimum and a maximum;
/// * **hover** — the transport, close and expand appear under the pointer, while
///   a thin progress line stays visible always, so a hidden-control player still
///   says where it is;
/// * **click vs drag** — a press that does not move is play/pause, a press that
///   moves is a window move; the distinction is a distance, not a timing trick.
@visibleForTesting
String miniPlayerClock(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60).toString().padLeft(h > 0 ? 2 : 1, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

/// How many pixels a press may travel before it is a drag, not a click.
const double miniDragSlop = 5;

class MiniPlayer extends StatefulWidget {
  const MiniPlayer({
    super.key,
    required this.onOpen,
    this.onFullscreen,
    this.bottomInset = 0,
  });

  final VoidCallback onOpen;

  /// Expand straight into fullscreen. Null falls back to [onOpen].
  final VoidCallback? onFullscreen;

  /// Room at the bottom of the window that the card must not cover — the phone
  /// tab bar.
  final double bottomInset;

  @override
  State<MiniPlayer> createState() => _MiniPlayerState();

  static void openWatch(BuildContext context) => _expand(context, false);

  static void openFullscreen(BuildContext context) => _expand(context, true);

  /// Expand into the watch page **without touching playback**.
  ///
  /// This used to `engine.close()` before pushing, which stopped the audio and
  /// made the page resolve the stream again — a restart and a buffer where the
  /// whole point was continuity. The page adopts the running engine instead
  /// (see `WatchPage._load`), so expanding is a widget swap.
  static void _expand(BuildContext context, bool fullscreen) {
    final host = PlaybackHost.instance;
    final id = host.info?.videoId;
    if (id == null) return;
    final at = host.engine?.position ?? Duration.zero;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => WatchPage(
          videoId: id,
          // Only used when the page has to open the stream itself; when it
          // adopts the running one the position is already right.
          startAt: at > Duration.zero ? at : null,
          initialFullscreen: fullscreen,
        ),
      ),
    );
  }

  /// "I" from anywhere: show the mini player, or put it back on the watch page.
  static void toggle(BuildContext context) {
    if (!PlaybackHost.instance.isActive) return;
    openWatch(context);
  }
}

class _MiniPlayerState extends State<MiniPlayer> {
  /// The card's rect in this window, or null before the first layout.
  Rect? _rect;

  /// Live drag state for the *window move*.
  Offset? _dragStart;
  Offset? _dragOrigin;
  bool _moved = false;

  double _resizeStartWidth = 0;
  double _resizeStartDx = 0;

  bool _hover = false;

  /// A completed video shows its own overlay instead of the transport.
  bool _finished = false;
  Timer? _finishTimer;

  /// The video id the card has already re-resolved once for.
  ///
  /// The card holds a URL that was resolved when playback started, and on a long
  /// watch that URL simply ages out — the overlay then showed mpv's raw words,
  /// "video: Failed to open https://rr2---sn-….googlevideo.com/videoplayback?
  /// expire=…", because the retry lived only on the watch page. Now the card
  /// retries itself, once per video, and only then admits defeat.
  String? _retriedFor;

  @override
  void dispose() {
    _finishTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: PlaybackHost.instance,
      builder: (context, _) {
        final host = PlaybackHost.instance;
        final engine = host.engine;
        if (engine == null || host.info == null) {
          // Still a Positioned, so the parent Stack keeps sizing to its fill.
          return const Positioned(left: 0, top: 0, child: SizedBox.shrink());
        }
        return AnimatedBuilder(
          animation: engine,
          builder: (context, __) => _build(context, host, engine),
        );
      },
    );
  }

  /// Answers a stale link the way the watch page does, without a page.
  ///
  /// Cheap to call on every frame: it does nothing unless the engine actually
  /// carries a stale-link failure for a video this card has not retried yet.
  void _retryStaleLink(BuildContext context, PlaybackHost host, PlayerEngine engine) {
    if (!isStaleStreamLink(engine.error)) return;
    final id = host.info?.videoId;
    if (id == null || _retriedFor == id) return;
    _retriedFor = id;
    recordStaleLinkRetry(where: 'mini player', error: engine.error);
    // Deferred out of the build phase: showing a toast and re-opening the
    // engine both touch listeners, and neither is allowed mid-build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;
      showOrinToast(context, staleLinkToast);
      unawaited(_playFromQueue(context, id, host.thumbnail, refresh: true));
    });
  }

  Widget _build(BuildContext context, PlaybackHost host, PlayerEngine engine) {
    _retryStaleLink(context, host, engine);
    final window = MediaQuery.sizeOf(context);
    final rect = _rect ??= _restored(window);
    // A window that shrank under the card,or a tab bar that appeared: the card
    // is pulled back inside rather than left half off the screen.
    final placed = clampMiniRect(rect, window, bottomInset: widget.bottomInset);
    if (placed != rect) {
      // Assign during build on purpose: no animation, no extra frame, and it
      // writes only the in-memory rect (the saved position stays as the user
      // left it, so growing the window again puts the card back).
      _rect = placed;
    }

    final finished = engine.isCompleted || _finished;
    if (engine.isCompleted && !_finished) {
      _onCompleted(engine);
    }

    return Positioned(
      left: placed.left,
      top: placed.top,
      width: placed.width,
      height: placed.height,
      child: TweenAnimationBuilder<double>(
        // A card that appears at full size is a card that pops into existence.
        tween: Tween(begin: 0.94, end: 1),
        duration: OrinMotion.base,
        curve: OrinMotion.out,
        builder: (context, scale, child) =>
            Transform.scale(scale: scale, child: child),
        child: MouseRegion(
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: AnimatedOpacity(
            // Idle and playing, the card dims a touch: it is a player you are
            // listening to, not a window you are looking at.
            opacity: _hover || !engine.isPlaying ? 1 : 0.94,
            duration: OrinMotion.base,
            child: _card(context, host, engine, placed, finished),
          ),
        ),
      ),
    );
  }

  Rect _restored(Size window) {
    // A widget test (or a very early frame) has no library yet; the default
    // corner is the correct answer then, not a crash.
    if (!Session.ready) {
      return miniDefaultRect(window, bottomInset: widget.bottomInset);
    }
    final s = Session.library.settings;
    return miniRestoredRect(
      window,
      left: s.miniLeft,
      top: s.miniTop,
      width: s.miniWidth,
      bottomInset: widget.bottomInset,
    );
  }

  void _onCompleted(PlayerEngine engine) {
    setState(() => _finished = true);
    // Autoplay-next, when the queue has one and the user asked for it: the card
    // advances by itself after the same countdown the watch page uses. With no
    // next, the replay overlay simply stays.
    final next = PlaybackQueue.instance.next;
    if (next == null || !Session.ready) return;
    if (!Session.library.settings.autoplayNext) return;
    final seconds = Session.library.settings.autoplayCountdown;
    _finishTimer?.cancel();
    _finishTimer = Timer(Duration(seconds: seconds < 1 ? 1 : seconds), () {
      if (mounted) {
        unawaited(_playFromQueue(context, next.videoId, next.thumbnail));
      }
    });
  }

  // ─────────────────────────────────────────────────────────────── gestures ──

  void _onDragStart(DragStartDetails d) {
    final r = _rect;
    if (r == null) return;
    _dragStart = d.globalPosition;
    _dragOrigin = r.topLeft;
    _moved = false;
  }

  void _onDragUpdate(DragUpdateDetails d) {
    final start = _dragStart;
    final origin = _dragOrigin;
    if (start == null || origin == null) return;
    final delta = d.globalPosition - start;
    if (!_moved && delta.distance < miniDragSlop) return;
    _moved = true;
    final window = MediaQuery.sizeOf(context);
    final r = _rect!;
    final next = Rect.fromLTWH(
      (origin.dx + delta.dx),
      (origin.dy + delta.dy),
      r.width,
      r.height,
    );
    setState(
      () =>
          _rect = clampMiniRect(next, window, bottomInset: widget.bottomInset),
    );
  }

  void _onDragEnd(DragEndDetails d) {
    final start = _dragStart;
    _dragStart = null;
    _dragOrigin = null;
    final moved = _moved;
    _moved = false;
    if (!moved) {
      // A press that did not move: play/pause, the way clicking a video does
      // everywhere. Opening the full page is the expand button's job.
      final engine = PlaybackHost.instance.engine;
      if (engine != null) {
        unawaited(engine.toggle());
        PlaybackHost.instance.refresh();
      }
      return;
    }
    final window = MediaQuery.sizeOf(context);
    final r = _rect;
    if (r == null || start == null) return;
    final snapped = snapMiniOffset(
      r,
      window,
      bottomInset: widget.bottomInset,
    );
    setState(() => _rect = r.shift(snapped - r.topLeft));
    _persist();
  }

  void _onResizeStart(DragStartDetails d) {
    _resizeStartWidth = _rect?.width ?? 0;
    _resizeStartDx = d.globalPosition.dx;
  }

  void _onResizeUpdate(DragUpdateDetails d) {
    final r = _rect;
    final window = MediaQuery.sizeOf(context);
    if (r == null) return;
    // Absolute, not incremental: a drag that runs into the maximum and comes
    // back must not have accumulated a phantom width.
    final width = clampMiniWidth(
      _resizeStartWidth - (d.globalPosition.dx - _resizeStartDx),
    );
    setState(
      () => _rect = clampMiniRect(
        Rect.fromLTWH(r.right - width, r.top, width, miniHeightFor(width)),
        window,
        bottomInset: widget.bottomInset,
      ),
    );
  }

  void _onResizeEnd(DragEndDetails d) => _persist();

  /// Remembers where the card is, through the same settings object as every
  /// other preference — so it survives videos, tabs and restarts.
  void _persist() {
    final r = _rect;
    if (r == null) return;
    Session.library.updateSettings(
      Session.library.settings.copyWith(
        miniLeft: r.left,
        miniTop: r.top,
        miniWidth: r.width,
      ),
    );
  }

  // ────────────────────────────────────────────────────────────────── chrome ──

  Widget _card(
    BuildContext context,
    PlaybackHost host,
    PlayerEngine engine,
    Rect placed,
    bool finished,
  ) {
    final queue = PlaybackQueue.instance;
    final prev = queue.previous;
    final next = queue.next;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(OrinRadius.md),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: _hover ? .46 : .32),
            blurRadius: _hover ? 28 : 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      // Opaque, not glass over the whole card.
      //
      // The glass tier blurs what is *behind* it, which on a floating video is
      // the page: a blurred copy of the feed was being painted over the picture,
      // so the frame looked washed out and the page showed through it. The
      // picture needs a solid backing; the glass stays on the chrome, where a
      // little of the page showing through is the point.
      child: ClipRRect(
        borderRadius: BorderRadius.circular(OrinRadius.md),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: OrinColor.bg1.withValues(alpha: .97),
            borderRadius: BorderRadius.circular(OrinRadius.md),
            border: Border.all(color: OrinColor.glassEdge),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onDoubleTap: widget.onOpen,
                      onPanStart: _onDragStart,
                      onPanUpdate: _onDragUpdate,
                      onPanEnd: _onDragEnd,
                      child: const ColoredBox(color: Colors.black),
                    ),
                    _picture(engine, host),
                    // Legibility for anything drawn on the frame.
                    const IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Color(0x66000000),
                              Color(0x00000000),
                              Color(0x99000000),
                            ],
                            stops: [0, .35, 1],
                          ),
                        ),
                      ),
                    ),
                    // The thin line that never hides. Bottom of the picture, so
                    // it reads as "this is how far in you are" rather than as a
                    // control you have to find.
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: _ThinProgress(engine: engine, info: host.info),
                    ),
                    // Hover controls.
                    AnimatedOpacity(
                      opacity: _hover || !engine.isPlaying ? 1 : 0,
                      duration: OrinMotion.fast,
                      child: IgnorePointer(
                        ignoring: !(_hover || !engine.isPlaying),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (!finished)
                              Center(
                                child: OrinGlass(
                                  tier: OrinGlassTier.sm,
                                  radius: OrinRadius.pill,
                                  sweep: false,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 2,
                                    vertical: 1,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _MiniButton(
                                        icon: OrinIcons.prev,
                                        onTap: prev == null
                                            ? null
                                            : () => unawaited(
                                                  _playFromQueue(
                                                    context,
                                                    prev.videoId,
                                                    prev.thumbnail,
                                                  ),
                                                ),
                                        tooltip: 'Previous in queue',
                                        size: 15,
                                      ),
                                      if (engine.isBuffering)
                                        const Padding(
                                          padding: EdgeInsets.all(7),
                                          child: SizedBox(
                                            width: 16,
                                            height: 16,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 1.6,
                                              color: Colors.white,
                                            ),
                                          ),
                                        )
                                      else
                                        _MiniButton(
                                          icon: engine.isPlaying
                                              ? OrinIcons.pause
                                              : OrinIcons.play,
                                          onTap: () {
                                            unawaited(engine.toggle());
                                            PlaybackHost.instance.refresh();
                                          },
                                          tooltip: engine.isPlaying
                                              ? 'Pause'
                                              : 'Play',
                                          size: 19,
                                        ),
                                      _MiniButton(
                                        icon: OrinIcons.next,
                                        onTap: next == null
                                            ? null
                                            : () => unawaited(
                                                  _playFromQueue(
                                                    context,
                                                    next.videoId,
                                                    next.thumbnail,
                                                  ),
                                                ),
                                        tooltip: 'Next in queue',
                                        size: 15,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            Positioned(
                              right: 4,
                              top: 4,
                              child: _circle(
                                icon: OrinIcons.fullscreen,
                                tooltip: 'Fullscreen',
                                onTap: widget.onFullscreen ?? widget.onOpen,
                                size: 12,
                              ),
                            ),
                            Positioned(
                              right: 34,
                              top: 4,
                              child: _circle(
                                icon: OrinIcons.expand,
                                tooltip: 'Open player (double-click)',
                                onTap: widget.onOpen,
                                size: 12,
                              ),
                            ),
                            Positioned(
                              right: 64,
                              top: 4,
                              child: _circle(
                                icon: OrinIcons.x,
                                tooltip: 'Close player',
                                onTap: () => unawaited(
                                  PlaybackHost.instance.stop(),
                                ),
                                size: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (finished)
                      _FinishedOverlay(
                        hasNext: next != null,
                        autoplay: Session.ready &&
                            Session.library.settings.autoplayNext,
                        seconds: Session.ready
                            ? Session.library.settings.autoplayCountdown
                            : 5,
                        onReplay: () {
                          _finishTimer?.cancel();
                          setState(() => _finished = false);
                          unawaited(engine.seek(Duration.zero));
                          unawaited(engine.play());
                        },
                        onNext: next == null
                            ? null
                            : () {
                                _finishTimer?.cancel();
                                setState(() => _finished = false);
                                unawaited(
                                  _playFromQueue(
                                    context,
                                    next.videoId,
                                    next.thumbnail,
                                  ),
                                );
                              },
                        onOpen: widget.onOpen,
                      ),
                    if (engine.error != null)
                      _ErrorOverlay(
                        message: engine.error!,
                        onRetry: () {
                          // Reopen the same video in the same engine: the card
                          // has no page to reload, so this is the reload — and
                          // it asks for a newly resolved stream, because the old
                          // URL is the thing that failed.
                          final id = host.info?.videoId;
                          if (id != null) {
                            _retriedFor = id;
                            unawaited(
                              _playFromQueue(
                                context,
                                id,
                                host.thumbnail,
                                refresh: true,
                              ),
                            );
                          }
                        },
                        onClose: () => unawaited(PlaybackHost.instance.stop()),
                      ),
                    // The resize grip: bottom-left, 16 dp, only while hovered so
                    // it never eats a click meant for the picture.
                    if (_hover)
                      Positioned(
                        left: 0,
                        bottom: 0,
                        child: MouseRegion(
                          cursor: SystemMouseCursors.resizeLeftRight,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onPanStart: _onResizeStart,
                            onPanUpdate: _onResizeUpdate,
                            onPanEnd: _onResizeEnd,
                            child: SizedBox(
                              width: 16,
                              height: 16,
                              child: CustomPaint(
                                painter: _GripPainter(),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(
                height: miniCaptionHeight,
                child: _Caption(
                  title: host.title,
                  subtitle: host.subtitle,
                  position: engine.position,
                  total: totalOf(engine, host.info),
                  onTap: widget.onOpen,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _picture(PlayerEngine engine, PlaybackHost host) {
    final controller = engine.controller;
    if (controller != null && !engine.isCompleted) {
      return IgnorePointer(
        child: mk.Video(controller: controller, controls: null),
      );
    }
    if (host.thumbnail.isNotEmpty) {
      return IgnorePointer(
        child: Image.network(
          host.thumbnail,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => const ColoredBox(color: Colors.black),
        ),
      );
    }
    return const ColoredBox(color: Colors.black);
  }

  Widget _circle({
    required String icon,
    required String tooltip,
    required VoidCallback onTap,
    double size = 12,
  }) =>
      OrinGlass(
        tier: OrinGlassTier.sm,
        radius: OrinRadius.pill,
        sweep: false,
        padding: EdgeInsets.zero,
        child:
            _MiniButton(icon: icon, onTap: onTap, tooltip: tooltip, size: size),
      );

  /// Swaps the mini player onto another video, in place.
  ///
  /// The engine is the app's only engine, so this is a stream swap: the card
  /// never leaves, and there is no page to return from. A failure is said out
  /// loud rather than left as a silent black card.
  static Future<void> _playFromQueue(
    BuildContext context,
    String videoId,
    String thumbnail, {
    bool refresh = false,
  }) async {
    final host = PlaybackHost.instance;
    final e = host.engine;
    if (e == null) return;
    try {
      final info = await launchInEngine(e, videoId, refresh: refresh);
      if (info == null) throw StateError('this video has no playable stream');
      PlaybackQueue.instance.setCurrent(videoId);
      host.adopt(e, info: info, thumbnail: thumbnail);
    } catch (err) {
      if (context.mounted) showOrinToast(context, 'Could not play that: $err');
    }
  }
}

/// The always-on progress line: 2 dp of brand over 2 dp of film, at the bottom
/// edge of the picture.
class _ThinProgress extends StatelessWidget {
  const _ThinProgress({required this.engine, required this.info});

  final PlayerEngine engine;
  final core.StreamInfo? info;

  @override
  Widget build(BuildContext context) {
    final total = totalOf(engine, info);
    final fraction = total > Duration.zero
        ? (engine.position.inMilliseconds / total.inMilliseconds)
            .clamp(0.0, 1.0)
        : 0.0;
    return SizedBox(
      height: 2,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: Colors.white.withValues(alpha: .18)),
          FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: fraction,
            child: ColoredBox(color: OrinColor.brand1),
          ),
        ],
      ),
    );
  }
}

class _Caption extends StatelessWidget {
  const _Caption({
    required this.title,
    required this.subtitle,
    required this.position,
    required this.total,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final Duration position;
  final Duration total;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: OrinType.caption.copyWith(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: OrinColor.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: OrinType.caption.copyWith(
                        fontSize: 10,
                        color: OrinColor.ink3,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // The clock, always: a 2 dp line says "somewhere in the middle",
              // a number says how much is left. `--:--` when the length is not
              // known, because a fake 0:00 is a lie about a broken duration.
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    miniPlayerClock(position),
                    style: OrinType.numeric.copyWith(
                      fontSize: 10,
                      color: OrinColor.ink3,
                    ),
                  ),
                  Text(
                    ' / ',
                    style: OrinType.numeric.copyWith(
                      fontSize: 10,
                      color: OrinColor.ink3.withValues(alpha: .6),
                    ),
                  ),
                  Text(
                    total > Duration.zero ? miniPlayerClock(total) : '--:--',
                    style: OrinType.numeric.copyWith(
                      fontSize: 10,
                      color: OrinColor.ink3,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
}

/// "It ended": replay, or the next one, or open the page and decide there.
class _FinishedOverlay extends StatelessWidget {
  const _FinishedOverlay({
    required this.hasNext,
    required this.autoplay,
    required this.seconds,
    required this.onReplay,
    required this.onNext,
    required this.onOpen,
  });

  final bool hasNext;
  final bool autoplay;
  final int seconds;
  final VoidCallback onReplay;
  final VoidCallback? onNext;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: const Color(0xC7101012),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _MiniButton(
                    icon: OrinIcons.replay,
                    onTap: onReplay,
                    tooltip: 'Replay',
                    size: 18,
                  ),
                  if (onNext != null)
                    _MiniButton(
                      icon: OrinIcons.next,
                      onTap: onNext,
                      tooltip: 'Play next',
                      size: 18,
                    ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                onNext != null && autoplay
                    ? 'Next in ${seconds}s'
                    : (onNext != null ? 'Up next' : 'Finished'),
                style: OrinType.caption.copyWith(
                  fontSize: 10,
                  color: Colors.white.withValues(alpha: .82),
                ),
              ),
            ],
          ),
        ),
      );
}

/// "Something went wrong": what, and the two things that can help.
class _ErrorOverlay extends StatelessWidget {
  const _ErrorOverlay({
    required this.message,
    required this.onRetry,
    required this.onClose,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: const Color(0xE6101012),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OrinIcon(
                    OrinIcons.warning,
                    size: 14,
                    color: OrinColor.danger,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      message,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: OrinType.caption.copyWith(
                        fontSize: 10,
                        color: Colors.white.withValues(alpha: .9),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _MiniButton(
                    icon: OrinIcons.replay,
                    onTap: onRetry,
                    tooltip: 'Try again',
                    size: 16,
                  ),
                  _MiniButton(
                    icon: OrinIcons.x,
                    onTap: onClose,
                    tooltip: 'Close player',
                    size: 14,
                  ),
                ],
              ),
            ],
          ),
        ),
      );
}

class _GripPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: .55)
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    // Three short lines in the corner, the way a resize grip looks everywhere.
    for (var i = 0; i < 3; i++) {
      final d = 5.0 + i * 4;
      canvas.drawLine(
        Offset(d, size.height - 1),
        Offset(0, size.height - d),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// How long the current video is, preferring the engine's own answer and falling
/// back to the stream info — the same precedence the watch page's progress bar
/// uses, so the two surfaces can never disagree about the length of a video.
@visibleForTesting
Duration totalOf(PlayerEngine engine, [core.StreamInfo? info]) {
  if (engine.duration > Duration.zero) return engine.duration;
  final seconds = info?.durationSeconds ?? engine.info?.durationSeconds ?? 0;
  return Duration(seconds: seconds);
}

class _MiniButton extends StatelessWidget {
  const _MiniButton({
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.size = 15,
  });

  final String icon;

  /// Null disables the button — previous/next with an empty queue, or either one
  /// at the end of the queue.
  final VoidCallback? onTap;
  final String? tooltip;
  final double size;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final button = GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: 30,
        height: 30,
        child: Center(
          child: OrinIcon(
            icon,
            size: size,
            color: enabled ? Colors.white : Colors.white.withValues(alpha: .35),
          ),
        ),
      ),
    );
    if (tooltip == null) return button;
    return Tooltip(message: tooltip!, child: button);
  }
}
