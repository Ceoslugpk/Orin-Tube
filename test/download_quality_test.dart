import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:orintube/data/download_locations.dart';
import 'package:orintube/data/download_queue.dart';
import 'package:orintube/data/library.dart';
import 'package:orintube/data/models.dart';
import 'package:orintube/features/watch/download_sheet.dart';

/// Downloads used to be one silent tap at the playback ceiling, written into the
/// app's own data folder. These tests pin the three things that replaced it: the
/// quality is chosen per item and reaches the transfer, video and audio are
/// separate choices, and the folder is the system Downloads folder.
core.StreamInfo testInfo() => core.StreamInfo(
      videoId: 'VID',
      title: 'Video',
      author: 'Channel',
      channelId: 'UC',
      durationSeconds: 600,
      viewCount: 1,
      uploadDate: '',
      description: '',
      thumbnails: const [],
      videoStreams: const [
        core.StreamFormat(
          itag: 137,
          url: 'https://example.invalid/1080.mp4',
          mimeType: 'video/mp4',
          qualityLabel: '1080p',
          bitrate: 4000000,
          contentLength: 100 * 1024 * 1024,
        ),
        core.StreamFormat(
          itag: 136,
          url: 'https://example.invalid/720.mp4',
          mimeType: 'video/mp4',
          qualityLabel: '720p',
          bitrate: 2000000,
          contentLength: 50 * 1024 * 1024,
        ),
        core.StreamFormat(
          itag: 135,
          url: 'https://example.invalid/480.mp4',
          mimeType: 'video/mp4',
          qualityLabel: '480p',
          bitrate: 900000,
          contentLength: 25 * 1024 * 1024,
        ),
      ],
      audioStreams: const [
        core.StreamFormat(
          itag: 251,
          url: 'https://example.invalid/a-best.webm',
          mimeType: 'audio/webm',
          bitrate: 160000,
          contentLength: 12 * 1024 * 1024,
        ),
        core.StreamFormat(
          itag: 140,
          url: 'https://example.invalid/a-mid.m4a',
          mimeType: 'audio/mp4',
          bitrate: 128000,
          contentLength: 9 * 1024 * 1024,
        ),
        core.StreamFormat(
          itag: 139,
          url: 'https://example.invalid/a-low.m4a',
          mimeType: 'audio/mp4',
          bitrate: 48000,
          contentLength: 4 * 1024 * 1024,
        ),
      ],
      captions: const [],
      chapters: const [],
      relatedVideoIds: const [],
      isLive: false,
      clientUsed: 'TEST',
      serverAbrUrl: null,
      hlsUrl: null,
    );

void main() {
  group('quality choices', () {
    test('only heights the video actually offers are listed', () {
      final choices = videoChoices(testInfo());
      expect(choices.map((c) => c.height), [1080, 720, 480]);
      expect(choices.first.label, '1080p');
      // The size is the size of that track, not a guess.
      expect(choices.first.bytes, 100 * 1024 * 1024);
    });

    test('audio is a separate list with its own sizes', () {
      final choices = audioChoices(testInfo());
      expect(choices.map((c) => c.$1), containsAll(['low', 'normal', 'high']));
      final high = choices.firstWhere((c) => c.$1 == 'high');
      final normal = choices.firstWhere((c) => c.$1 == 'normal');
      expect(high.$3, greaterThan(normal.$3));
    });

    test('a video with no video tracks offers nothing to pick', () {
      final info = testInfo();
      final hlsOnly = core.StreamInfo(
        videoId: info.videoId,
        title: info.title,
        author: info.author,
        channelId: info.channelId,
        durationSeconds: info.durationSeconds,
        viewCount: 0,
        uploadDate: '',
        description: '',
        thumbnails: const [],
        videoStreams: const [],
        audioStreams: info.audioStreams,
        captions: const [],
        chapters: const [],
        relatedVideoIds: const [],
        isLive: false,
        clientUsed: 'TEST',
        serverAbrUrl: 'https://example.invalid/abr',
        hlsUrl: 'https://example.invalid/hls.m3u8',
      );
      expect(videoChoices(hlsOnly), isEmpty);
    });

    test('sizes read like sizes', () {
      expect(formatBytes(0), 'size unknown');
      expect(formatBytes(5 * 1024 * 1024), '5.0 MB');
      expect(formatBytes(50 * 1024 * 1024), '50 MB');
      expect(formatBytes(2 * 1024 * 1024 * 1024), '2.0 GB');
    });
  });

  group('the queue honours the item', () {
    late Directory tmp;
    late Library library;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('orin-quality');
      library = Library(File('${tmp.path}/library.json'));
      await library.load();
    });

    tearDown(() async {
      try {
        await tmp.delete(recursive: true);
      } catch (_) {}
    });

    test('height and audio reach the transfer, per item', () async {
      final seen = <String>[];
      final queue = DownloadQueue(
        library: library,
        resolve: (id) async => testInfo(),
        fetch: (
          info,
          height,
          onProgress,
          isCancelled, {
          audioQuality = '',
        }) async {
          seen.add('$height/$audioQuality');
          final v = File('${tmp.path}/v.mp4');
          final a = File('${tmp.path}/a.m4a');
          await v.writeAsString('v');
          await a.writeAsString('a');
          return (v, a);
        },
      );

      queue.add(
        const Video(
          id: 'A',
          title: 'A',
          channel: 'C',
          views: '',
          when: '',
          duration: '1:00',
          h1: .5,
          h2: .5,
        ),
        maxHeight: 480,
        audioQuality: 'low',
      );
      await Future<void>.delayed(const Duration(milliseconds: 120));
      queue.add(
        const Video(
          id: 'B',
          title: 'B',
          channel: 'C',
          views: '',
          when: '',
          duration: '1:00',
          h1: .5,
          h2: .5,
        ),
        maxHeight: 720,
        audioQuality: 'high',
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));

      expect(seen, ['480/low', '720/high']);
      queue.dispose();
    });

    test('the choice survives a restart, so a re-queue keeps it', () async {
      library.upsertDownload(
        const DownloadEntry(
          videoId: 'K',
          title: 'K',
          channel: 'C',
          videoPath: '',
          audioPath: '',
          container: 'mp4',
          state: 'failed',
          maxHeight: 720,
          audioQuality: 'high',
        ),
      );
      await library.save();

      final reopened = Library(File('${tmp.path}/library.json'));
      await reopened.load();
      final entry = reopened.downloads.first;
      expect(entry.maxHeight, 720);
      expect(entry.audioQuality, 'high');
    });
  });

  group('download folder', () {
    test('an override wins and ~ is expanded', () {
      final env = {'HOME': '/home/ana'};
      final path = DownloadLocations.resolve(
        override: '~/Videos/yt',
        fallback: '/data/downloads',
        environment: env,
      );
      expect(path, '/home/ana/Videos/yt');
    });

    test('an empty override follows the system folder', () {
      final env = {'HOME': '/home/ana'};
      final path = DownloadLocations.resolve(
        override: '',
        fallback: '/data/downloads',
        environment: env,
      );
      expect(path, endsWith('Downloads'));
    });

    test('XDG user-dirs wins over the default name', () async {
      final cfg = await Directory.systemTemp.createTemp('orin-xdg');
      await File('${cfg.path}/user-dirs.dirs').writeAsString(
        'XDG_DOWNLOAD_DIR="\$HOME/Media/Incoming"\n',
      );
      final path = DownloadLocations.resolve(
        override: '',
        fallback: '/fallback',
        environment: {'HOME': '/home/ana', 'XDG_CONFIG_HOME': cfg.path},
      );
      expect(path, '/home/ana/Media/Incoming');
      await cfg.delete(recursive: true);
    });

    test('a path under home is shown with a tilde', () {
      expect(
        DownloadLocations.display('/home/ana/Downloads', {'HOME': '/home/ana'}),
        '~/Downloads',
      );
    });
  });
}
