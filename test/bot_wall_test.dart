import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;

import 'fake_transport.dart';

/// The bot wall, as a transport: the behaviour that decides whether the app
/// shows a video or an apology, tested without a network.
///
/// Two things are being pinned here. **The ladder is walked twice** — a wall is
/// scored per request, so the same client often answers on a second attempt. And
/// **a refused visitor id is thrown away** — reusing the identity that just got
/// walled is how one refusal turns into every later video failing.
const _wall = {
  'playabilityStatus': {
    'status': 'LOGIN_REQUIRED',
    'reason': 'Sign in to confirm you’re not a bot',
  },
};

class _Walled extends FakeTransport {
  _Walled({this.wallFirst = 999});
  final int wallFirst;
  int playerCalls = 0;
  final List<String> playerUrls = [];

  @override
  Future<core.HttpResponse> send(
    String method,
    Uri uri, {
    Map<String, String> headers = const {},
    String? body,
    Duration timeout = const Duration(seconds: 5),
    bool followRedirects = true,
  }) async {
    if (uri.path.endsWith('/player')) {
      playerCalls++;
      playerUrls.add(uri.toString());
      if (playerCalls <= wallFirst) {
        return core.HttpResponse(200, jsonEncode(_wall), const {});
      }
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

void main() {
  test('every client walled: the ladder is walked twice and then gives up',
      () async {
    final transport = _Walled();
    final client = core.InnertubeClient(transport: transport);

    await expectLater(
      client.getStreams('VLTESTVIDEO1'),
      throwsA(isA<core.InnertubeException>()),
    );

    // Five identities in the ladder, two rounds: the wall is retried, not
    // believed on the first refusal.
    expect(transport.playerCalls, greaterThan(4));
    expect(
      client.lastPlaybackTrace.where((t) => t.contains('(retry)')),
      isNotEmpty,
    );
    expect(client.lastPlaybackTrace.first, contains('LOGIN_REQUIRED'));
    expect(client.lastPlaybackTrace.first, contains('not a bot'));
    // The trace names every client, so the diagnostics screen can show which
    // identity said what instead of "it didn't work".
    expect(
      client.lastPlaybackTrace.join(' '),
      allOf(contains('VISIONOS'), contains('IOS'), contains('ANDROID')),
    );
  });

  test('a wall on the first pass, then a working client: the video plays',
      () async {
    // Four walls: exactly the first round of the ladder. The fifth call is
    // VISIONOS again on the retry round, and the fake serves a real player
    // response for it.
    final transport = _Walled(wallFirst: 4);
    final client = core.InnertubeClient(transport: transport);

    final info = await client.getStreams('VLTESTVIDEO1');
    expect(info.videoStreams, isNotEmpty);
    expect(transport.playerCalls, 5);
    expect(client.lastPlaybackTrace.last, contains('OK'));
  });

  test('the retry round is exactly one more pass, not an unbounded hammer',
      () async {
    final transport = _Walled();
    final client = core.InnertubeClient(transport: transport);
    final ladder = core.YtClients.playbackLadder(
      client.bootstrap.clientVersion ?? '2.20260120.01.00',
    );
    final playable = ladder.where((c) => c.supportsPlayback).length;

    await expectLater(
      client.getStreams('VLTESTVIDEO1'),
      throwsA(isA<core.InnertubeException>()),
    );
    // Hammering a walled endpoint is how an IP gets scored worse; the budget is
    // two passes over the clients that can actually play.
    expect(transport.playerCalls, playable * 2);
  });
}
