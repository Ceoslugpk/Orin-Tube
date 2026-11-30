import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/app/window_chrome.dart';

/// Hiding the system title bar is only safe where there is a window to redraw
/// and a drag region to replace it. Getting this wrong on a phone means a
/// full-screen app whose top 36 px do nothing; getting it wrong on a desktop
/// means a window that cannot be moved.
void main() {
  test('desktop platforms get the custom chrome', () {
    for (final p in ['linux', 'windows', 'macos']) {
      expect(usesCustomChrome(p), isTrue, reason: p);
    }
  });

  test('phones and anything else keep the system chrome', () {
    for (final p in ['android', 'ios', 'fuchsia', '']) {
      expect(usesCustomChrome(p), isFalse, reason: p);
    }
  });
}
