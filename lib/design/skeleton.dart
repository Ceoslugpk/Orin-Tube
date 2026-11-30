import 'package:material_ui/material_ui.dart';

import 'media_widgets.dart' show videoGridColumns;
import 'tokens.dart';

/// Skeleton loading, everywhere.
///
/// The rule this file exists to enforce: **a loading screen should already be
/// the shape of what is coming.** A spinner tells you to wait; a skeleton tells
/// you what you are waiting for, and — because it occupies the same space the
/// content will — stops the page from jumping when the content lands. Every list
/// in the app that fetches shows one of these instead of a spinner.
///
/// All the pieces share one shimmer ticker through [SkeletonGroup], so a page
/// with twenty placeholders runs one animation, not twenty. Reduce-motion turns
/// the sweep into a flat fill: the placeholders stay, the movement goes.
/// One shared ticker for every placeholder beneath it.
///
/// Optional on purpose: a skeleton outside a group falls back to its own
/// controller, so a card can be dropped anywhere without ceremony.
class SkeletonGroup extends StatefulWidget {
  const SkeletonGroup({super.key, required this.child});

  final Widget child;

  @override
  State<SkeletonGroup> createState() => _SkeletonGroupState();
}

class _SkeletonGroupState extends State<SkeletonGroup>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1350),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _SkeletonTicker(animation: _controller, child: widget.child);
}

class _SkeletonTicker extends InheritedNotifier<Animation<double>> {
  const _SkeletonTicker({
    required Animation<double> animation,
    required super.child,
  }) : super(notifier: animation);

  static Animation<double>? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SkeletonTicker>()?.notifier;
}

/// A single shimmering rectangle.
class SkeletonBox extends StatefulWidget {
  const SkeletonBox({
    super.key,
    this.width,
    this.height,
    this.radius = OrinRadius.sm,
    this.shape = BoxShape.rectangle,
  });

  final double? width;
  final double? height;
  final double radius;
  final BoxShape shape;

  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox>
    with SingleTickerProviderStateMixin {
  AnimationController? _own;
  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (_SkeletonTicker.maybeOf(context) == null && !_reduceMotion) {
      _own ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1350),
      )..repeat();
    }
  }

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final child = _base();
    final shared = _SkeletonTicker.maybeOf(context);
    final animation = shared ?? _own;
    if (animation == null || _reduceMotion) return child;
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) => _sweep(child, animation.value),
    );
  }

  Widget _base() => Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: OrinColor.fillMid,
          borderRadius: widget.shape == BoxShape.circle
              ? null
              : BorderRadius.circular(widget.radius),
          shape: widget.shape,
        ),
      );

  /// A band of lighter fill travelling left to right, drawn on top of the box.
  Widget _sweep(Widget child, double t) => Stack(
        fit: StackFit.passthrough,
        children: [
          child,
          Positioned.fill(
            child: ClipRRect(
              borderRadius: widget.shape == BoxShape.circle
                  ? BorderRadius.circular(999)
                  : BorderRadius.circular(widget.radius),
              child: FractionallySizedBox(
                alignment: Alignment(-1 + t * 2.4, 0),
                widthFactor: .45,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        OrinColor.fillMid.withValues(alpha: 0),
                        OrinColor.fillStrong.withValues(alpha: .55),
                        OrinColor.fillMid.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
}

/// A text line placeholder: full width by default, thinner for a second line.
class SkeletonLine extends StatelessWidget {
  const SkeletonLine({
    super.key,
    this.widthFactor = 1,
    this.height = 11,
    this.radius = 5,
  });

  final double widthFactor;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
        alignment: Alignment.centerLeft,
        widthFactor: widthFactor,
        child: SkeletonBox(height: height, radius: radius),
      );
}

/// The shape of one video row (thumbnail + title + meta).
class SkeletonVideoCard extends StatelessWidget {
  const SkeletonVideoCard({super.key, this.width});

  /// Fixed width for a horizontal rail; null means fill the parent.
  final double? width;

  @override
  Widget build(BuildContext context) {
    final card = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AspectRatio(
          aspectRatio: 16 / 9,
          child: SkeletonBox(width: width, radius: OrinRadius.sm),
        ),
        const SizedBox(height: OrinSpace.x3),
        const SkeletonLine(widthFactor: .92, height: 12),
        const SizedBox(height: 7),
        const SkeletonLine(widthFactor: .58, height: 10),
        const SizedBox(height: 6),
        const SkeletonLine(widthFactor: .34, height: 9),
      ],
    );
    return width == null ? card : SizedBox(width: width, child: card);
  }
}

/// [count] video cards stacked vertically, with the padding the real list uses.
class SkeletonVideoList extends StatelessWidget {
  const SkeletonVideoList({
    super.key,
    this.count = 4,
    this.padding = const EdgeInsets.fromLTRB(
      OrinSpace.x4,
      OrinSpace.x4,
      OrinSpace.x4,
      0,
    ),
  });

  final int count;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => SkeletonGroup(
        child: Padding(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < count; i++) ...[
                if (i > 0) const SizedBox(height: OrinSpace.x5),
                const SkeletonVideoCard(),
              ],
            ],
          ),
        ),
      );
}

/// A horizontal rail of cards — the shape of Home's "Continue watching" row.
class SkeletonRail extends StatelessWidget {
  const SkeletonRail({
    super.key,
    this.count = 3,
    this.cardWidth = 208,
    this.height,
  });

  final int count;
  final double cardWidth;
  final double? height;

  @override
  Widget build(BuildContext context) => SkeletonGroup(
        child: SizedBox(
          height: height ?? cardWidth * 9 / 16 + 74,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: OrinSpace.x4),
            itemCount: count,
            separatorBuilder: (_, __) => const SizedBox(width: OrinSpace.x3),
            itemBuilder: (_, __) => SkeletonVideoCard(width: cardWidth),
          ),
        ),
      );
}

/// A sliver wrapper so a skeleton can sit inside a `CustomScrollView`.
class SliverSkeletonList extends StatelessWidget {
  const SliverSkeletonList({super.key, this.count = 4});

  final int count;

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
        child: SkeletonVideoList(count: count),
      );
}

/// A grid of card-shaped placeholders that mirrors [VideoGrid] exactly.
///
/// The old loading state was one full-width box, which on a 1180 px window is a
/// 664 px tall rectangle — a giant grey slab that says "something is loading"
/// and nothing else. A placeholder should be the size of the thing it stands in
/// for, so the grid arrives where the grey was: same column count, same cell
/// extent, same gaps.
class SliverSkeletonGrid extends StatelessWidget {
  const SliverSkeletonGrid({
    super.key,
    this.count = 8,
    this.topPadding = 0,
  });

  final int count;

  /// Extra space above the grid, for pages that draw a chip row first.
  final double topPadding;

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(
        OrinSpace.x4,
        OrinSpace.x2 + topPadding,
        OrinSpace.x4,
        0,
      ),
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.crossAxisExtent;
          final columns = videoGridColumns(width);
          const gap = 20.0;
          final cell =
              ((width - gap * (columns - 1)) / columns).clamp(1.0, width);
          return SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: gap,
              crossAxisSpacing: gap,
              // 16:9 art + the two title lines and the meta line, exactly as
              // VideoGrid sizes a real card.
              mainAxisExtent: cell * 9 / 16 + 72,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, i) => const SkeletonVideoCard(),
              childCount: count,
            ),
          );
        },
      ),
    );
  }
}

/// The chip row every feed starts with, as a sliver, with the gap the old one
/// did not have.
///
/// The bug it fixes: a 38–40 dp chip strip sat directly on top of the cards with
/// no space between them, so the first row of thumbnails appeared to be glued to
/// the filter pills. It now owns its height *and* the space underneath it.
class SliverChipStrip extends StatelessWidget {
  const SliverChipStrip({
    super.key,
    required this.children,
    this.gapBelow = OrinSpace.x3,
    this.padding = const EdgeInsets.symmetric(horizontal: OrinSpace.x4),
  });

  final List<Widget> children;
  final double gapBelow;
  final EdgeInsets padding;

  /// 46 dp: a 30 dp pill has 8 dp of breathing room above and below, which is
  /// what makes the strip read as its own band instead of a sticker on the grid.
  static const height = 46.0;

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.only(bottom: gapBelow),
          child: SizedBox(
            height: height,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: padding,
              physics: const BouncingScrollPhysics(),
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) const SizedBox(width: OrinSpace.x2),
                  Center(child: children[i]),
                ],
              ],
            ),
          ),
        ),
      );
}

/// A channel header: avatar, name, stats, then a row of videos.
class SkeletonChannelHeader extends StatelessWidget {
  const SkeletonChannelHeader({super.key});

  @override
  Widget build(BuildContext context) => const SkeletonGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                OrinSpace.x4,
                OrinSpace.x4,
                OrinSpace.x4,
                OrinSpace.x4,
              ),
              child: Row(
                children: [
                  SkeletonBox(width: 66, height: 66, shape: BoxShape.circle),
                  SizedBox(width: OrinSpace.x3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SkeletonLine(widthFactor: .55, height: 15),
                        SizedBox(height: 8),
                        SkeletonLine(widthFactor: .35, height: 10),
                        SizedBox(height: 6),
                        SkeletonLine(widthFactor: .25, height: 10),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            SkeletonVideoList(count: 3),
          ],
        ),
      );
}

/// The watch page before the player exists: a 16:9 block, the title, the meta
/// row, then the related rail. The same silhouette the loaded page has.
class SkeletonWatchPage extends StatelessWidget {
  const SkeletonWatchPage({super.key});

  @override
  Widget build(BuildContext context) => const SkeletonGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(aspectRatio: 16 / 9, child: SkeletonBox(radius: 0)),
            Padding(
              padding: EdgeInsets.fromLTRB(
                OrinSpace.x4,
                OrinSpace.x4,
                OrinSpace.x4,
                0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonLine(widthFactor: .88, height: 15),
                  SizedBox(height: 9),
                  SkeletonLine(widthFactor: .62, height: 12),
                  SizedBox(height: 14),
                  SkeletonLine(widthFactor: .4, height: 10),
                ],
              ),
            ),
            SizedBox(height: OrinSpace.x5),
            SkeletonVideoList(count: 3),
          ],
        ),
      );
}

/// Comment rows: a small circle and two lines each.
class SkeletonComments extends StatelessWidget {
  const SkeletonComments({super.key, this.count = 5});

  final int count;

  @override
  Widget build(BuildContext context) => SkeletonGroup(
        child: Column(
          children: [
            for (var i = 0; i < count; i++)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: OrinSpace.x4,
                  vertical: OrinSpace.x3,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SkeletonBox(
                      width: 30,
                      height: 30,
                      shape: BoxShape.circle,
                    ),
                    const SizedBox(width: OrinSpace.x3),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SkeletonLine(
                            widthFactor: .28 + (i % 3) * .08,
                            height: 10,
                          ),
                          const SizedBox(height: 8),
                          SkeletonLine(
                            widthFactor: .78 + (i % 2) * .12,
                            height: 10,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );
}

/// Library-style rows: thumbnail on the left, two lines beside it.
class SkeletonHistoryList extends StatelessWidget {
  const SkeletonHistoryList({super.key, this.count = 6});

  final int count;

  @override
  Widget build(BuildContext context) => SkeletonGroup(
        child: Column(
          children: [
            for (var i = 0; i < count; i++)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: OrinSpace.x4,
                  vertical: OrinSpace.x2,
                ),
                child: Row(
                  children: [
                    const SkeletonBox(
                      width: 132,
                      height: 74,
                      radius: OrinRadius.sm,
                    ),
                    const SizedBox(width: OrinSpace.x3),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SkeletonLine(widthFactor: .9, height: 11),
                          const SizedBox(height: 7),
                          SkeletonLine(
                            widthFactor: .45 - (i % 2) * .1,
                            height: 9,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );
}
