import 'package:flutter/material.dart' show Offset, Rect, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/features/watch/mini_player_geometry.dart';

/// The mini player is a floating thing, which means every rule about it is a
/// rule about arithmetic: where it starts, how far it may drift, what happens
/// when the window shrinks under it. These are the arithmetic.
void main() {
  const window = Size(1440, 900);

  group('default placement', () {
    test('starts bottom-right with the margin', () {
      final r = miniDefaultRect(window);
      expect(r.width, miniDefaultWidth);
      expect(r.height, miniHeightFor(miniDefaultWidth));
      expect(r.right, window.width - miniMargin);
      expect(r.bottom, window.height - miniMargin);
    });

    test('respects a bottom inset so it never sits on a tab bar', () {
      final r = miniDefaultRect(window, bottomInset: 96);
      expect(r.bottom, window.height - 96 - miniMargin);
    });

    test('a window narrower than the default still gets a legal card', () {
      final r = miniDefaultRect(const Size(300, 400));
      expect(r.width, lessThanOrEqualTo(300));
      expect(r.width, greaterThanOrEqualTo(miniMinWidth - 1));
      expect(r.left, greaterThanOrEqualTo(0));
    });

    test('height locks to the picture plus its caption strip', () {
      expect(
          miniHeightFor(320), closeTo(320 * 9 / 16 + miniCaptionHeight, .01));
    });
  });

  group('width rules', () {
    test('clamps to the min and max', () {
      expect(clampMiniWidth(10), miniMinWidth);
      expect(clampMiniWidth(9999), miniMaxWidth);
      expect(clampMiniWidth(300), 300);
    });

    test('miniWidthAllowed is the legal range, inclusive', () {
      expect(miniWidthAllowed(miniMinWidth), isTrue);
      expect(miniWidthAllowed(miniMaxWidth), isTrue);
      expect(miniWidthAllowed(miniMinWidth - 1), isFalse);
      expect(miniWidthAllowed(miniMaxWidth + 1), isFalse);
    });

    test(
        'a window narrower than the minimum still clamps to something legal '
        'and is then fitted by clampMiniRect', () {
      final narrow = const Size(240, 900);
      final r = clampMiniRect(miniDefaultRect(narrow), narrow);
      expect(r.left, greaterThanOrEqualTo(0));
      expect(r.right, lessThanOrEqualTo(240));
    });
  });

  group('dragging and snapping', () {
    test('a released card near a corner lands in it', () {
      final near = Rect.fromLTWH(10, 12, 340, miniHeightFor(340));
      final snapped = snapMiniOffset(near, window);
      expect(snapped.dx, miniMargin);
      expect(snapped.dy, miniMargin);
    });

    test('a card dumped in the middle stays where it was put', () {
      final middle = Rect.fromLTWH(500, 400, 340, miniHeightFor(340));
      final snapped = snapMiniOffset(middle, window);
      expect(snapped.dx, 500);
      expect(snapped.dy, 400);
    });

    test('snapping keeps the card inside the window', () {
      final off = Rect.fromLTWH(-200, -300, 340, miniHeightFor(340));
      final snapped = snapMiniOffset(off, window);
      final r = Rect.fromLTWH(snapped.dx, snapped.dy, 340, miniHeightFor(340));
      expect(r.left, greaterThanOrEqualTo(0));
      expect(r.top, greaterThanOrEqualTo(0));
    });

    test('the snap distance is a threshold, not a magnet', () {
      final justOutside = Rect.fromLTWH(
        miniMargin + miniSnapDistance + 1,
        miniMargin,
        340,
        miniHeightFor(340),
      );
      expect(snapMiniOffset(justOutside, window).dx, justOutside.left);
    });
  });

  group('clamping after a window resize', () {
    test('a card hanging off the right edge is pulled back', () {
      final big = Rect.fromLTWH(1100, 700, 340, miniHeightFor(340));
      final r = clampMiniRect(big, const Size(800, 600));
      expect(r.right, lessThanOrEqualTo(800));
      expect(r.bottom, lessThanOrEqualTo(600));
      expect(r.width, 340);
    });

    test('the size survives the clamp', () {
      final r = Rect.fromLTWH(0, 0, miniMaxWidth, miniHeightFor(miniMaxWidth));
      final clamped = clampMiniRect(r, window);
      expect(clamped.width, miniMaxWidth);
    });
  });

  group('resizing', () {
    test('the opposite corner stays put and the aspect is locked', () {
      final start = Rect.fromLTWH(200, 200, 340, miniHeightFor(340));
      // The grip is the bottom-left corner: dragging left (negative dx) grows.
      final grown = resizeMiniRect(start, -80, window);
      expect(grown.width, greaterThan(start.width));
      // The grip is the bottom-left, so the top-right corner is the one that
      // must not move: the card grows up and to the left from a fixed anchor.
      expect(grown.right, closeTo(start.right, .01));
      expect(grown.top, closeTo(start.top, .01));
      expect(
        grown.height,
        closeTo(miniHeightFor(grown.width), .01),
        reason: 'aspect must stay 16:9 plus the caption strip',
      );
    });

    test('shrinking stops at the minimum', () {
      final start = Rect.fromLTWH(200, 200, 340, miniHeightFor(340));
      final tiny = resizeMiniRect(start, 9999, window);
      expect(tiny.width, greaterThanOrEqualTo(miniMinWidth - .01));
    });

    test('growing stops at the maximum', () {
      final start = Rect.fromLTWH(200, 200, 340, miniHeightFor(340));
      final huge = resizeMiniRect(start, -9999, window);
      expect(huge.width, lessThanOrEqualTo(miniMaxWidth + .01));
    });
  });

  group('restoring a remembered rectangle', () {
    test('comes back to the same place and size', () {
      final r = miniRestoredRect(window, left: 400, top: 300, width: 400);
      expect(r.left, 400);
      expect(r.top, 300);
      expect(r.width, 400);
    });

    test('a sentinel rectangle falls back to the default corner', () {
      final r = miniRestoredRect(window, left: -1, top: -1, width: 0);
      expect(r, miniDefaultRect(window));
    });

    test('a rectangle from a much larger display is brought on screen', () {
      final r = miniRestoredRect(
        const Size(1024, 700),
        left: 2200,
        top: 1400,
        width: 480,
      );
      expect(r.right, lessThanOrEqualTo(1024));
      expect(r.bottom, lessThanOrEqualTo(700));
    });
  });
}
