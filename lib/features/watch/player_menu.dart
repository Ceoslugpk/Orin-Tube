import 'package:material_ui/material_ui.dart';

import '../../design/orin_glass.dart';
import '../../design/orin_icon.dart';
import '../../design/orin_icons.dart';
import '../../design/tokens.dart';

/// One row in a player menu.
class PlayerMenuItem<T> {
  const PlayerMenuItem({
    required this.label,
    required this.value,
    this.detail,
    this.selected = false,
    this.icon,
  });

  final String label;
  final T value;

  /// A second line — the reason to pick this one ("≈ 240 MB", "Auto-generated").
  final String? detail;
  final bool selected;

  /// An [OrinIcons] asset path, for rows that act rather than choose.
  final String? icon;
}

/// Where a player pop-up goes, given the button that opened it.
///
/// Pulled out of `watch_page` so the rule can be asserted instead of eyeballed.
/// The card is anchored by its **bottom** edge, a few pixels above the anchor's
/// top, so it always opens upwards: the control bar sits at the bottom of the
/// picture, and a card that grows downwards runs into the scrub bar or off the
/// window. If there is not enough room above, the card gets shorter and scrolls
/// rather than flipping direction — one button that opens in whichever
/// direction an estimate guessed was the old bug.
@immutable
class PlayerMenuPlacement {
  const PlayerMenuPlacement({
    required this.left,
    required this.bottom,
    required this.width,
    required this.maxHeight,
  });

  /// Offset of the card's left edge inside the host box.
  final double left;

  /// Distance from the host's bottom edge to the card's bottom edge. Positive
  /// means the card ends above the bottom of the host — i.e. it points up.
  final double bottom;

  final double width;

  /// The tallest the card may be. It scrolls past this.
  final double maxHeight;

  @override
  String toString() => 'PlayerMenuPlacement(left: $left, bottom: $bottom, '
      'width: $width, maxHeight: $maxHeight)';
}

/// The placement for a pop-up above [anchor] inside a [host]-sized box.
PlayerMenuPlacement placePlayerMenu({
  required Rect anchor,
  required Size host,
  double preferredWidth = 264,
  double gap = 8,
  double margin = 8,
}) {
  final usable = (host.width - margin * 2).clamp(0.0, host.width);
  final width = preferredWidth.clamp(0.0, usable);
  final left = (anchor.center.dx - width / 2)
      .clamp(margin, (host.width - width - margin).clamp(margin, host.width));
  // The bottom edge mirrors the anchor's top edge, so the card's bottom sits
  // [gap] px above the button: growing up, never down.
  final bottom = (host.height - anchor.top + gap).clamp(0.0, host.height);
  // Everything above the card's bottom edge, less the gap. Never negative, and
  // never more than the room that actually exists.
  final room = (host.height - bottom - margin).clamp(80.0, 560.0);
  return PlayerMenuPlacement(
    left: left,
    bottom: bottom,
    width: width,
    maxHeight: room,
  );
}

/// The player's question-and-answer card: speed, subtitles, sleep, chapters,
/// quality.
///
/// The player used to answer every one of those with a modal bottom sheet — a
/// scrim over the entire window, a panel that slid up over the picture you were
/// still watching, and a tap on the scrim to dismiss. Choosing 1.25× should not
/// black out the video.
///
/// This is the other shape, the one every player actually uses: a ~260 px card
/// a few pixels above the button that opened it, the current value ticked,
/// dismissed by Escape or a tap anywhere else. It is a widget, not an overlay
/// entry: an `OverlayEntry` inserted from this route laid out and then painted
/// nothing on the release build (see Agent.md), and a card that belongs to the
/// page has no such question to answer.
class PlayerMenuCard<T> extends StatelessWidget {
  const PlayerMenuCard({
    super.key,
    required this.title,
    required this.items,
    required this.onPick,
    this.note,
    this.width = 264,
    this.maxHeight = 520,
  });

  final String title;
  final String? note;
  final List<PlayerMenuItem<T>> items;
  final ValueChanged<T> onPick;
  final double width;

  /// The tallest the card may be. The player's menus always open upwards, so this
  /// is the space between the control bar and the top of the picture — a 12-item
  /// chapter list on a short window shrinks and scrolls rather than sliding off
  /// the top, which is what "the menu opens the wrong way" looks like.
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      // The card is the same material as every other pop-up (round 20): glass,
      // `md` tier because it sits over live video and a bigger blur there costs
      // frames without adding legibility. It used to be a flat `bg2` slab, which
      // next to the glass header read as a different app.
      child: OrinGlass(
        tier: OrinGlassTier.md,
        radius: OrinRadius.md,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
              child: Text(
                title.toUpperCase(),
                style: OrinType.caption.copyWith(
                  fontSize: 10,
                  letterSpacing: 1.1,
                  fontWeight: FontWeight.w700,
                  color: OrinColor.ink3,
                ),
              ),
            ),
            // The card is anchored by its bottom edge, so the incoming height
            // constraint is unbounded: the list is capped and scrolls rather
            // than using Flexible, which measured zero and drew nothing.
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: (maxHeight - 96).clamp(96.0, 320.0),
              ),
              child: ListView(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                physics: const ClampingScrollPhysics(),
                children: [
                  for (final item in items)
                    _MenuRow(
                      label: item.label,
                      detail: item.detail,
                      selected: item.selected,
                      icon: item.icon,
                      onTap: () => onPick(item.value),
                    ),
                ],
              ),
            ),
            if (note != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                child: Text(
                  note!,
                  style: OrinType.caption.copyWith(
                    fontSize: 10.5,
                    height: 1.35,
                    color: OrinColor.ink3,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MenuRow extends StatefulWidget {
  const _MenuRow({
    required this.label,
    required this.selected,
    required this.onTap,
    this.detail,
    this.icon,
  });

  final String label;
  final String? detail;
  final bool selected;
  final String? icon;
  final VoidCallback onTap;

  @override
  State<_MenuRow> createState() => _MenuRowState();
}

class _MenuRowState extends State<_MenuRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: OrinMotion.fast,
          curve: OrinMotion.out,
          margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: _hover
                ? OrinColor.fillSoft
                : (widget.selected
                    ? OrinColor.brand1.withValues(alpha: .12)
                    : Colors.transparent),
            borderRadius: BorderRadius.circular(OrinRadius.sm),
          ),
          child: Row(
            children: [
              if (widget.icon != null) ...[
                OrinIcon(
                  widget.icon!,
                  size: 15,
                  color: widget.selected ? OrinColor.brand1 : OrinColor.ink2,
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: OrinType.body.copyWith(
                        fontSize: 12.5,
                        fontWeight:
                            widget.selected ? FontWeight.w700 : FontWeight.w500,
                        color:
                            widget.selected ? OrinColor.brand1 : OrinColor.ink,
                      ),
                    ),
                    if (widget.detail != null && widget.detail!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Text(
                          widget.detail!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: OrinType.caption.copyWith(
                            fontSize: 10.5,
                            color: OrinColor.ink3,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (widget.selected) ...[
                const SizedBox(width: 8),
                OrinIcon(
                  OrinIcons.check,
                  size: 14,
                  color: OrinColor.brand1,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
