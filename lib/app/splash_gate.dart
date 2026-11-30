import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../data/diagnostics.dart';
import '../design/tokens.dart';

/// The splash, and the gate that owns it.
///
/// Orin used to have no splash at all: `main()` waited for the library to load
/// before `runApp`, so the first thing a phone showed was the white launch
/// window — for as long as the disk took, on a cold start. That is two bugs in
/// one place. The window is now the brand's own dark (see
/// `android/app/src/main/res/drawable/launch_background.xml`) and the waiting
/// happens *inside* Flutter, where it can be animated and where it can show
/// something honest.
///
/// The animation is deliberately short: a mark that fades up and settles, a
/// brand arc that turns behind it, a wordmark that arrives last. It is a
/// splash, not an intro — it must never be the reason the app feels slow, which
/// is why [SplashGate] waits for the **longer** of the boot and a 900 ms floor
/// rather than a fixed delay, and why the whole thing is skipped when the
/// platform asks for reduced motion.

/// The mark's own colours — the launcher icon's, not the accent's.
///
/// The icon on the home screen is fixed artwork, so a splash that took its hues
/// from the user's accent would stop looking like the thing they tapped. The
/// accent still colours the app; it just does not colour the logo.
const Color _markAqua = Color(0xFF5CE1E6);
const Color _markBlue = Color(0xFF4C8DFF);
const Color _markViolet = Color(0xFF7B61FF);

/// How long the splash is shown even when the boot is instant.
///
/// Below about 800 ms an animation reads as a flicker; the point of the floor is
/// that the first frame is a composed brand moment instead of a flash of
/// something the user cannot name.
const Duration orinSplashMinimum = Duration(milliseconds: 900);

/// The cross-fade from the splash to the shell.
const Duration orinSplashFade = Duration(milliseconds: 320);

/// The splash itself: mark, arc, wordmark. Paints over whatever is behind it.
class OrinSplash extends StatefulWidget {
  const OrinSplash({super.key});

  @override
  State<OrinSplash> createState() => _OrinSplashState();
}

class _OrinSplashState extends State<OrinSplash> with TickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  late final AnimationController _orbit = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );

  late final Animation<double> _markFade = CurvedAnimation(
    parent: _intro,
    curve: const Interval(0, .45, curve: Curves.easeOut),
  );
  late final Animation<double> _markScale =
      Tween<double>(begin: .84, end: 1).animate(
    CurvedAnimation(
      parent: _intro,
      curve: const Interval(0, .65, curve: Curves.easeOutCubic),
    ),
  );
  late final Animation<double> _wordFade = CurvedAnimation(
    parent: _intro,
    curve: const Interval(.45, 1, curve: Curves.easeOut),
  );
  late final Animation<Offset> _wordRise = Tween<Offset>(
    begin: const Offset(0, .22),
    end: Offset.zero,
  ).animate(
    CurvedAnimation(
      parent: _intro,
      curve: const Interval(.45, 1, curve: Curves.easeOutCubic),
    ),
  );

  /// Reduced motion is honoured by not starting either controller: the splash
  /// then paints its finished state, which is a still logo — still a splash,
  /// no movement.
  bool _still = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (still == _still && (_intro.isAnimating || _intro.isCompleted)) return;
    _still = still;
    if (still) {
      _intro.value = 1;
      _orbit.stop();
    } else {
      _intro.forward();
      _orbit.repeat();
    }
  }

  @override
  void dispose() {
    _intro.dispose();
    _orbit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const colours = [_markAqua, _markBlue, _markViolet];
    return ColoredBox(
      color: OrinColor.bg0,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // A very soft brand bloom: enough that the black has a centre, not
          // so much that it becomes a gradient wallpaper.
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0, -.15),
                radius: .85,
                colors: [
                  _markViolet.withValues(alpha: .18),
                  OrinColor.bg0.withValues(alpha: 0),
                ],
              ),
            ),
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 176,
                  height: 176,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // The arc turns behind the mark: the one piece of
                      // continuous motion, and the thing that says "working"
                      // without a spinner having to say it too.
                      AnimatedBuilder(
                        animation: Listenable.merge([_orbit, _markFade]),
                        builder: (context, _) => CustomPaint(
                          size: const Size.square(176),
                          painter: _OrbitPainter(
                            progress: _orbit.value,
                            fade: _markFade.value,
                            colours: colours,
                          ),
                        ),
                      ),
                      // FadeTransition and friends rather than `Opacity(value)`
                      // in this build method: the wordmark is outside the
                      // builder above, so a plain Opacity would keep whatever
                      // value the *first* frame gave it — which is how this
                      // splash first shipped with an invisible wordmark.
                      FadeTransition(
                        opacity: _markFade,
                        child: ScaleTransition(
                          scale: _markScale,
                          child: const _GlowingMark(),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                FadeTransition(
                  opacity: _wordFade,
                  child: SlideTransition(
                    position: _wordRise,
                    child: const _Wordmark(),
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

/// The mark with its glow. The image is the same file the launcher icons are
/// built from, so the splash and the icon on the home screen cannot disagree.
class _GlowingMark extends StatelessWidget {
  const _GlowingMark();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: _markAqua.withValues(alpha: .32),
            blurRadius: 46,
            spreadRadius: 2,
          ),
          BoxShadow(
            color: _markViolet.withValues(alpha: .26),
            blurRadius: 72,
            spreadRadius: 1,
          ),
        ],
      ),
      child: Image.asset(
        'assets/brand/orin_mark.png',
        width: 104,
        height: 104,
        filterQuality: FilterQuality.medium,
        // The splash is the one screen that must never show a Flutter error
        // box: a missing asset is a blank mark, not a red screen.
        errorBuilder: (_, __, ___) => const SizedBox(width: 104, height: 104),
      ),
    );
  }
}

class _Wordmark extends StatelessWidget {
  const _Wordmark();

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      const TextSpan(
        children: [
          TextSpan(text: 'Orin'),
          TextSpan(
            text: ' Tube',
            style: TextStyle(
              color: _markViolet,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
      style: OrinType.title.copyWith(
        fontSize: 24,
        letterSpacing: .4,
        color: OrinColor.ink,
      ),
    );
  }
}

/// The halo: a faint ring the mark sits in, and a brand highlight that travels
/// around it.
///
/// Two arcs were the first attempt and they read as a scratch — the ends were
/// visible, and the brightest point of the gradient was inside the gap. A
/// complete ring with a moving highlight has no ends, which is what makes it
/// read as a lens rather than a spinner.
class _OrbitPainter extends CustomPainter {
  const _OrbitPainter({
    required this.progress,
    required this.fade,
    required this.colours,
  });

  final double progress;
  final double fade;
  final List<Color> colours;

  @override
  void paint(Canvas canvas, Size size) {
    if (fade <= 0) return;
    final rect = Offset.zero & size;
    final centre = rect.center;
    final radius = size.shortestSide / 2 - 2;

    // The ring itself: barely there, so the mark has somewhere to sit.
    canvas.drawCircle(
      centre,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = colours.first.withValues(alpha: .18 * fade),
    );

    // The highlight: one turn every 2.6 s, a comet with a soft tail.
    final turn = progress * math.pi * 2;
    final shader = SweepGradient(
      colors: [
        colours.first.withValues(alpha: 0),
        colours.first.withValues(alpha: .10 * fade),
        colours.first.withValues(alpha: .95 * fade),
        colours[1].withValues(alpha: .55 * fade),
        colours[2].withValues(alpha: 0),
      ],
      stops: const [0, .55, .74, .86, 1],
      transform: GradientRotation(turn),
    ).createShader(rect);

    canvas.drawCircle(
      centre,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..shader = shader,
    );
  }

  @override
  bool shouldRepaint(_OrbitPainter old) =>
      old.progress != progress || old.fade != fade || old.colours != colours;
}

/// Shows [child] once [boot] has finished **and** the splash has had its floor.
///
/// A `boot` that throws is not a reason to keep the logo on screen forever: the
/// failure goes to [Diagnostics] (where Settings → Diagnostics lists it) and the
/// shell is shown anyway, because every screen in the app has its own empty and
/// error states and none of them is worse than a splash that never ends.
class SplashGate extends StatefulWidget {
  const SplashGate({
    super.key,
    required this.boot,
    required this.child,
    this.minimum = orinSplashMinimum,
  });

  /// Null means "nothing to wait for": the gate hands over immediately, which is
  /// what desktop launches and widget tests get.
  final Future<void>? boot;

  final Widget child;
  final Duration minimum;

  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate> {
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    // Nothing to wait for: no splash at all. A test, a hot restart and a
    // desktop launch all arrive here, and none of them should be made to sit
    // through a minute of animation for a boot that already happened.
    if (widget.boot == null) {
      _ready = true;
      return;
    }
    unawaited(_run());
  }

  Future<void> _run() async {
    final floor = Future<void>.delayed(widget.minimum);
    try {
      await widget.boot;
    } catch (error) {
      Diagnostics.record('Startup', error);
    }
    await floor;
    if (!mounted) return;
    setState(() => _ready = true);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: orinSplashFade,
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      child: _ready ? widget.child : const OrinSplash(),
    );
  }
}
