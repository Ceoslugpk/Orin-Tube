import 'package:material_ui/material_ui.dart';

import '../../design/orin_glass.dart';
import '../../design/orin_icon.dart';
import '../../design/orin_icons.dart';
import '../../design/tokens.dart';

/// The floating list of search completions.
///
/// Shared by the search page and the header field: a suggestion list that only
/// exists on one of them is the bug report "the box does not suggest anything".
class SearchSuggestPanel extends StatelessWidget {
  const SearchSuggestPanel({
    super.key,
    required this.query,
    required this.suggestions,
    required this.recents,
    required this.onRun,
    required this.onFill,
    required this.onRemoveRecent,
    required this.onClearRecents,
  });

  final String query;
  final List<String> suggestions;
  final List<String> recents;
  final ValueChanged<String> onRun;
  final ValueChanged<String> onFill;
  final ValueChanged<String> onRemoveRecent;
  final VoidCallback onClearRecents;

  /// Recents that still match what is being typed, newest first, de-duplicated
  /// against the remote suggestions.
  List<String> get _matchingRecents {
    final q = query.toLowerCase();
    final seen = suggestions.map((s) => s.toLowerCase()).toSet();
    return recents
        .where((r) => r.toLowerCase().contains(q))
        .where((r) => !seen.contains(r.toLowerCase()))
        .take(3)
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final recents = _matchingRecents;
    final rows = <Widget>[];

    for (final r in recents) {
      rows.add(
        _SuggestionRow(
          text: r,
          query: query,
          leading: OrinIcons.history,
          onTap: () => onRun(r),
          onFill: () => onFill(r),
          onRemove: () => onRemoveRecent(r),
        ),
      );
    }
    for (final s in suggestions) {
      rows.add(
        _SuggestionRow(
          text: s,
          query: query,
          leading: OrinIcons.search,
          onTap: () => onRun(s),
          onFill: () => onFill(s),
        ),
      );
    }

    if (rows.isEmpty) return const SizedBox.shrink();

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child:
            Transform.translate(offset: Offset(0, -6 * (1 - t)), child: child),
      ),
      child: OrinGlass(
        tier: OrinGlassTier.lg,
        radius: OrinRadius.lg,
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 380),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  children: rows,
                ),
              ),
              if (recents.isNotEmpty) ...[
                Divider(height: 1, color: OrinColor.glassEdge),
                GestureDetector(
                  onTap: onClearRecents,
                  behavior: HitTestBehavior.opaque,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                    child: Row(
                      children: [
                        OrinIcon(
                          OrinIcons.trash,
                          size: 14,
                          color: OrinColor.ink3,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          'Clear recent searches',
                          style: OrinType.caption.copyWith(
                            fontSize: 12,
                            color: OrinColor.ink2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SuggestionRow extends StatelessWidget {
  const _SuggestionRow({
    required this.text,
    required this.query,
    required this.leading,
    required this.onTap,
    required this.onFill,
    this.onRemove,
  });

  final String text;
  final String query;
  final String leading;
  final VoidCallback onTap;
  final VoidCallback onFill;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    // Bold the part that matches what was typed — the whole reason a suggestion
    // list is readable at a glance.
    final q = query.toLowerCase();
    final at = q.isEmpty ? -1 : text.toLowerCase().indexOf(q);
    final base = OrinType.body.copyWith(fontSize: 13.5, color: OrinColor.ink);
    final strong = base.copyWith(fontWeight: FontWeight.w700);

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 8, 0),
          child: Row(
            children: [
              OrinIcon(leading, size: 15, color: OrinColor.ink3),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: at < 0
                      ? Text(
                          text,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: base,
                        )
                      : Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: text.substring(0, at),
                                style: base,
                              ),
                              TextSpan(
                                text: text.substring(at, at + query.length),
                                style: strong,
                              ),
                              TextSpan(
                                text: text.substring(at + query.length),
                                style: base,
                              ),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                ),
              ),
              if (onRemove != null)
                _RowButton(
                  icon: OrinIcons.x,
                  tooltip: 'Remove',
                  onTap: onRemove!,
                ),
              _RowButton(
                icon: OrinIcons.back,
                tooltip: 'Put in the search box',
                flip: true,
                onTap: onFill,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The suggestion dropdown.
///
/// YouTube's search box teaches one interaction: type, and a list of finished
/// queries appears under the field, with the matched part highlighted. The first
/// version here replaced the results with a list of plain rows, which meant you
/// lost your results the moment you typed, and there was no way to *fill* a
/// suggestion without running it.
///
/// This panel floats over the results instead of replacing them; each row runs
/// on tap and fills on the ↖ affordance; recents come first with their own
/// remove buttons, because "search again for the thing I searched yesterday" is
/// the most common query of all.

class _RowButton extends StatelessWidget {
  const _RowButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.flip = false,
  });

  final String icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool flip;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Transform.flip(
              flipX: flip,
              child: OrinIcon(icon, size: 14, color: OrinColor.ink3),
            ),
          ),
        ),
      );
}
