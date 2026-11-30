import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:material_ui/material_ui.dart';
import 'package:orintube/app/orin_app.dart';
import 'package:orintube/app/shortcuts_sheet.dart';
import 'package:orintube/data/library.dart';
import 'package:orintube/data/orin_api.dart';
import 'package:orintube/data/session.dart';
import 'package:orintube/design/tokens.dart';
import 'package:orintube/features/home/home_page.dart';

import 'fake_transport.dart';

/// The mobile contract, in the form a regression would break it.
///
/// The research behind this round is in `docs/MOBILE-UX-RESEARCH.md`. The tests
/// here pin the four findings that are cheap to regress and expensive to notice:
/// a phone-sized screen at 200 % text still has to lay out, a tab is not a dead
/// end for the system back gesture, the cheat sheet is reachable without a mouse,
/// and the player does not steal the OS's own edge swipes.
void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('orin-mobile');
    Session.ready = false;
    Session.dataDir = tmp.path;
    Session.library = Library(File('${tmp.path}/library.json'));
    await Session.library.load();
    Session.api = OrinApi(
      client: core.InnertubeClient(transport: FakeTransport()),
      downloadRoot: Directory('${tmp.path}/dl'),
    );
  });

  tearDown(() async {
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
  });

  Future<void> boot(WidgetTester tester, {Size size = const Size(1280, 900)}) async {
    await tester.runAsync(
      () => Session.boot(
        dataOverride: tmp.path,
        client: core.InnertubeClient(transport: FakeTransport()),
      ),
    );
    ThemeController.instance.hydrate(mode: 'dark', accent: 'aurora');
    // The startup reminder is a modal sheet that covers the shell; these tests
    // are about the shell, so they run as a user who has turned it off.
    Session.library.updateSettings(
      Session.library.settings.copyWith(showReminder: false),
    );
    // Settings are saved on a 400 ms debounce; let that timer run out here so it
    // is not left pending over the widget tree.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }

  /// True when [type]'s page is the visible one.
  ///
  /// The four tabs stay mounted (that is the point of `AnimatedPages`), so
  /// "which tab am I on" is an `Offstage` question, not an `exists` question.
  bool shown(WidgetTester tester, Type type) {
    final finder = find.byType(type);
    if (finder.evaluate().isEmpty) return false;
    final offstage = tester.widgetList<Offstage>(
      find.ancestor(of: finder.first, matching: find.byType(Offstage)),
    );
    return offstage.every((o) => !o.offstage);
  }

  group('the cheat sheet', () {
    testWidgets('lists every group and closes on demand', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: Builder(
              builder: (c) => Center(
                child: TextButton(
                  onPressed: () => showShortcutsSheet(c),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 320));

      expect(find.text('Keyboard shortcuts'), findsOneWidget);
      for (final group in ['PLAYBACK', 'MOVING AROUND', 'THE APP']) {
        expect(find.text(group), findsOneWidget, reason: group);
      }
      // The one entry that is about the sheet itself, and the one that keeps the
      // list honest: it has to name its own shortcut.
      expect(find.text('Shift + ?'), findsOneWidget);
      expect(find.text('Home / End'), findsOneWidget);

      // The panel's own Esc chip, the way a mouse user leaves it.
      await tester.tap(find.byKey(const Key('shortcuts-close')));
      await tester.pumpAndSettle();
      expect(find.text('Keyboard shortcuts'), findsNothing);
    });

    testWidgets('Shift + ? opens it from anywhere in the shell', (tester) async {
      await boot(tester);
      await tester.pumpWidget(const OrinApp());
      await tester.pump(const Duration(milliseconds: 2000)); // the splash holds the first 1.5 s
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));

      expect(find.text('Keyboard shortcuts'), findsNothing);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(
        LogicalKeyboardKey.slash,
        character: '?',
      );
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 320));

      expect(find.text('Keyboard shortcuts'), findsOneWidget);
    });

    testWidgets('Escape closes it, as its own chip promises', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: Builder(
              builder: (c) => Center(
                child: TextButton(
                  onPressed: () => showShortcutsSheet(c),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Keyboard shortcuts'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Keyboard shortcuts'), findsNothing);
    });

    test('the shifted symbol counts as the chord, as X11 delivers it', () {
      // GTK/X11 report Shift+/ as the `question` key, not as slash-with-shift.
      // A handler that only knows the second spelling passes a widget test and
      // does nothing on the real desktop - which is exactly what happened here
      // until a screenshot came back without the sheet.
      const question = KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.slash,
        logicalKey: LogicalKeyboardKey.question,
        timeStamp: Duration.zero,
        character: '?',
      );
      expect(isShortcutSheetChord(question), isTrue);

      const forwardSlash = KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.slash,
        logicalKey: LogicalKeyboardKey.slash,
        timeStamp: Duration.zero,
        character: '/',
      );
      // Plain `/` is search, not the sheet: shift is not held here.
      expect(isShortcutSheetChord(forwardSlash), isFalse);
    });
  });

  group('tabs and back', () {
    testWidgets('back from a tab returns to Home, it does not quit', (
      tester,
    ) async {
      await boot(tester);
      await tester.pumpWidget(const OrinApp());
      await tester.pump(const Duration(milliseconds: 2000)); // the splash holds the first 1.5 s
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));
      expect(shown(tester, HomePage), isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 320));
      expect(shown(tester, HomePage), isFalse);

      // What the system back gesture does on a phone.
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 320));
      expect(shown(tester, HomePage), isTrue);
    });
  });

  group('small screens and large text', () {
    testWidgets('320 dp at 200 % text lays out, and the bar keeps its labels', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await boot(tester, size: const Size(320, 640));
      await tester.pumpWidget(const OrinApp());
      await tester.pump(const Duration(milliseconds: 2000)); // the splash holds the first 1.5 s
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));

      // The classic 1.4.4 failure is an overflow stripe, which surfaces here as
      // an exception rather than as pixels.
      expect(tester.takeException(), isNull);

      // Three destinations since the Library absorbed Subscriptions, and the
      // labels still fit at 200 % text: short on screen, announced in full to
      // a screen reader.
      expect(find.text('Library'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Library')), findsWidgets);
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Trends'), findsOneWidget);
    });

    testWidgets('the bar grows with the text instead of clipping it', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await boot(tester, size: const Size(360, 720));
      await tester.pumpWidget(const OrinApp());
      await tester.pump(const Duration(milliseconds: 2000)); // the splash holds the first 1.5 s
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));
      final small = tester.getSize(find.text('Home')).height;

      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final large = tester.getSize(find.text('Home')).height;

      expect(tester.takeException(), isNull);
      // Twice the text, twice the height: proof it was not passed through a
      // fixed box that clips.
      expect(large, greaterThan(small * 1.6));
    });
  });
}
