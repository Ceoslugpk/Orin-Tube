import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import 'orin_glass.dart';
import 'orin_icon.dart';
import 'orin_icons.dart';
import 'skeleton.dart';
import 'tokens.dart';

/// 16:9 artwork: real thumbnail when the network gives us one, Orin gradient art
/// when it does not (offline, blocked host, or a surface like RSS that has no
/// thumbnail). Duration / live pills float on glass.
class VideoThumb extends StatelessWidget {
  const VideoThumb({
    super.key,
    required this.video,
    this.showDuration = true,
    this.showProgress = true,
    this.radius = OrinRadius.sm,
  });

  final Video video;
  final bool showDuration;
  final bool showProgress;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // One neutral grey, the same for every card: see `Video.art`.
            DecoratedBox(decoration: BoxDecoration(gradient: video.art)),
            if (video.thumbnail.isNotEmpty)
              Image.network(
                video.thumbnail,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                // The wait is a shimmer in the same grey, not a second shade of
                // it. Three different placeholders used to meet on one screen —
                // the gradient here, `SkeletonBox` in the rails, and the black
                // behind them — so a feed arriving looked like three different
                // apps loading.
                loadingBuilder: (context, child, progress) => progress == null
                    ? child
                    : SkeletonBox(radius: radius),
              ),
            // The ring is a motif for artwork that is standing in for a picture
            // that is not coming. Over a thumbnail that is merely late it was
            // decoration on top of the content.
            if (video.thumbnail.isEmpty)
              Positioned(
                left: -30,
                top: -40,
                child: Container(
                  width: 130,
                  height: 130,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: OrinColor.fillStrong, width: 1.2),
                  ),
                ),
              ),
            if (showDuration && (video.duration.isNotEmpty || video.isLive))
              Positioned(
                right: 8,
                bottom: 8,
                child: OrinGlass(
                  tier: OrinGlassTier.sm,
                  radius: 7,
                  sweep: false,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (video.isLive) ...[
                        Container(
                          width: 5,
                          height: 5,
                          decoration: BoxDecoration(
                            color: OrinColor.danger,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 4),
                      ],
                      Text(
                        video.isLive ? 'LIVE' : video.duration,
                        style: OrinType.numeric.copyWith(
                          fontSize: 10.5,
                          color: OrinColor.ink,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (showProgress && video.progress != null)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    bottom: Radius.circular(OrinRadius.sm),
                  ),
                  child: LinearProgressIndicator(
                    value: video.progress!.clamp(0.0, 1.0),
                    minHeight: 3,
                    backgroundColor: OrinColor.fillStrong,
                    valueColor: AlwaysStoppedAnimation(OrinColor.brand1),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class ChannelDot extends StatelessWidget {
  const ChannelDot({
    super.key,
    required this.name,
    this.thumbnail = '',
    this.size = 32,
  });

  final String name;
  final String thumbnail;
  final double size;

  @override
  Widget build(BuildContext context) {
    final letter = name.isEmpty ? '?' : name.characters.first.toUpperCase();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: OrinColor.brandGradient,
        border: Border.all(color: OrinColor.fillStrong),
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: thumbnail.isEmpty
          ? Text(
              letter,
              style: TextStyle(
                fontSize: size * .38,
                fontWeight: FontWeight.w800,
                color: OrinColor.onBrand,
              ),
            )
          : Image.network(
              thumbnail,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Text(
                letter,
                style: TextStyle(
                  fontSize: size * .38,
                  fontWeight: FontWeight.w800,
                  color: OrinColor.onBrand,
                ),
              ),
            ),
    );
  }
}

/// Standard feed row: 16:9 thumb, channel dot, title, meta line, overflow menu.
class VideoCard extends StatelessWidget {
  const VideoCard({
    super.key,
    required this.video,
    this.onTap,
    this.onMenu,
    this.onQueue,
  });

  final Video video;
  final VoidCallback? onTap;
  final VoidCallback? onMenu;

  /// Adds this video to the playback queue without leaving the list.
  final VoidCallback? onQueue;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          VideoThumb(video: video),
          const SizedBox(height: OrinSpace.x3 - 2),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ChannelDot(
                name: video.channel,
                thumbnail: video.resolvedAvatar,
              ),
              const SizedBox(width: OrinSpace.x3 - 2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      video.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: OrinType.body.copyWith(height: 1.34),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [
                        if (video.channel.isNotEmpty) video.channel,
                        if (video.views.isNotEmpty) video.views,
                        if (video.when.isNotEmpty) video.when,
                      ].join('  ·  '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: OrinType.caption.copyWith(fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              if (onQueue != null)
                GestureDetector(
                  key: const Key('queue-button'),
                  onTap: onQueue,
                  behavior: HitTestBehavior.opaque,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: OrinIcon(
                      OrinIcons.plus,
                      size: 17,
                      color: OrinColor.ink3,
                    ),
                  ),
                ),
              if (onMenu != null)
                GestureDetector(
                  onTap: onMenu,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: OrinIcon(
                      OrinIcons.more,
                      size: 18,
                      color: OrinColor.ink3,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// How many cards fit across [width].
///
/// Two rules fight here. Wide enough cards read better — a 1000 px-wide video
/// card is a poster, not a list item — but narrow ones stop being cards at all,
/// so the count is capped by the width a legible card needs (220 dp). Between
/// those bounds the target is one column per 330 dp: 4 across at 1180 px, 2 on
/// a tablet, 1 on a phone. Pure, so it is unit-tested without a widget tree
/// (`test/video_grid_test.dart`).
int videoGridColumns(double width) {
  if (!width.isFinite || width <= 0) return 1;
  final wanted = (width / 330).ceil();
  final thatFit = (width / 220).floor().clamp(1, 5);
  return wanted.clamp(1, thatFit);
}

/// The one place a list of videos becomes a grid.
///
/// Every page used to lay `VideoCard`s out in a single full-width column, which
/// is correct on a phone and absurd on a 1180 px desktop window: one thumbnail
/// filled the entire viewport and the rest of the feed sat below the fold. The
/// card itself was always grid-shaped, so this is a layout change, not a
/// redesign.
///
/// A sliver rather than a box so it can sit inside the pages' existing
/// `CustomScrollView`s, and `SliverLayoutBuilder` for the width because that is
/// the one number the delegate needs and the only place it is known — computed
/// from `MediaQuery` it would have to guess the nav rail and the padding, and
/// it would be wrong the day either changes.
///
/// Height is [mainAxisExtent], not an aspect ratio: the card's text block is a
/// fixed 72 dp, so a ratio would either clip the second title line or leave a
/// gap that grows with the window.
class VideoGrid extends StatelessWidget {
  const VideoGrid({
    super.key,
    required this.videos,
    required this.onTap,
    this.onQueue,
    this.onMenu,
    this.padding = const EdgeInsets.symmetric(horizontal: OrinSpace.x4),
  });

  final List<Video> videos;
  final ValueChanged<Video> onTap;
  final ValueChanged<Video>? onQueue;

  /// The card's overflow action — "remove from Saved", in the Library.
  final ValueChanged<Video>? onMenu;
  final EdgeInsets padding;

  /// Space under the 16:9 thumbnail: 2 title lines, the meta line, the gap.
  ///
  /// Text, so it scales. A fixed 72 dp was correct at 100 % and clipped the title
  /// off the bottom of every card the moment someone raised the system font size
  /// — the "content is lost when text is enlarged" failure of WCAG 1.4.4, and the
  /// one an overflow stripe in debug mode is warning you about.
  static const _metaHeight = 72.0;
  static const _gap = 20.0;

  @override
  Widget build(BuildContext context) {
    final queue = onQueue;
    final menu = onMenu;
    return SliverPadding(
      padding: padding,
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.crossAxisExtent;
          final columns = videoGridColumns(width);
          final cell =
              ((width - _gap * (columns - 1)) / columns).clamp(1.0, width);
          final scale = MediaQuery.textScalerOf(context).scale(1.0);
          // 52 dp of text (two title lines and the meta line) plus a 20 dp gap;
          // the whole block grows linearly with the text scale.
          final meta = 52 * scale.clamp(1.0, 2.2) + (_metaHeight - 52);
          return SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: _gap,
              crossAxisSpacing: _gap,
              mainAxisExtent: cell * 9 / 16 + meta,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, i) {
                final v = videos[i];
                return VideoCard(
                  video: v,
                  onTap: () => onTap(v),
                  onQueue: queue == null ? null : () => queue(v),
                  onMenu: menu == null ? null : () => menu(v),
                );
              },
              childCount: videos.length,
            ),
          );
        },
      ),
    );
  }
}

/// A compact "what plays next" row: thumbnail left, words right.
///
/// The sidebar on a desktop watch page is ~390 dp. A `VideoCard` there renders a
/// 390x219 thumbnail, so the list becomes one item per screen and reads as a
/// second feed. This is the shape that list actually wants: 150 dp of artwork and
/// two lines of text, six of them visible at once.
class UpNextRow extends StatelessWidget {
  const UpNextRow({
    super.key,
    required this.video,
    this.onTap,
    this.onQueue,
  });

  final Video video;
  final VoidCallback? onTap;
  final VoidCallback? onQueue;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 150,
            child: VideoThumb(video: video, radius: 10),
          ),
          const SizedBox(width: OrinSpace.x3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  video.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: OrinType.body.copyWith(fontSize: 12.5, height: 1.3),
                ),
                const SizedBox(height: 3),
                Text(
                  video.channel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: OrinType.caption.copyWith(fontSize: 11),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    if (video.views.isNotEmpty) video.views,
                    if (video.when.isNotEmpty) video.when,
                  ].join('  ·  '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: OrinType.caption.copyWith(
                    fontSize: 10.5,
                    color: OrinColor.ink3,
                  ),
                ),
              ],
            ),
          ),
          if (onQueue != null)
            GestureDetector(
              onTap: onQueue,
              behavior: HitTestBehavior.opaque,
              child: Padding(
                padding: const EdgeInsets.only(left: 6, top: 2),
                child: OrinIcon(
                  OrinIcons.plus,
                  size: 16,
                  color: OrinColor.ink3,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Wide card used by the Continue-watching rail: 268 dp, thumbnail on top.
class ContinueCard extends StatelessWidget {
  const ContinueCard({super.key, required this.video, this.onTap});

  final Video video;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: 264,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            VideoThumb(video: video),
            const SizedBox(height: OrinSpace.x2 + 2),
            Text(
              video.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: OrinType.body.copyWith(fontSize: 13.5, height: 1.3),
            ),
            const SizedBox(height: 3),
            Text(
              video.channel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: OrinType.caption.copyWith(fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.action, this.onAction});

  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OrinSpace.x4,
        OrinSpace.x5,
        OrinSpace.x4,
        OrinSpace.x3,
      ),
      child: Row(
        children: [
          Expanded(child: Text(title, style: OrinType.headline)),
          if (action != null)
            GestureDetector(
              onTap: onAction,
              child: Row(
                children: [
                  Text(action!, style: OrinType.caption),
                  OrinIcon(
                    OrinIcons.chevR,
                    size: 12,
                    color: OrinColor.ink3,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.action,
    this.onAction,
  });

  final String icon;
  final String title;
  final String body;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: OrinSpace.x6,
        vertical: OrinSpace.x8,
      ),
      child: Column(
        children: [
          OrinGlass(
            tier: OrinGlassTier.md,
            radius: OrinRadius.md,
            padding: const EdgeInsets.all(14),
            child: OrinIcon(icon, size: 26, color: OrinColor.brand1),
          ),
          const SizedBox(height: OrinSpace.x4),
          Text(title, style: OrinType.title, textAlign: TextAlign.center),
          const SizedBox(height: OrinSpace.x2),
          Text(
            body,
            style: OrinType.caption.copyWith(height: 1.5),
            textAlign: TextAlign.center,
          ),
          if (action != null) ...[
            const SizedBox(height: OrinSpace.x5),
            GestureDetector(
              onTap: onAction,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                decoration: BoxDecoration(
                  gradient: OrinColor.brandGradient,
                  borderRadius: BorderRadius.circular(OrinRadius.pill),
                ),
                child: Text(
                  action!,
                  style: OrinType.caption.copyWith(
                    color: OrinColor.onBrand,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class ErrorState extends StatelessWidget {
  const ErrorState({
    super.key,
    required this.message,
    this.onRetry,
    this.detail,
  });

  final String message;
  final String? detail;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return EmptyState(
      icon: OrinIcons.info,
      title: message,
      body: detail ??
          'The extractor could not reach YouTube. Check the connection and try again.',
      action: onRetry == null ? null : 'Try again',
      onAction: onRetry,
    );
  }
}
