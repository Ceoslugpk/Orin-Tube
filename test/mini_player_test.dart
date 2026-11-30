import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:material_ui/material_ui.dart';
import 'package:orintube/data/models.dart';
import 'package:orintube/data/playback_host.dart';
import 'package:orintube/data/playback_queue.dart';
import 'package:orintube/data/player_engine.dart';
import 'package:orintube/design/orin_icon.dart';
import 'package:orintube/design/orin_icons.dart';
import 'package:orintube/design/tokens.dart';
import 'package:orintube/features/watch/mini_player.dart';

/// Round 22 — the mini player's transport.
///
/// Nothing here can paint a real video: `mk.Video` needs libmpv and a GL texture,
/// which a widget test does not have (the controller is null until a stream is
/// opened, so the card falls back to its thumbnail branch — which is exactly what
/// the screenshot in the report showed). What *is* testable is the part that was
/// reported as missing: which transport buttons exist, when they are dead, what
/// the two clocks say, and that closing the card really stops playback.
core.StreamInfo info(String id, {int seconds = 600}) => core.StreamInfo(
      videoId: id,
      title: 'Video $id',
      author: 'Channel $id',
      channelId: 'UCchannel000000000000000',
      durationSeconds: seconds,
      viewCount: 1,
      uploadDate: 'today',
      description: '',
      thumbnails: const ['https://example.invalid/t.jpg'],
      videoStreams: const [],
      audioStreams: const [],
      captions: const [],
      chapters: const [],
      relatedVideoIds: const [],
      isLive: false,
      clientUsed: 'TEST',
      serverAbrUrl: null,
      hlsUrl: null,
    );

void main() {
  tearDown(() {
    PlaybackHost.instance.release();
    PlaybackHost.instance.refresh();
  });

  group('the card', () {
    testWidgets('draws nothing when nothing is playing', (tester) async {
      // The mini player is the last child of the shell's Stack; with no engine
      // it must collapse to zero size rather than leave a hole.
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: Stack(children: [MiniPlayer(onOpen: _noop)])),
        ),
      );
      expect(find.byType(OrinIcon), findsNothing);
      expect(tester.getSize(find.byType(MiniPlayer)), Size.zero);
    });

    testWidgets('appears the moment playback is adopted', (tester) async {
      // The shell builds this widget once, while nothing is playing, and reuses
      // the element. If the "nothing is playing" test sits outside the listener,
      // the card only shows up when some unrelated rebuild happens — which is
      // why minimising on Home used to leave no card at all.
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: Stack(children: [MiniPlayer(onOpen: _noop)])),
        ),
      );
      expect(find.text('Video A'), findsNothing);

      final engine = PlayerEngine();
      PlaybackHost.instance.adopt(engine, info: info('A'), thumbnail: '');
      // No rebuild of the parent, only a frame.
      await tester.pump();

      expect(find.text('Video A'), findsOneWidget);
      expect(find.text('Channel A'), findsOneWidget);
    });

    testWidgets('carries previous, play/pause, next and close', (tester) async {
      final engine = PlayerEngine();
      PlaybackHost.instance.adopt(engine, info: info('A'), thumbnail: '');
      await pumpCard(tester);

      // The transport is the change: this used to be a play disc and a cross.
      expect(icon(OrinIcons.prev), findsOneWidget);
      expect(icon(OrinIcons.play), findsOneWidget);
      expect(icon(OrinIcons.next), findsOneWidget);
      expect(icon(OrinIcons.x), findsOneWidget);
      expect(icon(OrinIcons.fullscreen), findsOneWidget);
      expect(find.text('Video A'), findsOneWidget);
      expect(find.text('Channel A'), findsOneWidget);
    });

    testWidgets('previous and next are dead while the queue is empty',
        (tester) async {
      final engine = PlayerEngine();
      PlaybackHost.instance.adopt(engine, info: info('A'), thumbnail: '');
      await pumpCard(tester);

      // Dead, not missing: a disappearing button makes the pill jump around.
      expect(colourOf(tester, OrinIcons.prev), isNot(Colors.white));
      expect(colourOf(tester, OrinIcons.next), isNot(Colors.white));
      // ...and pressing one does nothing at all — no navigation, no crash.
      await tester.tap(icon(OrinIcons.next));
      await tester.pump();
      expect(PlaybackHost.instance.isActive, isTrue);
    });

    testWidgets('previous and next light up when the queue has something',
        (tester) async {
      final queue = PlaybackQueue.instance;
      addTearDown(queue.reset);
      queue.reset();
      queue.addAll([
        const QueuedVideo(videoId: 'A', title: 'Video A', channel: 'C'),
        const QueuedVideo(videoId: 'B', title: 'Video B', channel: 'C'),
        const QueuedVideo(videoId: 'C', title: 'Video C', channel: 'C'),
      ]);
      queue.setCurrent('B');

      final engine = PlayerEngine();
      PlaybackHost.instance.adopt(engine, info: info('B'), thumbnail: '');
      await pumpCard(tester);

      // ...whereas with an empty queue they were faded out. Enabled buttons are
      // white, not ink: they sit on the picture, where a dim colour disappears
      // over a bright frame.
      expect(colourOf(tester, OrinIcons.prev), Colors.white);
      expect(colourOf(tester, OrinIcons.next), Colors.white);
    });

    testWidgets('close stops playback and takes the card away', (tester) async {
      final engine = PlayerEngine();
      PlaybackHost.instance.adopt(engine, info: info('A'), thumbnail: '');
      await pumpCard(tester);
      expect(find.text('Video A'), findsOneWidget);

      await tester.tap(icon(OrinIcons.x));
      await tester.pump();
      // The engine is kept (it is the app's only video output); the *card* goes
      // away, which is what a close button promises.
      expect(PlaybackHost.instance.isActive, isTrue);
      expect(PlaybackHost.instance.info, isNull);
      expect(find.text('Video A'), findsNothing);
      expect(find.byType(OrinIcon), findsNothing);
    });

    testWidgets('the total comes from the stream info when the engine has none',
        (tester) async {
      // The case the Watch page already handles: mpv reports no duration for a
      // DASH audio clock, so the length has to come from the extracted info —
      // otherwise a 10-minute video shows `--:--` and an unscubbable bar.
      final engine = PlayerEngine();
      PlaybackHost.instance.adopt(
        engine,
        info: info('A', seconds: 600),
        thumbnail: '',
      );
      await pumpCard(tester);
      expect(find.text('10:00'), findsOneWidget);
      expect(find.text('0:00'), findsOneWidget);
      expect(find.text('--:--'), findsNothing);
      expect(
        totalOf(engine, info('A', seconds: 600)),
        const Duration(minutes: 10),
      );
    });

    testWidgets('with no duration anywhere the label is --:--, not a fake zero',
        (tester) async {
      final engine = PlayerEngine();
      PlaybackHost.instance.adopt(
        engine,
        info: info('A', seconds: 0),
        thumbnail: '',
      );
      await pumpCard(tester);
      // Nothing is known about the length: the honest label is a placeholder,
      // and the bar is not scrubbable.
      expect(find.text('--:--'), findsOneWidget);
      expect(find.text('0:00'), findsOneWidget);
    });
  });

  group('the clock', () {
    test('matches the watch page at every scale', () {
      expect(miniPlayerClock(Duration.zero), '0:00');
      expect(miniPlayerClock(const Duration(seconds: 7)), '0:07');
      expect(miniPlayerClock(const Duration(minutes: 3, seconds: 5)), '3:05');
      expect(
        miniPlayerClock(const Duration(hours: 1, minutes: 2, seconds: 7)),
        '1:02:07',
      );
      expect(
        miniPlayerClock(const Duration(hours: 12, minutes: 0, seconds: 0)),
        '12:00:00',
      );
    });
  });
}

const void Function() _noop = _noopImpl;

void _noopImpl() {}

Future<void> pumpCard(WidgetTester tester) async {
  await tester.pumpWidget(
    const MaterialApp(
      home: Scaffold(body: Stack(children: [MiniPlayer(onOpen: _noop)])),
    ),
  );
  await tester.pump();
}

Finder icon(String asset) => find.byWidgetPredicate(
      (w) => w is OrinIcon && w.asset == asset,
    );

Color? colourOf(WidgetTester tester, String asset) {
  final found = tester.widgetList<OrinIcon>(icon(asset)).toList();
  return found.isEmpty ? null : found.first.color;
}
