import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orintube/features/watch/player_status_overlays.dart';

/// The two things that sit over the picture when the controls are not the
/// point: the spinner, and the lock.
void main() {
  Widget host(Widget child) => MaterialApp(
        home: Scaffold(
          backgroundColor: Colors.black,
          body: Center(child: child),
        ),
      );

  group('the spinner', () {
    testWidgets('a slow download says Buffering', (tester) async {
      await tester.pumpWidget(host(const BufferingBadge(stalled: false)));
      expect(find.text('Buffering'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('a stall says Still loading, which is the honest one', (
      tester,
    ) async {
      await tester.pumpWidget(host(const BufferingBadge(stalled: true)));
      expect(find.text('Still loading'), findsOneWidget);
      expect(find.text('Buffering'), findsNothing);
    });

    testWidgets('it is a badge over the picture, not a takeover', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          // Sized the way the player places it: centred over a 16:9 frame, so
          // the badge takes its own width rather than the frame's.
          const SizedBox(
            width: 360,
            height: 200,
            child: Center(child: BufferingBadge(stalled: false)),
          ),
        ),
      );
      // Small enough to leave the frame visible around it.
      final size =
          tester.getSize(find.byKey(const ValueKey('buffering-badge')));
      expect(size.width, lessThan(200));
      expect(size.height, lessThan(60));
    });

    testWidgets('an indeterminate spinner may animate forever', (
      tester,
    ) async {
      await tester.pumpWidget(host(const BufferingBadge(stalled: false)));
      // Two frames is enough to prove it did not settle into an error state.
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);
    });
  });

  group('the lock', () {
    testWidgets('the pill says Locked and unlocks on a tap', (tester) async {
      var unlocked = 0;
      await tester.pumpWidget(host(LockPill(onUnlock: () => unlocked++)));
      expect(find.text('Locked'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('lock-pill')));
      await tester.pump();
      expect(unlocked, 1);
    });

    testWidgets('it is the only control, so it stays visible', (tester) async {
      await tester.pumpWidget(host(LockPill(onUnlock: () {})));
      final size = tester.getSize(find.byKey(const ValueKey('lock-pill')));
      // A thumb-sized target: an unlock you cannot hit is a locked player.
      expect(size.height, greaterThanOrEqualTo(28));
      expect(size.width, greaterThan(size.height));
    });

    testWidgets('without a handler it is inert rather than broken', (
      tester,
    ) async {
      await tester.pumpWidget(host(const LockPill(onUnlock: null)));
      await tester.tap(find.byKey(const ValueKey('lock-pill')));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('screen readers hear what it does', (tester) async {
      await tester.pumpWidget(host(LockPill(onUnlock: () {})));
      final semantics =
          tester.getSemantics(find.byKey(const ValueKey('lock-pill')));
      expect(semantics.label, contains('Unlock'));
    });
  });
}
