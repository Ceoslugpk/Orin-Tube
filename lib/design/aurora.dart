import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// ─────────────────────────────────────────────────────────────────────────────
/// AuroraField — the light source behind every glass surface.
///
/// Four screen-blended radial blobs drifting on 22 / 27 / 31 / 25 s
/// shortest-path loops, container blurred 62 px. Aqua is the accent; violet and
/// azure carry the field. (DESIGN.md §3)
///
/// Cost note: one CustomPaint + one ImageFilter, no per-frame allocation.
/// `AuroraField.still` is used behind the player and for reduce-motion.
/// ─────────────────────────────────────────────────────────────────────────────

class AuroraField extends StatefulWidget {
  const AuroraField({super.key, this.still = true, this.intensity = 1});

  final bool still;
  final double intensity;

  @override
  State<AuroraField> createState() => _AuroraFieldState();
}

class _AuroraFieldState extends State<AuroraField>
    with SingleTickerProviderStateMixin {
  /// The drift is off by default, deliberately.
  ///
  /// This is a full-window `ImageFilter` blur (sigma 62) under an
  /// `AnimationController` that repeats forever: it re-blurs every pixel of the
  /// window sixty times a second, on every machine, whether or not anything is
  /// happening. Measured on a GPU-less box: the app never idled — raster
  /// 420–670 ms *per frame*, continuously, with nothing on screen moving. On a
  /// real GPU the same work is smaller but constant, which is exactly the
  /// "everything feels slightly stuck" report. Static, the blur is rendered
  /// once and cached in the RepaintBoundary below.
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 22),
  );

  @override
  void initState() {
    super.initState();
    if (!widget.still &&
        !(MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final painter = _AuroraPainter(
      t: widget.still || reduceMotion ? .35 : _c.value,
      intensity: reduceMotion ? widget.intensity * .55 : widget.intensity,
    );

    return RepaintBoundary(
      child: IgnorePointer(
        child: ImageFiltered(
          // 62 → 40: the field is a soft wash of four radial gradients; past
          // ~40 px the extra sigma is invisible and costs quadratically.
          imageFilter: ui.ImageFilter.blur(sigmaX: 40, sigmaY: 40),
          child: CustomPaint(painter: painter, size: Size.infinite),
        ),
      ),
    );
  }
}

class _AuroraPainter extends CustomPainter {
  _AuroraPainter({required this.t, required this.intensity});

  final double t;
  final double intensity;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    const tau = 6.28318530718;

    void blob(Color color, double cx, double cy, double rx, double ry) {
      canvas.drawCircle(
        Offset(cx * w, cy * h),
        (rx + ry) * .5 * w,
        Paint()
          ..blendMode = BlendMode.screen
          ..shader = ui.Gradient.radial(
            Offset(cx * w, cy * h),
            (rx + ry) * .5 * w,
            [
              color.withValues(alpha: color.a * intensity),
              color.withValues(alpha: 0),
            ],
            const [0, 1],
          ),
      );
    }

    // violet, drifting down-right
    final a = t * tau;
    blob(
      OrinColor.auroraViolet,
      .30 + math.sin(a) * .07,
      .22 + math.cos(a) * .06,
      .62,
      .44,
    );
    // azure, drifting left
    blob(
      OrinColor.auroraAzure,
      .80 + math.sin(a * .8 + 1.6) * .06,
      .46 + math.cos(a * .8) * .07,
      .58,
      .46,
    );
    // aqua accent, bottom-left
    blob(
      OrinColor.auroraAqua,
      .26 + math.cos(a * 1.2) * .05,
      .88 + math.sin(a * 1.2) * .04,
      .70,
      .40,
    );
    // magenta, bottom-right
    blob(
      OrinColor.auroraMagenta,
      .74 + math.sin(a * 1.4 + 2.2) * .05,
      .84 + math.cos(a * 1.4) * .04,
      .50,
      .34,
    );
  }

  @override
  bool shouldRepaint(_AuroraPainter old) =>
      old.t != t || old.intensity != intensity;
}
