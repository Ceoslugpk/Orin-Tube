import 'package:material_ui/material_ui.dart';

/// What the shell can do for a page inside it, for pages that are *tabs*.
///
/// A tab is a lateral move, not history: pressing back on Trends should return to
/// Home rather than close the app, and the header's back chevron has to do the
/// same thing the system back gesture does. A pushed route already knows how to
/// leave — `Navigator.canPop` answers it — so this scope only exists for the four
/// tabs, and only carries the one action they cannot work out for themselves.
///
/// It is read through [maybeOf], so the same header widget works in a pushed route
/// (no scope, pops) and in a tab (scope, goes Home) with no branching at the call
/// site.
class OrinTabScope extends InheritedWidget {
  const OrinTabScope({
    super.key,
    required this.isHome,
    required this.goHome,
    required super.child,
  });

  /// True when the visible tab is the start destination.
  final bool isHome;

  /// Selects the Home tab. Wired to the shell's index, so it also cross-fades.
  final VoidCallback goHome;

  static OrinTabScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<OrinTabScope>();

  @override
  bool updateShouldNotify(OrinTabScope old) =>
      old.isHome != isHome || old.goHome != goHome;
}
