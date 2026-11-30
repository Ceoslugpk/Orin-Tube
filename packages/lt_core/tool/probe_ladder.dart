import 'dart:io';

import 'package:lt_core/lt_core.dart' as core;

/// End-to-end check of the shipped ladder: resolve a video, then range-request
/// the URL it produced. This is the path the app now takes.
Future<void> main(List<String> args) async {
  final videoId = args.isEmpty ? 'dQw4w9WgXcQ' : args.first;
  final client = core.InnertubeClient();
  try {
    final info = await client.getStreams(videoId);
    print('client: ${info.clientUsed}');
    print('video: ${info.videoStreams.length} · audio: ${info.audioStreams.length}');
    final best = info.videoStreams.first;
    print('best: itag ${best.itag} ${best.qualityLabel} ${best.codecs}');
    print('has cpn: ${best.url.contains('&cpn=')}');
    final http = HttpClient();
    final req = await http.getUrl(Uri.parse(best.url));
    req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-2047');
    final res = await req.close();
    var bytes = 0;
    await for (final chunk in res) {
      bytes += chunk.length;
    }
    print('cdn: HTTP ${res.statusCode} · $bytes bytes');
    http.close(force: true);
  } catch (e) {
    print('failed: $e');
    print('trace: ${client.lastPlaybackTrace.join(' | ')}');
  }
}
