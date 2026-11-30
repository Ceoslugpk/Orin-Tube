import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/features/watch/download_pill.dart';

/// The download pill is a progress control: idle text, a percentage that comes
/// from the real byte count, and a filled ring while it runs.
void main() {
  Future<void> pump(
    WidgetTester tester, {
    required String state,
    double progress = 0,
  }) {
    return tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: DownloadPill(state: state, progress: progress, onTap: () {}),
          ),
        ),
      ),
    );
  }

  testWidgets('idle reads Download', (tester) async {
    await pump(tester, state: '');
    expect(find.text('Download'), findsOneWidget);
  });

  testWidgets('running shows the percentage and draws the ring', (
    tester,
  ) async {
    await pump(tester, state: 'running', progress: .47);
    expect(find.text('47%'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is DownloadRingPainter,
      ),
      findsOneWidget,
    );
  });

  testWidgets('queued and done have their own words', (tester) async {
    await pump(tester, state: 'queued');
    expect(find.text('Queued'), findsOneWidget);
    await pump(tester, state: 'done', progress: 1);
    expect(find.text('Saved'), findsOneWidget);
  });

  testWidgets('the ring sweeps with the fraction, not with time', (
    tester,
  ) async {
    const empty = DownloadRingPainter(
      progress: 0,
      track: Color(0xFF000000),
      fill: Color(0xFFFFFFFF),
    );
    const half = DownloadRingPainter(
      progress: .5,
      track: Color(0xFF000000),
      fill: Color(0xFFFFFFFF),
    );
    expect(half.shouldRepaint(empty), isTrue);
    expect(half.shouldRepaint(half), isFalse);
  });
}
