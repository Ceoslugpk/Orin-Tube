import 'package:material_ui/material_ui.dart';

import '../../design/orin_glass.dart';
import '../../design/tokens.dart';

/// "Playing in 5…" — the little card that gives you a chance to stop autoplay.
///
/// It exists because autoplay *without* a countdown is the single most
/// complained-about behaviour in every video app: the next video starts before
/// the credits finish and the only way to stop it is to leave the room. Five
/// seconds of visible warning turns the same behaviour into something you can
/// veto, and the countdown is drawn as a shrinking bar so it reads at a glance
/// without counting numbers.
class AutoplayOverlay extends StatelessWidget {
  const AutoplayOverlay({
    super.key,
    required this.title,
    required this.secondsLeft,
    required this.totalSeconds,
    required this.onPlayNow,
    required this.onCancel,
    this.channel = '',
  });

  final String title;
  final String channel;
  final int secondsLeft;
  final int totalSeconds;
  final VoidCallback onPlayNow;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final total = totalSeconds <= 0 ? 1 : totalSeconds;
    final left = secondsLeft.clamp(0, total);
    return Positioned.fill(
      child: ColoredBox(
        color: const Color(0xB3000000),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: OrinGlass(
              tier: OrinGlassTier.md,
              radius: OrinRadius.md,
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Up next in $left',
                    style: OrinType.caption.copyWith(
                      fontSize: 11,
                      color: OrinColor.ink2,
                      letterSpacing: .4,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: OrinType.body.copyWith(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      height: 1.3,
                    ),
                  ),
                  if (channel.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      channel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: OrinType.caption.copyWith(fontSize: 11),
                    ),
                  ],
                  const SizedBox(height: 10),
                  // The time left, as a bar rather than a spinner: motion is
                  // cheap to read and survives a paused ticker.
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: left / total,
                      minHeight: 3,
                      backgroundColor: OrinColor.fillStrong,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        OrinColor.brand1,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      _Pill(
                        label: 'Stay here',
                        onTap: onCancel,
                        primary: false,
                      ),
                      const SizedBox(width: OrinSpace.x2),
                      _Pill(
                        label: 'Play now',
                        onTap: onPlayNow,
                        primary: true,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.label,
    required this.onTap,
    required this.primary,
  });

  final String label;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            gradient: primary ? OrinColor.brandGradient : null,
            color: primary ? null : OrinColor.fillStrong,
            borderRadius: BorderRadius.circular(OrinRadius.pill),
          ),
          child: Text(
            label,
            style: OrinType.caption.copyWith(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: primary ? OrinColor.onBrand : OrinColor.ink,
            ),
          ),
        ),
      );
}
