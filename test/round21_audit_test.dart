import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:material_ui/material_ui.dart';
import 'package:orintube/data/models.dart';
import 'package:orintube/data/session.dart';
import 'package:orintube/design/orin_glass.dart';
import 'package:orintube/design/orin_icon.dart';
import 'package:orintube/design/orin_icons.dart';
import 'package:orintube/features/watch/download_activity.dart';
import 'package:orintube/features/watch/download_pill.dart';
import 'package:orintube/features/watch/player_gestures.dart';

import 'fake_transport.dart';

/// Round 21 — the two things reported, proven at the level they were reported
/// at: a cancel you can reach while the download is running, and a single click
/// on the picture that plays or pauses.
void main() {
  group('the download pill cancels in place', () {
    Future<(List<String>, List<String>)> pump(
      WidgetTester tester, {
      required String state,
      double progress = 0,
      bool canCancel = true,
    }) async {
      final taps = <String>[];
      final cancels = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: DownloadPill(
                state: state,
                progress: progress,
                onTap: () => taps.add(state),
                onCancel: canCancel ? () => cancels.add(state) : null,
              ),
            ),
          ),
        ),
      );
      return (taps, cancels);
    }

    testWidgets('while running, the × cancels and the pill itself does not', (
      tester,
    ) async {
      final (taps, cancels) = await pump(
        tester,
        state: 'running',
        progress: .42,
      );
      expect(find.text('42%'), findsOneWidget);

      // The × is drawn from the Orin sprite, not from Material icons.
      final x = find.byWidgetPredicate(
        (w) => w is OrinIcon && w.asset == OrinIcons.x,
      );
      expect(x, findsOneWidget);
      await tester.tap(x);
      await tester.pump();

      expect(cancels, ['running']);
      // The tap must not fall through to the pill body and open a sheet instead.
      expect(taps, isEmpty);
    });

    testWidgets('tapping the pill body still reports the tap', (tester) async {
      final (taps, cancels) = await pump(
        tester,
        state: 'running',
        progress: .1,
      );
      await tester.tap(find.text('10%'));
      await tester.pump();
      expect(taps, ['running']);
      expect(cancels, isEmpty);
    });

    testWidgets('a finished download has no × — deleting lives on its own page',
        (
      tester,
    ) async {
      await pump(tester, state: 'done', progress: 1);
      expect(find.text('Saved'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) => w is OrinIcon && w.asset == OrinIcons.x,
        ),
        findsNothing,
      );
    });

    testWidgets('a failed row reads Retry instead of a label that looks idle', (
      tester,
    ) async {
      await pump(tester, state: 'failed');
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Download'), findsNothing);
    });
  });

  group('the download status sheet', () {
    late Directory tmp;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('orin-r21');
      Session.ready = false;
      Session.dataDir = tmp.path;
    });

    tearDown(() async {
      try {
        await tmp.delete(recursive: true);
      } catch (_) {}
    });

    Future<List<DownloadAction>> pumpSheet(
      WidgetTester tester,
      DownloadEntry entry, {
      bool paused = false,
    }) async {
      await tester.runAsync(
        () => Session.boot(
          dataOverride: tmp.path,
          client: core.InnertubeClient(transport: FakeTransport()),
        ),
      );
      // Pause before the sheet is built, and without resuming afterwards: a
      // resume starts the pump, and the pump owns a 1 s ticker that outlives the
      // widget tree.
      if (paused) Session.queue.pause();
      Session.library.upsertDownload(entry);
      final picked = <DownloadAction>[];
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: DownloadActivitySheet(
                videoId: entry.videoId,
                onClose: () {},
                onAction: picked.add,
              ),
            ),
          ),
        ),
      );
      // Not pumpAndSettle: a queued download shows an indeterminate bar, which
      // never settles by design.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      // The library's write debounce is a 400 ms timer; letting it fire keeps the
      // test from ending with a pending timer.
      await tester.pump(const Duration(milliseconds: 600));
      return picked;
    }

    DownloadEntry entry({
      String state = 'running',
      int received = 0,
      int total = 0,
    }) =>
        DownloadEntry(
          videoId: 'r21videoid',
          title: 'A video being downloaded',
          channel: 'Channel',
          videoPath: '',
          audioPath: '',
          container: 'webm',
          state: state,
          receivedBytes: received,
          totalBytes: total,
          maxHeight: 720,
          audioQuality: 'high',
        );

    testWidgets('a running download offers Cancel, and the cancel is reported',
        (
      tester,
    ) async {
      final picked = await pumpSheet(
        tester,
        entry(received: 5 * 1024 * 1024, total: 10 * 1024 * 1024),
      );
      expect(find.text('Downloading'), findsOneWidget);
      expect(find.text('50 %'), findsOneWidget);
      // The bytes are the row's, not a guess.
      expect(find.textContaining('5.0 MB of 10 MB'), findsOneWidget);

      await tester.tap(find.text('Cancel download'));
      await tester.pump();
      expect(picked, [DownloadAction.cancel]);
    });

    testWidgets('a paused queue says so and offers to resume', (tester) async {
      final picked =
          await pumpSheet(tester, entry(state: 'queued'), paused: true);

      expect(find.text('Queue paused'), findsOneWidget);
      expect(find.text('Resume queue'), findsOneWidget);
      await tester.tap(find.text('Remove from queue'));
      await tester.pump();
      expect(picked, [DownloadAction.cancel]);
    });

    testWidgets('a finished download offers Delete, not Cancel',
        (tester) async {
      final picked = await pumpSheet(
        tester,
        entry(state: 'done', received: 1024, total: 1024),
      );
      expect(find.text('Saved for offline'), findsOneWidget);
      expect(find.text('Cancel download'), findsNothing);
      await tester.tap(find.text('Delete file'));
      await tester.pump();
      expect(picked, [DownloadAction.delete]);
    });

    testWidgets('the sheet is one glass panel, not a stack of them', (
      tester,
    ) async {
      await pumpSheet(tester, entry());
      expect(find.byType(OrinGlass), findsOneWidget);
    });
  });

  group('one click on the picture', () {
    Widget host({
      required List<int> taps,
      bool? playing = true,
      VoidCallback? onChrome,
    }) =>
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 400,
                height: 225,
                child: PlayerGestureLayer(
                  position: const Duration(seconds: 30),
                  duration: const Duration(seconds: 300),
                  volume: 1,
                  dim: 0,
                  isPlaying: playing,
                  onSeek: (_) {},
                  onVolume: (_) {},
                  onDim: (_) {},
                  onTap: () => onChrome?.call(),
                  onSurfaceTap: (kind) => taps.add(kind.index),
                  child: const ColoredBox(color: Colors.black),
                ),
              ),
            ),
          ),
        );

    testWidgets('is reported to the page, with the device that made it', (
      tester,
    ) async {
      final taps = <int>[];
      var chrome = 0;
      await tester.pumpWidget(host(taps: taps, onChrome: () => chrome++));
      await tester.tapAt(tester.getCenter(find.byType(PlayerGestureLayer)));
      await tester.pump(const Duration(milliseconds: 400));

      expect(taps, hasLength(1));
      // The chrome toggle is not the click's job any more.
      expect(chrome, 0);
    });

    testWidgets('flashes the glyph it applied, so the click is not silent', (
      tester,
    ) async {
      final taps = <int>[];
      await tester.pumpWidget(host(taps: taps, playing: true));
      await tester.tapAt(tester.getCenter(find.byType(PlayerGestureLayer)));
      await tester.pump(const Duration(milliseconds: 320));
      await tester.pump(const Duration(milliseconds: 60));

      // Playing → the click pauses, so the disc shows a pause glyph.
      expect(find.byType(PlayPauseFlash), findsOneWidget);
      final glyph = tester.widget<OrinIcon>(
        find.descendant(
          of: find.byType(PlayPauseFlash),
          matching: find.byType(OrinIcon),
        ),
      );
      expect(glyph.asset, OrinIcons.pause);
    });

    /// The player's composition: a gesture layer under a chrome whose scrim is a
    /// gradient. [wrapped] is the difference between a picture you can click and
    /// a picture with a dead zone the size of its own control bar.
    Widget chromeOverPlayer({
      required List<int> taps,
      required bool wrapped,
    }) {
      final scrim = const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xA6000000), Color(0x00000000)],
          ),
        ),
      );
      final Column controls = Column(
        children: const [
          Spacer(),
          Padding(padding: EdgeInsets.all(8)),
        ],
      );
      return MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 400,
              height: 225,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  PlayerGestureLayer(
                    position: Duration.zero,
                    duration: const Duration(minutes: 5),
                    volume: 1,
                    dim: 0,
                    onSeek: (_) {},
                    onVolume: (_) {},
                    onDim: (_) {},
                    onTap: () {},
                    onSurfaceTap: (kind) => taps.add(kind.index),
                    child: const ColoredBox(color: Colors.black),
                  ),
                  if (wrapped)
                    Stack(
                      fit: StackFit.expand,
                      children: [
                        IgnorePointer(child: scrim),
                        controls,
                      ],
                    )
                  else
                    // The shape that shipped: `Container(decoration: <gradient>,
                    // child: Column(...))`. A BoxDecoration answers a hit test
                    // with "yes, that point is inside me", so every pixel of the
                    // player became chrome and no click ever reached the picture.
                    Container(decoration: scrim.decoration, child: controls),
                ],
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('reaches the picture through the chrome scrim', (tester) async {
      final taps = <int>[];
      await tester.pumpWidget(chromeOverPlayer(taps: taps, wrapped: true));
      final centre = tester.getCenter(find.byType(PlayerGestureLayer).first);
      await tester.tapAt(Offset(centre.dx, centre.dy - 40));
      await tester.pump(const Duration(milliseconds: 400));
      expect(taps, isNotEmpty);
    });

    testWidgets('and would not, if the scrim were not inside an IgnorePointer',
        (
      tester,
    ) async {
      // Kept as a test rather than a comment: this is the exact regression, and
      // it is invisible in a screenshot — the picture looks fine either way.
      final taps = <int>[];
      await tester.pumpWidget(chromeOverPlayer(taps: taps, wrapped: false));
      final centre = tester.getCenter(find.byType(PlayerGestureLayer).first);
      await tester.tapAt(Offset(centre.dx, centre.dy - 40));
      await tester.pump(const Duration(milliseconds: 400));
      expect(taps, isEmpty);
    });
  });

  group('source guards', () {
    final watch = File('lib/features/watch/watch_page.dart').readAsStringSync();
    final library =
        File('lib/features/library/library_page.dart').readAsStringSync();
    final queue = File('lib/data/download_queue.dart').readAsStringSync();

    test('the click path does not special-case touch into "chrome only"', () {
      final body = watch.substring(
        watch.indexOf('void _onSurfaceTap('),
        watch.indexOf('/// PiP where the platform has it'),
      );
      expect(body, contains('_engine.toggle()'));
      expect(body, isNot(contains('_toggleChrome();')));
    });

    test('the offline player is a player: gestures, not just a button', () {
      final offline = library.substring(
        library.indexOf('class _OfflinePlayerPageState'),
      );
      expect(offline, contains('PlayerGestureLayer('));
      expect(offline, contains('onSurfaceTap:'));
    });

    test('the queue tells a pause apart from a failure', () {
      expect(queue, contains('on core.DownloadCancelled'));
      expect(queue, contains("state: 'queued'"));
      expect(queue, isNot(contains('mark(\'failed\')')));
    });

    test('cancel is reachable from the player, not only from the library', () {
      expect(watch, contains('DownloadAction.cancel'));
      // Whitespace-insensitive: the formatter decides where this expression
      // breaks, and a guard that fails on a line break is guarding the layout,
      // not the behaviour.
      expect(
        watch.replaceAll(RegExp(r'\s+'), ' '),
        contains('onCancel: _download == null'),
      );
    });
  });
}
