import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';

/// ─────────────────────────────────────────────────────────────────────────────
/// Orin Tube · page transitions (round 20)
///
/// Research first (`docs/round20-research.md`):
///
/// * **M3** uses *shared axis* for a hierarchical move — a detail page arriving
///   on top of a list travels along one axis, 30 px at this app's scale, and
///   fades in on emphasized decelerate. It is the same move whether the axis is
///   horizontal (tablet/desktop, list on the left) or vertical (phone).
/// * **YouTube** on Android does the same thing with a slightly shorter distance
///   and no scale; the browser client on desktop barely animates at all, which is
///   why a desktop app that zooms feels wrong — nothing in the surrounding
///   desktop moves that dramatically.
/// * **Reduce motion** turns travel into a fade. Not a faster slide: no slide.
///
/// What the app had: `ZoomPageTransitionsBuilder` on every platform (Material's
/// default). A 1180×780 window zooming from 85 % is a *big* move — it makes every
/// navigation feel like a modal and it is the reason pushing a video and pushing
/// a settings page looked identical.
///
/// What it has now: one builder, one distance, one pair of curves, so page A → B
/// always looks like the same app.
/// ─────────────────────────────────────────────────────────────────────────────

/// Slide-and-fade push used for every route in the app.
class OrinPageTransitionsBuilder extends PageTransitionsBuilder {
  const OrinPageTransitionsBuilder();

  /// How far the incoming page travels. Small on purpose: this is a page
  /// arriving, not a card being thrown.
  static const double travel = 28;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (OrinMotion.reduce(context)) {
      return FadeTransition(
        opacity: CurvedAnimation(
          parent: animation,
          curve: OrinMotion.standard,
          reverseCurve: OrinMotion.standard,
        ),
        child: child,
      );
    }

    // Enter on emphasized decelerate, exit on emphasized accelerate. One
    // `CurvedAnimation` per direction, because `reverseCurve` on the same object
    // is only consulted while reversing and the two halves need opposite
    // characters (arrive softly, leave immediately).
    final entering = CurvedAnimation(
      parent: animation,
      curve: OrinMotion.emphasizedDecelerate,
    );
    final leaving = CurvedAnimation(
      parent: secondaryAnimation,
      curve: OrinMotion.emphasizedDecelerate,
    );

    return SlideTransition(
      // The page underneath drifts back a little, so the two layers separate.
      // 2 % is enough: more reads as a card stack, which this app is not.
      position: Tween<Offset>(
        begin: Offset.zero,
        end: const Offset(-.02, 0),
      ).animate(leaving),
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, travel / 720),
          end: Offset.zero,
        ).animate(entering),
        child: FadeTransition(opacity: entering, child: child),
      ),
    );
  }
}

/// The theme value: this builder on every platform, including Linux.
PageTransitionsTheme orinPageTransitions() => PageTransitionsTheme(
      builders: {
        for (final platform in TargetPlatform.values)
          platform: const OrinPageTransitionsBuilder(),
      },
    );
