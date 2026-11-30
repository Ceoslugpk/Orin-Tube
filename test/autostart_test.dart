import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/data/autostart.dart';
import 'package:orintube/data/models.dart';

/// Start-on-login is a file, so it can be tested like one.
void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('orin-autostart'));
  tearDown(() => tmp.deleteSync(recursive: true));

  group('the desktop entry', () {
    test('is written where the session looks for it', () async {
      final on =
          await setStartOnLogin(true, exec: '/usr/bin/orin-tube', dir: tmp);
      expect(on, isTrue);
      final file = File('${tmp.path}/$autostartFileName');
      expect(file.existsSync(), isTrue);
      final text = file.readAsStringSync();
      expect(text, contains('Type=Application'));
      expect(text, contains('Exec=/usr/bin/orin-tube'));
      expect(text, contains('X-GNOME-Autostart-enabled=true'));
      expect(text, contains('Name=Orin Tube'));
    });

    test('turning it off removes the file and leaves nothing behind', () async {
      await setStartOnLogin(true, exec: '/usr/bin/orin-tube', dir: tmp);
      final off =
          await setStartOnLogin(false, exec: '/usr/bin/orin-tube', dir: tmp);
      expect(off, isFalse);
      expect(File('${tmp.path}/$autostartFileName').existsSync(), isFalse);
    });

    test('turning it off when it was never on is not an error', () async {
      expect(
        await setStartOnLogin(false, exec: 'x', dir: tmp),
        isFalse,
      );
    });

    test('the stored state can be read back', () async {
      expect(await startOnLoginEnabled(dir: tmp), isFalse);
      await setStartOnLogin(true, exec: 'x', dir: tmp);
      expect(await startOnLoginEnabled(dir: tmp), isTrue);
    });

    test('a missing directory is created rather than refused', () async {
      final nested = Directory('${tmp.path}/a/b/c');
      expect(
        await setStartOnLogin(true, exec: 'x', dir: nested),
        isTrue,
      );
      expect(nested.existsSync(), isTrue);
    });
  });

  group('the setting itself', () {
    test('is off by default', () {
      expect(const OrinSettings().startOnLogin, isFalse);
      expect(const OrinSettings().alertOnNewUploads, isTrue);
      expect(const OrinSettings().dndStartHour, -1);
      expect(const OrinSettings().dndEndHour, -1);
    });

    test('survives JSON, including the mini-player geometry', () {
      final s = const OrinSettings().copyWith(
        startOnLogin: true,
        alertOnNewUploads: false,
        dndStartHour: 22,
        dndEndHour: 7,
        miniLeft: 120,
        miniTop: 240,
        miniWidth: 400,
      );
      final back = OrinSettings.fromJson(s.toJson());
      expect(back.startOnLogin, isTrue);
      expect(back.alertOnNewUploads, isFalse);
      expect(back.dndStartHour, 22);
      expect(back.dndEndHour, 7);
      expect(back.miniLeft, 120);
      expect(back.miniTop, 240);
      expect(back.miniWidth, 400);
    });

    test('an old file without the new keys still loads', () {
      final back = OrinSettings.fromJson({'maxVideoHeight': 720});
      expect(back.maxVideoHeight, 720);
      expect(back.startOnLogin, isFalse);
      expect(back.miniWidth, 0);
    });
  });

  group('per-channel alerts', () {
    test('a subscription carries its own switch, on by default', () {
      const s = Subscription(channelId: 'c1', name: 'C');
      expect(s.alerts, isTrue);
      expect(s.copyWith(alerts: false).alerts, isFalse);
      expect(s.copyWith(alerts: false).name, 'C');
    });

    test('round trips through JSON', () {
      const s = Subscription(channelId: 'c1', name: 'C', alerts: false);
      expect(Subscription.fromJson(s.toJson()).alerts, isFalse);
    });

    test('a subscription from an older file is alerted by default', () {
      expect(Subscription.fromJson({'channelId': 'c1', 'name': 'C'}).alerts,
          isTrue);
    });
  });
}
