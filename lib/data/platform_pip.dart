import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Picture-in-picture, and the honest fallback for platforms that cannot do it.
///
/// Real PiP is a window-manager call: Android has `enterPictureInPictureMode`,
/// iOS has `AVPictureInPictureController`, and the three desktop targets have
/// windowing APIs that Flutter does not expose. Only Android is wired here
/// (channel `tube.orin/window` in `MainActivity.kt`); everywhere else this class
/// reports unsupported and the player falls back to a **mini player pinned
/// inside the app**, which keeps the video alive while you browse — the part of
/// PiP people actually use.
class PlatformPip {
  static const _channel = MethodChannel('tube.orin/window');

  static bool? _supported;

  /// Whether the *platform* can float the video in a system window.
  static Future<bool> isSupported() async {
    if (_supported != null) return _supported!;
    if (kIsWeb || !Platform.isAndroid) return _supported = false;
    try {
      final ok = await _channel.invokeMethod<bool>('isSupported');
      return _supported = ok ?? false;
    } on PlatformException {
      return _supported = false;
    } on MissingPluginException {
      return _supported = false;
    }
  }

  /// Enters Android PiP. Returns `false` when the device refuses (older API,
  /// low RAM, or a manifest that lost the flag) so the caller can fall back.
  static Future<bool> enter({
    int aspectWidth = 16,
    int aspectHeight = 9,
  }) async {
    if (!await isSupported()) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('enter', {
        'aspectWidth': aspectWidth,
        'aspectHeight': aspectHeight,
      });
      return ok ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
