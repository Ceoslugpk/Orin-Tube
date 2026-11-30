import 'package:material_ui/material_ui.dart';

import '../../design/focus_ring.dart';
import '../../design/orin_icon.dart';
import '../../design/tokens.dart';

/// One icon in the player's control bar.
///
/// Lives in its own file so the volume control (and its hover behaviour) can be
/// built and tested without the watch page behind it.
class PlayerChromeButton extends StatefulWidget {
  const PlayerChromeButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.size = 20,
    this.active = false,
    this.tooltip,
  });

  final String icon;
  final VoidCallback onTap;
  final double size;

  /// A lit state — subtitle track on, sleep timer running.
  final bool active;

  /// What the button does. Shown on hover, and read by screen readers.
  final String? tooltip;

  @override
  State<PlayerChromeButton> createState() => PlayerChromeButtonState();
}

class PlayerChromeButtonState extends State<PlayerChromeButton> {
  bool _hover = false;
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    // White, not `OrinColor.ink`: this bar sits on a video, in both themes, and
    // the app's ink is black in one of them.
    final glyph = OrinIcon(
      widget.icon,
      size: widget.size,
      color: widget.active
          ? OrinColor.brand1
          : Colors.white.withValues(alpha: _hover ? 1 : .92),
    );

    // 40 px targets: the smallest size that is comfortable with a mouse and
    // still fits eight controls on a 720 px player.
    //
    // Every control answers the pointer: a disc fades in under it, the glyph
    // brightens, and it dips 4 % on press. A bar of icons that do not react
    // reads as a screenshot, which is exactly what "the controls look dead"
    // means.
    return Semantics(
      button: true,
      label: widget.tooltip,
      child: Tooltip(
        message: widget.tooltip ?? '',
        waitDuration: const Duration(milliseconds: 500),
        decoration: BoxDecoration(
          color: OrinColor.bg2,
          borderRadius: BorderRadius.circular(OrinRadius.xs),
        ),
        textStyle: OrinType.caption.copyWith(
          fontSize: 11,
          color: OrinColor.ink,
        ),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() {
            _hover = false;
            _down = false;
          }),
          child: OrinFocusRing(
            onActivate: widget.onTap,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (_) => setState(() => _down = true),
              onTapCancel: () => setState(() => _down = false),
              onTapUp: (_) => setState(() => _down = false),
              onTap: widget.onTap,
              child: SizedBox(
                width: 40,
                height: 40,
                child: Center(
                  child: AnimatedScale(
                    duration: OrinMotion.fast,
                    curve: OrinMotion.out,
                    scale: _down ? .93 : 1,
                    child: AnimatedContainer(
                      duration: OrinMotion.fast,
                      curve: OrinMotion.out,
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(
                          alpha: _hover ? .14 : (_down ? .2 : 0),
                        ),
                      ),
                      child: Center(child: glyph),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

