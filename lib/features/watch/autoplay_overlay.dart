import 'package:material_ui/material_ui.dart';

import '../../design/orin_glass.dart';
import '../../design/orin_icon.dart';
import '../../design/orin_icons.dart';
import '../../design/tokens.dart';

/// "Up next in 5…" — what happens when the video you were watching ends.
///
/// Autoplay *without* a warning is the most complained-about behaviour in every
/// video app: the next video starts before the credits finish and the only way
/// to stop it is to leave the room. This card turns the same behaviour into
/// something you can veto.
///
/// The first version of it was a 340 px box in the dead centre of the picture,
/// which is the worst possible place to put anything: it covers the frame you
/// are still looking at, it is too small to show what is coming, and centring it
/// makes it read as a modal error rather than a suggestion. This one is a
/// *bottom-right card*, the place every video player puts "what plays next" —
/// out of the way of the picture, next to the control bar it belongs with, and
/// carrying the thumbnail so you can decide without reading.
class AutoplayOverlay extends StatelessWidget {
  const AutoplayOverlay({
    super.key,
    required this.title,
    required this.secondsLeft,
    required this.totalSeconds,
    required this.onPlayNow,
    required this.onCancel,
    this.channel = '',
    this.thumbnail = '',
    this.nextUpCount = 0,
    this.width = 0,
  });

  final String title;
  final String channel;
  final String thumbnail;
  final int secondsLeft;
  final int totalSeconds;
  final VoidCallback onPlayNow;
  final VoidCallback onCancel;

  /// How many more queued items follow this one; `0` hides the badge.
  final int nextUpCount;

  /// Width of the player box, so the card can sit on the smaller side of a
  /// narrow window instead of hanging off the edge.
  final double width;

  @override
  Widget build(BuildContext context) {
    final total = totalSeconds <= 0 ? 1 : totalSeconds;
    final left = secondsLeft.clamp(0, total);
    final compact = width > 0 && width < 520;

    final card = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: compact ? 300 : 380),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        builder: (context, t, child) => Opacity(
          opacity: t,
          // Rise into place rather than fade in: motion is what says "this
          // arrived", and it costs one transform.
          child: Transform.translate(
            offset: Offset(0, 12 * (1 - t)),
            child: child,
          ),
        ),
        child: OrinGlass(
          tier: OrinGlassTier.lg,
          radius: OrinRadius.md,
          padding: EdgeInsets.zero,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The countdown as a line across the top edge: it is the card's
              // own progress, and it does not need a number to be understood.
              ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(OrinRadius.md),
                ),
                child: SizedBox(
                  height: 2,
                  child: LinearProgressIndicator(
                    value: left / total,
                    backgroundColor: const Color(0x1FFFFFFF),
                    valueColor: AlwaysStoppedAnimation<Color>(OrinColor.brand1),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (thumbnail.isNotEmpty && !compact) ...[
                      _Thumbnail(url: thumbnail),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Text(
                                'UP NEXT IN $left',
                                style: OrinType.caption.copyWith(
                                  fontSize: 10.5,
                                  letterSpacing: 1.2,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white.withValues(alpha: .72),
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              if (nextUpCount > 0) ...[
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    '· ${nextUpCount + 1} in queue',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: OrinType.caption.copyWith(
                                      fontSize: 10.5,
                                      color: OrinColor.brand2,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 5),
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: OrinType.body.copyWith(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              height: 1.3,
                              color: Colors.white,
                            ),
                          ),
                          if (channel.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(
                              channel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: OrinType.caption.copyWith(
                                fontSize: 11.5,
                                color: Colors.white.withValues(alpha: .6),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Row(
                  children: [
                    _CardButton(
                      label: 'Play now',
                      icon: OrinIcons.play,
                      onTap: onPlayNow,
                      primary: true,
                    ),
                    const SizedBox(width: OrinSpace.x2),
                    _CardButton(
                      label: 'Stay on this video',
                      icon: OrinIcons.x,
                      onTap: onCancel,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return Stack(
      children: [
        const Positioned.fill(
          child: IgnorePointer(
            // A scrim that only darkens the bottom third: the picture above it
            // stays readable, which is the whole point of a 5-second warning.
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x00000000),
                    Color(0x55000000),
                    Color(0xA6000000),
                  ],
                  stops: [.45, .8, 1],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: OrinSpace.x3,
          right: OrinSpace.x3,
          bottom: OrinSpace.x3,
          child: Align(alignment: Alignment.bottomRight, child: card),
        ),
      ],
    );
  }
}

/// The next video's own thumbnail, dimmed, with the seconds left over it — the
/// same trick the card in your hand needs to answer "what is this?" instantly.
class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(OrinRadius.sm),
        child: SizedBox(
          width: 104,
          height: 59,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => ColoredBox(color: OrinColor.bg2),
              ),
              const DecoratedBox(
                decoration: BoxDecoration(color: Color(0x33000000)),
              ),
              Center(
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.black.withValues(alpha: .55),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: .35),
                    ),
                  ),
                  child: const OrinIcon(
                    OrinIcons.play,
                    size: 14,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
}

class _CardButton extends StatelessWidget {
  const _CardButton({
    required this.label,
    required this.icon,
    required this.onTap,
    this.primary = false,
  });

  final String label;

  /// An [OrinIcons] asset path — the app draws its own glyphs, not Material's.
  final String icon;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) => Expanded(
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              gradient: primary ? OrinColor.brandGradient : null,
              color: primary ? null : const Color(0x24FFFFFF),
              borderRadius: BorderRadius.circular(OrinRadius.pill),
              border:
                  primary ? null : Border.all(color: const Color(0x1FFFFFFF)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                OrinIcon(
                  icon,
                  size: 15,
                  color: primary
                      ? OrinColor.onBrand
                      : Colors.white.withValues(alpha: .85),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: OrinType.caption.copyWith(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: primary ? OrinColor.onBrand : Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}
