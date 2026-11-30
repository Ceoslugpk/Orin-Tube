import 'package:material_ui/material_ui.dart';

import '../../design/orin_glass.dart';
import '../../design/orin_icon.dart';
import '../../design/orin_icons.dart';
import '../../design/tokens.dart';

/// One choice in a [PlayerMenuCard].
class PlayerMenuItem<T> {
  const PlayerMenuItem({
    required this.label,
    required this.value,
    this.detail,
    this.selected = false,
  });

  /// What the row says. Short: "Auto", "1.5×", "1080p".
  final String label;

  /// What picking it means to the caller. A resolution, a rate, an id — the
  /// card never interprets it.
  final T value;

  /// A second, quieter line: the cost of the choice ("≈ 40 MB") or why it is
  /// there ("applies to this video only").
  final String? detail;

  /// Whether this is the current choice. Exactly one row is ticked when the
  /// setting has a value; none when it does not.
  final bool selected;
}

/// The player's own card: a titled list of choices with a tick on the current
/// one.
///
/// A plain widget rather than an overlay entry, so it can be pumped on its own
/// in a test and reused in a sheet, a popover or a side panel. Every player
/// menu in the app is one of these — quality, captions, speed, chapters,
/// repeat, fit — which is what keeps them looking and behaving the same.
class PlayerMenuCard<T> extends StatelessWidget {
  const PlayerMenuCard({
    super.key,
    required this.title,
    required this.items,
    required this.onPick,
    this.note,
    this.maxHeight = 320,
    this.width,
  });

  /// Rendered in the small caps the rest of the app uses for labels.
  final String title;

  final List<PlayerMenuItem<T>> items;

  /// Called with the picked row's value. The card does not close itself: the
  /// caller owns the pop, because a pick sometimes has to open the next card.
  final ValueChanged<T> onPick;

  /// One line under the title explaining the menu as a whole.
  final String? note;

  /// How tall the list may get before it scrolls. A forty-chapter list must not
  /// push the sheet past the window; it scrolls instead, and only the rows in
  /// view are built.
  final double maxHeight;

  final double? width;

  @override
  Widget build(BuildContext context) {
    final rows = items.length;
    // One row is 56 dp: label line plus the detail line. The list is only
    // constrained when it would otherwise run past [maxHeight]; a short menu
    // sizes to its contents so the card does not look like an empty box.
    final contentHeight = rows * 56.0 + (note == null ? 0 : 34) + 44;
    return OrinGlass(
      tier: OrinGlassTier.md,
      radius: OrinRadius.md,
      padding: const EdgeInsets.fromLTRB(
        OrinSpace.x4,
        OrinSpace.x3,
        OrinSpace.x4,
        OrinSpace.x3,
      ),
      child: SizedBox(
        width: width,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: contentHeight > maxHeight ? maxHeight : contentHeight,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(
                  left: OrinSpace.x1,
                  bottom: OrinSpace.x1,
                ),
                child: Text(
                  title.toUpperCase(),
                  style: OrinType.caption.copyWith(
                    fontSize: 10.5,
                    letterSpacing: 1.1,
                    color: OrinColor.ink3,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (note != null)
                Padding(
                  padding: const EdgeInsets.only(
                    left: OrinSpace.x1,
                    bottom: OrinSpace.x2,
                  ),
                  child: Text(
                    note!,
                    style: OrinType.caption.copyWith(
                      fontSize: 11,
                      height: 1.35,
                      color: OrinColor.ink3,
                    ),
                  ),
                ),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  itemCount: items.length,
                  itemBuilder: (context, i) {
                    final item = items[i];
                    return _Row<T>(
                      item: item,
                      onTap: () => onPick(item.value),
                      last: i == items.length - 1,
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Row<T> extends StatelessWidget {
  const _Row({required this.item, required this.onTap, required this.last});

  final PlayerMenuItem<T> item;
  final VoidCallback onTap;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final colour = item.selected ? OrinColor.brand1 : OrinColor.ink;
    return Semantics(
      button: true,
      selected: item.selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(
            horizontal: OrinSpace.x1,
            vertical: OrinSpace.x2,
          ),
          decoration: BoxDecoration(
            border: last
                ? null
                : Border(
                    bottom: BorderSide(color: OrinColor.glassEdge),
                  ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: OrinType.body.copyWith(
                        fontSize: 13.5,
                        color: colour,
                        fontWeight:
                            item.selected ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                    if (item.detail != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          item.detail!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: OrinType.caption.copyWith(
                            fontSize: 11,
                            color: OrinColor.ink3,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (item.selected)
                Padding(
                  padding: const EdgeInsets.only(left: OrinSpace.x2),
                  child: OrinIcon(
                    OrinIcons.check,
                    size: 16,
                    color: OrinColor.brand1,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
