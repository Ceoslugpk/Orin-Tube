import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:material_ui/material_ui.dart';
import 'package:orintube/app/header_bar.dart';
import 'package:orintube/data/models.dart';
import 'package:orintube/data/session.dart';
import 'package:orintube/design/media_widgets.dart';
import 'package:orintube/design/orin_icon.dart';
import 'package:orintube/design/orin_icons.dart';
import 'package:orintube/design/orin_overlays.dart';
import 'package:orintube/design/tokens.dart';
import 'package:orintube/features/library/library_page.dart';
import 'package:orintube/features/watch/download_pill.dart';
import 'package:orintube/features/watch/player_gestures.dart';
import 'package:orintube/features/watch/player_sheets.dart';
import 'package:orintube/features/watch/related_paging.dart';

import 'fake_transport.dart';

/// Round 23: the fifteen defects from the desktop player and library pass.
///
/// Where a fix lives in a private method of a 3 500-line page, the test is a
/// source guard — the same pattern `round21_audit_test.dart` uses. Where the
/// fix is a widget or a function, it is exercised directly.
String src(String path) => File(path).readAsStringSync();

String flat(String path) => src(path).replaceAll(RegExp(r'\s+'), ' ');

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('orin-r23');
    Session.ready = false;
    Session.dataDir = tmp.path;
  });

  group('1 · the Download pill matches the pills beside it', () {
    test('one metric, and both pills take it', () {
      expect(OrinSize.actionPill, 34.0);
      expect(
        flat('lib/features/watch/download_pill.dart'),
        contains('height: OrinSize.actionPill'),
      );
      expect(
        flat('lib/features/watch/watch_page.dart'),
        contains('height: OrinSize.actionPill'),
      );
      // The old shape sized itself from padding, which is what let the 20 dp
      // ring make it two pixels taller than a 15 dp glyph.
      expect(
        flat('lib/features/watch/download_pill.dart'),
        isNot(contains('vertical: 6')),
      );
    });

    testWidgets('the rendered pill is exactly that tall', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: DownloadPill(state: '', progress: 0, onTap: () {}),
            ),
          ),
        ),
      );
      final pill = tester.getSize(
        find
            .ancestor(
              of: find.text('Download'),
              matching: find.byType(SizedBox),
            )
            .first,
      );
      expect(pill.height, OrinSize.actionPill);
    });
  });

  group('2 · dismissing the quality menu does not restart the video', () {
    test('a null pick returns before any track is switched', () {
      final page = src('lib/features/watch/watch_page.dart');
      final open = page.indexOf('Future<void> _openQuality(');
      final body = page.substring(open, open + 2600);
      expect(body, contains('if (!mounted || picked == null) return;'));
      // …and the switch still happens for a real choice.
      expect(body, contains('switchVideo'));
    });
  });

  group('3 · the bar does not hide itself from under the pointer', () {
    test('hovering the bar parks the hide timer, and fullscreen waits longer',
        () {
      final page = flat('lib/features/watch/watch_page.dart');
      expect(page, contains('bool _barHover = false;'));
      expect(page, contains('_menu != null || _pointerHeld || _barHover'));
      expect(page, contains('final mouseDelay = _fullscreen ? 3000 : 2500;'));
      expect(page, contains('onEnter: (_) => onBarHover(true)'));
      expect(page, contains('onExit: (_) => onBarHover(false)'));
    });
  });

  group('4 · no black rectangle between videos', () {
    test('the thumbnail covers a video texture with no frame in it', () {
      final page = flat('lib/features/watch/watch_page.dart');
      expect(
        page,
        contains('(engine.isCompleted || !engine.hasPicture)'),
      );
      // …and it is fetched when the stream opens, not when it is needed.
      expect(page, contains('precacheImage(NetworkImage(warm), context)'));
    });
  });

  group('5 · every toast is the same small glass pill', () {
    test('no SnackBar survives anywhere in lib', () {
      final hits = <String>[];
      for (final f in Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))) {
        if (f.readAsStringSync().contains('showSnackBar')) hits.add(f.path);
      }
      expect(hits, isEmpty);
    });

    testWidgets('showOrinToast draws a glass pill, and replaces itself',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showOrinToast(context, 'Added to queue'),
                  child: const Text('go'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Added to queue'), findsOneWidget);
      expect(find.byType(OrinPopupSurface), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      // Small: the pill is a caption at 11.5 and the surface is tier sm.
      final surface = tester.widget<OrinPopupSurface>(
        find.byType(OrinPopupSurface),
      );
      expect(surface.tier, OrinGlassTier.sm);
      final text = tester.widget<Text>(find.text('Added to queue'));
      expect(text.style?.fontSize, 11.5);
    });

    testWidgets('the player toast is the same one', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showPlayerToast(context, 'Timer set'),
                  child: const Text('go'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(OrinPopupSurface), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  group('6 · no mouse gestures on the desktop player', () {
    Widget host({
      required bool dragGestures,
      required List<Duration> seeks,
      required List<double> volumes,
      required List<double> dims,
    }) =>
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 400,
                height: 225,
                child: PlayerGestureLayer(
                  dragGestures: dragGestures,
                  position: const Duration(seconds: 60),
                  duration: const Duration(seconds: 400),
                  volume: .8,
                  dim: 0,
                  onSeek: seeks.add,
                  onVolume: volumes.add,
                  onDim: dims.add,
                  onTap: () {},
                  child: const ColoredBox(color: Colors.black),
                ),
              ),
            ),
          ),
        );

    testWidgets('with drags off, a drag across the picture does nothing',
        (tester) async {
      final seeks = <Duration>[];
      final volumes = <double>[];
      final dims = <double>[];
      await tester.pumpWidget(
        host(
          dragGestures: false,
          seeks: seeks,
          volumes: volumes,
          dims: dims,
        ),
      );
      final centre = tester.getCenter(find.byType(PlayerGestureLayer));
      // Right half, upwards: the phone's volume gesture.
      await tester.dragFrom(
        Offset(centre.dx + 120, centre.dy + 60),
        const Offset(0, -80),
      );
      await tester.pump();
      // Left half, upwards: the phone's brightness gesture.
      await tester.dragFrom(
        Offset(centre.dx - 120, centre.dy + 60),
        const Offset(0, -80),
      );
      await tester.pump();
      // Anywhere, sideways: scrubbing.
      await tester.dragFrom(centre, const Offset(120, 0));
      await tester.pump();
      // Flush the double-tap recogniser's timer, or the test ends with one
      // pending and fails on that instead of on the behaviour.
      await tester.pump(const Duration(milliseconds: 500));
      expect(volumes, isEmpty);
      expect(dims, isEmpty);
      expect(seeks, isEmpty);
    });

    testWidgets('with drags on — a touch screen — they still work',
        (tester) async {
      final seeks = <Duration>[];
      final volumes = <double>[];
      final dims = <double>[];
      await tester.pumpWidget(
        host(
          dragGestures: true,
          seeks: seeks,
          volumes: volumes,
          dims: dims,
        ),
      );
      final centre = tester.getCenter(find.byType(PlayerGestureLayer));
      await tester.dragFrom(centre, const Offset(120, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(seeks, isNotEmpty);
    });

    test('volume lives on the arrow keys, and the player wires them', () {
      final page = flat('lib/features/watch/watch_page.dart');
      expect(page, contains('LogicalKeyboardKey.arrowUp'));
      expect(page, contains('LogicalKeyboardKey.arrowDown'));
      expect(page, contains('_engine.setVolume((_engine.volume + .05)'));
      // The browser-mouse handlers are configured off on a desktop build.
      expect(page, contains('dragGestures: !_desktopGestures'));
    });

    test('the duplicate "Play next" pill is gone', () {
      final page = src('lib/features/watch/watch_page.dart');
      expect(page.contains("label: 'Play next'"), isFalse);
    });
  });

  group('7 · the queue sheet is the download sheet', () {
    test('same shell, same close button, no drag handle', () {
      final queue = flat('lib/features/watch/queue_sheet.dart');
      expect(queue, contains('OrinGlass('));
      expect(queue, contains('radius: OrinRadius.xl'));
      expect(queue, contains('onTap: onClose'));
      expect(queue, contains('OrinIcons.x'));
      expect(
        queue.contains('width: 38'),
        isFalse,
        reason: 'the drag handle belonged to the other design',
      );
      // and the download sheet opens the same way
      final download = flat('lib/features/watch/download_sheet.dart');
      expect(download, contains('OrinGlass('));
      expect(download, contains('OrinIcons.x'));
    });
  });

  group('8 · Up next never runs out', () {
    Video v(String id) => Video(
          id: id,
          title: id,
          channel: 'c',
          views: '',
          when: '',
          duration: '',
          h1: .6,
          h2: .4,
        );

    test('a page is appended, duplicates dropped, order kept', () {
      final merged = mergeRelated(
        [v('a'), v('b')],
        [v('b'), v('c'), v('a'), v('d')],
      );
      expect(merged.map((e) => e.id), ['a', 'b', 'c', 'd']);
    });

    test('empty ids are dropped, because a row without one cannot be keyed',
        () {
      expect(mergeRelated([], [v(''), v('a')]).map((e) => e.id), ['a']);
    });

    test('the api keeps the continuation token and offers a next page', () {
      final api = flat('lib/data/orin_api.dart');
      expect(api, contains('nextPage: feed.nextPage'));
      expect(api, contains('Future<RelatedBundle> relatedMore('));
      final page = flat('lib/features/watch/watch_page.dart');
      expect(page, contains('_relatedNext = bundle.nextPage;'));
      expect(page, contains('relatedMore(widget.videoId, token)'));
      expect(page, contains('_upNextScroll.addListener(_maybeLoadRelated)'));
      // the old cap is gone — only the comment about it still says so
      expect(page.contains('in _related.take('), isFalse);
    });
  });

  group('9 · the description has a copy button', () {
    test('it copies the text and says so', () {
      final page = src('lib/features/watch/watch_page.dart');
      expect(page, contains('class _CopyDescriptionButton'));
      expect(page, contains('Clipboard.setData(ClipboardData(text: text))'));
      expect(page, contains("showOrinToast(context, 'Description copied')"));
      expect(OrinIcons.all, contains(OrinIcons.copy));
      expect(File('assets/icons/copy.svg').existsSync(), isTrue);
    });
  });

  group('10 · the settings gear follows the theme', () {
    testWidgets('it repaints in the palette of the new mode', (tester) async {
      ThemeController.instance.hydrate(mode: 'dark', accent: 'aurora');
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: OrinHeaderButton(
                asset: OrinIcons.settings,
                tooltip: 'Settings',
                onTap: _noop,
              ),
            ),
          ),
        ),
      );
      final dark = tester.widget<OrinIcon>(find.byType(OrinIcon)).color;
      expect(dark, OrinColor.ink2);

      ThemeController.instance.hydrate(mode: 'light', accent: 'aurora');
      await tester.pump();
      final light = tester.widget<OrinIcon>(find.byType(OrinIcon)).color;
      expect(light, OrinColor.ink2);
      expect(
        light,
        isNot(dark),
        reason: 'the glyph must be dark ink on paper, not the white it was '
            'built with in dark mode',
      );
      ThemeController.instance.hydrate(mode: 'dark', accent: 'aurora');
    });
  });

  group('11 · one Library screen, subscriptions included', () {
    testWidgets('four sections, subscriptions among them', (tester) async {
      await tester.runAsync(
        () => Session.boot(
          dataOverride: tmp.path,
          client: core.InnertubeClient(transport: FakeTransport()),
        ),
      );
      await tester.pumpWidget(const MaterialApp(home: LibraryPage()));
      await tester.pump();
      // Subscriptions is a section of the Library now, not a tab of its own and
      // not a separate page: one screen, one place to look.
      expect(find.text('Subscriptions'), findsWidgets);
      expect(find.text('History'), findsWidgets);
      expect(find.text('Saved'), findsWidgets);
      expect(find.text('Downloads'), findsWidgets);
      expect(
        flat('lib/features/library/library_page.dart'),
        contains('static const _sections = <({'),
      );
      // …and the standalone page is gone from the shell's page list.
      expect(
        flat('lib/app/shell.dart'),
        isNot(contains('SubscriptionsPage()')),
      );
    });
  });

  group('12 · the library sections are built for a window', () {
    testWidgets('history is a grid at every width: one shape, no phone variant',
        (tester) async {
      await tester.runAsync(
        () => Session.boot(
          dataOverride: tmp.path,
          client: core.InnertubeClient(transport: FakeTransport()),
        ),
      );
      for (var i = 0; i < 6; i++) {
        Session.library.recordWatch(
          HistoryEntry(
            videoId: 'VHISTORY00$i',
            title: 'Watched $i',
            channel: 'Channel $i',
            thumbnail: '',
            durationText: '5:00',
            durationSeconds: 300,
            watchedAt: DateTime(2026, 11, 20 - i),
            positionSeconds: 30,
          ),
        );
      }

      // The test view is 3x by default; a desktop window is 1x, and 2400/3 =
      // 800 logical would keep the page on its phone layout.
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1400, 900);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const MaterialApp(home: LibraryPage(initialTab: 1)),
      );
      await tester.pump();
      expect(find.byType(VideoGrid), findsOneWidget);
      expect(find.text('Watch history'), findsOneWidget);
      expect(find.text('Clear history'), findsOneWidget);

      // The same page on a phone-width window keeps the grid *and* the section
      // rail: the chip strip that used to replace the rail here made one screen
      // look like two, and the rail's counts are the reason to pick a section.
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpWidget(
        const MaterialApp(
          key: ValueKey('phone'),
          home: LibraryPage(initialTab: 1),
        ),
      );
      await tester.pump();
      expect(find.byType(VideoGrid), findsOneWidget);
      expect(find.text('Watched 5'), findsWidgets);
      // The rail is there at both sizes; narrow, it is icons with tooltips
      // rather than a strip of chips.
      expect(find.byTooltip('Downloads'), findsOneWidget);
      // Let the tab/hover animations finish, so the test does not end with a
      // timer pending.
      await tester.pump(const Duration(seconds: 1));
    });

    test('downloads keep a reading width and use card rows', () {
      final page = flat('lib/features/library/library_page.dart');
      expect(page, contains('class _DownloadRow'));
      expect(page, contains('(MediaQuery.sizeOf(context).width - 1040)'));
      expect(page, contains('class _SectionHeader'));
    });
  });

  group('13 · the mini player never keeps a video it no longer has', () {
    test('a page that starts playing clears the card', () {
      final page = flat('lib/features/watch/watch_page.dart');
      expect(
        page,
        contains(
          'if (PlaybackHost.instance.info?.videoId != widget.videoId) '
          '{ PlaybackHost.instance.release(); }',
        ),
      );
    });

    test('back from the player minimises instead of stopping', () {
      final page = flat('lib/features/watch/watch_page.dart');
      expect(page, contains('if (_info != null) { unawaited(_minimise());'));
      // …and the header chevron — the back button you can actually see — goes
      // through the same door instead of popping the route itself.
      expect(page, contains('onBack: _goBack'));
    });
  });
}

void _noop() {}
