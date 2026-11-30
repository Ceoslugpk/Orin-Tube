import 'package:material_ui/material_ui.dart';

import '../../design/orin_icon.dart';
import '../../design/orin_glass.dart';
import '../../design/tokens.dart';

/// One glyph-sized control in the player chrome.
///
/// It is shared: the bar along the bottom, the centre cluster and the volume
/// group all draw the same button, and a control that looks different in each
/// place reads as a different control.
class PlayerChromeButton extends StatelessWidget {
  const PlayerChromeButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.size = 20,
    this.glass = false,
    this.active = false,
    this.tooltip,
    this.color,
    this.enabled = true,
  });

  final String icon;
  final VoidCallback onTap;
  final double size;
  final bool glass;

  /// A lit state — subtitle track on, sleep timer running.
  final bool active;

  /// What the button does. Shown on hover, and read by screen readers.
  final String? tooltip;

  /// Overrides the glyph colour — the cast button is a hint, not a control, and
  /// reads quieter than the rest of the row.
  final Color? color;

  /// False when the action has nowhere to go (no next video in the queue). The
  /// button is still drawn, dimmed, so the row does not jump about as the queue
  /// changes — a control that appears and disappears is worse than one that is
  /// obviously unavailable.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final glyph = OrinIcon(
      icon,
      size: size,
      color: !enabled
          ? OrinColor.ink3.withValues(alpha: .5)
          : active
              ? OrinColor.brand1
              : (color ?? OrinColor.ink),
    );
    final core_ = glass
        ? OrinGlass(
            tier: OrinGlassTier.md,
            radius: OrinRadius.pill,
            padding: const EdgeInsets.all(11),
            child: glyph,
          )
        : glyph;

    // 36 px is the smallest target that is comfortable with a mouse and still
    // fits eight controls on a 720 px player.
    final button = SizedBox(
      width: glass ? 54 : 36,
      height: glass ? 54 : 36,
      child: Center(child: core_),
    );

    return Semantics(
      button: true,
      label: tooltip,
      child: Tooltip(
        message: tooltip ?? '',
        waitDuration: const Duration(milliseconds: 500),
        decoration: BoxDecoration(
          color: OrinColor.bg2,
          borderRadius: BorderRadius.circular(OrinRadius.xs),
        ),
        textStyle: OrinType.caption.copyWith(
          fontSize: 11,
          color: OrinColor.ink,
        ),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? onTap : null,
          child: button,
        ),
      ),
    );
  }
}
