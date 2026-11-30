import 'package:lt_core/lt_core.dart' as core;

/// Reproduce a user-reported failure: find the specific video, then ask every
/// client what it has for it.
Future<void> main(List<String> args) async {
  final client = core.InnertubeClient();
  if (args.isNotEmpty) {
    await dump(client, args.first);
    return;
  }
  final bundle = await client.searchFiltered(
    'Trending Songs 2026 Best Hindi Love Songs Romantic Playlist',
  );
  print('search hits: ${bundle.videos.length}');
  for (final v in bundle.videos.take(5)) {
    print('  ${v.id}  ${v.title}');
  }
  for (final v in bundle.videos.take(3)) {
    print('\n=== ${v.id} ${v.title}');
    await dump(client, v.id);
  }
}

Future<void> dump(core.InnertubeClient client, String videoId) async {
  final rows = await client.probePlayback(videoId);
  for (final r in rows) {
    print('  $r');
  }
  try {
    final info = await client.getStreams(videoId);
    print('  streams: ${info.videoStreams.length}v ${info.audioStreams.length}a '
        'hls=${info.hlsUrl != null} sabr=${info.serverAbrUrl != null} '
        'client=${info.clientUsed}');
    if (info.videoStreams.isNotEmpty) {
      final f = info.videoStreams.first;
      print('  best video: itag ${f.itag} ${f.qualityLabel} ${f.codecs}');
    }
  } catch (e) {
    print('  streams FAILED: $e');
  }
  print('  trace: ${client.lastPlaybackTrace.join(' | ')}');
}
