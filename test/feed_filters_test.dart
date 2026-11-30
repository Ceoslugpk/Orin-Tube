import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/data/feed_filters.dart';
import 'package:orintube/data/models.dart';

/// Feed filters look trivial and are not: the dangerous behaviours are hiding a
/// video because its duration failed to parse, and treating "watched" as
/// "finished". Both are covered here.
void main() {
  Video video(
    String id, {
    String duration = '12:34',
    bool isLive = false,
  }) =>
      Video(
        id: id,
        title: 'Video $id',
        channel: 'Channel',
        views: '1K views',
        when: '1 day ago',
        duration: duration,
        h1: .5,
        h2: .6,
        isLive: isLive,
      );

  test('inactive filters return the list untouched', () {
    final items = [video('a'), video('b')];
    expect(const FeedFilters().apply(items), same(items));
    expect(const FeedFilters().isActive, isFalse);
  });

  group('hide watched', () {
    const f = FeedFilters(hideWatched: true);

    test('drops anything in history, finished or not', () {
      final out = f.apply(
        [video('a'), video('b'), video('c')],
        watchedIds: {'a', 'c'},
      );
      expect(out.map((v) => v.id), ['b']);
    });

    test('keeps everything when history is empty', () {
      expect(f.apply([video('a')]).length, 1);
    });
  });

  group('hide shorts', () {
    const f = FeedFilters(hideShorts: true);

    test('60 seconds is a short, 61 is not', () {
      final out = f.apply([
        video('a', duration: '1:00'),
        video('b', duration: '1:01'),
        video('c', duration: '0:12'),
      ]);
      expect(out.map((v) => v.id), ['b']);
    });

    test('hour-long videos survive', () {
      expect(f.apply([video('a', duration: '1:02:03')]).length, 1);
    });

    test('an unreadable duration is never hidden', () {
      // Live streams have no duration, and a missing parse must not silently
      // remove a row — that is how a feed starts looking broken.
      final out = f.apply([
        video('live', duration: '', isLive: true),
        video('odd', duration: 'premiere'),
      ]);
      expect(out.map((v) => v.id), ['live', 'odd']);
    });
  });

  group('hide live', () {
    const f = FeedFilters(hideLive: true);

    test('drops live items only', () {
      final out = f.apply([
        video('live', duration: '', isLive: true),
        video('normal'),
      ]);
      expect(out.map((v) => v.id), ['normal']);
    });
  });

  test('filters compose', () {
    const f = FeedFilters(
      hideWatched: true,
      hideShorts: true,
      hideLive: true,
    );
    final out = f.apply(
      [
        video('a'),
        video('short', duration: '0:30'),
        video('live', duration: '', isLive: true),
        video('seen'),
      ],
      watchedIds: {'seen'},
    );
    expect(out.map((v) => v.id), ['a']);
    expect(f.activeCount, 3);
  });

  group('duration parsing', () {
    test('m:ss and h:mm:ss', () {
      expect(
        FeedFilters.parseClock('4:20'),
        const Duration(minutes: 4, seconds: 20),
      );
      expect(
        FeedFilters.parseClock('1:02:03'),
        const Duration(hours: 1, minutes: 2, seconds: 3),
      );
    });

    test('junk is null rather than zero', () {
      expect(FeedFilters.parseClock(''), isNull);
      expect(FeedFilters.parseClock('LIVE'), isNull);
      expect(FeedFilters.parseClock('1:2:3:4'), isNull);
      expect(FeedFilters.parseClock('-1:00'), isNull);
    });
  });

  test('the settings round-trip carries all three switches', () {
    const s = OrinSettings(
      feedHideWatched: true,
      feedHideShorts: true,
      feedHideLive: false,
    );
    final back = OrinSettings.fromJson(s.toJson());
    expect(back.feedHideWatched, isTrue);
    expect(back.feedHideShorts, isTrue);
    expect(back.feedHideLive, isFalse);
    expect(FeedFilters.from(back).activeCount, 2);
  });
}
