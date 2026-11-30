import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Keyboard map for the player, following the conventions people already have
/// from the YouTube web player and VLC, so nothing has to be learned.
///
/// | key | action |
/// |---|---|
/// | `space` / `k` | play-pause |
/// | `←` `→` | −5 s / +5 s (the fine step) |
/// | `j` `l` | −10 s / +10 s |
/// | `↑` `↓` | volume ±5 % |
/// | `m` | mute |
/// | `f` | fullscreen |
/// | `c` | subtitles |
/// | `t` | theatre (desktop two-pane) |
/// | `s` | sleep timer |
/// | `shift+.` `shift+,` | faster / slower by one rung |
/// | `i` | mini player |
/// | `0`–`9` | jump to 0–90 % |
/// | `home` `end` | start / the last five seconds |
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

  /// `Shift + .` and `Shift + ,` — the speed rungs.
  static const speedUp = <ShortcutActivator>[
    SingleActivator(LogicalKeyboardKey.period, shift: true),
    // The shifted symbol, which is what a real X11 layout reports.
    SingleActivator(LogicalKeyboardKey.greater),
  ];
  static const speedDown = <ShortcutActivator>[
    SingleActivator(LogicalKeyboardKey.comma, shift: true),
    SingleActivator(LogicalKeyboardKey.less),
  ];

  /// `i` — the mini player.
  static const miniPlayer = <ShortcutActivator>[
    SingleActivator(LogicalKeyboardKey.keyI),
  ];

  static const sleep = <ShortcutActivator>[
    SingleActivator(LogicalKeyboardKey.keyS),
  ];
  static const theatre = <ShortcutActivator>[
    SingleActivator(LogicalKeyboardKey.keyT),
  ];
}
