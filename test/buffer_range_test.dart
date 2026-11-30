import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/data/buffer_range.dart';

/// The buffered band and the spinner, without a video or a network.
void main() {
  const total = Duration(minutes: 4);

  group('the band behind the playhead', () {
    test('the fraction is where the download reached', () {
      expect(
        bufferedFraction(
          const Duration(seconds: 30),
          total,
          const Duration(minutes: 2),
        ),
        .5,
      );
    });

    test('a playhead past the download draws no band', () {
      expect(
        bufferedFraction(
          const Duration(seconds: 90),
          total,
          const Duration(minutes: 1),
        ),
        0,
      );
    });

    test('the band stops at the end of the video, not past it', () {
      expect(
        bufferedFraction(
          const Duration(minutes: 3),
          total,
          const Duration(minutes: 9),
        ),
        1,
      );
    });

    test('no duration, no band', () {
      expect(
        bufferedFraction(
            Duration.zero, Duration.zero, const Duration(minutes: 1)),
        0,
      );
    });
  });

  group('how far ahead', () {
    test('ahead is measured from the playhead', () {
      expect(
        bufferedAhead(
          const Duration(seconds: 20),
          const Duration(seconds: 50),
        ),
        const Duration(seconds: 30),
      );
    });

    test(
        'after a seek forward there is nothing ahead, and that is not negative',
        () {
      expect(
        bufferedAhead(
          const Duration(seconds: 50),
          const Duration(seconds: 20),
        ),
        Duration.zero,
      );
    });

    test('the end is clamped to the video', () {
      expect(bufferEnd(const Duration(minutes: 5), total), total);
      expect(bufferEnd(const Duration(minutes: 1), total),
          const Duration(minutes: 1));
      expect(bufferEnd(const Duration(seconds: -1), total), Duration.zero);
    });
  });

  group('when a spinner is honest', () {
    test('nothing ahead of the playhead means waiting', () {
      expect(
        looksStuck(
          position: const Duration(seconds: 40),
          bufferedTo: const Duration(seconds: 40),
          total: total,
        ),
        isTrue,
      );
    });

    test('a couple of seconds of runway is enough', () {
      expect(
        looksStuck(
          position: const Duration(seconds: 40),
          bufferedTo: const Duration(seconds: 45),
          total: total,
        ),
        isFalse,
      );
    });

    test('a video with no length is never "stuck"', () {
      expect(
        looksStuck(
          position: const Duration(seconds: 10),
          bufferedTo: Duration.zero,
          total: Duration.zero,
        ),
        isFalse,
      );
    });
  });
}
