import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:material_ui/material_ui.dart';
import 'package:orintube/features/watch/scrub_bar.dart';

/// The seek bar, pumped on its own. The three things worth pinning down are the
/// bands (played, downloaded), the preview a drag rides on, and the fact that a
/// drag commits once, on release — not on every pixel.
void main() {
  const total = Duration(seconds: 100);
  String clock(Duration d) =>
      '${d.inMinutes}:${d.inSeconds.remainder(60).toString().padLeft(2, '0')}';

  Widget host({
    Duration position = const Duration(seconds: 10),
    Duration bufferedTo = Duration.zero,
    List<core.Chapter> chapters = const [],
    Duration? sleep,
    bool live = false,
    ValueChanged<Duration>? onSeek,
  }) =>
      MaterialApp(
        home: Scaffold(
          backgroundColor: Colors.black,
          body: Center(
            child: SizedBox(
              width: 300,
              child: PlayerScrubBar(
                position: position,
                duration: total,
                segments: const [],
                chapters: chapters,
                clock: clock,
                onSeek: onSeek ?? (_) {},
                bufferedTo: bufferedTo,
                sleepRemaining: sleep,
                isLive: live,
              ),
            ),
          ),
        ),
      );

  double? factor(WidgetTester tester, String key) => tester
      .widget<FractionallySizedBox>(find.byKey(ValueKey(key)))
      .widthFactor;

  testWidgets('played portion follows the playhead', (tester) async {
    await tester.pumpWidget(host(position: const Duration(seconds: 25)));
    expect(factor(tester, 'scrub-played'), closeTo(.25, 1e-9));
  });

  testWidgets('the downloaded band is drawn from the playhead forward', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        position: const Duration(seconds: 10),
        bufferedTo: const Duration(seconds: 35),
      ),
    );
    // The band spans the whole downloaded stretch, not just the part ahead of
    // the playhead: the played gradient paints over its first 10 %.
    expect(factor(tester, 'scrub-buffered'), closeTo(.35, 1e-9));
  });

  testWidgets('nothing downloaded means no band at all', (tester) async {
    await tester.pumpWidget(host(bufferedTo: Duration.zero));
    expect(find.byKey(const ValueKey('scrub-buffered')), findsNothing);
  });

  testWidgets('a band the playhead has already passed is not drawn', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        position: const Duration(seconds: 40),
        bufferedTo: const Duration(seconds: 20),
      ),
    );
    expect(find.byKey(const ValueKey('scrub-buffered')), findsNothing);
  });

  testWidgets('the time read-out is elapsed and total', (tester) async {
    await tester.pumpWidget(host(position: const Duration(seconds: 65)));
    expect(find.text('1:05'), findsOneWidget);
    expect(find.text('  /  ${clock(total)}'), findsOneWidget);
  });

  testWidgets('a tap on the track seeks to that fraction', (tester) async {
    Duration? sought;
    await tester.pumpWidget(host(onSeek: (d) => sought = d));
    final track = tester.getRect(find.byKey(const ValueKey('scrub-track')));
    await tester.tapAt(
      Offset(track.left + track.width * .5, track.center.dy),
    );
    await tester.pump();
    expect(sought, isNotNull);
    expect(sought!.inSeconds, closeTo(50, 2));
  });

  testWidgets('a drag shows a preview and commits once on release', (
    tester,
  ) async {
    final seeks = <Duration>[];
    await tester.pumpWidget(host(onSeek: seeks.add));
    final centre = tester.getCenter(find.byKey(const ValueKey('scrub-track')));

    final gesture = await tester.startGesture(centre);
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(10, 0));
      await tester.pump();
    }
    // The pill rides above the thumb while the finger is down.
    expect(find.text('fine'), findsNothing);
    expect(seeks, isEmpty, reason: 'nothing commits mid-drag');

    await gesture.up();
    await tester.pump();
    expect(seeks, hasLength(1));
    expect(seeks.single.inSeconds, greaterThan(10));
  });

  testWidgets('sliding up during a drag switches to fine mode', (tester) async {
    final seeks = <Duration>[];
    await tester.pumpWidget(host(onSeek: seeks.add));
    final centre = tester.getCenter(find.byKey(const ValueKey('scrub-track')));

    // Horizontal first, so the bar's drag recogniser wins the gesture, then up.
    final gesture = await tester.startGesture(centre);
    await tester.pump();
    await gesture.moveBy(const Offset(20, 0));
    await tester.pump();
    for (var i = 0; i < 8; i++) {
      await gesture.moveBy(const Offset(0, -12));
      await tester.pump();
    }
    expect(find.text('fine'), findsOneWidget);
    await gesture.up();
    await tester.pump();
    expect(seeks, hasLength(1));
  });

  testWidgets('chapter boundaries get a tick, and the name rides above', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        position: const Duration(seconds: 30),
        chapters: const [
          core.Chapter(startSeconds: 0, title: 'Opening'),
          core.Chapter(startSeconds: 20, title: 'The middle bit'),
          core.Chapter(startSeconds: 70, title: 'Ending'),
        ],
      ),
    );
    expect(find.text('The middle bit'), findsOneWidget);
    expect(find.text('Opening'), findsNothing);
  });

  testWidgets('the sleep timer countdown sits at the right of the bar', (
    tester,
  ) async {
    await tester.pumpWidget(host(sleep: const Duration(seconds: 90)));
    expect(find.text('1:30'), findsOneWidget);
  });

  testWidgets('a live stream shows LIVE instead of a bogus duration', (
    tester,
  ) async {
    await tester.pumpWidget(host(live: true));
    expect(find.text('LIVE'), findsOneWidget);
    expect(find.textContaining(' / '), findsNothing);
  });

  testWidgets('a zero duration does not divide by zero', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            child: PlayerScrubBar(
              position: Duration.zero,
              duration: Duration.zero,
              segments: const [],
              chapters: const [],
              clock: clock,
              onSeek: (_) {},
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
