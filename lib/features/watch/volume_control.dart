import 'package:material_ui/material_ui.dart';

import '../../design/orin_icons.dart';
import '../../design/tokens.dart';
import 'player_chrome_button.dart';

/// The speaker and its slider, for the player's control bar.
///
/// Extracted from the watch page so the one behaviour that is easy to get wrong —
/// the slider widens under the pointer — can be tested without a video, an
/// engine or a route.
///
/// 84 dp is enough to nudge the level and not enough to pick one; the room a
/// pointer has is free, so the extra 40 dp appears under it rather than being
/// permanently spent on every window width.
class PlayerVolumeControl extends StatefulWidget {
  const PlayerVolumeControl({
    super.key,
    required this.value,
    required this.onVolume,
  });

  /// 0…1, as the engine reports it.
  final double value;
  final ValueChanged<double> onVolume;

  @override
  State<PlayerVolumeControl> createState() => _PlayerVolumeControlState();
}

class _PlayerVolumeControlState extends State<PlayerVolumeControl> {
  /// The level to come back to when unmuting.
  double _lastAudible = 1;
  bool _hover = false;

  static const collapsedWidth = 84.0;
  static const expandedWidth = 124.0;

  void _set(double next) {
    if (next > 0.001) _lastAudible = next;
    widget.onVolume(next);
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.value;
    final muted = v <= 0.001;
    if (!muted) _lastAudible = v;

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PlayerChromeButton(
            icon: OrinIcons.audio,
            size: 18,
            tooltip: muted ? 'Unmute' : 'Mute',
            active: muted,
            onTap: () => _set(
              muted ? (_lastAudible <= 0 ? 1.0 : _lastAudible) : 0.0,
            ),
          ),
          AnimatedContainer(
            key: const Key('player-volume-slider'),
            duration: OrinMotion.fast,
            curve: OrinMotion.out,
            width: _hover ? expandedWidth : collapsedWidth,
            height: 26,
            child: SliderTheme(
              data: SliderThemeData(
                trackHeight: 3,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 11),
                activeTrackColor: OrinColor.brand1,
                inactiveTrackColor: OrinColor.fillMid,
                thumbColor: OrinColor.ink,
              ),
              child: Slider(
                value: v.clamp(0.0, 1.0),
                onChanged: _set,
              ),
            ),
          ),
          const SizedBox(width: OrinSpace.x2),
        ],
      ),
    );
  }
}
