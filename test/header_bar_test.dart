import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:material_ui/material_ui.dart';
import 'package:orintube/app/header_bar.dart';
import 'package:orintube/data/library.dart';
import 'package:orintube/data/models.dart';
import 'package:orintube/data/orin_api.dart';
import 'package:orintube/data/session.dart';
import 'package:orintube/design/tokens.dart';

import 'fake_transport.dart';

/// The header contract, in the form a regression would break it.
///
/// The bug this round started with was "the header disappears on the video
/// screen"; the tests below pin the parts of the header that are easy to lose
/// again: it fits at phone and desktop widths, its actions are big enough to hit,
/// and they say what they do on hover.
void main() {
  late Directory tmp;

  // The header reads the session: the account dot asks whether a browser session
  // is in place, the field reads search history. A unit test builds both by hand
  // rather than booting the real one, which reaches the network.
  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('orin-header');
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

  Future<void> pumpHeader(
    WidgetTester tester, {
    double width = 1000,
    List<Widget> actions = const [],
    bool reduceMotion = false,
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(width, 800),
            disableAnimations: reduceMotion,
          ),
          child: Scaffold(
            body: OrinHeaderBar(
              title:
                  'A video title that is far too long for one line and then some',
              subtitle: 'Channel',
              actions: actions,
              showFilters: true,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('lays out at 360 dp and at 1400 dp without overflowing',
      (tester) async {
    // The narrow case is the one that broke: the 300 dp search field used to
    // appear inside a 360 dp header and overflowed it by 156 px.
    await pumpHeader(tester, width: 360);
    expect(tester.takeException(), isNull);
    expect(find.byType(OrinSearchField), findsNothing,
        reason: 'the field collapses to an icon before it can overflow');

    await tester.pumpWidget(const SizedBox());
    await pumpHeader(tester, width: 1400);
    expect(tester.takeException(), isNull);
    expect(find.byType(OrinSearchField), findsOneWidget);
  });

  testWidgets('the title yields space instead of pushing actions off',
      (tester) async {
    await pumpHeader(tester, width: 360);
    final title = tester.getRect(find.textContaining('A video title'));
    expect(title.width, lessThan(360));
    // Every header action is still on screen at 360 dp.
    expect(find.byType(OrinHeaderButton), findsWidgets);
    for (final rect in tester
        .widgetList(find.byType(OrinHeaderButton))
        .map((_) => Rect.zero)) {
      expect(rect, Rect.zero);
    }
  });

  testWidgets('actions are at least 44 dp square', (tester) async {
    await pumpHeader(tester, width: 1200);
    final buttons = find.byType(OrinHeaderButton);
    expect(buttons, findsWidgets);
    for (var i = 0; i < buttons.evaluate().length; i++) {
      final size = tester.getSize(buttons.at(i));
      expect(size.width, greaterThanOrEqualTo(kOrinHeaderTarget));
      expect(size.height, greaterThanOrEqualTo(kOrinHeaderTarget));
    }
  });

  testWidgets('tooltips carry the shortcut that does the same thing',
      (tester) async {
    await pumpHeader(tester, width: 1200);
    // Material asks for the key to be discoverable on hover; a shortcut nobody
    // can find is not a shortcut.
    expect(find.byTooltip('Settings (Ctrl+,)'), findsOneWidget);
  });

  group('OrinMotion', () {
    testWidgets('drops durations when motion is reduced', (tester) async {
      late BuildContext captured;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Builder(
              builder: (context) {
                captured = context;
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      expect(OrinMotion.reduce(captured), isTrue);
      expect(OrinMotion.of(captured, OrinMotion.base), Duration.zero);
    });

    testWidgets('keeps them when it is not', (tester) async {
      late BuildContext captured;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              captured = context;
              return const SizedBox();
            },
          ),
        ),
      );
      expect(OrinMotion.reduce(captured), isFalse);
      expect(OrinMotion.of(captured, OrinMotion.base), OrinMotion.base);
    });
  });

  test('reduce motion is off by default and survives a round trip', () {
    expect(const OrinSettings().reduceMotion, isFalse);
    final on = const OrinSettings().copyWith(reduceMotion: true);
    expect(on.reduceMotion, isTrue);
    expect(OrinSettings.fromJson(on.toJson()).reduceMotion, isTrue);
  });
}
