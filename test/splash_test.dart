import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orintube/app/splash_gate.dart';
import 'package:orintube/data/diagnostics.dart';

/// The splash, as a gate rather than a picture.
///
/// Three things can go wrong here and all three are silent on a phone: the
/// splash never leaves (a boot that throws, or a floor that is awaited in the
/// wrong order), it leaves too early (a warm start shows a flicker of logo), or
/// it keeps animating behind the app (a ticker that was never disposed, which
/// costs frames forever). Each of those is a test below.
Widget _host(Widget child, {bool stillMotion = false}) => MaterialApp(
      home: stillMotion
          ? MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: child,
            )
          : child,
    );

/// The opacity of every fade in the splash, in tree order: the mark first, the
/// wordmark second. `FadeTransition` rather than `Opacity` because the wordmark
/// sits outside the orbit's builder — a plain `Opacity` there keeps whatever
/// value the first frame gave it, which is how this splash first shipped with
/// an invisible wordmark.
List<double> _opacities(WidgetTester tester) => tester
    .widgetList<FadeTransition>(
      // Scoped to the splash: a MaterialApp route brings its own fades, and
      // those are always at 1.
      find.descendant(
        of: find.byType(OrinSplash),
        matching: find.byType(FadeTransition),
      ),
    )
    .map((f) => f.opacity.value)
    .toList();

void main() {
  group('the gate', () {
    testWidgets('the app opens on the splash, not on an empty frame',
        (tester) async {
      final boot = Completer<void>();
      await tester.pumpWidget(
        _host(SplashGate(boot: boot.future, child: const Text('shell'))),
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byType(OrinSplash), findsOneWidget);
      expect(find.text('shell'), findsNothing);
      boot.complete();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
    });

    testWidgets('the shell arrives once the boot and the floor are both done',
        (tester) async {
      final boot = Completer<void>();
      await tester.pumpWidget(
        _host(SplashGate(boot: boot.future, child: const Text('shell'))),
      );
      await tester.pump(const Duration(milliseconds: 100));
      boot.complete();
      // The floor is 900 ms; a boot that finishes instantly must not cut the
      // animation off at 100 ms, which reads as a flicker.
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(OrinSplash), findsOneWidget);

      await tester.pump(orinSplashMinimum);
      await tester.pump(orinSplashFade);
      expect(find.text('shell'), findsOneWidget);
      expect(find.byType(OrinSplash), findsNothing);
    });

    testWidgets(
        'a slow boot keeps the splash up instead of showing a shell '
        'that has no library yet', (tester) async {
      final boot = Completer<void>();
      await tester.pumpWidget(
        _host(SplashGate(boot: boot.future, child: const Text('shell'))),
      );
      await tester.pump(const Duration(seconds: 3));
      expect(find.byType(OrinSplash), findsOneWidget);
      expect(find.text('shell'), findsNothing);

      boot.complete();
      await tester.pump(orinSplashMinimum);
      await tester.pump(orinSplashFade);
      expect(find.text('shell'), findsOneWidget);
    });

    testWidgets('a boot that throws still hands over', (tester) async {
      final boot = Completer<void>();
      await tester.pumpWidget(
        _host(SplashGate(boot: boot.future, child: const Text('shell'))),
      );
      await tester.pump(const Duration(milliseconds: 100));
      boot.completeError(Exception('settings.json is not JSON'));
      await tester.pump(orinSplashMinimum);
      await tester.pump(orinSplashFade);

      expect(
        find.text('shell'),
        findsOneWidget,
        reason: 'a splash that never ends is worse than an empty library',
      );
      expect(
        Diagnostics.events.map((e) => e.label),
        contains('Startup'),
        reason: 'the failure has to be somewhere the user can find it',
      );
    });

    testWidgets('no boot means no splash', (tester) async {
      await tester.pumpWidget(
        _host(const SplashGate(boot: null, child: Text('shell'))),
      );
      await tester.pump();
      expect(find.text('shell'), findsOneWidget);
      expect(find.byType(OrinSplash), findsNothing);
    });
  });

  group('the splash itself', () {
    testWidgets('carries the mark and the name', (tester) async {
      await tester.pumpWidget(_host(const OrinSplash()));
      await tester.pump(const Duration(milliseconds: 1200));

      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Image &&
              w.image is AssetImage &&
              (w.image as AssetImage).assetName == 'assets/brand/orin_mark.png',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Orin'), findsOneWidget);
      expect(find.textContaining('Tube'), findsOneWidget);
    });

    testWidgets('the animation settles: both fades reach full and stay there',
        (tester) async {
      await tester.pumpWidget(_host(const OrinSplash()));
      await tester.pump(const Duration(milliseconds: 60));
      final early = _opacities(tester);
      await tester.pump(const Duration(milliseconds: 1200));
      final settled = _opacities(tester);

      expect(early, isNotEmpty);
      expect(early.first, lessThan(.9), reason: 'the mark fades up');
      expect(
        early.last,
        0,
        reason: 'the wordmark comes last, not with the mark',
      );
      expect(settled, everyElement(1.0));
    });

    testWidgets('reduced motion paints the finished state and starts nothing',
        (tester) async {
      await tester.pumpWidget(_host(const OrinSplash(), stillMotion: true));
      await tester.pump();

      expect(find.byType(OrinSplash), findsOneWidget);
      expect(
        tester.binding.transientCallbackCount,
        0,
        reason: 'no ticker may be running: that is what reduced motion means',
      );
      expect(_opacities(tester), everyElement(1.0));
    });

    testWidgets('the orbit stops when the splash goes away', (tester) async {
      final boot = Completer<void>()..complete();
      await tester.pumpWidget(
        _host(SplashGate(boot: boot.future, child: const Text('shell'))),
      );
      await tester.pump(orinSplashMinimum);
      await tester.pump(orinSplashFade);
      await tester.pumpAndSettle();
      expect(
        tester.binding.transientCallbackCount,
        0,
        reason: 'a splash that keeps ticking behind the app costs every frame',
      );
    });
  });
}
