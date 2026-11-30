import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orintube/features/watch/player_insets.dart';

/// The chrome against a phone's hardware insets.
///
/// Fullscreen is the one place the player paints into the cutout and the gesture
/// bar on purpose, so the chrome has to move in by exactly those insets or the
/// back button ends up behind a camera hole and the scrub bar inside the area a
/// swipe belongs to the system. Nothing here needs a player: the rule is one
/// `if` and one `Padding`, and what the test pins down is that it is the right
/// rule for the right case.
const _chrome = Key('chrome');

/// A phone held upright with a notch and a gesture bar: the shape that broke the
/// fullscreen chrome.
const _phone = EdgeInsets.fromLTRB(0, 44, 0, 24);

/// A phone held sideways, where the notch is on a side edge.
const _sideways = EdgeInsets.fromLTRB(38, 0, 0, 12);

/// Pumps [PlayerChromeInsets] filling a window of exactly [size], so the
/// measurements below are the ones a phone would report.
Future<void> _pump(
  WidgetTester tester, {
  required bool fullscreen,
  required Size size,
  EdgeInsets viewPadding = EdgeInsets.zero,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(size: size, viewPadding: viewPadding),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: PlayerChromeInsets(
          fullscreen: fullscreen,
          child: const SizedBox.expand(key: _chrome),
        ),
      ),
    ),
  );
}

void main() {
  const portrait = Size(400, 800);
  const landscape = Size(800, 400);

  group('windowed', () {
    testWidgets('the page safe area has already paid, so nothing is added',
        (tester) async {
      await _pump(
        tester,
        fullscreen: false,
        size: portrait,
        viewPadding: _phone,
      );
      expect(
        tester.getRect(find.byKey(_chrome)),
        const Rect.fromLTWH(0, 0, 400, 800),
        reason: 'padding twice in a window is a video nobody can centre',
      );
    });
  });

  group('fullscreen', () {
    testWidgets('the chrome clears the notch and the gesture bar',
        (tester) async {
      await _pump(
        tester,
        fullscreen: true,
        size: portrait,
        viewPadding: _phone,
      );
      final rect = tester.getRect(find.byKey(_chrome));
      expect(rect.top, 44, reason: 'the notch is at the top of a phone');
      expect(rect.bottom, 800 - 24, reason: 'the gesture bar is at the bottom');
      expect(rect.left, 0);
      expect(rect.right, 400);
    });

    testWidgets('sideways, a notch on an edge is cleared too', (tester) async {
      await _pump(
        tester,
        fullscreen: true,
        size: landscape,
        viewPadding: _sideways,
      );
      final rect = tester.getRect(find.byKey(_chrome));
      expect(rect.left, 38);
      expect(rect.right, 800);
      expect(rect.top, 0, reason: 'nothing covers the top edge here');
      expect(rect.bottom, 400 - 12);
    });

    testWidgets('the picture is untouched: only the chrome box shrinks',
        (tester) async {
      // The video itself is painted outside this widget and keeps the whole
      // surface; what must not happen is the inset box swallowing the width.
      await _pump(
        tester,
        fullscreen: true,
        size: portrait,
        viewPadding: _phone,
      );
      final rect = tester.getRect(find.byKey(_chrome));
      expect(rect.height, lessThan(800));
      expect(rect.width, 400);
    });

    testWidgets('a desktop window has no insets, so the chrome fills it',
        (tester) async {
      await _pump(tester, fullscreen: true, size: portrait);
      expect(
        tester.getRect(find.byKey(_chrome)),
        const Rect.fromLTWH(0, 0, 400, 800),
      );
    });

    testWidgets('leaving fullscreen takes the padding back off',
        (tester) async {
      await _pump(
        tester,
        fullscreen: true,
        size: portrait,
        viewPadding: _phone,
      );
      expect(tester.getRect(find.byKey(_chrome)).top, 44);

      await _pump(
        tester,
        fullscreen: false,
        size: portrait,
        viewPadding: _phone,
      );
      expect(
        tester.getRect(find.byKey(_chrome)).top,
        0,
        reason: 'the page safe area is back; two paddings leave a gap',
      );
    });
  });
}
