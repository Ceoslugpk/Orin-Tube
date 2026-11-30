import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'orin_icons.dart';
import 'tokens.dart';

/// Renders one of the 48 Orin glyphs, tinted with `srcIn` so a single asset
/// serves every state (ink-3 → ink → brand). Icons never change stroke weight
/// between states — only colour and scale (DESIGN.md §5).
class OrinIcon extends StatelessWidget {
  const OrinIcon(
    this.asset, {
    super.key,
    this.size = 20,
    this.color,
  });

  /// Use [OrinIcons.home] & friends — the full asset path.
  final String asset;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return SvgPicture.asset(
      asset,
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(color ?? OrinColor.ink, BlendMode.srcIn),
      excludeFromSemantics: true,
    );
  }
}
