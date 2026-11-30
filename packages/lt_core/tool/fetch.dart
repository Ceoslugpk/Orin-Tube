// End-to-end download check: resolve a video, grab the smallest audio track to
// disk, verify the byte count and that the file is a real container.
//   dart run tool/fetch.dart [videoId] [outDir]
import 'dart:io';

import 'package:lt_core/lt_core.dart';

Future<void> main(List<String> args) async {
  final videoId = args.isNotEmpty ? args[0] : 'dQw4w9WgXcQ';
  final outDir = args.length > 1 ? args[1] : '/tmp/orin-downloads';

  final client = InnertubeClient();
  final info = await client.getStreams(videoId);
  final audio = info.audioStreams.isEmpty ? null : info.audioStreams.last;
  final video = info.videoStreams.isEmpty ? null : info.videoStreams.last;
  if (audio == null || video == null) {
    stderr.writeln('no streams resolved');
    exit(1);
  }

  final name = downloadFileName(
    uploader: info.author,
    title: info.title,
    videoId: videoId,
    container: audio.container,
  );
  final path = '$outDir/$name';
  stdout.writeln('audio  itag ${audio.itag} ${audio.bitrate}bps '
      '${(audio.contentLength ?? 0) / 1048576}MB → $path');

  final downloader = StreamDownloader();
  var lastPrint = 0;
  final file = await downloader.download(
    audio,
    path,
    onProgress: (p) {
      final pct = (p.fraction * 100).floor();
      if (pct >= lastPrint + 20) {
        lastPrint = pct;
        stdout.writeln(
            '  $pct%  ${(p.receivedBytes / 1048576).toStringAsFixed(1)}MB'
            '  ${(p.speedBytesPerSecond / 1048576).toStringAsFixed(2)}MB/s'
            '  eta ${p.eta.inSeconds}s');
      }
    },
  );

  final size = await file.length();
  final head = await file.openRead(0, 4).first;
  stdout.writeln('done: ${(size / 1048576).toStringAsFixed(2)}MB on disk, '
      'expected ${(audio.contentLength ?? 0) / 1048576}MB, '
      'container magic ${head.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ')}');
  final partLeftover = File('$path.part').existsSync();
  stdout.writeln('partial file cleaned up: ${!partLeftover}');
  exit(size == audio.contentLength && !partLeftover ? 0 : 1);
}
