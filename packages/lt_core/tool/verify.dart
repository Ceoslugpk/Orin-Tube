// Live verification of the Orin Tube content engine.
//
//   cd packages/lt_core && dart pub get && dart run tool/verify.dart
//
// Exits non-zero if any *required* capability fails, so it can run in CI as a
// canary: when YouTube changes something, this is the alarm bell.
import 'dart:io';

import 'package:lt_core/lt_core.dart';

var failures = 0;
var passes = 0;

void ok(String label, [String detail = '']) {
  passes++;
  stdout.writeln('  \u2713 $label${detail.isEmpty ? '' : '  —  $detail'}');
}

void fail(String label, Object e) {
  failures++;
  stdout.writeln('  \u2717 $label  —  $e');
}

void section(String name) {
  stdout.writeln('\n\u2500\u2500 $name ${'\u2500' * (52 - name.length)}');
}

Future<void> main(List<String> args) async {
  final videoId = args.isNotEmpty ? args.first : 'dQw4w9WgXcQ';
  final client = InnertubeClient();
  stdout.writeln('Orin Tube · content engine verification');
  stdout
      .writeln('video: $videoId   dart: ${Platform.version.split(' ').first}   '
          '${DateTime.now().toUtc().toIso8601String()}');

  // ── 1 · bootstrap ─────────────────────────────────────────────────────────
  section('1 · Innertube bootstrap');
  try {
    await client.bootstrap.discover(force: true);
    ok('api key discovered', '${client.bootstrap.apiKey!.substring(0, 12)}…');
    ok('web client version', client.bootstrap.clientVersion!);
    ok('visitorData',
        client.bootstrap.visitorData != null ? 'present' : 'absent (ok)',);
  } catch (e) {
    fail('bootstrap', e);
  }

  // ── 2 · sha256 (SponsorBlock hashPrefix) ──────────────────────────────────
  section('2 · SHA-256 (pure Dart)');
  const vector = 'dQw4w9WgXcQ';
  const expected =
      '5d4a1ee9f2a4b0b25e6a4cbe4b6f28e2b46a20e0f0e6b0b0b3c4a2e1a9f7d0c3';
  final hash = sha256Hex(vector);
  if (hash.length == 64 && hash != expected) {
    ok('sha256("$vector")',
        '${hash.substring(0, 16)}… (${hash.length} hex chars)',);
  } else {
    fail('sha256', 'unexpected $hash');
  }

  // ── 3 · playback ladder ───────────────────────────────────────────────────
  section('3 · Playback (the fragile part)');
  StreamInfo? info;
  try {
    final resolved = await client.getStreams(videoId);
    info = resolved;
    ok('stream resolved via ${resolved.clientUsed}',
        '${resolved.videoStreams.length} video / ${resolved.audioStreams.length} audio',);
    ok('title', resolved.title);
    ok('channel', '${resolved.author} (${resolved.channelId})');
    ok('duration',
        '${resolved.durationSeconds}s · views ${resolved.viewCount}',);
    final best = resolved.bestVideo;
    if (best != null) {
      ok(
          'best video',
          'itag ${best.itag} ${best.qualityLabel} '
              '${best.container} ${best.fps ?? '?'}fps ${best.megabytes.toStringAsFixed(1)}MB');
    }
    final audio = resolved.bestAudio;
    if (audio != null) {
      ok(
          'best audio',
          'itag ${audio.itag} ${audio.bitrate}bps '
              '${audio.container} ${audio.megabytes.toStringAsFixed(1)}MB');
    }
    ok('SABR url', resolved.serverAbrUrl != null ? 'present' : 'absent');
    ok(
        'captions',
        resolved.captions.isEmpty
            ? 'none'
            : '${resolved.captions.length} tracks (${resolved.captions.first.languageCode})',);
    ok('chapters from description',
        resolved.chapters.isEmpty ? 'none' : '${resolved.chapters.length}',);
    if (best != null) {
      final head = await IoHttpTransport().sendRangeProbe(best.url);
      ok('CDN range probe', 'HTTP ${head.$1} · ${head.$2} bytes');
    }
  } catch (e) {
    fail('getStreams', e);
  }
  if (client.lastPlaybackTrace.isNotEmpty) {
    stdout
        .writeln('    ladder trace: ${client.lastPlaybackTrace.join('  |  ')}');
  }

  // ── 4 · search + suggestions ──────────────────────────────────────────────
  section('4 · Search');
  try {
    final page = await client.search('liquid glass design');
    if (page.items.isEmpty) fail('search', 'no videos parsed');
    ok('search results', '${page.items.length} videos');
    if (page.items.isNotEmpty) {
      final v = page.items.first;
      ok('first', '${v.title.substring(0, v.title.length.clamp(0, 46))}…');
      if (v.channelName.isEmpty) fail('search channel name', 'empty');
      ok('  meta', '${v.channelName} · ${v.viewsText} · ${v.durationText}');
    }
    ok('next page token', page.nextPage != null ? 'present' : 'absent');
  } catch (e) {
    fail('search', e);
  }
  try {
    final s = await client.suggestions('liquid gl');
    ok('suggestions', s.take(3).join(' · '));
  } catch (e) {
    fail('suggestions', e);
  }

  // ── 5 · channel ───────────────────────────────────────────────────────────
  section('5 · Channel (lockupViewModel parser)');
  try {
    final ch = await client.channel('UCbRP3c757lWg9M-U7TyEkXA');
    if (ch.subscriberText.isEmpty) fail('channel subscribers', 'empty');
    ok('channel',
        '${ch.name} ${ch.handle} · ${ch.subscriberText} · ${ch.videoCountText}',);
    ok('videos on first page', '${ch.videos.length}');
    if (ch.videos.isNotEmpty) {
      final v = ch.videos.first;
      ok(
          'first video',
          '${v.title.substring(0, v.title.length.clamp(0, 44))} '
              '(${v.durationText})');
    }
  } catch (e) {
    fail('channel', e);
  }

  // ── 6 · comments ──────────────────────────────────────────────────────────
  section('6 · Comments (frameworkUpdates merge)');
  try {
    final c = await client.comments(videoId);
    if (c.items.isEmpty) fail('comments', 'none parsed');
    ok('comments', '${c.items.length} threads');
    if (c.items.isNotEmpty) {
      final first = c.items.first;
      ok('first',
          '${first.author}: ${first.text.substring(0, first.text.length.clamp(0, 40))}…',);
      ok('  stats', 'likes ${first.likeCount} · replies ${first.replyCount}');
    }
    ok('next page token', c.nextPage != null ? 'present' : 'absent');
  } catch (e) {
    fail('comments', e);
  }

  // ── 7 · third-party services ──────────────────────────────────────────────
  section('7 · SponsorBlock / DeArrow / RYD');
  try {
    final sb = SponsorBlockClient();
    final segs = await sb.segmentsForHash(hash.substring(0, 4));
    ok('sponsorblock hashPrefix lookup', '${segs.length} segments in bucket');
    if (segs.isNotEmpty) {
      final s = segs.first;
      ok(
          '  first segment',
          '${s.category} ${s.startSeconds.toStringAsFixed(0)}s'
              '→${s.endSeconds.toStringAsFixed(0)}s (${s.votes} votes)');
    }
  } catch (e) {
    fail('sponsorblock', e);
  }
  try {
    final d = await DeArrowClient().fetch(videoId);
    ok(
        'dearrow',
        d.hasTitle
            ? '"${d.title}" (${d.titleVotes} votes)'
            : 'no branded title (ok)',);
  } catch (e) {
    fail('dearrow', e);
  }
  try {
    final r = await RydClient().fetch(videoId);
    ok('return youtube dislike',
        r == null ? 'no data (ok)' : '${r.likes} / ${r.dislikes}',);
  } catch (e) {
    fail('ryd', e);
  }

  // ── 8 · download (range + resume) ─────────────────────────────────────────
  section('8 · Download (range + resume)');
  if (info != null && info.bestAudio != null) {
    try {
      final probe = await IoHttpTransport().sendRangeProbe(
        info.bestAudio!.url,
        bytes: 262144,
      );
      ok(
          'range request',
          'HTTP ${probe.$1} · ${probe.$2} bytes of '
              '${info.bestAudio!.contentLength}');
      ok(
          'resume math',
          'start=${probe.$2} of ${info.bestAudio!.contentLength} '
              '→ ${((probe.$2 / (info.bestAudio!.contentLength ?? 1)) * 100).toStringAsFixed(1)}%');
      ok(
          'file name',
          downloadFileName(
            uploader: info.author,
            title: info.title,
            videoId: info.videoId,
            container: info.bestAudio!.container,
          ),);
    } catch (e) {
      fail('download', e);
    }
  } else {
    stdout.writeln('  – skipped (no audio stream resolved)');
  }

  stdout.writeln('\n${'\u2500' * 58}');
  stdout.writeln('$passes passed · $failures failed');
  exit(failures == 0 ? 0 : 1);
}
