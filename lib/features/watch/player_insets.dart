import 'package:material_ui/material_ui.dart';

/// Keeps the player's chrome off the parts of a screen that are not the screen.
///
/// Windowed, nothing here does anything: the watch page already sits inside a
/// `SafeArea`, so the system bars are paid for once, at the top of the tree.
///
/// Fullscreen is the other case, and it is the one that goes wrong on a real
/// phone. The page turns its `SafeArea` *off* in fullscreen on purpose — the
/// picture should run edge to edge, under the cutout and under the gesture bar,
/// which is what every video player does. What must not run under them is the
/// chrome painted on top of the picture: the back button at `y = 0` is a back
/// button half hidden behind a camera hole, and the scrub bar at the bottom edge
/// is a scrub bar inside the gesture area, where a swipe is the system's, not
/// the player's.
///
/// So: the video goes edge to edge, the buttons stay insets away from the edge.
///
/// `viewPadding` rather than `padding`: the cutout and the gesture bar are
/// hardware insets, they do not scroll away and they are not consumed by the
/// keyboard. `SafeArea` removes `padding` from the subtree, which is exactly
/// why `padding` would read as zero in the windowed case and would make this
/// class look correct while doing nothing.
class PlayerChromeInsets extends StatelessWidget {
  const PlayerChromeInsets({
    super.key,
    required this.fullscreen,
    required this.child,
  });

  /// Whether the player owns the whole screen. Only then does the chrome pay
  /// for the insets itself.
  final bool fullscreen;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!fullscreen) return child;
    final insets = MediaQuery.viewPaddingOf(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        insets.left,
        insets.top,
        insets.right,
        insets.bottom,
      ),
      child: child,
    );
  }
}
