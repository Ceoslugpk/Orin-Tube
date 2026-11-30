import 'package:flutter_test/flutter_test.dart';
// The parser only, not the router: importing the router would drag the four
// destination pages (and the whole app) into this test's compile.
import 'package:orintube/data/orin_links.dart';

/// A link that silently does nothing is worse than one that fails loudly: the
/// user taps a YouTube link in a chat app, Orin opens to Home, and the app looks
/// broken. These are the exact shapes that arrive from Android.
void main() {
  WatchLink watch(String url) => parseOrinLink(url)! as WatchLink;

  group('watch links', () {
    test('youtu.be short link', () {
      final link = watch('https://youtu.be/dQw4w9WgXcQ');
      expect(link.videoId, 'dQw4w9WgXcQ');
      expect(link.startAt, isNull);
    });

    test('watch?v= with a time', () {
      final link = watch('https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=95');
      expect(link.videoId, 'dQw4w9WgXcQ');
      expect(link.startAt, const Duration(seconds: 95));
    });

    test('live and embed resolve to the video', () {
      const urls = [
        'https://www.youtube.com/live/dQw4w9WgXcQ',
        'https://www.youtube.com/embed/dQw4w9WgXcQ',
      ];
      for (final url in urls) {
        expect(watch(url).videoId, 'dQw4w9WgXcQ', reason: url);
      }
    });

    test('a link the app makes is a link the app can open', () {
      // Share produces these; parse must read them back, timecode included.
      expect(
        watchUrl('dQw4w9WgXcQ'),
        'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      );
      final timed = watchUrl('dQw4w9WgXcQ', at: const Duration(seconds: 95));
      expect(timed, endsWith('&t=95'));
      final link = watch(timed);
      expect(link.videoId, 'dQw4w9WgXcQ');
      expect(link.startAt, const Duration(seconds: 95));
      // Under five seconds the caller sends the plain form; the helper itself is
      // honest about any duration it is given.
      expect(watchUrl('dQw4w9WgXcQ', at: Duration.zero), isNot(contains('t=')));
    });

    test('a shorts link opens the shorts feed, not the watch page', () {
      // The link names a Short; opening a 16:9 watch page for it is the wrong
      // page even though the id is the same.
      final link = parseOrinLink('https://www.youtube.com/shorts/dQw4w9WgXcQ');
      expect(link, isA<ShortsLink>());
      expect((link! as ShortsLink).videoId, 'dQw4w9WgXcQ');
    });

    test('our own scheme, both spellings', () {
      // The engine sometimes strips the scheme and hands over `/watch?v=…`,
      // which orin_app.dart rebuilds as `orintube:/watch?v=…`.
      const urls = [
        'orintube://watch?v=dQw4w9WgXcQ',
        'orintube:/watch?v=dQw4w9WgXcQ',
      ];
      for (final url in urls) {
        expect(watch(url).videoId, 'dQw4w9WgXcQ', reason: url);
      }
    });

    test('start= is accepted as well as t=', () {
      final link =
          watch('https://www.youtube.com/watch?v=dQw4w9WgXcQ&start=42');
      expect(link.startAt, const Duration(seconds: 42));
    });
  });

  group('time formats', () {
    Duration? at(String t) {
      final link = parseOrinLink('https://youtu.be/dQw4w9WgXcQ?t=$t');
      return (link! as WatchLink).startAt;
    }

    test('plain seconds', () {
      expect(at('90'), const Duration(seconds: 90));
    });
    test('seconds with a suffix', () {
      expect(at('90s'), const Duration(seconds: 90));
    });
    test('minutes and seconds', () {
      expect(at('1m30s'), const Duration(seconds: 90));
    });
    test('hours', () {
      expect(at('1h2m3s'), const Duration(hours: 1, minutes: 2, seconds: 3));
    });
    test('nonsense is ignored rather than fatal', () {
      expect(at('soon'), isNull);
    });
  });

  group('other surfaces', () {
    test('playlist', () {
      final link = parseOrinLink(
        'https://www.youtube.com/playlist?list=PL1234567890',
      );
      expect(link, isA<PlaylistLink>());
      expect((link! as PlaylistLink).playlistId, 'PL1234567890');
    });

    test('handles', () {
      final link = parseOrinLink('https://www.youtube.com/@mrbeast');
      expect(link, isA<ChannelLink>());
      expect((link! as ChannelLink).channelId, '@mrbeast');
    });

    test('channel ids', () {
      const id = 'UCabcdefghijklmnopqrstuv';
      final link = parseOrinLink('https://www.youtube.com/channel/$id');
      expect(link, isA<ChannelLink>());
      expect((link! as ChannelLink).channelId, id);
    });

    test('search link', () {
      final link = parseOrinLink('orintube://search?q=lofi%20beats');
      expect(link, isA<SearchLink>());
      expect((link! as SearchLink).query, 'lofi beats');
    });
  });

  group('rejections', () {
    test('empty and malformed', () {
      expect(parseOrinLink(''), isNull);
      expect(parseOrinLink('not a url'), isNull);
    });

    test('someone else\'s host is not ours to open', () {
      expect(parseOrinLink('https://example.com/watch?v=dQw4w9WgXcQ'), isNull);
    });

    test('a YouTube page we have no screen for', () {
      const url = 'https://www.youtube.com/feed/subscriptions';
      expect(parseOrinLink(url), isNull);
    });

    test('a short slug is not a video id', () {
      expect(parseOrinLink('https://youtu.be/short'), isNull);
    });
  });

  group('launchLinkFrom (desktop %U arguments)', () {
    test('takes the URL a .desktop file passes', () {
      expect(
        launchLinkFrom(['orintube://watch?v=dQw4w9WgXcQ']),
        'orintube://watch?v=dQw4w9WgXcQ',
      );
    });

    test('accepts a plain YouTube URL too', () {
      expect(
        launchLinkFrom(['https://www.youtube.com/watch?v=dQw4w9WgXcQ']),
        'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      );
    });

    test('ignores flags and skips to the first real link', () {
      expect(
        launchLinkFrom(
          ['--enable-software-rendering', '-v', 'orintube://channel/UC123'],
        ),
        'orintube://channel/UC123',
      );
    });

    test('a plain launch has nothing to open', () {
      expect(launchLinkFrom(const []), isNull);
      expect(launchLinkFrom(const ['', '   ', '--verbose']), isNull);
    });

    test('a URL this app does not handle is not opened', () {
      expect(launchLinkFrom(['https://example.com/watch?v=x']), isNull);
      expect(launchLinkFrom(['file:///etc/passwd']), isNull);
    });

    test('whitespace around the argument is tolerated', () {
      expect(
        launchLinkFrom(['  orintube://watch?v=dQw4w9WgXcQ  ']),
        'orintube://watch?v=dQw4w9WgXcQ'.trim(),
      );
    });
  });
}
