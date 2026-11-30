/// How the picture fills the player box, and which way the phone turns in
/// fullscreen.
///
/// These are two of the settings that only matter when they are wrong: a 4:3
/// video in a 16:9 window is either letterboxed with black bars (fit), cropped
/// (zoom), or stretched (which nobody wants but some files need), and a
/// fullscreen video on a phone either turns the phone or does not.
library;

import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:material_ui/material_ui.dart' show BoxFit;

/// `fit` (letterbox), `zoom` (crop to fill), `stretch` (distort to fill).
const resizeModeChoices = <(String, String)>[
  ('fit', 'Fit — black bars, nothing cut off'),
  ('zoom', 'Zoom — fill the box, crop the edges'),
  ('stretch', 'Stretch — fill the box, distort'),
];

/// The box fit for a resize mode id. Unknown ids are `fit`: letterboxing is the
/// only choice that never loses part of the picture.
BoxFit resizeFitFor(String? id) => switch (id) {
      'zoom' => BoxFit.cover,
      'stretch' => BoxFit.fill,
      _ => BoxFit.contain,
    };

const fullscreenOrientationChoices = <(String, String)>[
  ('auto', 'Follow the device'),
  ('landscape', 'Always landscape'),
  ('portrait', 'Always portrait'),
];

/// The orientations to lock to when entering fullscreen, or `null` for "let the
/// device decide" (which is what [SystemChrome.setPreferredOrientations] takes
/// as a reset).
List<DeviceOrientation>? fullscreenOrientationsFor(String? id) => switch (id) {
      'landscape' => const [
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ],
      'portrait' => const [
          DeviceOrientation.portraitUp,
          DeviceOrientation.portraitDown,
        ],
      // `auto` and anything unknown: leave the lock off.
      _ => null,
    };
