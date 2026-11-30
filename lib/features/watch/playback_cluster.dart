import 'package:material_ui/material_ui.dart';

import '../../design/orin_icons.dart';
import '../../design/tokens.dart';
import 'player_chrome_button.dart';

/// Previous / play-pause / next, in the middle of the picture.
///
/// Every phone player has this cluster, and for a reason: it is the one set of
/// targets a thumb finds without looking, so play-pause is the biggest and its
/// neighbours are a fixed step away rather than wherever the row happens to
/// land. The neighbours stay drawn when the queue has nothing next or previous
/// — dimmed instead of gone, so the row does not shift under a thumb as the
/// queue changes.
class PlaybackCluster extends StatelessWidget {
  const PlaybackCluster({
    super.key,
    required this.playing,
    required this.onPlayPause,
    this.onPrevious,
    this.onNext,
  });

  final bool playing;
  final VoidCallback onPlayPause;

  /// Null when there is nowhere to go: the button stays, dimmed and inert.
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        PlayerChromeButton(
          key: const ValueKey('player-previous'),
          icon: OrinIcons.prev,
          size: 26,
          tooltip: 'Previous video',
          enabled: onPrevious != null,
          onTap: onPrevious ?? () {},
        ),
        const SizedBox(width: OrinSpace.x5),
        PlayerChromeButton(
          key: const ValueKey('player-play-pause'),
          icon: playing ? OrinIcons.pause : OrinIcons.play,
          size: 34,
          glass: true,
          tooltip: playing ? 'Pause' : 'Play',
          onTap: onPlayPause,
        ),
        const SizedBox(width: OrinSpace.x5),
        PlayerChromeButton(
          key: const ValueKey('player-next'),
          icon: OrinIcons.next,
          size: 26,
          tooltip: 'Next video',
          enabled: onNext != null,
          onTap: onNext ?? () {},
        ),
      ],
    );
  }
}
