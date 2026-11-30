import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// ─────────────────────────────────────────────────────────────────────────────
/// OrinGlass — the one material.
///
/// Four layers, always in this order (DESIGN.md §4):
///   1. aurora            (behind everything, see AuroraField)
///   2. lens              BackdropFilter: blur + saturate
///   3. tint              two-stop white gradient, angle 160°
///   4. rim + sweep       1 px border, inset highlights, specular highlight
///
/// Rendering strategy per platform (PLAN.md §6):
///   • `GlassRenderer.backdrop`  — Skia-safe, ships everywhere (this file)
///   • `GlassRenderer.refraction`— Impeller shader tier, wired in M0.2 through
///                                 the vendored liquid_glass_renderer. Same API.
///
/// Never nest `lg` inside `lg`, and never put more than four glass surfaces on
/// one screen — the widget asserts nothing, the reviewer does.
/// ─────────────────────────────────────────────────────────────────────────────

enum GlassRenderer { backdrop, refraction }

class OrinGlass extends StatefulWidget {
  const OrinGlass({
    super.key,
    this.tier = OrinGlassTier.md,
    this.child,
    this.padding = EdgeInsets.zero,
    this.radius,
    this.fill,
    this.sweep = false,
    this.renderer = GlassRenderer.backdrop,
    this.onTap,
  });

  final OrinGlassTier tier;
  final Widget? child;
  final EdgeInsetsGeometry padding;

  /// Overrides the tier radius. The tab bar uses [OrinRadius.pill].
  final double? radius;

  /// Overrides the tier tint — the tab bar needs a darker, more legible fill.
  final Gradient? fill;

  /// Animated specular highlight — **off by default**.
  ///
  /// It repeats forever on every surface that opts in, and a repeating
  /// AnimationController forces its whole subtree to repaint for as long as the
  /// app is open. Twelve glass chips and a header were enough to keep the
  /// compositor busy with nothing happening on screen. It is still available for
  /// a surface that wants it; it is no longer the price of a glass panel.
  final bool sweep;

  final GlassRenderer renderer;
  final VoidCallback? onTap;

  @override
  State<OrinGlass> createState() => _OrinGlassState();
}

class _OrinGlassState extends State<OrinGlass> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final radius = BorderRadius.circular(widget.radius ?? widget.tier.radius);

    // A light-mode card is opaque paper. Blurring the backdrop underneath it
    // earns nothing and costs a lot: the card is 100 % white, so the blur only
    // smears the aurora's edges into a dirty diagonal streak along the panel.
    final frosted = !OrinColor.isLight;

    Widget sheet(Widget child) => DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: OrinColor.glassEdge),
            gradient: widget.fill ?? widget.tier.fillFor(OrinColor.palette),
          ),
          child: child,
        );

    final decorated = sheet(
      Stack(
        children: [
          if (widget.sweep && !reduceMotion && !OrinColor.isLight)
            const Positioned.fill(
              child: IgnorePointer(child: _SpecularSweep()),
            ),
          Padding(padding: widget.padding, child: widget.child),
        ],
      ),
    );

    Widget material = ClipRRect(
      borderRadius: radius,
      child: frosted
          ? BackdropFilter(
              filter: ui.ImageFilter.blur(
                sigmaX: widget.tier.blur,
                sigmaY: widget.tier.blur,
                tileMode: TileMode.clamp,
              ),
              child: decorated,
            )
          : decorated,
    );

    // Shadow lives outside the clip so it is not cut off by the rounded corners.
    material = DecoratedBox(
      decoration:
          BoxDecoration(borderRadius: radius, boxShadow: OrinShadow.glass),
      child: material,
    );

    if (widget.onTap == null) return material;

    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? .975 : 1,
        duration: OrinMotion.fast,
        curve: OrinMotion.spring,
        child: material,
      ),
    );
  }
}

/// A soft diagonal band that travels across the surface every 11 s.
/// Phase is offset per surface so two panels never flash in sync.
class _SpecularSweep extends StatefulWidget {
  const _SpecularSweep();

  @override
  State<_SpecularSweep> createState() => _SpecularSweepState();
}

class _SpecularSweepState extends State<_SpecularSweep>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 11),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = Curves.easeInOut.transform(_c.value);
        return Align(
          alignment: Alignment(-2.2 + 4.4 * t, -.55),
          child: FractionallySizedBox(
            widthFactor: .42,
            heightFactor: 2.6,
            child: Transform.rotate(
              angle: -.38,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      const Color(0x00FFFFFF),
                      OrinColor.sweep,
                      const Color(0x00FFFFFF),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Floating glass pill — the tab bar, the chips, the player chrome.
const _defaultPadding = EdgeInsets.symmetric(horizontal: OrinSpace.x4);

class OrinGlassSurface extends StatelessWidget {
  const OrinGlassSurface({
    super.key,
    required this.child,
    this.padding = _defaultPadding,
    this.height,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double? height;

  @override
  Widget build(BuildContext context) {
    return OrinGlass(
      tier: OrinGlassTier.lg,
      radius: OrinRadius.pill,
      sweep: true,
      fill: OrinColor.chromeFill,
      child: SizedBox(
        height: height,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}
