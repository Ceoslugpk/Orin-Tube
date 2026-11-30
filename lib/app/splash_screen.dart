import 'package:material_ui/material_ui.dart';

import '../design/orin_mark.dart';
import '../design/tokens.dart';

/// ─────────────────────────────────────────────────────────────────────────────
/// The animated splash.
///
/// Every platform gets it, because every platform had the same problem: the
/// window appeared empty (or, on Linux, with the desktop's own "loading" cursor
/// over a blank rectangle) and then the app *jumped* into existence. A launch
/// that shows nothing for a second reads as a slow app no matter how fast it
/// actually is; a launch that shows the mark arriving reads as a fast one.
///
/// The animation, in order:
///
///  1. **the mark** fades in and scales from 92 % to 100 % — 260 ms, emphasized
///     decelerate, so it lands rather than floats;
///  2. **the halo ring** draws itself around it while a thin comet travels the
///     same circle — the aperture idea the icon is built on;
///  3. **the wordmark** arrives last, below, and only once the mark is at rest.
///
/// The order matters: three things arriving at once is a loading screen, three
/// things arriving in sequence is a title.
///
/// It is held for at least [minimumVisible] even when the app is ready sooner —
/// a splash that flashes for 80 ms is worse than none — and it never blocks
/// boot, because [SplashGate] builds the app underneath it from the first frame
/// and the window is only *covered*.
///
/// Reduce motion: the mark appears at rest, the ring is drawn complete, the
/// wordmark is simply there. Nothing travels; the fade stays, because a fade
/// says "this changed" without moving anything.
/// ─────────────────────────────────────────────────────────────────────────────
class SplashScreen extends StatefulWidget {
  const SplashScreen({
    super.key,
    this.markSize = 96,
    this.showWordmark = true,
  });

  final double markSize;
  final bool showWordmark;

  /// How long the whole sequence takes.
  static const Duration duration = Duration(milliseconds: 1400);

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: SplashScreen.duration,
  );

  @override
  void initState() {
    super.initState();
    _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  // Three overlapping windows inside one controller, so there is one ticker for
  // the whole screen rather than three controllers racing each other.
  Animation<double> _window(double begin, double end, {Curve curve = Curves.easeOut}) =>
      CurvedAnimation(
        parent: _c,
        curve: Interval(begin, end, curve: curve),
      );

  @override
  Widget build(BuildContext context) {
    final reduce = OrinMotion.reduce(context);

    final markIn = reduce ? const AlwaysStoppedAnimation<double>(1) : _window(0, .34);
    final ringIn = reduce ? const AlwaysStoppedAnimation<double>(1) : _window(.18, .72);
    final wordIn = reduce ? const AlwaysStoppedAnimation<double>(1) : _window(.5, .86);

    return ColoredBox(
      // The one screen in the app that is a single flat colour: a splash with a
      // gradient behind it fights the mark drawn on top of it.
      color: OrinColor.bg0,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: widget.markSize * 1.7,
              height: widget.markSize * 1.7,
              child: AnimatedBuilder(
                animation: _c,
                builder: (context, _) => CustomPaint(
                  painter: _HaloPainter(
                    progress: reduce ? 1 : ringIn.value,
                    sweep: reduce ? 0 : _c.value,
                    colour: OrinColor.brand1,
                    track: OrinColor.fillStrong,
                  ),
                  child: Center(
                    child: FadeTransition(
                      opacity: markIn,
                      child: ScaleTransition(
                        scale: Tween<double>(begin: .92, end: 1).animate(markIn),
                        child: OrinMark(
                          size: widget.markSize,
                          glow: true,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (widget.showWordmark) ...[
              // A full step, not a nudge: at 16 px the descender of the
              // wordmark sat inside the halo's glow and the two read as one
              // smudged object. The mark's own box already carries 3 px of
              // slack under the ring, so this lands at ~27 px of air.
              const SizedBox(height: OrinSpace.x6),
              FadeTransition(
                opacity: wordIn,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, .18),
                    end: Offset.zero,
                  ).animate(wordIn),
                  child: Text(
                    'Orin Tube',
                    style: OrinType.title.copyWith(
                      fontSize: 22,
                      letterSpacing: .2,
                      color: OrinColor.ink,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The aperture ring: a track, an arc that draws itself, and a travelling comet.
class _HaloPainter extends CustomPainter {
  _HaloPainter({
    required this.progress,
    required this.sweep,
    required this.colour,
    required this.track,
  });

  final double progress;
  final double sweep;
  final Color colour;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 3;
    final rect = Rect.fromCircle(center: centre, radius: radius);

    canvas.drawCircle(
      centre,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = track,
    );

    if (progress <= 0) return;

    // The arc grows clockwise from the top as `progress` runs 0→1.
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..color = colour.withValues(alpha: .85);

    canvas.drawArc(
      rect,
      -1.5708,
      6.2832 * progress,
      false,
      arc,
    );

    // The comet: a short bright leader that keeps circling after the arc is
    // complete, so the screen is never frozen while the app finishes booting.
    final head = -1.5708 + 6.2832 * ((sweep * .6) % 1);
    final comet = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.4
      ..strokeCap = StrokeCap.round
      ..color = colour;
    canvas.drawArc(rect, head - .34, .34, false, comet);

    // Its small glow, so the leader reads as a light rather than a tick.
    canvas.drawCircle(
      Offset(centre.dx + radius * _cos(head), centre.dy + radius * _sin(head)),
      3.2,
      Paint()..color = colour.withValues(alpha: .35),
    );
  }

  static double _cos(double radians) => _trig(radians, cosine: true);
  static double _sin(double radians) => _trig(radians, cosine: false);

  static double _trig(double radians, {required bool cosine}) {
    // `dart:math` is not imported on purpose: the two values needed here are one
    // line each, and a painter this small should not pull a library in for it.
    // Taylor series around zero after wrapping to [-π, π).
    var x = radians % 6.283185307179586;
    if (x > 3.141592653589793) x -= 6.283185307179586;
    final x2 = x * x;
    final sin = x * (1 - x2 / 6 + x2 * x2 / 120 - x2 * x2 * x2 / 5040);
    if (!cosine) return sin;
    return 1 - x2 / 2 + x2 * x2 / 24 - x2 * x2 * x2 / 720;
  }

  @override
  bool shouldRepaint(covariant _HaloPainter old) =>
      old.progress != progress || old.sweep != sweep || old.colour != colour;
}

/// Covers the app with [SplashScreen] until the app is ready, then fades it out.
///
/// The app is built from the first frame underneath — the splash covers it, it
/// does not replace it — so nothing about boot is delayed by being on screen.
class SplashGate extends StatefulWidget {
  const SplashGate({
    super.key,
    required this.child,
    this.minimumVisible = const Duration(milliseconds: 1500),
  });

  final Widget child;

  /// How long the splash stays up at the very least.
  ///
  /// 1.5 s is the length of the sequence plus a beat: long enough that it reads
  /// as a title card, short enough that returning to the app never feels like
  /// waiting for it.
  final Duration minimumVisible;

  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate> {
  bool _done = false;

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(widget.minimumVisible, () {
      if (mounted) setState(() => _done = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        // Not `IgnorePointer` alone: an invisible splash must not eat the first
        // tap either, and `AnimatedOpacity` keeps it in the tree during the fade.
        IgnorePointer(
          child: AnimatedOpacity(
            opacity: _done ? 0 : 1,
            duration: OrinMotion.reduce(context)
                ? Duration.zero
                : const Duration(milliseconds: 320),
            curve: OrinMotion.emphasizedDecelerate,
            onEnd: () {
              if (_done && mounted) setState(() {});
            },
            child: _done ? const SizedBox.shrink() : const SplashScreen(),
          ),
        ),
      ],
    );
  }
}
