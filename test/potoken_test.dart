import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:orintube/data/orin_api.dart';

/// A transport that answers like the Innertube player endpoint and remembers
/// every request body it was given.
class _FakeTransport implements core.HttpTransport {
  _FakeTransport({this.playability = 'OK'});

  final String playability;
  final List<Map<String, dynamic>> bodies = [];

  @override
  Future<core.HttpResponse> send(
    String method,
    Uri uri, {
    Map<String, String> headers = const {},
    String? body,
    Duration timeout = const Duration(seconds: 25),
    bool followRedirects = true,
  }) async {
    if (uri.path.contains('watch')) {
      return const core.HttpResponse(200, '<html></html>', {});
    }
    if (uri.path.endsWith('/player')) {
      final decoded = jsonDecode(body ?? '{}') as Map<String, dynamic>;
      bodies.add(decoded);
      final tokened = decoded['serviceIntegrityDimensions'] != null;
      return core.HttpResponse(
        200,
        jsonEncode({
          'playabilityStatus': {
            'status': playability,
            'reason': 'Sign in to confirm you\u2019re not a bot',
          },
          if (tokened && playability == 'OK')
            'streamingData': {
              'adaptiveFormats': [
                {
                  'itag': 137,
                  'mimeType': 'video/mp4; codecs="avc1.640028"',
                  'height': 1080,
                  'bitrate': 4500000,
                  'url': 'https://example.test/v137',
                },
                {
                  'itag': 140,
                  'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
                  'bitrate': 128000,
                  'url': 'https://example.test/a140',
                },
              ],
            },
        }),
        {},
      );
    }
    return const core.HttpResponse(404, '', {});
  }

  @override
  Future<core.RangeResponse> openRange(
    Uri uri, {
    int start = 0,
    int? end,
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 25),
  }) async =>
      throw UnimplementedError('not used by the player request');
}

void main() {
  group('poToken playback request', () {
    test('the token is sent in serviceIntegrityDimensions', () async {
      final transport = _FakeTransport();
      final client = core.InnertubeClient(transport: transport);

      final info = await client.getStreamsWithPoToken(
        'fflkpFHrBvc',
        playerToken: 'PLAYER',
        streamToken: 'STREAM',
        visitorData: 'VISITOR',
      );

      expect(info.videoStreams, isNotEmpty);
      expect(info.audioStreams, isNotEmpty);
      final player = transport.bodies.last;
      expect(player['videoId'], 'fflkpFHrBvc');
      expect(
        (player['serviceIntegrityDimensions'] as Map)['poToken'],
        'PLAYER',
      );
      // The two tokens are not interchangeable: the player token unlocks the
      // request, the streaming token is a query parameter on the media URLs.
      expect(player['cpn'], isA<String>());
      expect(info.videoStreams.first.url, contains('&pot=STREAM'));
      expect(info.videoStreams.first.url, contains('&cpn='));
    });

    test('a refusal is reported as a refusal, not as empty streams', () async {
      final transport = _FakeTransport(playability: 'LOGIN_REQUIRED');
      final client = core.InnertubeClient(transport: transport);

      await expectLater(
        client.getStreamsWithPoToken(
          'fflkpFHrBvc',
          playerToken: 'PLAYER',
          visitorData: 'VISITOR',
        ),
        throwsA(isA<core.InnertubeException>()),
      );
      expect(
        client.lastPlaybackTrace.join(' | '),
        contains('LOGIN_REQUIRED'),
      );
    });
  });

  group('PlaybackException wording', () {
    test('a bot check is named as a bot check', () {
      final error = PlaybackException(
        videoId: 'fflkpFHrBvc',
        ladder: const [
          'ANDROID_VR: LOGIN_REQUIRED \u2014 Sign in to confirm '
              'you\u2019re not a bot'
        ],
      );

      expect(error.botChecked, isTrue);
      // The copy names the cause the app can act on — a missing visitor id —
      // rather than telling the user to sign in to fix someone else's check.
      expect(error.summary, contains('visitor id'));
      expect(error.summary, contains('no account'));
      expect(error.summary, isNot(contains('ciphered')));
    });

    test('LOGIN_REQUIRED without the sentence is not called a bot check', () {
      // A stale client version answers exactly this, and it is not the user's
      // problem to solve by signing in.
      final error = PlaybackException(
        videoId: 'x',
        ladder: const ['ANDROID_VR: LOGIN_REQUIRED'],
      );
      expect(error.botChecked, isFalse);
      expect(error.summary, isNot(contains('bot')));
    });

    test('the client-written marker is enough on its own', () {
      final error = PlaybackException(
        videoId: 'x',
        ladder: const ['VISIONOS: LOGIN_REQUIRED · visitor=none · bot wall'],
      );
      expect(error.botChecked, isTrue);
    });

    test('anything else keeps the generic explanation', () {
      final error = PlaybackException(
        videoId: 'x',
        ladder: const ['ANDROID_VR: playable but no formats'],
      );

      expect(error.botChecked, isFalse);
      expect(error.summary, contains('no playable stream'));
    });
  });
}
