import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:orintube/data/download_queue.dart';
import 'package:orintube/data/library.dart';
import 'package:orintube/data/models.dart';

/// A downloaded video is expected to work with the radio off. That means the
/// three things the watch page would have fetched — the picture, the chapter
/// list, the SponsorBlock ranges — have to be on disk beside the media, and a
/// queue interrupted by a kill has to pick itself up again.
core.StreamInfo infoWithChapters(String id) => core.StreamInfo(
      videoId: id,
      title: 'Video $id',
      author: 'Channel',
      channelId: 'UCchannel000000000000000',
      durationSeconds: 600,
      viewCount: 1,
      uploadDate: 'today',
      description: '',
      thumbnails: const ['https://example.invalid/t.jpg'],
      videoStreams: const [],
      audioStreams: const [],
      captions: const [],
      chapters: const [
        core.Chapter(title: 'Intro', startSeconds: 0),
        core.Chapter(title: 'Main', startSeconds: 120),
      ],
      relatedVideoIds: const [],
      isLive: false,
      clientUsed: 'TEST',
      serverAbrUrl: null,
      hlsUrl: null,
    );

Video video(String id) => Video(
      id: id,
      title: 'Video $id',
      channel: 'Channel',
      views: '1 view',
      when: 'now',
      duration: '10:00',
      h1: .6,
      h2: .4,
    );

void main() {
  late Directory tmp;
  late Library library;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('orin-offline');
    library = Library(File('${tmp.path}/library.json'));
    await library.load();
  });

  tearDown(() async {
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
  });

  Future<void> until(bool Function() done, {int ms = 3000}) async {
    final sw = Stopwatch()..start();
    while (!done()) {
      if (sw.elapsedMilliseconds > ms) return;
      await pumpEventQueue(times: 2);
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  DownloadQueue build() => DownloadQueue(
        library: library,
        resolve: (id) async => infoWithChapters(id),
        fetch: (
          info,
          height,
          onProgress,
          isCancelled, {
          audioQuality = '',
        }) async {
          final v = File('${tmp.path}/${info.videoId}.webm');
          final a = File('${tmp.path}/${info.videoId}.m4a');
          await v.writeAsString('video');
          await a.writeAsString('audio');
          return (v, a);
        },
        fetchThumb: (id, url) async {
          final f = File('${tmp.path}/$id.jpg');
          await f.writeAsString('jpeg');
          return f;
        },
        fetchSponsors: (id) async => const [
          core.SponsorSegment(
            uuid: 'seg-1',
            videoId: 'DONE',
            category: 'sponsor',
            startSeconds: 30,
            endSeconds: 75,
            votes: 3,
            locked: false,
            actionType: 'skip',
          ),
        ],
      );

  test('a finished download keeps chapters, sponsors, picture and length',
      () async {
    final queue = build()..add(video('DONE'));
    await until(
      () => library.downloads.any((d) => d.videoId == 'DONE' && d.isDone),
    );

    final entry = library.downloads.firstWhere((d) => d.videoId == 'DONE');
    expect(entry.isDone, isTrue);
    expect(entry.chapters.map((c) => c.title), ['Intro', 'Main']);
    expect(entry.chapters[1].startSeconds, 120);
    expect(entry.sponsors, hasLength(1));
    expect(entry.sponsors.first.startSeconds, 30.0);
    expect(entry.sponsors.first.endSeconds, 75.0);
    expect(entry.durationSeconds, 600);
    expect(entry.thumbnailPath, endsWith('DONE.jpg'));
    expect(File(entry.thumbnailPath).existsSync(), isTrue);
    queue.dispose();
  });

  test('a failed thumbnail does not fail the download', () async {
    final queue = DownloadQueue(
      library: library,
      resolve: (id) async => infoWithChapters(id),
      fetch: (
        info,
        height,
        onProgress,
        isCancelled, {
        audioQuality = '',
      }) async {
        final v = File('${tmp.path}/${info.videoId}.webm');
        final a = File('${tmp.path}/${info.videoId}.m4a');
        await v.writeAsString('video');
        await a.writeAsString('audio');
        return (v, a);
      },
      fetchThumb: (id, url) async => throw const FileSystemException('nope'),
      fetchSponsors: (id) async => const [],
    )..add(video('NOTHUMB'));
    await until(
      () => library.downloads.any((d) => d.videoId == 'NOTHUMB' && d.isDone),
    );
    final entry = library.downloads.firstWhere((d) => d.videoId == 'NOTHUMB');
    expect(entry.isDone, isTrue, reason: 'a cosmetic failure is not a failure');
    expect(entry.thumbnailPath, isEmpty);
    // The remote URL is still recorded, so the list can fall back to it.
    expect(entry.thumbnail, isNotEmpty);
    queue.dispose();
  });

  test('an interrupted transfer is re-armed at launch', () async {
    // What a kill leaves behind: a `running` row that nothing will ever finish.
    library.upsertDownload(
      const DownloadEntry(
        videoId: 'KILLED',
        title: 'Interrupted',
        channel: 'Channel',
        videoPath: '',
        audioPath: '',
        container: 'webm',
        state: 'running',
        receivedBytes: 500,
        totalBytes: 1000,
      ),
    );

    final queue = build();
    expect(queue.resumeOnLaunch(), 1);
    await until(
      () => library.downloads.any((d) => d.videoId == 'KILLED' && d.isDone),
    );

    final entry = library.downloads.firstWhere((d) => d.videoId == 'KILLED');
    expect(entry.isDone, isTrue);
    expect(entry.chapters, isNotEmpty);
    queue.dispose();
  });

  test('an idle queue is left alone at launch', () async {
    library.upsertDownload(
      const DownloadEntry(
        videoId: 'FINISHED',
        title: 'Done earlier',
        channel: 'Channel',
        videoPath: '/tmp/x.webm',
        audioPath: '/tmp/x.m4a',
        container: 'webm',
        state: 'done',
      ),
    );
    final queue = build();
    expect(queue.resumeOnLaunch(), 0);
    final entry = library.downloads.firstWhere((d) => d.videoId == 'FINISHED');
    expect(entry.state, 'done');
    queue.dispose();
  });

  test('chapters and sponsors survive a restart', () async {
    final queue = build()..add(video('PERSIST'));
    await until(
      () => library.downloads.any((d) => d.videoId == 'PERSIST' && d.isDone),
    );
    queue.dispose();
    await library.save();

    final reopened = Library(File('${tmp.path}/library.json'));
    await reopened.load();
    final entry = reopened.downloads.firstWhere((d) => d.videoId == 'PERSIST');
    expect(entry.chapters.map((c) => c.title), ['Intro', 'Main']);
    expect(entry.sponsors.first.category, 'sponsor');
    expect(entry.durationSeconds, 600);
    expect(entry.thumbnailPath, isNotEmpty);
  });
}
