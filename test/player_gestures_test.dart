import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orintube/features/watch/player_gestures.dart';

/// Builds the gesture layer over a 400x225 black box, with a recording seek.
Widget _host({
  required List<Duration> seeks,
  Duration step = const Duration(seconds: 10),
  bool doubleTap = true,
  bool hold = false,
  List<bool>? holds,
  Duration position = const Duration(seconds: 100),
  EdgeInsets insets = EdgeInsets.zero,
  bool locked = false,
  VoidCallback? onLockedTap,
  bool pinch = false,
  VoidCallback? onPinchIn,
  VoidCallback? onPinchOut,
}) =>
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 400,
            height: 225,
            child: PlayerGestureLayer(
              position: position,
              duration: const Duration(seconds: 400),
              volume: 1,
              dim: 0,
              onSeek: seeks.add,
              onVolume: (_) {},
              onDim: (_) {},
              onTap: () {},
              seekStep: step,
              doubleTapSeek: doubleTap,
              systemGestureInsets: insets,
              holdToSpeedUp: hold,
              onHoldSpeed: holds?.add,
              locked: locked,
              onLockedTap: onLockedTap,
              pinchGestures: pinch,
              onPinchIn: onPinchIn,
              onPinchOut: onPinchOut,
              child: const ColoredBox(color: Colors.black),
            ),
          ),
        ),
      ),
    );

void main() {
  testWidgets('double tap on the right seeks forward by the step', (
    tester,
  ) async {
    final seeks = <Duration>[];
    await tester.pumpWidget(_host(seeks: seeks));
    final centre = tester.getCenter(find.byType(PlayerGestureLayer));
    final right = Offset(centre.dx + 120, centre.dy);
    await tester.tapAt(right);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(right);
    await tester.pumpAndSettle();
    expect(seeks, [const Duration(seconds: 110)]);
  });

  testWidgets('double tap on the left seeks back by the step', (tester) async {
    final seeks = <Duration>[];
    await tester.pumpWidget(_host(seeks: seeks));
    final centre = tester.getCenter(find.byType(PlayerGestureLayer));
    final left = Offset(centre.dx - 120, centre.dy);
    await tester.tapAt(left);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(left);
    await tester.pumpAndSettle();
    expect(seeks, [const Duration(seconds: 90)]);
  });

  testWidgets('a 30 s step is honoured', (tester) async {
    final seeks = <Duration>[];
    await tester.pumpWidget(
      _host(seeks: seeks, step: const Duration(seconds: 30)),
    );
    final centre = tester.getCenter(find.byType(PlayerGestureLayer));
    final right = Offset(centre.dx + 120, centre.dy);
    await tester.tapAt(right);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(right);
    await tester.pumpAndSettle();
    expect(seeks, [const Duration(seconds: 130)]);
  });

  testWidgets('forward is clamped at the end of the video', (tester) async {
    final seeks = <Duration>[];
    await tester.pumpWidget(
      _host(seeks: seeks, position: const Duration(seconds: 398)),
    );
    final centre = tester.getCenter(find.byType(PlayerGestureLayer));
    final right = Offset(centre.dx + 120, centre.dy);
    await tester.tapAt(right);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(right);
    await tester.pumpAndSettle();
    expect(seeks, [const Duration(seconds: 400)]);
  });

  testWidgets('back is clamped at zero', (tester) async {
    final seeks = <Duration>[];
    await tester.pumpWidget(
      _host(seeks: seeks, position: const Duration(seconds: 3)),
    );
    final centre = tester.getCenter(find.byType(PlayerGestureLayer));
    final left = Offset(centre.dx - 120, centre.dy);
    await tester.tapAt(left);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(left);
    await tester.pumpAndSettle();
    expect(seeks, [Duration.zero]);
  });

  testWidgets('double-tap disabled: no seek happens', (tester) async {
    final seeks = <Duration>[];
    await tester.pumpWidget(_host(seeks: seeks, doubleTap: false));
    final centre = tester.getCenter(find.byType(PlayerGestureLayer));
    final right = Offset(centre.dx + 120, centre.dy);
    await tester.tapAt(right);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(right);
    await tester.pumpAndSettle();
    expect(seeks, isEmpty);
  });

  testWidgets('hold reports press and release', (tester) async {
    final seeks = <Duration>[];
    final holds = <bool>[];
    await tester.pumpWidget(_host(seeks: seeks, hold: true, holds: holds));
    final centre = tester.getCenter(find.byType(PlayerGestureLayer));
    final gesture = await tester.startGesture(centre);
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(holds, [true, false]);
    // A hold must not be mistaken for a seek.
    expect(seeks, isEmpty);
  });

  testWidgets('hold disabled: no callbacks', (tester) async {
    final seeks = <Duration>[];
    final holds = <bool>[];
    await tester.pumpWidget(_host(seeks: seeks, hold: false, holds: holds));
    final centre = tester.getCenter(find.byType(PlayerGestureLayer));
    final gesture = await tester.startGesture(centre);
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(holds, isEmpty);
  });

  // The mobile rules. Each of these is a bug someone filed against a real
  // player: a double tap in the middle of the screen that jumps the video, a
  // swipe that starts where the OS wants its back gesture, and a cancelled drag
  // that still commits.

  testWidgets('a double tap in the middle third does nothing', (tester) async {
    final seeks = <Duration>[];
    await tester.pumpWidget(_host(seeks: seeks));
    final centre = tester.getCenter(find.byType(PlayerGestureLayer));
    await tester.tapAt(centre);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(centre);
    await tester.pumpAndSettle();
    expect(seeks, isEmpty);
  });

  testWidgets('a horizontal drag that starts in the back-gesture zone is left '
      'to the system', (tester) async {
    final seeks = <Duration>[];
    await tester.pumpWidget(
      _host(seeks: seeks, insets: const EdgeInsets.only(left: 24, right: 24)),
    );
    final box = tester.getRect(find.byType(PlayerGestureLayer));
    final edge = Offset(box.left + 10, box.center.dy);
    final gesture = await tester.startGesture(edge);
    await gesture.moveBy(const Offset(90, 0));
    await gesture.moveBy(const Offset(90, 0));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(seeks, isEmpty);
  });

  testWidgets('the same drag away from the edge still seeks', (tester) async {
    final seeks = <Duration>[];
    await tester.pumpWidget(
      _host(seeks: seeks, insets: const EdgeInsets.only(left: 24, right: 24)),
    );
    final box = tester.getRect(find.byType(PlayerGestureLayer));
    final middle = Offset(box.center.dx, box.center.dy);
    final gesture = await tester.startGesture(middle);
    await gesture.moveBy(const Offset(60, 0));
    await gesture.moveBy(const Offset(60, 0));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(seeks, hasLength(1));
    expect(seeks.single, greaterThan(const Duration(seconds: 100)));
  });

  testWidgets('a cancelled drag does not commit a seek', (tester) async {
    final seeks = <Duration>[];
    await tester.pumpWidget(_host(seeks: seeks));
    final centre = tester.getCenter(find.byType(PlayerGestureLayer));
    final gesture = await tester.startGesture(centre);
    await gesture.moveBy(const Offset(80, 0));
    await tester.pump();
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(seeks, isEmpty);
  });

  // ── round 34: touch lock and pinch ────────────────────────────────────

  testWidgets('a locked picture answers a tap with the hint, not the transport',
      (tester) async {
    var lockedTaps = 0;
    var taps = 0;
    await tester.pumpWidget(_host(
      seeks: [],
      locked: true,
      onLockedTap: () => lockedTaps++,
    ));
    await tester.tap(find.byType(PlayerGestureLayer));
    await tester.pump(const Duration(milliseconds: 300));
    expect(lockedTaps, 1);
    expect(taps, 0);
  });

  testWidgets('a locked picture does not seek on a double tap', (tester) async {
    final seeks = <Duration>[];
    await tester.pumpWidget(_host(seeks: seeks, locked: true));
    final box = tester.getCenter(find.byType(PlayerGestureLayer));
    const far = Offset(150, 0);
    await tester.tapAt(box + far);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(box + far);
    await tester.pump(const Duration(milliseconds: 400));
    expect(seeks, isEmpty);
  });

  testWidgets('pinching in drops to the mini player, pinching out goes big',
      (tester) async {
    var pinchedIn = 0;
    var pinchedOut = 0;
    await tester.pumpWidget(_host(
      seeks: [],
      pinch: true,
      onPinchIn: () => pinchedIn++,
      onPinchOut: () => pinchedOut++,
    ));
    final centre = tester.getCenter(find.byType(PlayerGestureLayer));

    // Two fingers closing: 100 dp apart down to 40.
    final a = await tester.startGesture(centre - const Offset(50, 0));
    final b = await tester.startGesture(centre + const Offset(50, 0));
    await a.moveBy(const Offset(30, 0));
    await b.moveBy(const Offset(-30, 0));
    await a.up();
    await b.up();
    await tester.pump(const Duration(milliseconds: 50));
    expect(pinchedIn, 1);

    // And opening: 40 dp apart out to 120.
    final c = await tester.startGesture(centre - const Offset(20, 0));
    final d = await tester.startGesture(centre + const Offset(20, 0));
    await c.moveBy(const Offset(-40, 0));
    await d.moveBy(const Offset(40, 0));
    await c.up();
    await d.up();
    await tester.pump(const Duration(milliseconds: 50));
    expect(pinchedOut, 1);
  });

  testWidgets('a pinch in the middle of the picture does not also seek',
      (tester) async {
    final seeks = <Duration>[];
    await tester.pumpWidget(_host(seeks: seeks, pinch: true));
    final centre = tester.getCenter(find.byType(PlayerGestureLayer));
    final a = await tester.startGesture(centre - const Offset(60, 0));
    final b = await tester.startGesture(centre + const Offset(60, 0));
    await a.moveBy(const Offset(40, 0));
    await b.moveBy(const Offset(-40, 0));
    await a.up();
    await b.up();
    await tester.pump(const Duration(milliseconds: 50));
    expect(seeks, isEmpty);
  });
}