import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Keyboard map for the player, following the conventions people already have
/// from the YouTube web player and VLC, so nothing has to be learned.
///
/// | key | action |
/// |---|---|
/// | `space` / `k` | play-pause |
/// | `←` `→` | −5 s / +5 s |
/// | `j` `l` | −10 s / +10 s |
/// | `↑` `↓` | volume ±5 % |
/// | `m` | mute |
/// | `f` | fullscreen |
/// | `c` | subtitles |
/// | `t` | theatre (desktop two-pane) |
/// | `s` | sleep timer |
/// | `0`–`9` | jump to 0–90 % |
/// | `esc` | leave fullscreen / pop |
abstract final class PlayerKeys {
  static const playPause = <ShortcutActivator>[
    SingleActivator(LogicalKeyboardKey.space),
    SingleActivator(LogicalKeyboardKey.keyK),
  ];

  static const back5 = <ShortcutActivator>[
    SingleActivator(LogicalKeyboardKey.arrowLeft),
  ];
  static const forward5 = <ShortcutActivator>[
    SingleActivator(LogicalKeyboardKey.arrowRight),
  ];
  static const back10 = <ShortcutActivator>[
    SingleActivator(LogicalKeyboardKey.keyJ),
  ];
  static const forward10 = <ShortcutActivator>[
    SingleActivator(LogicalKeyboardKey.keyL),
  ];

  static const volumeUp = <ShortcutActivator>[
    SingleActivator(LogicalKeyboardKey.arrowUp),
  ];
  static const volumeDown = <ShortcutActivator>[
    SingleActivator(LogicalKeyboardKey.arrowDown),
  ];

  static const mute = <ShortcutActivator>[
    SingleActivator(LogicalKeyboardKey.keyM),
  ];
  static const fullscreen = <ShortcutActivator>[
    SingleActivator(LogicalKeyboardKey.keyF),
  ];
  static const captions = <ShortcutActivator>[
    SingleActivator(LogicalKeyboardKey.keyC),
  ];
  static const sleep = <ShortcutActivator>[
    SingleActivator(LogicalKeyboardKey.keyS),
  ];
  static const theatre = <ShortcutActivator>[
    SingleActivator(LogicalKeyboardKey.keyT),
  ];
}
