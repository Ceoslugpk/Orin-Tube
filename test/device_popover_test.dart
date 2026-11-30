// The account popover, painted.
//
// Regression test for the bug the user reported as "shitty yellow lines": the
// card is an overlay entry, an overlay entry is outside any `Material`, and
// `MaterialApp` therefore hands it `_errorTextStyle` — red monospace with a
// **double yellow underline** (`decorationColor: 0xFFFFFF00`,
// `TextDecorationStyle.double`). `TextStyle.merge` keeps an inherited
// `decoration` when the incoming style does not set one, so every line in the
// card was painted with two yellow rules under it while the glyphs looked right.
//
// A widget test cannot see pixels, but it can see the style that would be
// painted, which is where the bug was.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:material_ui/material_ui.dart';
import 'package:orintube/data/session.dart';
import 'package:orintube/features/settings/device_popover.dart';

import 'fake_transport.dart';

void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('orin-popover');
  });

  tearDown(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<void> open(WidgetTester tester) async {
    await tester.runAsync(
      () => Session.boot(
        dataOverride: tmp.path,
        client: core.InnertubeClient(transport: FakeTransport()),
      ),
    );
    await tester
        .pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox())));
    final context = tester.element(find.byType(Scaffold));
    // Not awaited: the future completes when the popover is dismissed.
    showDevicePopover(context, anchor: const Offset(0, 80));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
  }

  testWidgets('the card opens with the prompt and the import action',
      (tester) async {
    await open(tester);
    expect(find.text('This device'), findsOneWidget);
    expect(
      find.text('Import your cookies for a better experience.'),
      findsOneWidget,
    );
    expect(find.text('Import cookies from browser'), findsOneWidget);
  });

  testWidgets('no line is underlined, and none carries the fallback style',
      (tester) async {
    await open(tester);

    // The style the card's text actually inherits.
    final element = tester.element(find.text('This device'));
    final inherited = DefaultTextStyle.of(element).style;
    expect(
      inherited.decoration ?? TextDecoration.none,
      TextDecoration.none,
      reason: 'overlay text is inheriting MaterialApp\'s _errorTextStyle',
    );
    expect(inherited.decorationColor, isNot(const Color(0xFFFFFF00)));
    expect(inherited.fontFamily, isNot('monospace'));

    // And every painted line in the card, one by one.
    final painted = tester
        .widgetList<RichText>(
          find.descendant(
            of: find.byType(Material),
            matching: find.byType(RichText),
          ),
        )
        .map((r) => r.text.style)
        .whereType<TextStyle>()
        .toList();
    expect(painted, isNotEmpty);
    for (final style in painted) {
      expect(style.decoration ?? TextDecoration.none, TextDecoration.none);
      expect(style.decorationColor, isNot(const Color(0xFFFFFF00)));
    }
  });

  testWidgets('the card lives under a Material, which is what fixes it',
      (tester) async {
    await open(tester);
    expect(
      find.ancestor(
        of: find.text('Import cookies from browser'),
        matching: find.byType(Material),
      ),
      findsWidgets,
    );
  });
}
