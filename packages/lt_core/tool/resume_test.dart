// Proves resume: seed a .part with the first N bytes, then download with a
// cancellation after ~40% so a second run has to pick up where it stopped.
import 'dart:io';
import 'package:lt_core/lt_core.dart';

Future<void> main() async {
  final client = InnertubeClient();
  final info = await client.getStreams('dQw4w9WgXcQ');
  final audio = info.audioStreams.last;
  const path = '/tmp/orin-downloads/resume-test.webm';
  final total = audio.contentLength!;
  final seedBytes = total ~/ 3;

  // 1) fetch a third of the file ourselves, write it as the .part
  final seed = await IoHttpTransport().openRange(
    Uri.parse(audio.url),
    start: 0,
    end: seedBytes - 1,
  );
  final part = File('$path.part');
  final sink = part.openWrite();
  await for (final chunk in seed.bytes) {
    sink.add(chunk);
  }
  await sink.close();
  print(
      'seeded .part with ${await part.length()} of $total bytes (status ${seed.statusCode})',);

  // 2) cancel almost immediately, to prove cancellation leaves a valid .part
  var calls = 0;
  try {
    await StreamDownloader()
        .download(audio, path, isCancelled: () => ++calls > 3);
    print('FAIL: expected cancellation');
  } on DownloadCancelled {
    print(
        'cancelled cleanly at ${await part.length()} bytes, .part intact: ${await part.exists()}',);
  }

  // 3) run to completion — must resume, not restart
  var resumedAt = -1;
  final f = await StreamDownloader().download(
    audio,
    path,
    onProgress: (p) {
      if (resumedAt < 0) resumedAt = p.receivedBytes;
    },
  );
  final size = await f.length();
  print(
      'resumed from $resumedAt (seeded $seedBytes) → final $size / $total → ${size == total ? 'OK' : 'CORRUPT'}',);
  print('.part removed: ${!File('$path.part').existsSync()}');
}
