import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:material_ui/material_ui.dart';
import 'package:orintube/data/session.dart';
import 'package:orintube/features/watch/download_sheet.dart';

import 'fake_transport.dart';
import 'download_quality_test.dart' show testInfo;

/// The download sheet is the answer to "Download video is not even showing any
/// quality": it has to name every quality the video offers, show what each one
/// costs in bytes, and let the video and the audio be chosen separately.
///
/// Rendered rather than asserted on the model, because a sheet that knows the
/// qualities and does not draw them is exactly the bug that was reported.
void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('orin-sheet');
    Session.ready = false;
    Session.dataDir = tmp.path;
  });

  tearDown(() async {
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
  });

  Future<List<DownloadChoice>> pumpSheet(WidgetTester tester, Size size) async {
    await tester.runAsync(
      () => Session.boot(
        dataOverride: tmp.path,
        client: core.InnertubeClient(transport: FakeTransport()),
      ),
    );

    final picked = <DownloadChoice>[];
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DownloadSheet(
              info: testInfo(),
              title: 'A video with a long title that wraps',
              onConfirm: picked.add,
              onCancel: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return picked;
  }

  testWidgets('every offered quality is on screen, with its size', (
    tester,
  ) async {
    await pumpSheet(tester, const Size(1280, 900));

    expect(find.text('1080p'), findsOneWidget);
    expect(find.text('720p'), findsOneWidget);
    expect(find.text('480p'), findsOneWidget);
    // Sizes, not just labels: the complaint was that the sheet showed nothing
    // about what the download would cost.
    expect(find.text('100 MB'), findsOneWidget);
    expect(find.text('50 MB'), findsOneWidget);

    // Audio is its own row with its own choices.
    expect(find.text('AUDIO'), findsOneWidget);
    expect(find.text('VIDEO'), findsOneWidget);
    expect(find.text('High (best)'), findsOneWidget);
    expect(find.text('Low'), findsOneWidget);
  });

  testWidgets('picking a quality returns that quality', (tester) async {
    final picked = await pumpSheet(tester, const Size(1280, 900));

    await tester.tap(find.text('480p'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Low'));
    await tester.pumpAndSettle();
    // The title and the button both say "Download"; the button is the last one.
    await tester.tap(find.text('Download').last);
    await tester.pumpAndSettle();

    expect(picked, hasLength(1));
    expect(picked.single.maxHeight, 480);
    expect(picked.single.audioQuality, 'low');
    // 25 MB of video plus 4 MB of low audio.
    expect(picked.single.bytes, 29 * 1024 * 1024);
  });

  testWidgets('the sheet lays out on a phone without overflowing', (
    tester,
  ) async {
    await pumpSheet(tester, const Size(390, 844));
    expect(tester.takeException(), isNull);
    expect(find.text('1080p'), findsOneWidget);
  });
}
