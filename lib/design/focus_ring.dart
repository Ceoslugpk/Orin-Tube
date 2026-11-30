import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// A visible keyboard focus ring for controls that are not Material buttons.
///
/// The player's controls are `GestureDetector`s painted by hand: they look
/// right and click right, but before this widget `Tab` could not reach them at
/// all, so every action on the video - play, mute, fullscreen, captions - was
/// pointer-only. WCAG 2.2 SC 2.1.1 (Keyboard) treats that as a failure, and the
/// desktop research listed it as a known gap.
///
/// Wrapping a control in this gives it a focus node, an `Enter`/`Space`
/// activation, a hand cursor, and a ring that appears *only* for keyboard focus -
/// a ring drawn on mouse-down is noise, which is why the highlight is driven by
/// `onShowFocusHighlight` rather than by focus alone.
///
/// The ring is drawn outside the control's own circle so it never hides the
/// glyph, and it is 2 dp at the brand colour: the same language as the header's
/// focus outline, so "this is focused" looks the same everywhere in the app.
class OrinFocusRing extends StatefulWidget {
  const OrinFocusRing({
    super.key,
    required this.child,
    required this.onActivate,
    this.borderRadius,
    this.shape = BoxShape.circle,
    this.mouseCursor = SystemMouseCursors.click,
    this.autofocus = false,
  });

  final Widget child;
  final VoidCallback onActivate;

  /// Only used when [shape] is [BoxShape.rectangle].
  final BorderRadius? borderRadius;
  final BoxShape shape;
  final MouseCursor mouseCursor;
  final bool autofocus;

  @override
  State<OrinFocusRing> createState() => _OrinFocusRingState();
}

class _OrinFocusRingState extends State<OrinFocusRing> {
  bool _ring = false;

  @override
  Widget build(BuildContext context) {
    return FocusableActionDetector(
      autofocus: widget.autofocus,
      mouseCursor: widget.mouseCursor,
      onShowFocusHighlight: (v) {
        if (v != _ring) setState(() => _ring = v);
      },
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onActivate();
            return null;
          },
        ),
      },
      child: AnimatedContainer(
        duration: OrinMotion.fast,
        curve: OrinMotion.out,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          shape: widget.shape,
          borderRadius:
              widget.shape == BoxShape.circle ? null : widget.borderRadius,
          border: Border.all(
            color: _ring ? OrinColor.brand1 : Colors.transparent,
            width: 2,
          ),
        ),
        child: widget.child,
      ),
    );
  }
}
