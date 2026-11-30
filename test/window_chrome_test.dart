import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/app/window_chrome.dart';

/// The rule this file guards changed in round 33: the app no longer draws a
/// title bar at all. Hiding the system one and painting a replacement put two
/// headers on a desktop window and took the drag region away from the window
/// manager, which is the thing that knows how to move, maximise and snap.
///
/// Two facts to hold, therefore: no platform gets an app-drawn bar, and every
/// desktop still counts as a window worth sizing and centring.
void main() {
  test('no platform gets an app-drawn title bar', () {
    for (final p in ['linux', 'windows', 'macos', 'android', 'ios', '']) {
      expect(usesCustomChrome(p), isFalse, reason: p);
    }
  });

  test('desktops still get a managed window', () {
    for (final p in ['linux', 'windows', 'macos']) {
      expect(hasDesktopWindow(p), isTrue, reason: p);
    }
  });

  test('phones get no window management at all', () {
    for (final p in ['android', 'ios', 'fuchsia', '']) {
      expect(hasDesktopWindow(p), isFalse, reason: p);
    }
  });
}
