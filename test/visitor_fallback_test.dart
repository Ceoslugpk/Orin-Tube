import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;

/// A visitor identity is the whole difference between a video playing and a bot
/// wall (see docs/ANON-YOUTUBE.md: 1/12 videos playable without one, 12/12
/// with one). So the three things that decide whether a request carries one are
/// pinned here: the per-client mint, the WEB-minted fallback when a mobile
/// client refuses to issue one, and the honest trace line either way.
class _Transport implements core.HttpTransport {
  _Transport({this.mintFor = const {}, this.playerStatus = 'OK'});

  /// Client names `/visitor_id` is willing to answer for. Everything else gets
  /// an empty response context, which is what VISIONOS and IOS do in the field.
  final Set<String> mintFor;
  final String playerStatus;
  final List<String> calls = [];

  @override
  Future<core.HttpResponse> send(
    String method,
    Uri uri, {
    Map<String, String> headers = const {},
    String? body,
    Duration timeout = const Duration(seconds: 5),
    bool followRedirects = true,
  }) async {
    calls.add(uri.path);
    if (uri.path.contains('/watch')) {
      // No VISITOR_DATA: the consent-page shape, so the scrape cannot rescue it.
      return const core.HttpResponse(
        200,
        '{"INNERTUBE_API_KEY":"K","INNERTUBE_CLIENT_VERSION":"2.1"}',
        {},
      );
    }
    if (uri.path.endsWith('/visitor_id')) {
      final name = headers['X-Youtube-Client-Name'];
      if (mintFor.contains(name)) {
        return core.HttpResponse(
          200,
          jsonEncode({
            'responseContext': {'visitorData': 'MINTED_FOR_$name'},
          }),
          {},
        );
      }
      return const core.HttpResponse(200, '{"responseContext":{}}', {});
    }
    if (uri.path.endsWith('/player')) {
      return core.HttpResponse(
        200,
        jsonEncode({
          'playabilityStatus': playerStatus == 'OK'
              ? {'status': 'OK'}
              : {
                  'status': playerStatus,
                  'reason': "Sign in to confirm you're not a bot",
                },
          'videoDetails': {
            'videoId': 'VID',
            'title': 'T',
            'author': 'A',
            'channelId': 'UC',
            'lengthSeconds': '10',
          },
          'streamingData': {
            'adaptiveFormats': [
              {
                'itag': 137,
                'url': 'https://example.com/v.mp4',
                'mimeType': 'video/mp4',
                'qualityLabel': '1080p',
                'bitrate': 1,
              },
              {
                'itag': 140,
                'url': 'https://example.com/a.m4a',
                'mimeType': 'audio/mp4',
                'bitrate': 1,
              },
            ],
          },
        }),
        {},
      );
    }
    return const core.HttpResponse(404, '{}', {});
  }

  @override
  Future<core.RangeResponse> openRange(
    Uri uri, {
    int start = 0,
    int? end,
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 5),
  }) async =>
      throw UnimplementedError();
}

void main() {
  const webClientName = '1'; // WEB

  test('a client that refuses to mint borrows a WEB visitor', () async {
    // Only WEB answers /visitor_id — the mobile clients decline, as they do.
    final t = _Transport(mintFor: {webClientName});
    final client = core.InnertubeClient(transport: t);
    await client.bootstrap.discover(force: true);

    final visitor = await client.visitorFor(core.YtClients.visionOs);
    expect(visitor, 'MINTED_FOR_$webClientName');
  });

  test('the borrowed visitor is reused, not re-minted every resolve', () async {
    final t = _Transport(mintFor: {webClientName});
    final client = core.InnertubeClient(transport: t);
    await client.bootstrap.discover(force: true);

    final a = await client.visitorFor(core.YtClients.visionOs);
    final before = t.calls.where((c) => c.endsWith('/visitor_id')).length;
    final b = await client.visitorFor(core.YtClients.visionOs);
    final after = t.calls.where((c) => c.endsWith('/visitor_id')).length;

    expect(a, b);
    expect(after, before, reason: 'second call must hit the cache');
  });

  test('the trace says where the visitor came from', () async {
    final t = _Transport(mintFor: {webClientName});
    final client = core.InnertubeClient(transport: t);
    final info = await client.getStreams('VID');
    expect(info.videoStreams, isNotEmpty);
    expect(client.playbackSummary, contains('visitor=web'));
    expect(client.lastWasBotWall, isFalse);
  });

  test('a wall is recorded as a wall, not as a generic failure', () async {
    final t =
        _Transport(mintFor: {webClientName}, playerStatus: 'LOGIN_REQUIRED');
    final client = core.InnertubeClient(transport: t);
    await expectLater(
      client.getStreams('VID'),
      throwsA(isA<core.InnertubeException>()),
    );
    expect(client.lastWasBotWall, isTrue);
    expect(client.playbackSummary, contains('bot wall'));
  });

  test('an unrelated refusal is not reported as a bot wall', () async {
    // ERROR is what a stale client version or a vanished video returns. The
    // app used to call that a bot check and send the user to sign in.
    final t = _Transport(mintFor: {webClientName}, playerStatus: 'ERROR');
    final client = core.InnertubeClient(transport: t);
    await expectLater(
      client.getStreams('VID'),
      throwsA(isA<core.InnertubeException>()),
    );
    expect(client.lastWasBotWall, isFalse);
  });

  test('the bootstrap fetch accepts the consent cookie', () async {
    final t = _CapturingTransport();
    final client = core.InnertubeClient(transport: t);
    await client.bootstrap.discover(force: true);
    expect(t.watchHeaders['Cookie'], contains('SOCS='));
  });
}

class _CapturingTransport extends _Transport {
  _CapturingTransport() : super(mintFor: const {'1'});

  final Map<String, String> watchHeaders = {};

  @override
  Future<core.HttpResponse> send(
    String method,
    Uri uri, {
    Map<String, String> headers = const {},
    String? body,
    Duration timeout = const Duration(seconds: 5),
    bool followRedirects = true,
  }) {
    if (uri.path.contains('/watch')) {
      watchHeaders.addAll(headers);
    }
    return super.send(
      method,
      uri,
      headers: headers,
      body: body,
      timeout: timeout,
      followRedirects: followRedirects,
    );
  }
}
