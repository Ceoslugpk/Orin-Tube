import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:material_ui/material_ui.dart';
import 'package:orintube/data/session.dart';
import 'package:orintube/design/tokens.dart';
import 'package:orintube/features/settings/settings_page.dart';

import '../test/fake_transport.dart';

/// Not part of the suite — run it explicitly:
///
///     flutter test tool/bench_settings.dart
///
/// It measures the two things the user reported as "laggy" and "took a few
/// seconds": opening Settings, and switching theme or accent. Numbers come from
/// the same code path the app uses (real Session, real page); the absolute
/// values are slower than a release build because this is a JIT test VM, which
/// is fine — what matters is the before/after ratio on one machine.
void main() {
  late Directory tmp;

  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('orin-bench');
  });

  tearDownAll(() async {
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
  });

  Future<void> boot(WidgetTester tester) async {
    Session.ready = false;
    await tester.runAsync(
      () => Session.boot(
        dataOverride: tmp.path,
        client: core.InnertubeClient(transport: FakeTransport()),
      ),
    );
  }

  int ms(void Function() body) {
    final sw = Stopwatch()..start();
    body();
    return sw.elapsedMilliseconds;
  }

  testWidgets('settings: first frame', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await boot(tester);

    final sw = Stopwatch()..start();
    await tester.pumpWidget(const MaterialApp(home: SettingsPage()));
    await tester.pump();
    sw.stop();
    // ignore: avoid_print
    print('BENCH settings first frame: ${sw.elapsedMilliseconds} ms');
  });

  testWidgets('a palette repaint costs one frame of', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await boot(tester);

    Future<double> frameCost(Widget page) async {
      await tester.pumpWidget(page);
      await tester.pump();
      final sw = Stopwatch()..start();
      for (var i = 0; i < 10; i++) {
        ThemeController.instance.setMode(
          i.isEven ? OrinThemeMode.light : OrinThemeMode.dark,
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      sw.stop();
      return sw.elapsedMicroseconds / 10 / 1000;
    }

    final plain = await frameCost(
      const MaterialApp(home: Scaffold(body: SizedBox.shrink())),
    );
    final settings = await frameCost(
      const MaterialApp(home: SettingsPage()),
    );
    // ignore: avoid_print
    print('BENCH repaint frame: empty page ${plain.toStringAsFixed(1)} ms, '
        'settings ${settings.toStringAsFixed(1)} ms');
  });

  testWidgets('settings: the whole cross-fade', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await boot(tester);
    await tester.pumpWidget(const MaterialApp(home: SettingsPage()));
    await tester.pump();

    final theme = ThemeController.instance;
    final sw = Stopwatch()..start();
    theme.setMode(OrinThemeMode.light);
    var frames = 0;
    while (theme.isAnimating && frames < 200) {
      await tester.pump(const Duration(milliseconds: 16));
      frames++;
    }
    if (frames == 0) {
      await tester.pump(const Duration(milliseconds: 16));
      frames = 1;
    }
    sw.stop();
    // ignore: avoid_print
    print('BENCH theme cross-fade: $frames frames, '
        '${sw.elapsedMilliseconds} ms wall');
  });
}
