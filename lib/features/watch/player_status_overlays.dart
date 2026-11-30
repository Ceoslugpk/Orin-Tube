import 'package:material_ui/material_ui.dart';

import '../../design/orin_icon.dart';
import '../../design/orin_icons.dart';
import '../../design/orin_glass.dart';
import '../../design/tokens.dart';

/// The spinner over the picture while the player waits for data.
///
/// Two states, two sentences. "Buffering" is the player asking for more; "Still
/// loading" is the honest one for a stall, where the download has run out — the
/// case where a bare spinner looks like a frozen app. Both are quiet, centred,
/// and sit above the picture rather than replacing it, so a video that resumes
/// does not flash.
class BufferingBadge extends StatelessWidget {
  const BufferingBadge({super.key, required this.stalled});

  /// True when nothing is downloaded ahead of the playhead: the download ran
  /// out rather than merely being slow.
  final bool stalled;

  @override
  Widget build(BuildContext context) => OrinGlass(
        key: const ValueKey('buffering-badge'),
        tier: OrinGlassTier.sm,
        radius: OrinRadius.pill,
        sweep: false,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 1.8,
                color: OrinColor.ink,
              ),
            ),
            const SizedBox(width: 9),
            Text(
              stalled ? 'Still loading' : 'Buffering',
              style: OrinType.caption.copyWith(
                fontSize: 11.5,
                color: OrinColor.ink,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );
}

/// The touch lock's only control.
///
/// A locked picture is a picture you can put in a pocket, or hand to a child, or
/// scrub a pan with — so the lock has to be visible enough to be undoable and
/// small enough not to be the thing you were hiding. It stays on screen: an
/// invisible lock is a broken player.
class LockPill extends StatelessWidget {
  const LockPill({super.key, required this.onUnlock});

  final VoidCallback? onUnlock;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'Unlock the player',
        child: GestureDetector(
          key: const ValueKey('lock-pill'),
          behavior: HitTestBehavior.opaque,
          onTap: onUnlock,
          child: OrinGlass(
            tier: OrinGlassTier.sm,
            radius: OrinRadius.pill,
            sweep: false,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                OrinIcon(OrinIcons.lock, size: 13, color: OrinColor.ink2),
                const SizedBox(width: 6),
                Text(
                  'Locked',
                  style: OrinType.caption.copyWith(
                    fontSize: 11,
                    color: OrinColor.ink2,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}
