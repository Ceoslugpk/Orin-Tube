import 'package:material_ui/material_ui.dart';
import 'package:lt_core/lt_core.dart' as core;

import '../../data/buffer_range.dart';
import '../../data/live_edge.dart';
import '../../data/models.dart' show sponsorColor;
import '../../design/orin_icon.dart';
import '../../design/orin_icons.dart';
import '../../design/tokens.dart';
import 'gesture_policy.dart';

/// The seek bar: chapters, sponsor segments, the downloaded window, the played
/// gradient, and the time preview a drag rides on.
///
/// Public because it is the one piece of the chrome with arithmetic in it worth
/// testing on its own: how much of the track is buffered, where a drag lands,
/// and when a drag has dropped into fine mode.
class PlayerScrubBar extends StatefulWidget {
  const PlayerScrubBar({
    super.key,
    required this.position,
    required this.duration,
    required this.segments,
    required this.chapters,
    required this.clock,
    required this.onSeek,
    this.sleepRemaining,
    this.isLive = false,
    this.onGoLive,
    this.bufferedTo = Duration.zero,
  });

  final Duration position;
  final Duration duration;
  final List<core.SponsorSegment> segments;
  final List<core.Chapter> chapters;
  final String Function(Duration) clock;
  final ValueChanged<Duration> onSeek;
  final Duration? sleepRemaining;
  final bool isLive;
  final Future<void> Function()? onGoLive;

  /// How far the download has reached — the lighter band behind the gradient.
  final Duration bufferedTo;

  @override
  State<PlayerScrubBar> createState() => _PlayerScrubBarState();
}

class _PlayerScrubBarState extends State<PlayerScrubBar> {
  /// Where the thumb started and where it is pointing, in time. Non-null only
  /// while a drag is in progress: the bar follows the thumb and the seek is
  /// committed on release, so a wobbly thumb cannot thrash the engine.
  Duration? _dragFrom;
  Duration? _preview;

  /// Where the finger went down, in global coordinates. Travel is measured
  /// from here rather than summed from each event's delta: a dropped frame (or
  /// a coalesced move) loses a delta forever, while a position is still a
  /// position. On a slow phone that is the difference between a scrub that
  /// tracks the thumb and one that lags behind it.
  Offset? _origin;
  double _dx = 0;
  double _dy = 0;

  /// While dragging, the bar draws the *target*, not the playhead: the knob
  /// under your thumb has to be where the video will be.
  Duration get _shown => _preview ?? widget.position;

  void _dragStart(DragStartDetails d) {
    setState(() {
      _dragFrom = widget.position;
      _preview = widget.position;
      _origin = d.globalPosition;
      _dx = 0;
      _dy = 0;
    });
  }

  void _dragUpdate(DragUpdateDetails d, double width) {
    final from = _dragFrom;
    final origin = _origin;
    if (from == null || origin == null) return;
    final travel = d.globalPosition - origin;
    setState(() {
      _dx = travel.dx;
      _dy = travel.dy;
      _preview = scrubTarget(
        start: from,
        dx: _dx,
        dy: _dy,
        barWidth: width,
        total: widget.duration,
      );
    });
  }

  void _dragEnd() {
    final target = _preview;
    setState(() {
      _dragFrom = null;
      _preview = null;
      _origin = null;
      _dx = 0;
      _dy = 0;
    });
    if (target != null) widget.onSeek(target);
  }

  String? get _chapterTitle {
    if (widget.chapters.isEmpty) return null;
    // The chapter name follows the playhead, not a drag preview: the label is
    // a description of what is playing, and a scrub that never commits should
    // not leave the chapter line lying.
    final at = widget.position.inSeconds;
    var current = widget.chapters.first;
    for (final c in widget.chapters) {
      if (c.startSeconds <= at) current = c;
    }
    return current.title;
  }

  @override
  Widget build(BuildContext context) {
    final position = _shown;
    final total = widget.duration.inMilliseconds == 0
        ? 1
        : widget.duration.inMilliseconds;
    double frac(int ms) => (ms / total).clamp(0.0, 1.0);
    final chapter = _chapterTitle;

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
                  fontSize: 10.5,
                  color: OrinColor.ink2,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          LayoutBuilder(
            builder: (context, box) {
              final width = box.maxWidth;
              void seekTo(Offset local) {
                final f = (local.dx / width).clamp(0.0, 1.0);
                widget.onSeek(
                  seekTargetForFraction(f, widget.duration),
                );
              }

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => seekTo(d.localPosition),
                onHorizontalDragStart: _dragStart,
                onHorizontalDragUpdate: (d) => _dragUpdate(d, width),
                onHorizontalDragEnd: (_) => _dragEnd(),
                onHorizontalDragCancel: _dragEnd,
                child: SizedBox(
                  key: const ValueKey('scrub-track'),
                  height: 20,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.centerLeft,
                    children: [
                      // track
                      Container(
                        height: 3,
                        decoration: BoxDecoration(
                          color: OrinColor.fillStrong,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      // chapter boundaries — the same tick marks a "chapters"
                      // thumb strip would show, minus the thumbnails
                      for (final c in widget.chapters.skip(1))
                        Positioned(
                          left: frac(c.startSeconds * 1000) * width - .5,
                          child: Container(
                            width: 1,
                            height: 7,
                            color: OrinColor.ink3.withValues(alpha: .8),
                          ),
                        ),
                      // sponsor widget.segments, drawn on the track
                      for (final s in widget.segments)
                        Positioned(
                          left: frac((s.startSeconds * 1000).round()) * width,
                          child: Container(
                            height: 3,
                            width:
                                ((s.endSeconds - s.startSeconds) * 1000 / total)
                                        .clamp(0.0, 1.0) *
                                    width,
                            color: sponsorColor(
                              s.category,
                            ).withValues(alpha: .85),
                          ),
                        ),
                      // The downloaded window, behind the played gradient.
                      // Drawn first so the gradient paints over it, and hidden
                      // entirely when there is nothing to say.
                      if (bufferedFraction(
                            position,
                            widget.duration,
                            widget.bufferedTo,
                          ) >
                          0)
                        FractionallySizedBox(
                          key: const ValueKey('scrub-buffered'),
                          widthFactor: bufferedFraction(
                            position,
                            widget.duration,
                            widget.bufferedTo,
                          ),
                          child: Container(
                            height: 3,
                            decoration: BoxDecoration(
                              color: OrinColor.ink3.withValues(alpha: .45),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      // played portion
                      FractionallySizedBox(
                        key: const ValueKey('scrub-played'),
                        widthFactor: frac(position.inMilliseconds),
                        child: Container(
                          height: 3,
                          decoration: BoxDecoration(
                            gradient: OrinColor.brandGradient,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      // knob
                      Align(
                        alignment: Alignment(
                          frac(position.inMilliseconds) * 2 - 1,
                          0,
                        ),
                        child: Container(
                          width: 11,
                          height: 11,
                          decoration: BoxDecoration(
                            color: OrinColor.ink,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: OrinColor.brand1.withValues(alpha: .5),
                                blurRadius: 10,
                                spreadRadius: -2,
                              ),
                            ],
                          ),
                        ),
                      ),
                      // The time preview: the one number a scrub is for. It
                      // rides above the thumb, and repeats the word "fine"
                      // while a slide up has turned the drag into a quarter
                      // speed — otherwise the bar looks like it is ignoring
                      // the thumb.
                      if (_preview != null)
                        Positioned(
                          left: (frac(_shown.inMilliseconds) * width - 34)
                              .clamp(0.0, (width - 68).clamp(0.0, width)),
                          top: -30,
                          child: _ScrubPreview(
                            label: widget.clock(_shown),
                            fine: isFineScrub(_dy),
                          ),
                        ),
                    ],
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
                    widget.clock(position),
                    style: OrinType.numeric.copyWith(
                      fontSize: 10.5,
                      color: OrinColor.ink2,
                    ),
                  ),
                  Text(
                    '  /  ${widget.clock(widget.duration)}',
                    style: OrinType.numeric.copyWith(
                      fontSize: 10.5,
                      color: OrinColor.ink3,
                    ),
                  ),
                ],
                if (widget.isLive)
                  _LiveBadge(
                    behind: widget.duration - position,
                    onGoLive: widget.onGoLive,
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
                  Text(
                    '${widget.segments.length} segments hidden',
                    style: OrinType.caption.copyWith(
                      fontSize: 10,
                      color: OrinColor.brand1,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The bubble that follows a scrub: the time under the thumb, and whether the
/// drag has dropped into its fine mode.

class _ScrubPreview extends StatelessWidget {
  const _ScrubPreview({required this.label, required this.fine});

  final String label;
  final bool fine;

  @override
  Widget build(BuildContext context) => Container(
        width: 68,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: .78),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: OrinColor.fillStrong),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              textAlign: TextAlign.center,
              style: OrinType.numeric.copyWith(
                fontSize: 11,
                color: Colors.white,
              ),
            ),
            if (fine)
              Text(
                'fine',
                textAlign: TextAlign.center,
                style: OrinType.caption.copyWith(
                  fontSize: 8.5,
                  color: OrinColor.brand1,
                ),
              ),
          ],
        ),
      );
}

class _LiveBadge extends StatelessWidget {
  const _LiveBadge({required this.behind, this.onGoLive});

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
