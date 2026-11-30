import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:material_ui/material_ui.dart';
import 'package:orintube/data/playback_host.dart';
import 'package:orintube/data/player_engine.dart';
import 'package:orintube/design/orin_glass.dart';
import 'package:orintube/features/watch/mini_player.dart';
import 'package:orintube/features/watch/mini_player_geometry.dart';

/// The desktop card as a pointer sees it: dragged, snapped, resized — and still
/// closable with the flick people were taught.
///
/// `mini_player_geometry_test.dart` pins the arithmetic; this is the wiring, and
/// the wiring is where the mistakes live: a card that jumps by the pointer's
/// position instead of its delta, a resize measured from the last frame so the
/// width compounds, a drag that is also a flick and dismisses the video.
///
/// Nothing here asserts a distance to the pixel. A real drag keeps the first
/// few pixels as slop (Flutter's, not this card's), so the honest invariants are
/// the relative ones: a second drag of the same size moves the card by the same
/// amount, a resize keeps its anchor corner, and nothing leaves the window.
core.StreamInfo _info() => core.StreamInfo(
      videoId: 'A',
      title: 'Video A',
      author: 'Channel A',
      channelId: 'UCchannel000000000000000',
      durationSeconds: 600,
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

/// The card's rectangle as laid out, which is the geometry its state holds.
Rect _card(WidgetTester tester) => tester.getRect(find.byType(OrinGlass));

const _window = Size(800, 600);

Future<void> _pump(WidgetTester tester) async {
  tester.view.physicalSize = _window;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    const MaterialApp(
      home: Scaffold(body: Stack(children: [MiniPlayer(onOpen: _noop)])),
    ),
  );
  PlaybackHost.instance.adopt(PlayerEngine(), info: _info(), thumbnail: '');
  await tester.pump();
}

/// A slow drag in [steps] moves, so the recogniser sees a movement stream rather
/// than one jump (a single jump is consumed as the slop that starts the pan).
Future<void> _drag(
  WidgetTester tester,
  Offset by, {
  Offset? from,
  int steps = 12,
  Duration between = const Duration(milliseconds: 40),
}) async {
  final start = from ?? _card(tester).center;
  final gesture = await tester.startGesture(start);
  await tester.pump();
  for (var i = 0; i < steps; i++) {
    await gesture.moveBy(by / steps.toDouble());
    await tester.pump(between);
  }
  await gesture.up();
  await tester.pumpAndSettle();
}

void _noop() {}

void main() {
  tearDown(() {
    PlaybackHost.instance.release();
    PlaybackHost.instance.refresh();
  });

  group('the desktop card starts where the geometry says', () {
    testWidgets('bottom-right, a margin in from both edges', (tester) async {
      await _pump(tester);
      expect(_card(tester), miniDefaultRect(_window));
    });
  });

  group('dragging', () {
    testWidgets('moves by the drag, and two equal drags move it equally',
        (tester) async {
      await _pump(tester);
      final first = _card(tester);
      await _drag(tester, const Offset(-120, -120));
      final second = _card(tester);
      final step1 = first.left - second.left;

      await _drag(tester, const Offset(-120, -120));
      final third = _card(tester);
      final step2 = second.left - third.left;

      expect(step1, greaterThan(0));
      expect(step2, closeTo(step1, .01), reason: 'a drag has no drift');
      expect(third.size, first.size, reason: 'moving is not resizing');
      expect(
        PlaybackHost.instance.isShowing,
        isTrue,
        reason: 'a slow drag places the card; it does not close the video',
      );
    });

    testWidgets('let go near a corner, it lands in the corner', (tester) async {
      await _pump(tester);
      await _drag(tester, const Offset(-400, -300));
      final card = _card(tester);
      expect(card.left, miniMargin);
      expect(card.top, miniMargin);
    });

    testWidgets('let go in the middle, it stays where it was dropped',
        (tester) async {
      await _pump(tester);
      final before = _card(tester);
      // Far enough from the corner that the snap threshold does not reach it —
      // inside the threshold the card is *supposed* to go back to the corner.
      await _drag(tester, const Offset(-200, -160));
      final card = _card(tester);
      expect(
        card.left,
        lessThan(before.left - miniSnapDistance),
        reason: 'a card that always snaps cannot be parked beside a document',
      );
      expect(card.top, lessThan(before.top - miniSnapDistance));
      expect(card.left, greaterThan(miniMargin + .01));
      expect(card.top, greaterThan(miniMargin + .01));
    });

    testWidgets('cannot be pushed off the window', (tester) async {
      await _pump(tester);
      await _drag(tester, const Offset(1200, 1200));
      final card = _card(tester);
      expect(card.right, lessThanOrEqualTo(_window.width));
      expect(card.bottom, lessThanOrEqualTo(_window.height));
      expect(card.left, greaterThanOrEqualTo(0));
    });

    testWidgets('a flick still closes the card', (tester) async {
      await _pump(tester);
      await tester.fling(find.byType(OrinGlass), const Offset(300, 0), 2000);
      await tester.pumpAndSettle();
      expect(PlaybackHost.instance.isShowing, isFalse);
    });
  });

  group('resizing from the grip', () {
    /// The grip is the bottom-left 22 dp of the card.
    Offset gripOf(WidgetTester tester) =>
        _card(tester).bottomLeft + const Offset(11, -11);

    testWidgets('grows to the left, keeping the right edge and the ratio',
        (tester) async {
      await _pump(tester);
      final before = _card(tester);
      await _drag(tester, const Offset(-60, 0), from: gripOf(tester));

      final after = _card(tester);
      expect(after.width, greaterThan(before.width));
      expect(
        after.right,
        closeTo(before.right, .01),
        reason: 'the anchor is the corner you did not grab',
      );
      expect(
        after.height,
        closeTo(miniHeightFor(after.width), .01),
        reason: '16:9 plus the caption strip, never a stretched picture',
      );
      expect(after.left, lessThan(before.left));
      expect(PlaybackHost.instance.isShowing, isTrue);
    });

    testWidgets('one step per move, not compounding', (tester) async {
      await _pump(tester);
      final before = _card(tester);
      final grip = gripOf(tester);
      final gesture = await tester.startGesture(grip);
      await tester.pump();
      // The first move (and part of the second) is spent on Flutter's slop.
      // Past that, every 30 px of pointer must add exactly 30 px of width —
      // anything else means the resize is measured from the last frame.
      await gesture.moveBy(const Offset(-40, 0));
      await tester.pump(const Duration(milliseconds: 40));
      await gesture.moveBy(const Offset(-30, 0));
      await tester.pump(const Duration(milliseconds: 40));
      final firstMove = _card(tester).width;
      await gesture.moveBy(const Offset(-30, 0));
      await tester.pump(const Duration(milliseconds: 40));
      final secondMove = _card(tester).width;
      await gesture.moveBy(const Offset(-30, 0));
      await tester.pump(const Duration(milliseconds: 40));
      final thirdMove = _card(tester).width;
      await gesture.up();
      await tester.pumpAndSettle();

      expect(firstMove, greaterThan(before.width));
      expect(secondMove - firstMove, closeTo(30, .01));
      expect(thirdMove - secondMove, closeTo(30, .01));
    });

    testWidgets('cannot be made wider than the grip window allows',
        (tester) async {
      await _pump(tester);
      await _drag(tester, const Offset(-900, 0), from: gripOf(tester));
      final card = _card(tester);
      expect(card.width, lessThanOrEqualTo(miniMaxWidth));
      expect(card.left, greaterThanOrEqualTo(0));
    });
  });

  group('a window that shrinks', () {
    testWidgets('pulls the card back inside it', (tester) async {
      await _pump(tester);
      await _drag(tester, const Offset(-400, -300)); // into the top-left
      tester.view.physicalSize = const Size(500, 400);
      await tester.pumpAndSettle();
      final card = _card(tester);
      expect(card.right, lessThanOrEqualTo(500));
      expect(card.bottom, lessThanOrEqualTo(400));
      expect(card.left, greaterThanOrEqualTo(0));
    });
  });
}
