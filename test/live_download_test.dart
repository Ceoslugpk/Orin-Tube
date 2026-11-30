@Tags(['live'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/data/orin_api.dart';

/// End-to-end check of the download side against the real network: resolve, pull
/// both tracks, save the picture, fetch the sponsor ranges. The queue's own
/// behaviour is unit-tested; this proves the seams it calls actually work.
///
/// Run with: flutter test test/live_download_test.dart --tags live
void main() {
  test(
    'a real download leaves a usable set of files',
    () async {
      final root = await Directory.systemTemp.createTemp('orin-live-dl');
      final api = OrinApi(downloadRoot: root);

      final info = await api.streams('jNQXAC9IVRw');
      // ignore: avoid_print
      print('[LIVE] resolved ${info.title} via ${info.clientUsed} '
          '(${info.videoStreams.length}v/${info.audioStreams.length}a, '
          '${info.durationSeconds}s, ${info.chapters.length} chapters)');

      final (video, audio) = await api.download(info, 360);
      final vsize = await video.length();
      final asize = await audio.length();
      // ignore: avoid_print
      print('[LIVE] video ${video.path.split('/').last} = $vsize bytes; '
          'audio ${audio.path.split('/').last} = $asize bytes');
      expect(vsize, greaterThan(100000));
      expect(asize, greaterThan(10000));

      final thumb = await api.saveThumbnail(
        'jNQXAC9IVRw',
        info.thumbnails.last,
      );
      expect(thumb, isNotNull);
      final thumbBytes = await thumb!.length();
      // ignore: avoid_print
      print('[LIVE] thumbnail = ${thumb.path} ($thumbBytes bytes)');
      expect(thumbBytes, greaterThan(1000));

      final segments = await api.sponsors('jNQXAC9IVRw');
      // ignore: avoid_print
      print('[LIVE] sponsorblock ranges: ${segments.length}');

      // Second call must be served from the file, not the network.
      final again =
          await api.saveThumbnail('jNQXAC9IVRw', info.thumbnails.last);
      expect(again?.path, thumb.path);

      await root.delete(recursive: true);
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
