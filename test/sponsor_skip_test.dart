import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:orintube/data/sponsor_skip.dart';

core.SponsorSegment _seg({
  String uuid = 'u1',
  double start = 10,
  double end = 20,
}) =>
    core.SponsorSegment(
      uuid: uuid,
      videoId: 'dQw4w9WgXcQ',
      category: 'sponsor',
      startSeconds: start,
      endSeconds: end,
      votes: 1,
      locked: false,
      actionType: 'skip',
    );

void main() {
  group('mode ids', () {
    test('round-trip every mode', () {
      for (final m in SponsorSkipMode.values) {
        expect(sponsorSkipModeFromId(sponsorSkipModeId(m)), m);
      }
    });

    test('unknown and null fall back to auto, not off', () {
      // A library written by a newer build must not silently stop skipping.
      expect(sponsorSkipModeFromId(null), SponsorSkipMode.auto);
      expect(sponsorSkipModeFromId('gremlin'), SponsorSkipMode.auto);
    });
  });

  group('decideSponsorSkip', () {
    final seg = _seg();

    test('off never moves, even inside a segment', () {
      final a = decideSponsorSkip(
        mode: SponsorSkipMode.off,
        position: const Duration(seconds: 15),
        segments: [seg],
        handled: {},
      );
      expect(a, isA<SkipNothing>());
    });

    test('auto skips on the first frame inside the segment', () {
      final a = decideSponsorSkip(
        mode: SponsorSkipMode.auto,
        position: const Duration(seconds: 10),
        segments: [seg],
        handled: {},
      );
      expect(a, isA<SkipNow>());
      expect((a as SkipNow).endSeconds, 20);
      expect(a.uuid, 'u1');
    });

    test('auto skips again after a scrub back in', () {
      final a = decideSponsorSkip(
        mode: SponsorSkipMode.auto,
        position: const Duration(seconds: 12),
        segments: [seg],
        handled: {'u1'},
      );
      expect(a, isA<SkipNow>());
    });

    test('once stays put on a second visit', () {
      final a = decideSponsorSkip(
        mode: SponsorSkipMode.once,
        position: const Duration(seconds: 12),
        segments: [seg],
        handled: {'u1'},
      );
      expect(a, isA<SkipNothing>());
    });

    test('once still cuts the first time', () {
      final a = decideSponsorSkip(
        mode: SponsorSkipMode.once,
        position: const Duration(seconds: 11),
        segments: [seg],
        handled: {},
      );
      expect(a, isA<SkipNow>());
    });

    test('manual offers and never seeks', () {
      final a = decideSponsorSkip(
        mode: SponsorSkipMode.manual,
        position: const Duration(seconds: 11),
        segments: [seg],
        handled: {},
      );
      expect(a, isA<SkipOffer>());
      expect((a as SkipOffer).segment.uuid, 'u1');
    });

    test('manual keeps offering even once handled', () {
      final a = decideSponsorSkip(
        mode: SponsorSkipMode.manual,
        position: const Duration(seconds: 15),
        segments: [seg],
        handled: {'u1'},
      );
      expect(a, isA<SkipOffer>());
    });

    test('outside every segment nothing happens in any mode', () {
      for (final m in SponsorSkipMode.values) {
        for (final p in [0, 9, 20, 40]) {
          final a = decideSponsorSkip(
            mode: m,
            position: Duration(seconds: p),
            segments: [seg],
            handled: {},
          );
          expect(a, isA<SkipNothing>(), reason: '$m at $p');
        }
      }
    });

    test('boundaries: start is inside, end is not', () {
      expect(
        decideSponsorSkip(
          mode: SponsorSkipMode.auto,
          position: const Duration(seconds: 10),
          segments: [seg],
          handled: {},
        ),
        isA<SkipNow>(),
      );
      expect(
        decideSponsorSkip(
          mode: SponsorSkipMode.auto,
          position: const Duration(seconds: 20),
          segments: [seg],
          handled: {},
        ),
        isA<SkipNothing>(),
      );
    });

    test('no segments is never an error', () {
      final a = decideSponsorSkip(
        mode: SponsorSkipMode.auto,
        position: const Duration(seconds: 5),
        segments: const [],
        handled: {},
      );
      expect(a, isA<SkipNothing>());
    });

    test('offeredSegment mirrors manual mode', () {
      expect(offeredSegment([seg], const Duration(seconds: 15))?.uuid, 'u1');
      expect(offeredSegment([seg], const Duration(seconds: 25)), isNull);
    });
  });
}
