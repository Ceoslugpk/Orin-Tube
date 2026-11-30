// Renders the round-28 splash to a PNG, headlessly.
//
// The release build still cannot be photographed in this sandbox (the frame
// pipeline stalls on 2 vCPU — see docs/round27-plan.md), so this is the honest
// substitute: the *real* `OrinSplash` widget, at phone size, rasterised by the
// same engine the app uses, with Roboto loaded so the wordmark is not a row of
// boxes. Three moments are captured — the mark arriving, the composed splash,
// and the hand-over frame — because "animated" is not something one still can
// prove.
//
// Run:  flutter test tool/shot_splash_test.dart
// Out:  docs/shots/round28-splash-{early,settled,reduced-motion}.png
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orintube/app/splash_gate.dart';

const _fonts = '/home/user/.cache/flutter/bin/cache/artifacts/material_fonts';

Future<void> _loadRoboto() async {
  final loader = FontLoader('Roboto');
  for (final name in const [
    'Roboto-Regular.ttf',
    'Roboto-Medium.ttf',
    'Roboto-Bold.ttf',
  ]) {
    final file = File('$_fonts/$name');
    if (!file.existsSync()) continue;
    loader.addFont(file.readAsBytes().then((b) => b.buffer.asByteData()));
  }
  await loader.load();
}

Future<void> _shoot(WidgetTester tester, GlobalKey key, String path) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2.0);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final out = File(path);
    out.parent.createSync(recursive: true);
    out.writeAsBytesSync(bytes!.buffer.asUint8List());
    // ignore: avoid_print
    print('wrote ${out.path} (${bytes.lengthInBytes} bytes)');
  });
}

Widget app(GlobalKey key, Widget child) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(fontFamily: 'Roboto', brightness: Brightness.dark),
      home: DefaultTextStyle(
        // The family has to be on the style: `ThemeData(fontFamily:)` does not
        // reach text in a widget test (the test font wins).
        style: const TextStyle(fontFamily: 'Roboto', color: Color(0xFFFFFFFF)),
        child: RepaintBoundary(key: key, child: child),
      ),
    );

Future<GlobalKey> _pumpSplash(WidgetTester tester,
    {bool stillMotion = false}) async {
  tester.view.physicalSize = const Size(720, 1280); // 360 × 640 logical
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);

  final key = GlobalKey();
  final splash = stillMotion
      ? MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: const OrinSplash(),
        )
      : const OrinSplash();
  await tester.pumpWidget(app(key, splash));
  return key;
}

void main() {
  setUpAll(_loadRoboto);

  testWidgets('the mark arriving', (tester) async {
    final key = await _pumpSplash(tester);
    // 320 ms in: the mark is most of the way up, the wordmark is not there yet.
    await tester.pump(const Duration(milliseconds: 320));
    await _shoot(tester, key, 'docs/shots/round28-splash-early.png');
  });

  testWidgets('the composed splash', (tester) async {
    final key = await _pumpSplash(tester);
    await tester.pump(const Duration(milliseconds: 1600));
    await _shoot(tester, key, 'docs/shots/round28-splash-settled.png');
  });

  testWidgets('reduced motion: the still frame', (tester) async {
    final key = await _pumpSplash(tester, stillMotion: true);
    await tester.pump();
    await _shoot(tester, key, 'docs/shots/round28-splash-reduced-motion.png');
  });
}
