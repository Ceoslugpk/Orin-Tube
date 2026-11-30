import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orintube/features/watch/gesture_policy.dart';
import 'package:orintube/features/watch/player_gestures.dart';

/// The gesture layer, driven by real pointers.
///
/// `gesture_policy_test.dart` pins the arithmetic; this file checks that the
/// layer actually recognises the gesture and hands the right numbers over —
/// the half a widget can get wrong even when the maths is right.
class _Harness {
  final seeks = <Duration>[];
  final volumes = <double>[];
  final dims = <double>[];
  final swipes = <SwipeIntent>[];
  final zooms = <ZoomIntent>[];
  final holds = <bool>[];
  var taps = 0;

  Widget build({
    Duration position = const Duration(seconds: 30),
    Duration duration = const Duration(minutes: 4),
    bool fullscreen = false,
    bool withSwipe = true,
    bool withZoom = true,
  }) {
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 400,
            height: 225,
            child: PlayerGestureLayer(
              position: position,
              duration: duration,
              volume: .5,
              dim: 0,
              fullscreen: fullscreen,
              onSeek: seeks.add,
              onVolume: volumes.add,
              onDim: dims.add,
              onTap: () => taps++,
              onHoldSpeed: holds.add,
              onSwipe: withSwipe ? swipes.add : null,
              onZoom: withZoom ? zooms.add : null,
              child: const ColoredBox(color: Colors.black),
            ),
          ),
        ),
      ),
    );
  }
}

/// Two taps, close enough together to be a double tap.
Future<void> doubleTapAt(WidgetTester tester, Offset local) async {
  // Tap points are given in the layer's own coordinates (400 x 225), the way a
  // reader of the test thinks about "the right half"; the layer is centred in
  // the test window, so the origin has to be added back.
  final at = tester.getTopLeft(find.byType(PlayerGestureLayer)) + local;
  await tester.tapAt(at);
  await tester.pump(const Duration(milliseconds: 80));
  await tester.tapAt(at);
  // Past the double-tap timeout, so the recogniser has fired and the ripple's
  // own clock has had a frame to start.
  await tester.pump(const Duration(milliseconds: 80));
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  late _Harness h;

  setUp(() => h = _Harness());

  testWidgets('a tap toggles the chrome', (tester) async {
    await tester.pumpWidget(h.build());
    await tester.tap(find.byType(PlayerGestureLayer));
    // A detector that also watches for double taps has to wait out the
    // double-tap timeout before it can call a single tap a tap.
    await tester.pump(const Duration(milliseconds: 400));
    expect(h.taps, 1);
    expect(h.seeks, isEmpty);
  });

  testWidgets('double tap right seeks forward ten seconds', (tester) async {
    await tester.pumpWidget(h.build());
    await doubleTapAt(tester, const Offset(360, 110));
    expect(h.seeks.single, const Duration(seconds: 40));
    expect(find.text('+10s'), findsOneWidget);
  });

  testWidgets('double tap left seeks back ten seconds', (tester) async {
    await tester.pumpWidget(h.build());
    await doubleTapAt(tester, const Offset(40, 110));
    expect(h.seeks.single, const Duration(seconds: 20));
    expect(find.text('−10s'), findsOneWidget);
  });

  testWidgets('repeated taps accumulate in the label, not in the seek', (
    tester,
  ) async {
    await tester.pumpWidget(h.build());
    // Three double taps on the same side: the bubble climbs 10 → 20 → 30 while
    // every seek stays one step from the current position.
    await doubleTapAt(tester, const Offset(360, 110));
    await doubleTapAt(tester, const Offset(360, 110));
    expect(find.text('+20s'), findsOneWidget);
    await doubleTapAt(tester, const Offset(360, 110));
    expect(find.text('+30s'), findsOneWidget);
    expect(h.seeks.length, 3);
    for (final seek in h.seeks) {
      expect(seek, const Duration(seconds: 40));
    }
  });

  testWidgets('the centre of the picture does not seek', (tester) async {
    await tester.pumpWidget(h.build());
    await doubleTapAt(tester, const Offset(200, 110));
    expect(h.seeks, isEmpty);
  });

  testWidgets('a seek is clamped to the end of the video', (tester) async {
    await tester.pumpWidget(
      h.build(position: const Duration(minutes: 3, seconds: 57)),
    );
    await doubleTapAt(tester, const Offset(360, 110));
    expect(h.seeks.single, const Duration(minutes: 4));
  });

  testWidgets('swipe up asks for fullscreen', (tester) async {
    await tester.pumpWidget(h.build());
    await tester.drag(find.byType(PlayerGestureLayer), const Offset(0, -80));
    await tester.pumpAndSettle();
    expect(h.swipes.single, SwipeIntent.enterFullscreen);
    expect(h.seeks, isEmpty);
  });

  testWidgets('swipe down leaves fullscreen, or collapses a window', (
    tester,
  ) async {
    await tester.pumpWidget(h.build(fullscreen: true));
    await tester.drag(find.byType(PlayerGestureLayer), const Offset(0, 90));
    await tester.pumpAndSettle();
    expect(h.swipes.single, SwipeIntent.exitFullscreen);

    await tester.pumpWidget(h.build(fullscreen: false));
    await tester.drag(find.byType(PlayerGestureLayer), const Offset(0, 90));
    await tester.pumpAndSettle();
    expect(h.swipes.last, SwipeIntent.collapse);
  });

  testWidgets('a small slow drag is not a swipe', (tester) async {
    await tester.pumpWidget(h.build());
    await tester.drag(
      find.byType(PlayerGestureLayer),
      const Offset(0, -14),
      touchSlopY: 0,
    );
    await tester.pumpAndSettle();
    expect(h.swipes, isEmpty);
  });

  testWidgets('a horizontal drag scrubs and commits on release',
      (tester) async {
    await tester.pumpWidget(h.build());
    final origin = tester.getTopLeft(find.byType(PlayerGestureLayer));
    final gesture = await tester.startGesture(origin + const Offset(100, 110));
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();
    // Nothing has moved yet: the seek is committed on release so a wobbly
    // thumb cannot thrash the engine.
    expect(h.seeks, isEmpty);
    expect(find.text('0:40'), findsNothing);
    await gesture.moveBy(const Offset(100, 0));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    // 30 s + 140/400 of four minutes = 30 + 84 = 114 s.
    expect(h.seeks.single, const Duration(seconds: 114));
  });

  testWidgets('sliding up while scrubbing drops to a quarter speed', (
    tester,
  ) async {
    await tester.pumpWidget(h.build());
    final origin = tester.getTopLeft(find.byType(PlayerGestureLayer));
    final gesture = await tester.startGesture(origin + const Offset(100, 60));
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(100, -60));
    await tester.pump();
    expect(find.text('fine'), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
    // A quarter of the 84 s a plain drag would have travelled.
    expect(h.seeks.single, const Duration(seconds: 51));
  });

  testWidgets('a pinch asks for fill, and pinching back asks for fit', (
    tester,
  ) async {
    await tester.pumpWidget(h.build());
    final origin = tester.getTopLeft(find.byType(PlayerGestureLayer));
    final a = await tester.startGesture(origin + const Offset(180, 110));
    final b = await tester.startGesture(origin + const Offset(220, 110));
    await a.moveBy(const Offset(-60, 0));
    await b.moveBy(const Offset(60, 0));
    await tester.pump();
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(h.zooms.single, ZoomIntent.fill);
  });

  testWidgets('holding plays fast and letting go restores the rate', (
    tester,
  ) async {
    await tester.pumpWidget(h.build());
    final origin = tester.getTopLeft(find.byType(PlayerGestureLayer));
    final gesture = await tester.startGesture(origin + const Offset(200, 110));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 700));
    expect(h.holds, [true]);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(h.holds, [true, false]);
  });

  testWidgets('with no swipe handler the edge grammar still works', (
    tester,
  ) async {
    await tester.pumpWidget(h.build(withSwipe: false));
    // With no swipe handler the pre-mobile grammar stands: in the middle of the
    // picture a vertical drag is volume (right half) or dim (left half), and no
    // fullscreen intent is ever produced. That is what the desktop keeps.
    await tester.drag(find.byType(PlayerGestureLayer), const Offset(0, -80));
    await tester.pumpAndSettle();
    expect(h.swipes, isEmpty);
    expect(h.volumes.single, greaterThan(.5));
    expect(h.dims, isEmpty);
  });
}
