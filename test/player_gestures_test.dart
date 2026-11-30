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
}
