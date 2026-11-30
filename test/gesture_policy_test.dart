import 'dart:ui' show Offset, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/features/watch/gesture_policy.dart';

/// The rules from the mobile brief, in milliseconds and pixels.
///
/// These are the parts of the gesture layer that a person can argue about
/// ("+30 s, not +60 s"), so they are pinned here rather than inferred from a
/// widget test that would need a phone-shaped window to say the same thing.
void main() {
  group('double tap seeks, and the taps accumulate', () {
    test('one tap is ten seconds', () {
      final acc = SeekAccumulator();
      final tap = acc.tap(forward: true, now: Duration.zero);
      expect(tap.delta, const Duration(seconds: 10));
      expect(tap.totalSeconds, 10);
      expect(seekLabel(tap), '+10s');
    });

    test('two taps inside the window are +20s, three are +30s', () {
      final acc = SeekAccumulator();
      acc.tap(forward: true, now: Duration.zero);
      final second = acc.tap(
        forward: true,
        now: const Duration(milliseconds: 300),
      );
      final third = acc.tap(
        forward: true,
        now: const Duration(milliseconds: 600),
      );
      expect(second.totalSeconds, 20);
      expect(third.totalSeconds, 30);
      expect(seekLabel(third), '+30s');
      // The delta is always one step: applying the total every tap is the bug
      // that would seek 10 + 20 + 30 = 60 s instead of 30.
      expect(second.delta, const Duration(seconds: 10));
      expect(third.delta, const Duration(seconds: 10));
    });

    test('a pause longer than the window starts the count again', () {
      final acc = SeekAccumulator();
      acc.tap(forward: true, now: Duration.zero);
      final later = acc.tap(
        forward: true,
        now: const Duration(milliseconds: 701),
      );
      expect(later.totalSeconds, 10);
      expect(later.taps, 1);
    });

    test('tapping the other side reverses and restarts', () {
      final acc = SeekAccumulator();
      acc.tap(forward: true, now: Duration.zero);
      acc.tap(forward: true, now: const Duration(milliseconds: 200));
      final back = acc.tap(
        forward: false,
        now: const Duration(milliseconds: 400),
      );
      expect(back.forward, isFalse);
      expect(back.delta, const Duration(seconds: -10));
      expect(back.totalSeconds, 10);
      expect(seekLabel(back), '−10s');
    });

    test('an explicit reset closes the run', () {
      final acc = SeekAccumulator();
      acc.tap(forward: true, now: Duration.zero);
      acc.tap(forward: true, now: const Duration(milliseconds: 100));
      expect(acc.seconds, 20);
      acc.reset();
      expect(acc.seconds, 0);
      expect(acc.taps, 0);
      expect(
          acc.tap(forward: true, now: const Duration(milliseconds: 200)).taps,
          1);
    });
  });

  group('which half was tapped', () {
    const size = Size(400, 225);

    test('the outer forties seek, the middle is the controls tap', () {
      expect(seekHalfFor(const Offset(20, 100), size), isFalse);
      expect(seekHalfFor(const Offset(200, 100), size), isNull);
      expect(seekHalfFor(const Offset(380, 100), size), isTrue);
    });

    test('a hair either side of the dead zone', () {
      // Dead zone is the centre 20 %: 160 → 240 on a 400 dp wide picture.
      expect(seekHalfFor(const Offset(159, 100), size), isFalse);
      expect(seekHalfFor(const Offset(161, 100), size), isNull);
      expect(seekHalfFor(const Offset(239, 100), size), isNull);
      expect(seekHalfFor(const Offset(241, 100), size), isTrue);
    });

    test('no width, no answer', () {
      expect(seekHalfFor(const Offset(10, 10), Size.zero), isNull);
    });
  });

  group('swipe up is fullscreen, swipe down is not', () {
    test('a long upward drag enters fullscreen from the window', () {
      expect(
        resolveSwipe(const Offset(0, -60), fullscreen: false),
        SwipeIntent.enterFullscreen,
      );
    });

    test('a flick qualifies without travelling far', () {
      expect(
        resolveSwipe(
          const Offset(0, -18),
          fullscreen: false,
          velocity: const Offset(0, -1200),
        ),
        SwipeIntent.enterFullscreen,
      );
    });

    test('a small slow drag is a shaky tap, not a swipe', () {
      expect(
        resolveSwipe(
          const Offset(0, -12),
          fullscreen: false,
          velocity: const Offset(0, -200),
        ),
        SwipeIntent.none,
      );
    });

    test('down leaves fullscreen, or collapses a windowed player', () {
      expect(
        resolveSwipe(const Offset(0, 80), fullscreen: true),
        SwipeIntent.exitFullscreen,
      );
      expect(
        resolveSwipe(const Offset(0, 80), fullscreen: false),
        SwipeIntent.collapse,
      );
    });

    test('up in fullscreen has nowhere to go', () {
      expect(
        resolveSwipe(const Offset(0, -90), fullscreen: true),
        SwipeIntent.none,
      );
    });

    test('sideways is not this gesture', () {
      expect(
        resolveSwipe(const Offset(-120, 4), fullscreen: false),
        SwipeIntent.none,
      );
    });
  });

  group('pinch has two ends, not a dial', () {
    test('spreading the fingers fills, pinching them fits', () {
      expect(resolvePinch(1.4), ZoomIntent.fill);
      expect(resolvePinch(.7), ZoomIntent.fit);
    });

    test('a pinch that barely moved changes nothing', () {
      expect(resolvePinch(1.08), ZoomIntent.none);
      expect(resolvePinch(.95), ZoomIntent.none);
    });

    test('the hint reaches full at the fill threshold mid-pinch', () {
      expect(pinchProgress(1.0), 0);
      expect(pinchProgress(1.25), 1);
      expect(pinchProgress(1.5), 1);
    });
  });

  group('hold to speed restores what the user chose', () {
    test('a 2× hold returns to 1.5× if that was the chosen rate', () {
      expect(rateAfterHold(1.5), 1.5);
      expect(rateAfterHold(.5), .5);
      expect(rateAfterHold(1), 1);
    });
  });

  group('scrubbing on the bar', () {
    const total = Duration(minutes: 4);

    test('a drag maps across the whole bar', () {
      expect(
        scrubTarget(
          start: const Duration(seconds: 60),
          dx: 0,
          dy: 0,
          barWidth: 400,
          total: total,
        ),
        const Duration(seconds: 60),
      );
      // Half the bar is half the video.
      expect(
        scrubTarget(
          start: Duration.zero,
          dx: 200,
          dy: 0,
          barWidth: 400,
          total: total,
        ),
        const Duration(minutes: 2),
      );
    });

    test('the ends are clamped, not overshot', () {
      expect(
        scrubTarget(
          start: const Duration(seconds: 10),
          dx: -300,
          dy: 0,
          barWidth: 400,
          total: total,
        ),
        Duration.zero,
      );
      expect(
        scrubTarget(
          start: const Duration(seconds: 10),
          dx: 900,
          dy: 0,
          barWidth: 400,
          total: total,
        ),
        total,
      );
    });

    test('sliding up while dragging turns the same travel into a quarter', () {
      final coarse = scrubTarget(
        start: const Duration(seconds: 30),
        dx: 120,
        dy: 0,
        barWidth: 400,
        total: total,
      );
      final fine = scrubTarget(
        start: const Duration(seconds: 30),
        dx: 120,
        dy: -60,
        barWidth: 400,
        total: total,
      );
      final moved = fine - const Duration(seconds: 30);
      final plain = coarse - const Duration(seconds: 30);
      expect(moved.inMilliseconds, (plain.inMilliseconds * .25).round());
      expect(isFineScrub(-60), isTrue);
      expect(isFineScrub(-20), isFalse);
    });

    test('a bar with no width, or a video with no length, does nothing', () {
      expect(
        scrubTarget(
          start: const Duration(seconds: 5),
          dx: 100,
          dy: 0,
          barWidth: 0,
          total: total,
        ),
        const Duration(seconds: 5),
      );
      expect(
        scrubTarget(
          start: Duration.zero,
          dx: 100,
          dy: 0,
          barWidth: 400,
          total: Duration.zero,
        ),
        Duration.zero,
      );
    });

    test('a tap on the bar lands on its fraction', () {
      expect(seekTargetForFraction(.25, total), const Duration(minutes: 1));
      expect(seekTargetForFraction(-1, total), Duration.zero);
      expect(seekTargetForFraction(2, total), total);
    });
  });

  group('the numbers the brief names', () {
    test('ten seconds a tap, forty dp a swipe, forty-eight to go fine', () {
      expect(seekTapStep, const Duration(seconds: 10));
      expect(swipeThreshold, 40);
      expect(fineScrubThreshold, 48);
      expect(fineScrubFactor, .25);
      expect(seekTapWindow, const Duration(milliseconds: 700));
    });
  });
}
