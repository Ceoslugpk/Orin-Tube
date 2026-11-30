import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:material_ui/material_ui.dart';
import 'package:orintube/data/playback_host.dart';
import 'package:orintube/data/playback_queue.dart';
import 'package:orintube/data/player_engine.dart';
import 'package:orintube/design/orin_icon.dart';
import 'package:orintube/design/orin_icons.dart';
import 'package:orintube/features/watch/mini_player.dart';

/// The phone shape of the mini player: a bar along the bottom, not a floating
/// card. A card that floats over the feed on a 390 dp screen covers the thing
/// the person was reading; a bar does not.
core.StreamInfo info({int seconds = 600}) => core.StreamInfo(
  videoId: 'A',
  title: 'A fairly long video title that will not fit',
  author: 'Channel A',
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

Finder icon(String asset) =>
    find.byWidgetPredicate((w) => w is OrinIcon && w.asset == asset);

void main() {
  tearDown(() {
    PlaybackHost.instance.release();
    PlaybackHost.instance.refresh();
    PlaybackQueue.instance.reset();
  });

  Future<void> pumpPhone(WidgetTester tester, {VoidCallback? onOpen}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(children: [MiniPlayer(onOpen: onOpen ?? () {})]),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('a phone gets a bar, not a card', (tester) async {
    PlaybackHost.instance.adopt(PlayerEngine(), info: info(), thumbnail: '');
    await pumpPhone(tester);
    expect(find.byKey(const ValueKey('mini-player-bar')), findsOneWidget);
    // It spans the width of the screen rather than floating in a corner.
    final rect = tester.getRect(find.byKey(const ValueKey('mini-player-bar')));
    expect(rect.width, greaterThan(300));
    expect(rect.bottom, lessThanOrEqualTo(844));
  });

  testWidgets('the bar carries picture, title, transport and close', (
    tester,
  ) async {
    PlaybackHost.instance.adopt(PlayerEngine(), info: info(), thumbnail: '');
    await pumpPhone(tester);
    expect(find.textContaining('A fairly long video title'), findsOneWidget);
    expect(icon(OrinIcons.play), findsOneWidget);
    expect(icon(OrinIcons.prev), findsOneWidget);
    expect(icon(OrinIcons.next), findsOneWidget);
    expect(icon(OrinIcons.x), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the elapsed clock and the length are both on the bar', (
    tester,
  ) async {
    PlaybackHost.instance.adopt(
      PlayerEngine(),
      info: info(seconds: 600),
      thumbnail: '',
    );
    await pumpPhone(tester);
    expect(find.textContaining('0:00 / 10:00'), findsOneWidget);
  });

  testWidgets('tapping the title opens the full player', (tester) async {
    var opened = 0;
    PlaybackHost.instance.adopt(PlayerEngine(), info: info(), thumbnail: '');
    await pumpPhone(tester, onOpen: () => opened++);
    await tester.tap(find.textContaining('A fairly long video title'));
    await tester.pump();
    expect(opened, 1);
  });

  testWidgets('close takes the bar away and keeps the engine', (tester) async {
    PlaybackHost.instance.adopt(PlayerEngine(), info: info(), thumbnail: '');
    await pumpPhone(tester);
    await tester.tap(icon(OrinIcons.x));
    await tester.pump();
    expect(find.byKey(const ValueKey('mini-player-bar')), findsNothing);
    expect(PlaybackHost.instance.isActive, isTrue);
  });

  testWidgets('swiping the bar down closes it', (tester) async {
    PlaybackHost.instance.adopt(PlayerEngine(), info: info(), thumbnail: '');
    await pumpPhone(tester);
    await tester.fling(
      find.byKey(const ValueKey('mini-player-bar')),
      const Offset(0, 60),
      1200,
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('mini-player-bar')), findsNothing);
  });

  testWidgets('a slow drag does not close it', (tester) async {
    PlaybackHost.instance.adopt(PlayerEngine(), info: info(), thumbnail: '');
    await pumpPhone(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('mini-player-bar'))),
    );
    for (var i = 0; i < 5; i++) {
      await gesture.moveBy(const Offset(0, 6));
      await tester.pump(const Duration(milliseconds: 40));
    }
    await gesture.up();
    await tester.pump();
    expect(find.byKey(const ValueKey('mini-player-bar')), findsOneWidget);
  });

  testWidgets('previous and next are dead without a queue', (tester) async {
    PlaybackHost.instance.adopt(PlayerEngine(), info: info(), thumbnail: '');
    await pumpPhone(tester);
    await tester.tap(icon(OrinIcons.next));
    await tester.pump();
    // Nothing changes: no navigation, no crash, the bar is still there.
    expect(find.byKey(const ValueKey('mini-player-bar')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a desktop window still gets the floating card', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    PlaybackHost.instance.adopt(PlayerEngine(), info: info(), thumbnail: '');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: Stack(children: [MiniPlayer(onOpen: () {})])),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('mini-player-bar')), findsNothing);
    expect(find.byType(AspectRatio), findsOneWidget);
  });
}
