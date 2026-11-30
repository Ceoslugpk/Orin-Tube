import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:material_ui/material_ui.dart';
import 'package:orintube/app/header_bar.dart';
import 'package:orintube/app/orin_app.dart';
import 'package:orintube/app/nav_scope.dart';
import 'package:orintube/data/library.dart';
import 'package:orintube/data/orin_api.dart';
import 'package:orintube/data/session.dart';
import 'package:orintube/design/tokens.dart';
import 'package:orintube/features/home/home_page.dart';

import 'fake_transport.dart';

/// Two audit findings, pinned so they cannot come back.
///
/// 1. Text on a screen with no `Material` ancestor is drawn in Flutter's error
///    style — monospace with a yellow double underline. Every pushed route
///    (History, Downloads, Saved, Shorts, Search, Settings) was in that state.
/// 2. Only the player page had a visible way back. A tab is not a dead end:
///    every screen except Home needs a chevron, and it has to do what the system
///    back gesture does.
void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('orin-audit');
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
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }

  /// Every rendered text run that carries an underline.
  List<String> underlined(WidgetTester tester) {
    final found = <String>[];
    for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
      final span = rich.text;
      span.visitChildren((child) {
        if (child is! TextSpan) return true;
        final style = child.style;
        if (style?.decoration != null &&
            style!.decoration != TextDecoration.none &&
            style.decoration!.contains(TextDecoration.underline)) {
          found.add(child.text ?? '');
        }
        return true;
      });
      if (span is TextSpan && span.style?.decoration != null) {
        if (span.style!.decoration!.contains(TextDecoration.underline)) {
          found.add(span.text ?? '');
        }
      }
    }
    return found;
  }

  group('the yellow underline', () {
    test('no style in the type scale can inherit a decoration', () {
      // Flutter merges a widget's style over its ancestor's, and only names it
      // sets win. Naming `TextDecoration.none` is what makes the error style's
      // yellow underline impossible, whichever widget tree the text lands in.
      final styles = <String, TextStyle>{
        'display': OrinType.display,
        'title': OrinType.title,
        'headline': OrinType.headline,
        'body': OrinType.body,
        'caption': OrinType.caption,
        'micro': OrinType.micro,
        'numeric': OrinType.numeric,
      };
      styles.forEach((name, style) {
        expect(style.decoration, TextDecoration.none, reason: name);
      });
    });

    testWidgets('text with no Material ancestor renders merges clean', (
      tester,
    ) async {
      // `MaterialApp(home: X)` gives X the error DefaultTextStyle and no Material,
      // which is the situation a pushed route was in.
      await tester.pumpWidget(
        MaterialApp(home: Text('no material here', style: OrinType.body)),
      );
      expect(underlined(tester), isEmpty);
    });

    testWidgets('a pushed route has no underlined text', (tester) async {
      await boot(tester);
      await tester.pumpWidget(const OrinApp());
      await tester.pump(const Duration(milliseconds: 2000)); // the splash holds the first 1.5 s
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));

      // History is pushed over the shell from the sidebar — and the real pages
      // do not carry their own Scaffold, so neither does this. The raw TextStyle
      // is deliberate: it is what a page that is not using the type scale at all
      // would render, so this test measures the Material ancestor and nothing else.
      Navigator.of(tester.element(find.byType(HomePage))).push(
        MaterialPageRoute<void>(
          builder: (_) => Padding(
            padding: const EdgeInsets.all(24),
            child: Text('History', style: TextStyle(fontSize: 20)),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(underlined(tester), isEmpty);
    });
  });

  group('a way back from everywhere', () {
    testWidgets('Home has no chevron, a tab does, and it goes Home', (
      tester,
    ) async {
      await boot(tester);
      await tester.pumpWidget(const OrinApp());
      await tester.pump(const Duration(milliseconds: 2000)); // the splash holds the first 1.5 s
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));

      expect(find.byType(OrinBackButton), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 320));
      expect(find.byType(OrinBackButton), findsOneWidget);

      await tester.tap(find.byType(OrinBackButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 320));

      final offstage = tester.widgetList<Offstage>(
        find.ancestor(
          of: find.byType(HomePage).first,
          matching: find.byType(Offstage),
        ),
      );
      expect(offstage.every((o) => !o.offstage), isTrue);
      expect(find.byType(OrinBackButton), findsNothing);
    });

    testWidgets('Escape does what the chevron promises', (tester) async {
      await boot(tester);
      await tester.pumpWidget(const OrinApp());
      await tester.pump(const Duration(milliseconds: 2000)); // the splash holds the first 1.5 s
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));

      await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 320));
      expect(find.byType(OrinBackButton), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 320));
      expect(find.byType(OrinBackButton), findsNothing);
    });

    testWidgets('a standalone header pops the route it is on', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const Scaffold(
                        body: OrinHeaderBar(title: 'Pushed'),
                      ),
                    ),
                  ),
                  child: const Text('push'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('push'));
      await tester.pumpAndSettle();
      expect(find.byType(OrinBackButton), findsOneWidget);

      await tester.tap(find.byType(OrinBackButton));
      await tester.pumpAndSettle();
      expect(find.byType(OrinBackButton), findsNothing);
      expect(find.text('Pushed'), findsNothing);
    });
  });
}
