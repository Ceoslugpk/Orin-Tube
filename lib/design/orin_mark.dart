import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// ─────────────────────────────────────────────────────────────────────────────
/// The Orin mark — "aperture play".
///
///   aperture ring : circle r=31, stroke 9.4, brand gradient 0°→62°
///   play glyph    : M42.5 36.5 L67 50 L42.5 63.5, #EAF6FF, 4.2 self-stroke
///
/// Vector, so it is crisp at 20 px and at 1024 px for the app-icon master.
/// Below 20 px drop the ring and keep the glyph (`OrinMark.glyphOnly`).
/// ─────────────────────────────────────────────────────────────────────────────

class OrinMark extends StatelessWidget {
  const OrinMark({
    super.key,
    this.size = 26,
    this.glyphOnly = false,
    this.glow = false,
  });

  final double size;
  final bool glyphOnly;

  /// Splash only: soft brand glow behind the mark.
  final bool glow;

  @override
  Widget build(BuildContext context) {
    final mark = SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _AperturePainter(glyphOnly: glyphOnly)),
    );

    if (!glow) return mark;

    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: OrinColor.brand1.withValues(alpha: .38),
            blurRadius: size * .55,
            spreadRadius: size * .04,
          ),
          BoxShadow(
            color: OrinColor.brand3.withValues(alpha: .28),
            blurRadius: size * .9,
            spreadRadius: size * .02,
          ),
        ],
      ),
      child: mark,
    );
  }
}

class _AperturePainter extends CustomPainter {
  const _AperturePainter({required this.glyphOnly});

  final bool glyphOnly;

  static Color get _glyph => OrinColor.glyph;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / 100;
    final rect = Offset.zero & size;
    final shader = OrinColor.brandGradient.createShader(rect);

    if (!glyphOnly) {
      canvas.drawCircle(
        Offset(50 * s, 50 * s),
        31 * s,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 9.4 * s
          ..shader = shader
          ..isAntiAlias = true,
      );
    }

    final play = Path()
      ..moveTo(42.5 * s, 36.5 * s)
      ..lineTo(67 * s, 50 * s)
      ..lineTo(42.5 * s, 63.5 * s)
      ..close();

    // fill + same-colour stroke = rounded corners without a second path
    canvas.drawPath(play, Paint()..color = _glyph);
    canvas.drawPath(
      play,
      Paint()
        ..color = _glyph
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.2 * s
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_AperturePainter old) => old.glyphOnly != glyphOnly;
}

/// Mark + wordmark lockup used in the app bar and on the splash.
class OrinLockup extends StatelessWidget {
  const OrinLockup({
    super.key,
    this.markSize = 26,
    this.subtitle,
    this.wordmarkSize = 19,
  });

  final double markSize;
  final String? subtitle;
  final double wordmarkSize;

  @override
  Widget build(BuildContext context) {
    // Flexible throughout: the lockup lives in headers that also carry actions,
    // so at 360 dp the subtitle has to truncate rather than push a button off
    // the right edge.
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        OrinMark(size: markSize),
        const SizedBox(width: OrinSpace.x2 + 1),
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: 'Orin',
                      style: TextStyle(
                        fontSize: wordmarkSize,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -.4,
                        color: OrinColor.ink,
                      ),
                    ),
                    TextSpan(
                      text: ' Tube',
                      style: TextStyle(
                        fontSize: wordmarkSize,
                        fontWeight: FontWeight.w400,
                        letterSpacing: -.2,
                        color: OrinColor.ink2,
                      ),
                    ),
                  ],
                ),
              ),
              if (subtitle != null)
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: OrinType.caption.copyWith(fontSize: 10.5),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
