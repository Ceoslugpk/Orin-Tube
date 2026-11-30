// What the DeArrow switch actually does, tested without a network.
//
// The settings page has had a "DeArrow titles & thumbnails" row since the first
// build and it was dead — stored, never read. These cases pin the rule that
// makes it worth turning on, using the shape sponsor.ajay.app really returns.
import 'package:lt_core/lt_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DeArrow picks the submission worth showing', () {
    test('zero-vote joke loses to a real submission', () {
      final r = DeArrowClient.pickBranding({
        'titles': [
          {'title': 'The video is unavailable', 'original': false, 'votes': 0},
          {'title': 'Rick Astley — Never Gonna Give You Up', 'votes': 12},
        ],
      }, videoId: 'dQw4w9WgXcQ');
      expect(r.title, 'Rick Astley — Never Gonna Give You Up');
      expect(r.titleVotes, 12);
      expect(r.hasThumbnail, isFalse);
    });

    test('a lone zero-vote title is not applied', () {
      final r = DeArrowClient.pickBranding({
        'titles': [
          {'title': 'lol', 'original': false, 'votes': 0},
        ],
      });
      expect(r.title, isNull);
      expect(r.original, isTrue);
    });

    test('original submission never beats a community one', () {
      final r = DeArrowClient.pickBranding({
        'titles': [
          {'title': 'Official title', 'original': true, 'votes': 99},
          {'title': 'Better title', 'original': false, 'votes': 2},
        ],
      });
      expect(r.title, 'Better title');
    });

    test('locked submission wins regardless of votes', () {
      final r = DeArrowClient.pickBranding({
        'titles': [
          {'title': 'Popular', 'original': false, 'votes': 40},
          {
            'title': 'Moderator approved',
            'original': false,
            'votes': 1,
            'locked': true
          },
        ],
      });
      expect(r.title, 'Moderator approved');
    });

    test('thumbnail needs a timestamp and a vote', () {
      const base = 'https://dearrow-thumb.ajay.app/api/v1/getThumbnail'
          '?videoID=abc&time=';

      final none = DeArrowClient.pickBranding({
        'thumbnails': [
          {'timestamp': null, 'original': true, 'votes': 9},
          {'timestamp': 12.5, 'original': false, 'votes': 0},
        ],
      }, videoId: 'abc');
      expect(none.thumbnailUrl, isNull);

      final yes = DeArrowClient.pickBranding({
        'thumbnails': [
          {'timestamp': null, 'original': true, 'votes': 9},
          {'timestamp': 3.92349, 'original': false, 'votes': 2},
          {'timestamp': 12.5, 'original': false, 'votes': 6},
        ],
      }, videoId: 'abc');
      expect(yes.thumbnailUrl, '${base}12.500');
    });

    test('empty payload changes nothing', () {
      final r = DeArrowClient.pickBranding(const {});
      expect(r.hasTitle, isFalse);
      expect(r.hasThumbnail, isFalse);
      expect(r.original, isTrue);
    });

    test('fetch degrades to the original title on a bad response', () async {
      final client = DeArrowClient(
        transport: _Stub(500, 'nope'),
        baseUrl: 'https://example.invalid',
      );
      final r = await client.fetch('abc');
      expect(r.original, isTrue);
      expect(r.title, isNull);
    });
  });
}

class _Stub implements HttpTransport {
  _Stub(this.status, this.body);
  final int status;
  final String body;

  @override
  Future<HttpResponse> send(
    String method,
    Uri uri, {
    Map<String, String> headers = const {},
    String? body,
    Duration timeout = const Duration(seconds: 25),
    bool followRedirects = true,
  }) async =>
      HttpResponse(status, this.body, const {});

  @override
  Future<RangeResponse> openRange(
    Uri uri, {
    int start = 0,
    int? end,
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 25),
  }) async =>
      RangeResponse(404, const Stream.empty(), 0);
}
