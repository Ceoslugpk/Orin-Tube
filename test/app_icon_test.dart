import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/data/app_icon.dart';
import 'package:orintube/data/models.dart';

/// Launcher icon switching is Android-only, so on the test host the only honest
/// assertions are: the preference round-trips, and nothing throws when the
/// platform has no channel. The Android half is covered by
/// `kotlin_source_test.dart` (manifest and alias map) and by compiling the
/// Kotlin in the gate.
void main() {
  group('settings', () {
    test('the icon choice survives a round trip', () {
      const s = OrinSettings(appIcon: 'mono');
      expect(OrinSettings.fromJson(s.toJson()).appIcon, 'mono');
    });

    test('an older library file defaults to the stock icon', () {
      final loaded = OrinSettings.fromJson({'maxVideoHeight': 720});
      expect(loaded.appIcon, 'default');
    });

    test('copyWith changes only the icon', () {
      const s = OrinSettings(appIcon: 'default', maxVideoHeight: 480);
      final next = s.copyWith(appIcon: 'light');
      expect(next.appIcon, 'light');
      expect(next.maxVideoHeight, 480);
      expect(s.appIcon, 'default');
    });
  });

  group('unsupported platform', () {
    test('reports no variants instead of throwing', () async {
      if (Platform.isAndroid) return; // covered on-device by the channel
      expect(await AppIcon.available(), isEmpty);
      expect(AppIcon.isSupportedPlatform, isFalse);
    });

    test('set() fails quietly', () async {
      if (Platform.isAndroid) return;
      expect(await AppIcon.set('mono'), isFalse);
      expect(await AppIcon.current(), isNull);
    });
  });
}
