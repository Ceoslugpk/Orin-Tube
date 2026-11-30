import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;

/// The Shorts feed is composed on the client — there is no global Shorts
/// surface to read (`reel/reel_watch_sequence` answers HTTP 400, probed
/// 2026-11-27). So the composition rules are ours to get right, and they are
/// what these tests pin: round-robin across channels, no duplicates, honour the
/// exclude set, and never invent an item out of a failed channel.
class _FakeShorts implements core.HttpTransport {
  _FakeShorts(this.byChannel);

  /// channelId → shorts ids, in order.
  final Map<String, List<String>> byChannel;
  final List<String> requested = [];

  @override
  Future<core.HttpResponse> send(
    String method,
    Uri uri, {
    Map<String, String> headers = const {},
    String? body,
    Duration timeout = const Duration(seconds: 25),
    bool followRedirects = true,
  }) async {
    if (!uri.path.contains('youtubei')) {
      // bootstrap page
      return const core.HttpResponse(
        200,
        '<html><script>'
        '"INNERTUBE_API_KEY":"TESTKEY123",'
        '"INNERTUBE_CLIENT_VERSION":"2.20260101.00.00",'
        '"VISITOR_DATA":"VISITOR123"'
        '</script></html>',
        {},
      );
    }
    final map = jsonDecode(body ?? '{}') as Map<String, dynamic>;
    if (uri.path.endsWith('reel/reel_watch_sequence')) {
      return _reel(map);
    }
    final browseId = map['browseId'] as String? ?? '';
    requested.add('$browseId:${map['params']}');
    // The Shorts tab of UCa seeds a sequence; other channels have no Shorts.
    if (browseId == 'UCseed' &&
        map['params'] == core.InnertubeSurfaces.shortsTabParams) {
      return core.HttpResponse(
        200,
        jsonEncode({
          'contents': {
            'items': [
              {
                'shortsLockupViewModel': {
                  'onTap': {
                    'innertubeCommand': {
                      'reelWatchEndpoint': {
                        'videoId': 'seed1',
                        'sequenceParams': 'SEQ-PARAMS',
                        'thumbnail': {
                          'thumbnails': [
                            {'url': 'https://i.ytimg.com/vi/seed1/frame0.jpg'},
                          ],
                        },
                      },
                    },
                  },
                },
              },
            ],
          },
        }),
        const {},
      );
    }
    final ids = byChannel[browseId] ?? const <String>[];
    if (ids.isEmpty) {
      // A channel with no Shorts tab: a bare page, no items.
      return core.HttpResponse(
        200,
        jsonEncode({'responseContext': {}}),
        const {},
      );
    }
    return core.HttpResponse(
      200,
      jsonEncode({
        'contents': {
          'items': [
            for (final id in ids)
              {
                'shortsLockupViewModel': {
                  'entityId': 'shorts-shelf-item-$id',
                  'overlayMetadata': {
                    'primaryText': {'content': 'Short $id'},
                    'secondaryText': {'content': '12K views'},
                  },
                  // Neither the `thumbnails` key nor the top-level position:
                  // one large channel's lockups carry everything — id and
                  // poster — only inside onTap → reelWatchEndpoint. This shape
                  // is why the parser searches the whole lockup.
                  'onTap': {
                    'innertubeCommand': {
                      'reelWatchEndpoint': {
                        'videoId': id,
                        'thumbnail': {
                          'thumbnails': [
                            {
                              'url': 'https://i.ytimg.com/vi/$id/frame0.jpg',
                            },
                          ],
                        },
                      },
                    },
                  },
                },
              },
          ],
        },
      }),
      const {},
    );
  }

  core.HttpResponse _reel(Map<String, dynamic> body) {
    if (body.containsKey('continuation')) {
      return core.HttpResponse(
        200,
        jsonEncode({
          'entries': [_entry('page2a', title: 'Second page')],
        }),
        const {},
      );
    }
    return core.HttpResponse(
      200,
      jsonEncode({
        'entries': [
          _entry('r1', title: 'First', seconds: 42),
          // Only the first entry carries the prefetched player response, exactly
          // as the live endpoint behaves.
          {
            'command': {
              'reelWatchEndpoint': {
                'videoId': 'r2',
                'thumbnail': {
                  'thumbnails': [
                    {'url': 'https://i.ytimg.com/vi/r2/frame0.jpg'},
                  ],
                },
              },
            },
          },
          _entry('r1', title: 'Duplicate'),
        ],
        'continuationEndpoint': {
          'continuationCommand': {'token': 'NEXT-TOKEN'},
        },
      }),
      const {},
    );
  }

  Map<String, dynamic> _entry(
    String id, {
    String title = '',
    int seconds = 0,
  }) =>
      {
        'command': {
          'reelWatchEndpoint': {
            'videoId': id,
            'thumbnail': {
              'thumbnails': [
                {'url': 'https://i.ytimg.com/vi/$id/frame0.jpg'},
              ],
            },
            if (seconds > 0)
              'unserializedPrefetchData': {
                'playerResponse': {
                  'videoDetails': {
                    'title': title,
                    'author': 'MrBeast',
                    'channelId': 'UCX6OQ3DkcsbYNE6H8uQQuVA',
                    'lengthSeconds': '$seconds',
                  },
                },
              },
          },
        },
      };

  @override
  Future<core.RangeResponse> openRange(
    Uri uri, {
    int start = 0,
    int? end,
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 25),
  }) async =>
      throw UnimplementedError();
}

void main() {
  core.InnertubeClient clientFor(_FakeShorts transport) =>
      core.InnertubeClient(transport: transport);

  test('interleaves channels instead of stacking them', () async {
    final transport = _FakeShorts({
      'UCa': ['a1', 'a2', 'a3'],
      'UCb': ['b1', 'b2'],
    });
    final feed = await clientFor(transport).shortsFeed(['UCa', 'UCb']);
    expect(
      feed.items.map((v) => v.id),
      ['a1', 'b1', 'a2', 'b2', 'a3'],
      reason: 'one channel posting more must not fill the first screens',
    );
    expect(feed.channels, 2);
  });

  test('drops duplicates, keeps the first occurrence', () async {
    final transport = _FakeShorts({
      'UCa': ['same', 'a2'],
      'UCb': ['same', 'b2'],
    });
    final feed = await clientFor(transport).shortsFeed(['UCa', 'UCb']);
    expect(feed.items.map((v) => v.id), ['same', 'a2', 'b2']);
  });

  test('honours the exclude set', () async {
    final transport = _FakeShorts({
      'UCa': ['a1', 'a2'],
    });
    final feed = await clientFor(
      transport,
    ).shortsFeed(['UCa'], exclude: {'a1'});
    expect(feed.items.map((v) => v.id), ['a2']);
  });

  test('a channel that fails does not sink the feed', () async {
    final transport = _FakeShorts({
      'UCa': ['a1'],
      'UCb': const [],
    });
    final feed = await clientFor(transport).shortsFeed(['UCa', 'UCb']);
    expect(feed.items.map((v) => v.id), ['a1']);
    expect(feed.items.first.title, 'Short a1');
    expect(feed.items.first.thumbnail, contains('a1'));
  });

  test('nothing anywhere is reported as nothing, not as an error', () async {
    final transport = _FakeShorts({'UCa': const []});
    final feed = await clientFor(transport).shortsFeed(['UCa']);
    expect(feed.items, isEmpty);
    expect(feed.channels, 1);
  });

  group('recommended sequence', () {
    test('a channel seeds the sequence and the entries parse', () async {
      final transport = _FakeShorts(const {});
      final client = clientFor(transport);
      final page = await client.shortsSequenceFrom('UCseed');
      expect(page, isNotNull);
      expect(
        page!.items.map((v) => v.id),
        ['r1', 'r2'],
        reason: 'duplicate entry dropped',
      );
      expect(page.continuation, 'NEXT-TOKEN');

      final first = page.items.first;
      expect(first.title, 'First');
      expect(first.channelName, 'MrBeast');
      expect(first.durationText, '0:42');
      expect(first.thumbnail, contains('frame0'));

      // The bare entry still carries a poster — that is what the poster-only
      // pages of the swipe feed show before their title is known.
      expect(page.items[1].title, isEmpty);
      expect(page.items[1].thumbnail, contains('r2/frame0'));
    });

    test('the next page comes from the continuation token', () async {
      final transport = _FakeShorts(const {});
      final page = await clientFor(transport).reelsMore('NEXT-TOKEN');
      expect(page.items.map((v) => v.id), ['page2a']);
    });

    test('a channel with no Shorts yields no seed', () async {
      final transport = _FakeShorts({'UCb': const []});
      expect(await clientFor(transport).shortsSequenceFrom('UCb'), isNull);
    });
  });

  test('the verified Shorts tab params are what gets sent', () async {
    final transport = _FakeShorts({
      'UCa': ['a1'],
    });
    await clientFor(transport).shortsFeed(['UCa']);
    expect(
      transport.requested.first,
      'UCa:${core.InnertubeSurfaces.shortsTabParams}',
    );
    expect(
      core.InnertubeSurfaces.shortsTabParams,
      'EgZzaG9ydHPyBgUKA5oBAA%3D%3D',
      reason: 'verified against two channels; discovery is only a fallback',
    );
  });
}
