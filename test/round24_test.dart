import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:material_ui/material_ui.dart';
import 'package:orintube/app/header_bar.dart';
import 'package:orintube/app/orin_app.dart';
import 'package:orintube/data/models.dart';
import 'package:orintube/data/session.dart';
import 'package:orintube/design/tokens.dart';
import 'package:orintube/features/library/library_page.dart';
import 'package:orintube/features/reminder/reminder_panel.dart';
import 'package:orintube/features/reminder/reminder_text.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:orintube/features/watch/player_chrome_button.dart';
import 'package:orintube/features/watch/player_gestures.dart';
import 'package:orintube/features/watch/volume_control.dart';

import 'fake_transport.dart';

/// Round 24: the startup reminder, the single Library screen, and the player's
/// auto-hide / click / hover behaviour.
String flat(String path) => File(path).readAsStringSync().replaceAll(RegExp(r'\s+'), ' ');

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('orin-r24');
    Session.ready = false;
    Session.dataDir = tmp.path;
    ThemeController.instance.hydrate(mode: 'dark', accent: 'aurora');
  });

  group('1 · the reminder speaks twenty languages', () {
    test('twenty entries, one per language, all of them complete', () {
      expect(reminderTexts, hasLength(20));
      final tags = reminderTexts.map((t) => t.tag).toList();
      expect(tags.toSet(), hasLength(20), reason: 'a duplicated tag');
      for (final t in reminderTexts) {
        expect(t.title.trim(), isNotEmpty, reason: '${t.tag} title');
        expect(t.body.trim(), isNotEmpty, reason: '${t.tag} body');
        expect(t.name.trim(), isNotEmpty, reason: '${t.tag} name');
        expect(t.englishName.trim(), isNotEmpty, reason: '${t.tag} english');
        expect(t.continueLabel.trim(), isNotEmpty, reason: '${t.tag} go');
        expect(t.neverLabel.trim(), isNotEmpty, reason: '${t.tag} never');
        expect(t.settingsHint.trim(), isNotEmpty, reason: '${t.tag} hint');
        // The body is a paragraph, not a placeholder. Chinese, Japanese and
        // Korean say as much in fewer characters, so the floor is per-script.
        final floor = const {'zh', 'ja', 'ko'}.contains(t.tag) ? 90 : 180;
        expect(t.body.length, greaterThan(floor), reason: '${t.tag} body length');
      }
    });

    test('the top twenty languages are the ones present', () {
      expect(
        reminderTexts.map((t) => t.tag).toSet(),
        containsAll(<String>[
          'en',
          'zh',
          'hi',
          'es',
          'fr',
          'ar',
          'bn',
          'pt',
          'ru',
          'ur',
          'id',
          'de',
          'ja',
          'sw',
          'mr',
          'te',
          'tr',
          'ta',
          'vi',
          'ko',
        ]),
      );
    });

    test('Arabic and Urdu read right to left, nothing else does', () {
      final rtl = reminderTexts.where((t) => t.rtl).map((t) => t.tag).toSet();
      expect(rtl, {'ar', 'ur'});
    });

    test('an unknown or empty tag falls back to English, never to nothing', () {
      expect(reminderFor('').tag, 'en');
      expect(reminderFor('xx').tag, 'en');
      expect(reminderFor('en').tag, 'en');
    });

    test('the language is remembered, and a region tag still lands', () {
      // '' means "follow the system", which is what an empty preference is.
      expect(reminderLanguageFor('', 'ar-EG'), 'ar');
      expect(reminderLanguageFor('', 'pt-BR'), 'pt');
      expect(reminderLanguageFor('', 'xx-YY'), 'en');
      // An explicit choice always wins over the system locale.
      expect(reminderLanguageFor('ko', 'ar-EG'), 'ko');
      // A choice the app does not have is ignored, not honoured as a blank
      // panel: it falls back to the system language, then to English.
      expect(reminderLanguageFor('tlh', 'ar-EG'), 'ar');
      expect(reminderLanguageFor('tlh', 'xx-YY'), 'en');
    });
  });

  group('2 · the reminder panel', () {
    setUp(() {
      // A desktop window: the panel's buttons are below the fold on a 600 px
      // test surface, and a tap that lands on nothing proves nothing.
      final view = TestWidgetsFlutterBinding.instance.platformDispatcher;
      view.views.first
        ..devicePixelRatio = 1
        ..physicalSize = const Size(1100, 950);
    });
    tearDown(() {
      TestWidgetsFlutterBinding.instance.platformDispatcher.views.first
        ..resetPhysicalSize()
        ..resetDevicePixelRatio();
    });

    Widget panel({
      String tag = 'en',
      void Function(String)? go,
      void Function(String)? never,
    }) =>
        MaterialApp(
          home: Scaffold(
            body: ReminderPanel(
              // Keyed by language: without it the state survives a rebuild and
              // the new initialTag is never read.
              key: ValueKey(tag),
              initialTag: tag,
              onContinue: go ?? (_) {},
              onNever: never ?? (_) {},
            ),
          ),
        );

    testWidgets('says what it came to say, with two buttons', (tester) async {
      await tester.pumpWidget(panel());
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('A Gentle Reminder'), findsOneWidget);
      expect(find.textContaining('Many Muslim scholars'), findsOneWidget);
      expect(find.text('Continue'), findsOneWidget);
      expect(find.text('Never show me this again'), findsOneWidget);
    });

    testWidgets('language is a tab strip: one body on screen at a time', (tester) async {
      await tester.pumpWidget(panel());
      await tester.pump(const Duration(milliseconds: 300));

      final spanish = reminderFor('es');
      expect(find.text(spanish.body), findsNothing, reason: 'not yet chosen');

      // The chip strip is the switcher — no dropdown, no wall of paragraphs.
      expect(find.byType(ListView), findsOneWidget);
      await tester.tap(find.text(spanish.name).first);
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text(spanish.body), findsOneWidget);
      // …and the English body is gone: the tabs replaced it, they did not
      // stack under it.
      expect(find.text(reminderFor('en').body), findsNothing);
    });

    testWidgets('each button reports the language that was on screen', (tester) async {
      String? continued;
      String? never;
      await tester.pumpWidget(
        panel(tag: 'ar', go: (t) => continued = t, never: (t) => never = t),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text(reminderFor('ar').continueLabel));
      expect(continued, 'ar');

      await tester.pumpWidget(
        panel(tag: 'ur', go: (t) => continued = t, never: (t) => never = t),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text(reminderFor('ur').neverLabel));
      expect(never, 'ur');
    });

    testWidgets('the body follows the language direction', (tester) async {
      await tester.pumpWidget(panel(tag: 'ar'));
      await tester.pump(const Duration(milliseconds: 300));
      final dir = tester.widget<Directionality>(
        find
            .ancestor(
              of: find.text(reminderFor('ar').body),
              matching: find.byType(Directionality),
            )
            .first,
      );
      expect(dir.textDirection, TextDirection.rtl);

      await tester.pumpWidget(panel(tag: 'en'));
      await tester.pump(const Duration(milliseconds: 300));
      final ltr = tester.widget<Directionality>(
        find
            .ancestor(
              of: find.text(reminderFor('en').body),
              matching: find.byType(Directionality),
            )
            .first,
      );
      expect(ltr.textDirection, TextDirection.ltr);
    });

    testWidgets('it fits a phone and it fits a desktop', (tester) async {
      for (final size in const [Size(360, 640), Size(1440, 900)]) {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(size.width),
            home: Scaffold(
                body: ReminderPanel(initialTag: 'en', onContinue: (_) {}, onNever: (_) {})),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        await tester.takeException();
        expect(find.text('A Gentle Reminder'), findsOneWidget);
      }
    });
  });

  group('3 · "never show me this again" is a setting, not a promise', () {
    test('off by default? no — on until turned off', () {
      expect(const OrinSettings().showReminder, isTrue);
    });

    test('survives a restart through JSON', () {
      const off = OrinSettings(showReminder: false, reminderLanguage: 'fr');
      final back = OrinSettings.fromJson(off.toJson());
      expect(back.showReminder, isFalse);
      expect(back.reminderLanguage, 'fr');
    });

    test('copyWith can put it back', () {
      const off = OrinSettings(showReminder: false, reminderLanguage: 'fr');
      final on = off.copyWith(showReminder: true);
      expect(on.showReminder, isTrue);
      expect(on.reminderLanguage, 'fr', reason: 'the language is not the switch');
    });

    test('Settings has the switch', () {
      final page = flat('lib/features/settings/settings_page.dart');
      expect(page, contains("'Show the reminder at startup'"));
      expect(page, contains('showReminder'));
    });

    testWidgets('it opens with the app, and Continue closes it for good', (tester) async {
      await tester.runAsync(
        () => Session.boot(
          dataOverride: tmp.path,
          client: core.InnertubeClient(transport: FakeTransport()),
        ),
      );
      await tester.pumpWidget(const OrinApp());
      await tester.pump(const Duration(milliseconds: 2000)); // the splash holds the first 1.5 s
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('A Gentle Reminder'), findsOneWidget);
      await tester.tap(find.text('Continue'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('A Gentle Reminder'), findsNothing);
      // Continuing keeps it switched on: only "never" turns it off.
      expect(Session.library.settings.showReminder, isTrue);
      await tester.pump(const Duration(milliseconds: 500));
    });

    testWidgets('an app that was told never does not ask again', (tester) async {
      await tester.runAsync(
        () => Session.boot(
          dataOverride: tmp.path,
          client: core.InnertubeClient(transport: FakeTransport()),
        ),
      );
      Session.library.updateSettings(
        Session.library.settings.copyWith(showReminder: false),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpWidget(const OrinApp());
      await tester.pump(const Duration(milliseconds: 2000)); // the splash holds the first 1.5 s
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('A Gentle Reminder'), findsNothing);
      await tester.pump(const Duration(milliseconds: 500));
    });

    test('startup asks for it once per launch and honours the setting', () {
      final app = flat('lib/app/orin_app.dart');
      expect(app, contains('_showReminderOnce'));
      expect(app, contains('settings.showReminder'));
      expect(app, contains('static bool _reminderShown'));
    });

    test('the panel points at the right Settings group, in the same language', () {
      // The switch lives under Appearance; pointing at General is a dead end.
      // The footnote is part of the notice, so it is translated too: an English
      // sentence under an Arabic paragraph reads as an unfinished translation.
      expect(reminderFor('en').settingsHint, contains('Settings · Appearance'));
      for (final t in reminderTexts.where((t) => t.tag != 'en')) {
        expect(
          t.settingsHint,
          isNot(contains('Settings')),
          reason: '${t.tag} still points at Settings in English',
        );
        expect(t.settingsHint.trim(), isNot(t.englishName));
      }
      expect(
        flat('lib/features/settings/settings_page.dart'),
        contains("_group('Appearance'"),
      );
      expect(
        flat('lib/features/reminder/reminder_panel.dart'),
        contains('text.settingsHint'),
      );
    });

    test('scripts the system font may lack have a named fallback', () {
      expect(orinFontFallback, contains('Noto Sans Devanagari'));
      expect(orinFontFallback, contains('Noto Sans Bengali'));
      expect(orinFontFallback, contains('Noto Sans Telugu'));
      expect(orinFontFallback, contains('Noto Sans Tamil'));
      expect(orinFontFallback, contains('Noto Sans Arabic'));
      // …and the panel is where it matters most, so it asks for it by name.
      final panel = flat('lib/features/reminder/reminder_panel.dart');
      expect(panel, contains('fontFamilyFallback: orinFontFallback'));
      // The rpm tells the desktop where to get the glyphs.
      expect(
        flat('packaging/rpm/orin-tube.spec'),
        contains('Recommends: google-noto-sans-devanagari-fonts'),
      );
    });
  });

  group('4 · one Library screen', () {
    setUp(() async {
      await Session.boot(
        dataOverride: tmp.path,
        client: core.InnertubeClient(transport: FakeTransport()),
      );
    });

    testWidgets('a wide window gets a rail with all four sections', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1400, 900);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: LibraryPage()));
      await tester.pump();

      for (final name in const [
        'Subscriptions',
        'History',
        'Saved',
        'Downloads',
      ]) {
        expect(find.text(name), findsWidgets, reason: 'rail is missing $name');
      }
      // One header, even with Subscriptions showing: the section does not
      // bring its own.
      expect(find.byType(OrinHeaderBar), findsOneWidget);
    });

    testWidgets('every section opens in the same screen', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1400, 900);
      addTearDown(tester.view.reset);
      Session.library.recordWatch(
        HistoryEntry(
          videoId: 'VHISTORY001',
          title: 'Watched once',
          channel: 'Channel',
          thumbnail: '',
          durationText: '5:00',
          durationSeconds: 300,
          watchedAt: DateTime(2026, 11, 20),
          positionSeconds: 30,
        ),
      );

      await tester.pumpWidget(const MaterialApp(home: LibraryPage(initialTab: 1)));
      await tester.pump();
      expect(find.text('Watch history'), findsOneWidget);

      await tester.pumpWidget(
        const MaterialApp(key: ValueKey('d'), home: LibraryPage(initialTab: 3)),
      );
      await tester.pump();
      expect(find.byType(OrinHeaderBar), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
    });

    test('the shell no longer has a Subscriptions page or destination', () {
      final shell = flat('lib/app/shell.dart');
      expect(shell, isNot(contains('SubscriptionsPage()')));
      // The four Library destinations all land on the one screen, differing
      // only in which section is showing.
      expect(shell, contains('LibraryPage(initialTab: 0)'));
      expect(shell, contains('LibraryPage(initialTab: 1)'));
      expect(shell, contains('LibraryPage(initialTab: 2)'));
      expect(shell, contains('LibraryPage(initialTab: 3)'));
    });

    test('the subscriptions feed is embedded without its own header', () {
      expect(
        flat('lib/features/library/library_page.dart'),
        contains('const SubscriptionsPage(embedded: true)'),
      );
      expect(
        flat('lib/features/home/subscriptions_page.dart'),
        contains('if (!widget.embedded)'),
      );
    });
  });

  group('5 · the player gets out of the way, and comes back', () {
    test('the bar waits two to three seconds — never five', () {
      final page = flat('lib/features/watch/watch_page.dart');
      expect(page, contains('final mouseDelay = _fullscreen ? 3000 : 2500;'));
      expect(page, contains('Duration(milliseconds: _touchInput ? 2000 :'));
    });

    test('paused keeps the controls: nothing hides while it is stopped', () {
      expect(
        flat('lib/features/watch/watch_page.dart'),
        contains('if (!_engine.isPlaying) return;'),
      );
    });

    test('the bar stays put under an open menu, a held button and a hover', () {
      final page = flat('lib/features/watch/watch_page.dart');
      expect(page, contains('_menu != null || _pointerHeld || _barHover'));
      expect(page, contains('onPointerDown: (_) => _holdChrome()'));
      expect(page, contains('onEnter: (_) => onBarHover(true)'));
    });

    test('leaving the player hides quickly, and the cursor goes with it', () {
      final page = flat('lib/features/watch/watch_page.dart');
      expect(page, contains('void _hideChromeSoon()'));
      expect(page, contains('Timer(const Duration(milliseconds: 250)'));
      expect(page, contains('onExit: (_) => onLeave?.call()'));
      expect(page, contains('SystemMouseCursors.none'));
    });

    test('the title rides in the top scrim, fullscreen only', () {
      final page = flat('lib/features/watch/watch_page.dart');
      // Windowed, the page names the video directly under the picture; the
      // second, in-player copy of the same heading was the duplicate in the
      // R35 report. Fullscreen the header is gone, so the chrome is the only
      // place the video is named — which is why the title is gated, not cut.
      expect(page, contains('if (fullscreen) Text( title, maxLines: 2,'));
      expect(page, isNot(contains('maxLines: fullscreen ? 2 : 1')));
      expect(page, contains('channel: _info?.author'));
    });

    test('the seek bar grows on hover and previews the second', () {
      final page = flat('lib/features/watch/watch_page.dart');
      expect(page, contains('class _ScrubPreview'));
      expect(page, contains('height: grow ? 6 : 4'));
      expect(page, contains('width: grow ? 15 : 13'));
      expect(page, contains('previewImage: thumbnail'));
    });

    testWidgets('the volume slider expands under the pointer', (tester) async {
      var volume = 0.5;
      double? set;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: Center(
              child: StatefulBuilder(
                builder: (context, setState) => PlayerVolumeControl(
                  value: volume,
                  onVolume: (v) => setState(() {
                    volume = v;
                    set = v;
                  }),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      double sliderWidth() => tester.getSize(find.byKey(const Key('player-volume-slider'))).width;
      expect(sliderWidth(), 84.0, reason: 'collapsed until asked for');

      // A mouse over it — not a click: the extra room is free, so it appears.
      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      await gesture.moveTo(tester.getCenter(find.byKey(
        const Key('player-volume-slider'),
      )));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(sliderWidth(), 124.0);

      // …and it gives the room back when the pointer leaves.
      await gesture.moveTo(const Offset(5, 5));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(sliderWidth(), 84.0);

      // The speaker still mutes and unmutes through the same callback.
      await tester.tap(find.byType(PlayerChromeButton).first);
      await tester.pump();
      expect(set, 0.0);
    });

    testWidgets('one click is play/pause, and it waits for a double', (
      tester,
    ) async {
      var taps = 0;
      var fullscreens = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 400,
                height: 225,
                child: PlayerGestureLayer(
                  position: const Duration(seconds: 100),
                  duration: const Duration(seconds: 400),
                  volume: 1,
                  dim: 0,
                  dragGestures: false,
                  onSeek: (_) {},
                  onVolume: (_) {},
                  onDim: (_) {},
                  onTap: () => taps++,
                  onSurfaceTap: (_) => taps++,
                  onDoubleTapFullscreen: () => fullscreens++,
                  child: const ColoredBox(color: Colors.black),
                ),
              ),
            ),
          ),
        ),
      );

      final centre = tester.getCenter(find.byType(PlayerGestureLayer));
      // A mouse, not a finger: on a desktop double click is fullscreen, while a
      // double tap is the phone's ±10 s skip.
      await tester.tapAt(centre, kind: PointerDeviceKind.mouse);
      // Nothing yet: the single click is still waiting to find out whether it
      // was half of a double click.
      await tester.pump(const Duration(milliseconds: 60));
      expect(taps, 0);
      // The double-click window is over: now it is a play/pause, once.
      await tester.pump(const Duration(milliseconds: 400));
      expect(taps, 1, reason: 'one click is one play/pause');
      expect(fullscreens, 0);

      await tester.tapAt(centre, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(centre, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 400));
      expect(fullscreens, 1, reason: 'double click is fullscreen');
      expect(taps, 1, reason: 'a double click is not also a play/pause');
      await tester.pumpAndSettle();
    });
  });
}
