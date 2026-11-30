import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;

/// The `sp` token is a protobuf we build by hand. The only thing that makes that
/// safe is that YouTube's own published tokens are reproduced exactly: if the
/// encoder drifts, these fail before a user ever sees the wrong results.
void main() {
  group('reproduces YouTube\'s own tokens', () {
    test('videos', () {
      expect(const core.SearchQueryFilters().params, 'EgIQAQ');
    });

    test('view count + today + video is the token the Trending tab sends', () {
      const f = core.SearchQueryFilters(
        sort: core.SearchSort.viewCount,
        date: core.SearchDate.today,
      );
      expect(f.params, 'CAMSBAgCEAE');
    });

    test('the other type tokens match YouTube\'s', () {
      expect(
        const core.SearchQueryFilters(type: core.SearchFilter.channels).params,
        'EgIQAg',
      );
      expect(
        const core.SearchQueryFilters(type: core.SearchFilter.playlists).params,
        'EgIQAw',
      );
      expect(
        const core.SearchQueryFilters(type: core.SearchFilter.movies).params,
        'EgIQBA',
      );
      expect(
        const core.SearchQueryFilters(type: core.SearchFilter.live).params,
        'EgJAAQ',
      );
    });

    test('view count alone drops the date field', () {
      const f = core.SearchQueryFilters(sort: core.SearchSort.viewCount);
      expect(f.params, 'CAMSAhAB');
    });
  });

  group('composition', () {
    /// Decode our own output back into (field, value) pairs — an independent
    /// check that the *shape* is a protobuf and not just the right string.
    Map<int, int> varints(String token) {
      final b64 = token.padRight((token.length + 3) ~/ 4 * 4, '=');
      final data = base64Url.decode(b64);
      final out = <int, int>{};
      var i = 0;
      while (i < data.length) {
        final tag = data[i++];
        final field = tag >> 3;
        final wire = tag & 7;
        if (wire == 0) {
          var value = 0;
          var shift = 0;
          while (true) {
            final byte = data[i++];
            value |= (byte & 0x7f) << shift;
            if (byte < 0x80) break;
            shift += 7;
          }
          out[field] = value;
        } else if (wire == 2) {
          var len = 0;
          var shift = 0;
          while (true) {
            final byte = data[i++];
            len |= (byte & 0x7f) << shift;
            if (byte < 0x80) break;
            shift += 7;
          }
          // Recurse into the filters message.
          final start = i;
          while (i < start + len) {
            final subTag = data[i++];
            final subField = subTag >> 3;
            var value = 0;
            var shift2 = 0;
            while (true) {
              final byte = data[i++];
              value |= (byte & 0x7f) << shift2;
              if (byte < 0x80) break;
              shift2 += 7;
            }
            out[100 + subField] = value;
          }
        } else {
          break;
        }
      }
      return out;
    }

    test('sort lands in field 1, filters in field 2', () {
      const f = core.SearchQueryFilters(
        sort: core.SearchSort.viewCount,
        date: core.SearchDate.thisWeek,
        duration: core.SearchDuration.short,
      );
      final v = varints(f.params);
      expect(v[1], 3, reason: 'sort = view count');
      expect(v[101], 3, reason: 'filters.uploadDate = this week');
      expect(v[102], 1, reason: 'filters.type = video');
      expect(v[103], 1, reason: 'filters.duration = under 4 min');
    });

    test('defaults produce no sort and no optional filters', () {
      final v = varints(const core.SearchQueryFilters().params);
      expect(v.containsKey(1), isFalse);
      expect(v[102], 1);
      expect(v.containsKey(101), isFalse);
      expect(v.containsKey(103), isFalse);
    });

    test('channels and playlists use their own type numbers', () {
      const channels =
          core.SearchQueryFilters(type: core.SearchFilter.channels);
      const playlists =
          core.SearchQueryFilters(type: core.SearchFilter.playlists);
      expect(varints(channels.params)[102], 2);
      expect(varints(playlists.params)[102], 3);
    });
  });

  group('value semantics', () {
    test('equal filters encode identically and compare equal', () {
      const a = core.SearchQueryFilters(sort: core.SearchSort.viewCount);
      const b = core.SearchQueryFilters(sort: core.SearchSort.viewCount);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a.params, b.params);
    });

    test('isDefault and activeCount', () {
      expect(const core.SearchQueryFilters().isDefault, isTrue);
      expect(const core.SearchQueryFilters().activeCount, 0);
      const f = core.SearchQueryFilters(
        sort: core.SearchSort.viewCount,
        date: core.SearchDate.today,
      );
      expect(f.isDefault, isFalse);
      expect(f.activeCount, 2);
    });

    test('copyWith changes one axis', () {
      const base = core.SearchQueryFilters(sort: core.SearchSort.viewCount);
      final next = base.copyWith(date: core.SearchDate.thisMonth);
      expect(next.sort, core.SearchSort.viewCount);
      expect(next.date, core.SearchDate.thisMonth);
      expect(base.date, core.SearchDate.any);
    });
  });
}
