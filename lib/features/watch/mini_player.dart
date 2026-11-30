import 'package:lt_core/lt_core.dart' as core;
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart' as mk;

import '../../data/playback_host.dart';
import '../../data/session.dart';
import '../../data/playback_queue.dart';
import '../../data/player_engine.dart';
import '../../design/orin_glass.dart';
import '../../design/orin_icon.dart';
import '../../design/orin_icons.dart';
import '../../design/tokens.dart';
import 'mini_player_geometry.dart';
import 'watch_page.dart';

/// The clock the mini player shows: `m:ss`, `h:mm:ss`.
///
/// The same shape as the watch page's, because the two are read one after the
/// other on the same video and a card that says `0:07` next to a bar that says
/// `00:07` looks like two different players.
String miniPlayerClock(Duration d) {
  final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  final minutes = d.inMinutes.remainder(60);
  if (d.inHours > 0) {
    return '${d.inHours}:${minutes.toString().padLeft(2, '0')}:$seconds';
  }
  return '$minutes:$seconds';
}

/// How long the video is, from whichever source knows.
///
/// mpv reports no duration for the audio clock of a DASH stream, and a card
/// with `--:--` on a ten-minute video looks broken — so the extracted stream
/// info is the fallback, exactly as the watch page does it.
Duration totalOf(PlayerEngine engine, core.StreamInfo? info) {
  final fromEngine = engine.duration;
  if (fromEngine > Duration.zero) return fromEngine;
  final seconds = info?.durationSeconds ?? 0;
  return seconds > 0 ? Duration(seconds: seconds) : Duration.zero;
}

/// The mini player: the same `VideoController` the watch page was using, painted
/// in a small glass card that floats above the tab bar.
///
/// It is deliberately *not* a second player. The engine keeps running, so audio
/// never stutters when the page is dismissed, and picking the card up reopens the
/// watch page at the current position (history is already written).
///
/// The card is the brief's mini player: thumbnail or live picture, title,
/// channel, elapsed and total, previous / play-pause / next, expand, close. A
/// flick away closes it; a tap anywhere on the picture expands.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key, required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: PlaybackHost.instance,
      builder: (context, _) {
        final host = PlaybackHost.instance;
        final engine = host.engine;
        // Visibility follows the *info*, not the engine: closing the card keeps
        // the engine (it is the app's only video output) and drops the info.
        if (engine == null || host.info == null) {
          // Still a Positioned, so the parent Stack keeps sizing to its fill.
          return const Positioned(left: 0, top: 0, child: SizedBox.shrink());
        }

        final info = host.info!;
        final size = MediaQuery.sizeOf(context);
        final total = totalOf(engine, info);
        final position = engine.position;

        // A phone does not want a floating window: it wants a bar along the
        // bottom, out of the way of the content and under the thumb. Below this
        // width the card becomes one — picture, title, transport, close, in a
        // single 56 dp row.
        if (size.width < miniBarWidth) {
          return Positioned(
            left: 8,
            right: 8,
            bottom: 8,
            child: MiniPlayerBar(
              info: info,
              position: position,
              total: total,
              playing: engine.isPlaying,
              onOpen: onOpen,
              onPlayPause: () {
                engine.toggle();
                PlaybackHost.instance.refresh();
              },
              onNext: _playNext,
              onPrevious: _playPrevious,
              onClose: () => PlaybackHost.instance.dismiss(),
              thumbnail: host.thumbnail,
              live: engine.controller,
            ),
          );
        }

        // A desktop card is yours to place: drag it, let it snap to a corner,
        // resize it from the bottom-left grip. The arithmetic is
        // `mini_player_geometry.dart`; `_FloatingCard` is the pointer and
        // the memory.
        return _FloatingCard(
          child: OrinGlass(
            tier: OrinGlassTier.md,
            radius: OrinRadius.md,
            sweep: false,
            padding: EdgeInsets.zero,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(OrinRadius.md),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GestureDetector(
                    onTap: onOpen,
                    child: AspectRatio(
                      aspectRatio: 16 / 9,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          const ColoredBox(color: Colors.black),
                          if (engine.controller != null)
                            mk.Video(
                              controller: engine.controller!,
                              controls: null,
                            )
                          else if (host.thumbnail.isNotEmpty)
                            Image.network(
                              host.thumbnail,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) =>
                                  const ColoredBox(color: Colors.black),
                            ),
                          // No play disc over the picture: the card now has a
                          // real transport row, and a second play button that
                          // does not play is a control that lies. A tap on the
                          // picture still opens the page.
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 6, 4, 4),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: GestureDetector(
                                onTap: onOpen,
                                behavior: HitTestBehavior.opaque,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      info.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: OrinType.caption.copyWith(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: OrinColor.ink,
                                      ),
                                    ),
                                    const SizedBox(height: 1),
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            info.author,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: OrinType.caption.copyWith(
                                              fontSize: 10,
                                              color: OrinColor.ink3,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          miniPlayerClock(position),
                                          style: OrinType.numeric.copyWith(
                                            fontSize: 9.5,
                                            color: OrinColor.ink3,
                                          ),
                                        ),
                                        Text(
                                          ' / ',
                                          style: OrinType.numeric.copyWith(
                                            fontSize: 9.5,
                                            color: OrinColor.ink3,
                                          ),
                                        ),
                                        Text(
                                          total > Duration.zero
                                              ? miniPlayerClock(total)
                                              : '--:--',
                                          style: OrinType.numeric.copyWith(
                                            fontSize: 9.5,
                                            color: OrinColor.ink3,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            _MiniButton(
                              icon: OrinIcons.x,
                              tooltip: 'Close player',
                              onTap: () => PlaybackHost.instance.dismiss(),
                            ),
                          ],
                        ),
                        // The transport the brief asks for: prev / play-pause /
                        // next, then the way back to the full page.
                        Row(
                          children: [
                            _MiniButton(
                              icon: OrinIcons.prev,
                              tooltip: 'Previous video',
                              // Dead, not missing: a button that comes and
                              // goes makes the pill jump about under a thumb.
                              enabled: PlaybackQueue.instance.previous != null,
                              onTap: _playPrevious,
                            ),
                            _MiniButton(
                              icon: engine.isPlaying
                                  ? OrinIcons.pause
                                  : OrinIcons.play,
                              tooltip: engine.isPlaying ? 'Pause' : 'Play',
                              onTap: () {
                                engine.toggle();
                                PlaybackHost.instance.refresh();
                              },
                            ),
                            _MiniButton(
                              icon: OrinIcons.next,
                              tooltip: 'Next video',
                              enabled: PlaybackQueue.instance.next != null,
                              onTap: _playNext,
                            ),
                            const Spacer(),
                            _MiniButton(
                              icon: OrinIcons.fullscreen,
                              tooltip: 'Open the player',
                              onTap: onOpen,
                            ),
                          ],
                        ),
                      ],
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

  static void _playNext() {
    final node = PlaybackQueue.instance.next;
    final host = PlaybackHost.instance;
    if (node == null || host.info == null) return;
    PlaybackQueue.instance.setCurrent(node.videoId);
    host.refresh();
  }

  static void _playPrevious() {
    final node = PlaybackQueue.instance.previous;
    final host = PlaybackHost.instance;
    if (node == null || host.info == null) return;
    PlaybackQueue.instance.setCurrent(node.videoId);
    host.refresh();
  }

  /// Opens the watch page for whatever the mini player is holding.
  static void openWatch(BuildContext context) {
    final host = PlaybackHost.instance;
    final id = host.info?.videoId;
    if (id == null) return;
    final engine = host.release();
    if (engine != null) {
      engine.close();
      engine.dispose();
    }
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => WatchPage(videoId: id)),
    );
  }
}

/// The desktop card, placed by hand.
///
/// The card used to be pinned to the bottom-right at a fixed width, which is
/// fine until the thing it covers is the thing you are reading. Now it can be
/// dragged — and snaps into a corner it is let go near — resized from the grip
/// in its bottom-left, and put back where it was the next time the app starts.
/// The arithmetic is `mini_player_geometry.dart`; this class is the pointer and
/// the memory, and the memory is three numbers in [OrinSettings].
///
/// Dragging moves the card instead of closing it. A *flick* still closes it: the
/// gesture a phone player taught people, and a card that ignores it is a card
/// that will not go away.
class _FloatingCard extends StatefulWidget {
  const _FloatingCard({required this.child});

  final Widget child;

  @override
  State<_FloatingCard> createState() => _FloatingCardState();
}

class _FloatingCardState extends State<_FloatingCard> {
  Rect? _rect;
  Size _window = Size.zero;

  /// Where the resize started, and where the pointer was when it did: a grip
  /// resize is measured from the corner it grabbed, not from the last frame, or
  /// the card grows exponentially while the finger moves at a constant speed.
  Rect? _resizeStart;
  double _resizeAnchor = 0;

  @override
  Widget build(BuildContext context) {
    final window = MediaQuery.sizeOf(context);
    final rect = _place(window);
    return Positioned.fromRect(
      rect: rect,
      child: GestureDetector(
        onPanUpdate: (d) {
          final current = _rect;
          if (current == null) return;
          setState(() {
            _rect = clampMiniRect(
              current.translate(d.delta.dx, d.delta.dy),
              window,
            );
          });
        },
        onPanEnd: (d) => _settle(d, window),
        child: Stack(
          children: [
            Positioned.fill(child: widget.child),
            Positioned(left: 0, bottom: 0, child: _grip(window)),
          ],
        ),
      ),
    );
  }

  /// The current rectangle, seeded from the remembered one on the first frame
  /// and pulled back inside the window whenever the window shrinks.
  Rect _place(Size window) {
    final current = _rect;
    if (current != null && window == _window) return current;
    _window = window;
    if (current != null) return _rect = clampMiniRect(current, window);
    final (left, top, width) = _savedGeometry;
    return _rect = miniRestoredRect(
      window,
      left: left,
      top: top,
      width: width,
    );
  }

  /// Let go: snap to a corner if it is close enough, or stay put, then remember.
  void _settle(DragEndDetails d, Size window) {
    final rect = _rect;
    if (rect == null) return;
    final v = d.velocity.pixelsPerSecond;
    // Fast and sideways means "go away". A drag into a corner ends slow, so
    // this does not fight placement.
    if (v.dx.abs() >= 700 && v.dy.abs() < 400) {
      PlaybackHost.instance.dismiss();
      return;
    }
    final at = snapMiniOffset(rect, window);
    setState(() {
      _rect = Rect.fromLTWH(at.dx, at.dy, rect.width, rect.height);
    });
    _persist();
  }

  Widget _grip(Size window) => MouseRegion(
        cursor: SystemMouseCursors.resizeUpLeftDownRight,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          // 22 dp of corner is a target a mouse can find without aiming, and it
          // sits under the caption strip rather than over the picture.
          child: SizedBox(
            width: 22,
            height: 22,
            child: CustomPaint(
              painter: _GripPainter(OrinColor.ink3),
            ),
          ),
          onPanStart: (d) {
            _resizeStart = _rect;
            _resizeAnchor = d.globalPosition.dx;
          },
          onPanUpdate: (d) {
            final start = _resizeStart;
            if (start == null) return;
            setState(() {
              _rect = resizeMiniRect(
                start,
                d.globalPosition.dx - _resizeAnchor,
                window,
              );
            });
          },
          onPanEnd: (_) {
            _resizeStart = null;
            _persist();
          },
          onPanCancel: () => _resizeStart = null,
        ),
      );

  /// The remembered rectangle, or the "never placed" sentinel. Reading settings
  /// is guarded: a widget test and the first frame before the library has booted
  /// both have none, and a card that cannot be placed is worse than a card in
  /// the default corner.
  (double, double, double) get _savedGeometry {
    try {
      final settings = Session.library.settings;
      return (settings.miniLeft, settings.miniTop, settings.miniWidth);
    } catch (_) {
      return (-1, -1, 0);
    }
  }

  void _persist() {
    final rect = _rect;
    if (rect == null) return;
    try {
      final settings = Session.library.settings;
      Session.library.updateSettings(
        settings.copyWith(
          miniLeft: rect.left,
          miniTop: rect.top,
          miniWidth: rect.width,
        ),
      );
    } catch (_) {
      // No library to write to: the card keeps its place for this run only.
    }
  }
}

/// Three ticks out of the bottom-left corner: the shape a resize grip has had
/// since the first window manager, and the only affordance the card needs.
class _GripPainter extends CustomPainter {
  const _GripPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    for (final inset in const [5.0, 9.0, 13.0]) {
      canvas.drawLine(
        Offset(inset, size.height - 3),
        Offset(3, size.height - inset),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_GripPainter oldDelegate) => oldDelegate.color != color;
}

class _MiniButton extends StatelessWidget {
  const _MiniButton({
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.enabled = true,
  });

  final String icon;
  final VoidCallback onTap;
  final String? tooltip;

  /// False when the action has nowhere to go. The colour is the state: white on
  /// the card's dark glass when it works, and a dim ink when it does not.
  final bool enabled;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: tooltip,
        enabled: enabled,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.all(7),
            child: OrinIcon(
              icon,
              size: 15,
              color: enabled ? Colors.white : OrinColor.ink3,
            ),
          ),
        ),
      );
}

/// Below this width the mini player is a bar, not a card.
const double miniBarWidth = 640;

/// The phone mini player: one row along the bottom of the app.
///
/// It carries exactly what the brief asks of it — picture, title, play/pause,
/// close — plus previous and next, which is the difference between a mini
/// player you can drive and one you have to open to use.
class MiniPlayerBar extends StatelessWidget {
  const MiniPlayerBar({
    super.key,
    required this.info,
    required this.position,
    required this.total,
    required this.playing,
    required this.onOpen,
    required this.onPlayPause,
    required this.onClose,
    required this.thumbnail,
    this.onNext,
    this.onPrevious,
    this.live,
  });

  final core.StreamInfo info;
  final Duration position;
  final Duration total;
  final bool playing;
  final VoidCallback onOpen;
  final VoidCallback onPlayPause;
  final VoidCallback onClose;
  final String thumbnail;
  final VoidCallback? onNext;
  final VoidCallback? onPrevious;

  /// The live picture, when there is a controller to paint it with.
  final mk.VideoController? live;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      // Swipe the bar away to close, like every phone player.
      onVerticalDragEnd: (d) {
        if (d.velocity.pixelsPerSecond.dy.abs() >= 300) onClose();
      },
      onHorizontalDragEnd: (d) {
        if (d.velocity.pixelsPerSecond.dx.abs() >= 700) onClose();
      },
      child: OrinGlass(
        key: const ValueKey('mini-player-bar'),
        tier: OrinGlassTier.md,
        radius: OrinRadius.md,
        sweep: false,
        padding: EdgeInsets.zero,
        child: SizedBox(
          height: 56,
          child: Row(
            children: [
              GestureDetector(
                onTap: onOpen,
                behavior: HitTestBehavior.opaque,
                child: ClipRRect(
                  borderRadius: const BorderRadius.horizontal(
                    left: Radius.circular(OrinRadius.md),
                  ),
                  child: SizedBox(
                    width: 76,
                    height: 56,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        const ColoredBox(color: Colors.black),
                        if (live case final controller?)
                          mk.Video(controller: controller, controls: null)
                        else if (thumbnail.isNotEmpty)
                          Image.network(
                            thumbnail,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) =>
                                const ColoredBox(color: Colors.black),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GestureDetector(
                  onTap: onOpen,
                  behavior: HitTestBehavior.opaque,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        info.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: OrinType.caption.copyWith(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: OrinColor.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        total > Duration.zero
                            ? '${miniPlayerClock(position)} / '
                                '${miniPlayerClock(total)} · ${info.author}'
                            : '${miniPlayerClock(position)} · ${info.author}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: OrinType.numeric.copyWith(
                          fontSize: 10,
                          color: OrinColor.ink3,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              _MiniButton(
                icon: OrinIcons.prev,
                tooltip: 'Previous video',
                enabled: onPrevious != null,
                onTap: onPrevious ?? () {},
              ),
              _MiniButton(
                icon: playing ? OrinIcons.pause : OrinIcons.play,
                tooltip: playing ? 'Pause' : 'Play',
                onTap: onPlayPause,
              ),
              _MiniButton(
                icon: OrinIcons.next,
                tooltip: 'Next video',
                enabled: onNext != null,
                onTap: onNext ?? () {},
              ),
              _MiniButton(
                icon: OrinIcons.x,
                tooltip: 'Close player',
                onTap: onClose,
              ),
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }
}
