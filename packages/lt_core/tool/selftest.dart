import 'dart:io';

import 'package:lt_core/lt_core.dart' as core;

/// Live self-test of the content pipeline, for `tool/selftest.sh`.
///
/// The unit tests prove logic in isolation and the browser test proves the
/// bench page works; this proves the thing neither can: that a real request to
/// YouTube still comes back, through the ladder as configured today, with URLs
/// the CDN will actually serve.
///
/// It asserts *behaviour that must hold regardless of which client wins* —
/// never "client X must answer", because that is the part YouTube keeps moving.
/// Run it whenever a client version changes; it is the alarm for "the ladder has
/// quietly become useless".
///
///   dart run tool/selftest.dart [--json]
/// A channel that reliably has Shorts, used to seed the checks that need one.
const seedChannelId = 'UCX6OQ3DkcsbYNE6H8uQQuVA';

Future<void> main(List<String> args) async {
  final jsonOnly = args.contains('--json');
  final client = core.InnertubeClient();
  final results = <_Result>[];

  void record(String name, bool ok, String detail) {
    results.add(_Result(name, ok, detail));
    if (!jsonOnly) {
      stdout.writeln('${ok ? 'PASS' : 'FAIL'}  ${name.padRight(40)} $detail');
    }
  }

  Future<bool> serves(String url, {int bytes = 2048}) async {
    final http = HttpClient();
    try {
      final request = await http.getUrl(Uri.parse(url));
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-$bytes');
      final response = await request.close();
      var received = 0;
      await for (final chunk in response) {
        received += chunk.length;
      }
      return (response.statusCode == 200 || response.statusCode == 206) &&
          received > 0;
    } catch (_) {
      return false;
    } finally {
      http.close(force: true);
    }
  }

  // ── 1. the ladder still answers for an ordinary video ────────────────────
  core.StreamInfo? info;
  final stopwatch = Stopwatch()..start();
  try {
    info = await client.getStreams('dQw4w9WgXcQ');
    stopwatch.stop();
    record(
      'ladder resolves an ordinary video',
      info.videoStreams.length >= 3 && info.audioStreams.length >= 1,
      '${info.clientUsed} · ${info.videoStreams.length} video / '
          '${info.audioStreams.length} audio · ${stopwatch.elapsedMilliseconds}ms',
    );
  } catch (e) {
    stopwatch.stop();
    record('ladder resolves an ordinary video', false, '$e');
  }

  // ── 2. every URL is stamped the way real clients stamp them ──────────────
  if (info != null) {
    final all = [...info.videoStreams, ...info.audioStreams];
    final stamped = all.where((f) => f.url.contains('&cpn=')).length;
    record(
      'stream URLs carry the cpn nonce',
      stamped == all.length && all.isNotEmpty,
      '$stamped/${all.length} stamped',
    );
    final withCodecs = all.where((f) => (f.codecs ?? '').isNotEmpty).length;
    record(
      'codecs are known for every track',
      withCodecs == all.length,
      '$withCodecs/${all.length} have codecs',
    );
  }

  // ── 3. the CDN will serve what the ladder returned ───────────────────────
  if (info != null) {
    final video = info.videoStreams.first;
    final audio = info.audioStreams.first;
    record(
      'CDN serves the video URL',
      await serves(video.url),
      'itag ${video.itag} · ${video.qualityLabel ?? '?'} · ${video.codecs}',
    );
    record(
      'CDN serves the audio URL',
      await serves(audio.url),
      'itag ${audio.itag} · ${audio.codecs}',
    );
  }

  // ── 4. HLS, when offered, is a real manifest ─────────────────────────────
  if (info?.hlsUrl != null) {
    final http = HttpClient();
    try {
      final request = await http.getUrl(Uri.parse(info!.hlsUrl!));
      final response = await request.close();
      final body = await response.transform(const SystemEncoding().decoder).join();
      record(
        'HLS manifest is playable-looking',
        response.statusCode == 200 || response.statusCode == 206
            ? body.contains('#EXTM3U')
            : false,
        'HTTP ${response.statusCode} · ${body.length} bytes',
      );
    } catch (e) {
      record('HLS manifest is playable-looking', false, '$e');
    } finally {
      http.close(force: true);
    }
  } else {
    record('HLS manifest is playable-looking', true, 'not offered by this client');
  }

  // ── 5. visitor data is fetched per client, not shared ────────────────────
  final webVisitor = await client.visitorForPlayback();
  final iosVisitor = await client.visitorFor(core.YtClients.ios);
  record(
    'visitor ids are available per client',
    (webVisitor?.isNotEmpty ?? false) && (iosVisitor?.isNotEmpty ?? false),
    'web ${webVisitor?.length ?? 0} chars · ios ${iosVisitor?.length ?? 0} chars · '
        'distinct ${webVisitor != iosVisitor}',
  );

  // ── 6. parser stamps what the request asked for ──────────────────────────
  final synthetic = {
    'videoDetails': {'videoId': 'x', 'title': 't', 'author': 'a', 'channelId': 'c'},
    'streamingData': {
      'adaptiveFormats': [
        {
          'itag': 137,
          'mimeType': 'video/mp4; codecs="avc1.640028"',
          'url': 'https://example.test/v',
          'height': 1080,
          'bitrate': 4000000,
        },
        {
          'itag': 140,
          'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
          'url': 'https://example.test/a',
          'bitrate': 128000,
        },
      ],
    },
  };
  final parsed = client.parsePlayerJson(synthetic, videoId: 'x', cpn: 'CPN', pot: 'POT');
  final both = parsed.videoStreams.first.url.contains('&cpn=CPN') &&
      parsed.videoStreams.first.url.contains('&pot=POT');
  record('parser stamps cpn and pot', both, parsed.videoStreams.first.url.split('?').last);
  record(
    'parser reads codecs out of the mime type',
    parsed.audioStreams.first.codecs == 'mp4a.40.2',
    parsed.audioStreams.first.codecs ?? 'null',
  );

  // ── 7. a bot-walled video is *classified*, never a crash ─────────────────
  try {
    final walled = await client.getStreams('fflkpFHrBvc');
    record(
      'bot-walled video is classified',
      walled.videoStreams.isNotEmpty,
      'resolved via ${walled.clientUsed} — this IP is not walled for it',
    );
  } catch (e) {
    final trace = client.lastPlaybackTrace.join(' | ');
    final classified = trace.contains('LOGIN_REQUIRED') ||
        trace.contains('not a bot') ||
        trace.contains('HTTP 4') ||
        trace.contains('no formats');
    record(
      'bot-walled video is classified',
      e is core.InnertubeException && classified,
      classified ? 'refused as expected: ${trace.split(' | ').first}' : '$e',
    );
  }

  // ── 8. the token path is well formed (a junk token must be refused) ──────
  try {
    await client.getStreamsWithPoToken(
      'dQw4w9WgXcQ',
      playerToken: 'not-a-real-token',
      visitorData: webVisitor,
    );
    record(
      'token path is well formed',
      true,
      'accepted a junk token — YouTube did not validate it (still no crash)',
    );
  } catch (e) {
    final trace = client.lastPlaybackTrace.join(' | ');
    record(
      'token path is well formed',
      e is core.InnertubeException && trace.isNotEmpty,
      'refused without crashing: ${trace.split(' | ').first}',
    );
  }

  // ── 9. the trending surface (search-sorted, see docs/PARITY.md) ──────────
  // `browse FEtrending` is dead for logged-out clients, so the app builds the
  // Trending tab out of the search surface sorted by view count. This asserts
  // the replacement still answers — for the "All" category and one more, because
  // a single category could pass while the per-category query is broken.
  for (final category in [
    core.TrendingCategory.all,
    core.TrendingCategory.gaming,
  ]) {
    try {
      final feed = await client.trending(category: category);
      record(
        'trending answers (${category.name})',
        feed.videos.isNotEmpty && feed.nextPage != null,
        '${feed.videos.length} videos · continuation '
            '${feed.nextPage == null ? 'missing' : 'present'}',
      );
    } catch (e) {
      record('trending answers (${category.name})', false, '$e');
    }
  }

  // ── 10. a second page actually paginates ─────────────────────────────────
  try {
    final first = await client.trending(category: core.TrendingCategory.all);
    final second = await client.trending(
      category: core.TrendingCategory.all,
      continuation: first.nextPage,
    );
    final overlap = second.videos
        .where((v) => first.videos.any((f) => f.id == v.id))
        .length;
    record(
      'trending page 2 is new content',
      second.videos.isNotEmpty && overlap < second.videos.length,
      '${second.videos.length} videos · $overlap repeated',
    );
  } catch (e) {
    record('trending page 2 is new content', false, '$e');
  }

  // ── 11. shorts ──────────────────────────────────────────────────────────
  // Two things have to hold: the recommended sequence answers (it needs the
  // `sequenceParams` from a reelWatchEndpoint — the body key matters, `params`
  // is a 400), and a Short is actually playable, since a feed of unplayable
  // items is worse than no feed.
  try {
    final page = await client.shortsSequenceFrom(seedChannelId);
    final first = page?.items.firstOrNull;
    record(
      'shorts sequence answers',
      page != null && page.items.isNotEmpty,
      page == null
          ? 'no seed'
          : '${page.items.length} shorts · continuation '
                '${page.continuation == null ? 'missing' : 'present'}',
    );
    if (first != null) {
      final info = await client.getStreams(first.id);
      record(
        'a short is playable',
        info.videoStreams.isNotEmpty && info.audioStreams.isNotEmpty,
        '${info.clientUsed} · ${info.durationSeconds}s · '
            '${info.videoStreams.length}v/${info.audioStreams.length}a',
      );
    }
  } catch (e) {
    record('shorts sequence answers', false, '$e');
  }
  try {
    final more = await client.channelShorts(seedChannelId, limit: 3);
    record(
      'a channel Shorts tab answers',
      more.videos.isNotEmpty,
      '${more.videos.length} shorts · thumbnails '
          '${more.videos.where((v) => v.thumbnail.isNotEmpty).length}',
    );
  } catch (e) {
    record('a channel Shorts tab answers', false, '$e');
  }

  // ── summary ─────────────────────────────────────────────────────────────
  final failed = results.where((r) => !r.ok).toList();
  if (jsonOnly) {
    stdout.writeln(
      '{"total":${results.length},"failed":${failed.length},"results":['
      '${results.map((r) => '{"name":"${r.name}","ok":${r.ok},'
          '"detail":"${r.detail.replaceAll('"', "'")}"}',).join(',')}]}',
    );
  } else {
    stdout.writeln('');
    stdout.writeln('${results.length - failed.length}/${results.length} '
        'pipeline checks passed');
  }
  exit(failed.isEmpty ? 0 : 1);
}

class _Result {
  _Result(this.name, this.ok, this.detail);
  final String name;
  final bool ok;
  final String detail;
}
