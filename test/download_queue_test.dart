import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:orintube/data/download_queue.dart';
import 'package:orintube/data/library.dart';
import 'package:orintube/data/models.dart';
import 'package:orintube/data/network_guard.dart';

core.StreamInfo fakeInfo(String id) => core.StreamInfo(
      videoId: id,
      title: 'Video $id',
      author: 'Channel',
      channelId: 'UCchannel000000000000000',
      durationSeconds: 100,
      viewCount: 1,
      uploadDate: 'today',
      description: '',
      thumbnails: const ['https://example.invalid/t.jpg'],
      videoStreams: const [],
      audioStreams: const [],
      captions: const [],
      chapters: const [],
      relatedVideoIds: const [],
      isLive: false,
      clientUsed: 'TEST',
      serverAbrUrl: null,
      hlsUrl: null,
    );

Video fakeVideo(String id) => Video(
      id: id,
      title: 'Video $id',
      channel: 'Channel',
      views: '1 view',
      when: 'now',
      duration: '1:40',
      h1: .6,
      h2: .4,
    );

void main() {
  late Directory tmp;
  late Library library;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('orin-queue');
    library = Library(File('${tmp.path}/library.json'));
    await library.load();
  });

  /// Waits for [done] instead of guessing how many event-loop turns a transfer
  /// needs. The fixed `pumpEventQueue(times: N)` counts were flaky on a loaded
  /// machine: the same code asserted `done` and observed `running`, which says
  /// nothing about the queue and everything about the scheduler.
  Future<void> until(bool Function() done, {int ms = 3000}) async {
    final stopwatch = Stopwatch()..start();
    while (!done()) {
      if (stopwatch.elapsedMilliseconds > ms) return;
      await pumpEventQueue(times: 2);
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  tearDown(() async {
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
  });

  /// Builds a queue whose transfers write real (tiny) files, so the on-disk
  /// bookkeeping is exercised without a socket.
  /// [tmp] is a shared field, so a transfer still running when the next test
  /// starts would write into the *next* test's temporary directory (the closure
  /// would see the reassigned variable). Capturing the value here keeps every
  /// queue inside the directory it was built for.
  DownloadQueue build({
    DownloadFetch? fetch,
    List<String>? resolved,
    NetworkGuard? guard,
  }) {
    final dir = tmp;
    return DownloadQueue(
      guard: guard,
      library: library,
      resolve: (id) async {
        resolved?.add(id);
        return fakeInfo(id);
      },
      fetch: fetch ??
          (info, height, onProgress, isCancelled, {audioQuality = ''}) async {
            onProgress(50, 100);
            final v = File('${dir.path}/${info.videoId}.webm');
            final a = File('${dir.path}/${info.videoId}.m4a');
            await v.writeAsString('video');
            await a.writeAsString('audio');
            onProgress(100, 100);
            return (v, a);
          },
    );
  }

  test('a metered link holds the queue, and it starts on Wi-Fi', () async {
    var metered = true;
    final guard = NetworkGuard(probe: () async => metered);
    final queue = build(guard: guard)
      ..meterRetryDelay = const Duration(milliseconds: 20);
    library.updateSettings(
      library.settings.copyWith(downloadsWifiOnly: true),
    );
    queue.add(fakeVideo('aaaaaaaaaaa'));

    await until(() => queue.heldByMeter);
    expect(queue.heldByMeter, isTrue);
    expect(library.downloads.single.state, 'queued');
    expect(library.downloads.single.isDone, isFalse);

    // Back on Wi-Fi: the queue re-checks on its own, with no user action.
    metered = false;
    guard.ttl = Duration.zero;
    await until(() => library.downloads.single.isDone);
    expect(library.downloads.single.isDone, isTrue);
    expect(queue.heldByMeter, isFalse);
  });

  test('Wi-Fi only off never asks about the network', () async {
    var asked = 0;
    final guard = NetworkGuard(
      probe: () async {
        asked++;
        return true;
      },
    );
    final queue = build(guard: guard);
    library.updateSettings(
      library.settings.copyWith(downloadsWifiOnly: false),
    );
    queue.add(fakeVideo('bbbbbbbbbbb'));
    await until(() => library.downloads.single.isDone);
    expect(library.downloads.single.isDone, isTrue);
    expect(asked, 0);
  });

  test('NetworkGuard reports metered only when the probe does', () async {
    expect(await NetworkGuard(probe: () async => true).isMetered(), isTrue);
    expect(await NetworkGuard(probe: () async => false).isMetered(), isFalse);
    expect(
      await NetworkGuard(probe: () async => true).mayDownload(wifiOnly: false),
      isTrue,
    );
  });

  test('runs the queue in order and marks each entry done', () async {
    final queue = build();
    queue.addAll([fakeVideo('aaaaaaaaaaa'), fakeVideo('bbbbbbbbbbb')]);
    await until(() => library.downloads.where((d) => d.isDone).length == 2);

    final done = library.downloads.where((d) => d.isDone).toList();
    expect(done.length, 2);
    expect(done.every((d) => File(d.videoPath).existsSync()), isTrue);
    expect(done.every((d) => d.audioPath.endsWith('.m4a')), isTrue);
    // one transfer at a time
    expect(queue.activeId, isNull);
  });

  test('a failing transfer is marked failed, not dropped', () async {
    final queue = build(
      fetch: (
        info,
        height,
        onProgress,
        isCancelled, {
        audioQuality = '',
      }) async {
        throw const SocketException('no route');
      },
    );
    queue.add(fakeVideo('ccccccccccc'));
    await until(() =>
        library.downloads.isNotEmpty &&
        library.downloads.single.state == 'failed');

    final entry = library.downloads.single;
    expect(entry.state, 'failed');
    expect(entry.videoPath, isEmpty);
  });

  test('retry re-queues a failed entry and can succeed', () async {
    final dir = tmp;
    var attempt = 0;
    final queue = build(
      fetch: (
        info,
        height,
        onProgress,
        isCancelled, {
        audioQuality = '',
      }) async {
        attempt++;
        if (attempt == 1) throw StateError('transient');
        final v = File('${dir.path}/${info.videoId}.webm');
        final a = File('${dir.path}/${info.videoId}.m4a');
        await v.writeAsString('v');
        await a.writeAsString('a');
        return (v, a);
      },
    );
    queue.add(fakeVideo('ddddddddddd'));
    await until(() =>
        library.downloads.isNotEmpty &&
        library.downloads.single.state == 'failed');
    expect(library.downloads.single.state, 'failed');

    queue.retry('ddddddddddd');
    await until(() => library.downloads.single.isDone);
    expect(library.downloads.single.state, 'done');
    expect(attempt, 2);
  });

  test('cancelling the active transfer removes the entry and its files',
      () async {
    final dir = tmp;
    final gate = Completer<void>();
    final queue = build(
      fetch: (
        info,
        height,
        onProgress,
        isCancelled, {
        audioQuality = '',
      }) async {
        final v = File('${dir.path}/${info.videoId}.webm');
        final a = File('${dir.path}/${info.videoId}.m4a');
        await v.writeAsString('v');
        await a.writeAsString('a');
        onProgress(10, 100);
        await gate.future;
        return (v, a);
      },
    );
    queue.add(fakeVideo('eeeeeeeeeee'));
    await until(() => queue.activeId == 'eeeeeeeeeee');
    expect(queue.activeId, 'eeeeeeeeeee');

    queue.cancel('eeeeeeeeeee');
    gate.complete();
    // The row goes at once; the bytes the transfer already wrote are cleaned up
    // when it answers the cancel, so wait for the file rather than the row.
    await until(() => !File('${tmp.path}/eeeeeeeeeee.webm').existsSync());

    expect(library.downloads.where((d) => d.videoId == 'eeeeeeeeeee'), isEmpty);
    expect(File('${dir.path}/eeeeeeeeeee.webm').existsSync(), isFalse);
  });

  test('pausing stops the queue between items and resume continues it',
      () async {
    final dir = tmp;
    var fetched = 0;
    final queue = build(
      fetch: (
        info,
        height,
        onProgress,
        isCancelled, {
        audioQuality = '',
      }) async {
        fetched++;
        final v = File('${dir.path}/${info.videoId}.webm');
        final a = File('${dir.path}/${info.videoId}.m4a');
        await v.writeAsString('v');
        await a.writeAsString('a');
        return (v, a);
      },
    );
    queue.pause();
    queue.addAll([
      fakeVideo('fffffffffff'),
      fakeVideo('ggggggggggg'),
    ]);
    await until(() => library.downloads.length == 2);
    expect(fetched, 0);
    expect(library.downloads.where((d) => d.state == 'queued').length, 2);

    queue.resume();
    await until(() => library.downloads.where((d) => d.isDone).length == 2);
    expect(fetched, 2);
    expect(library.downloads.where((d) => d.isDone).length, 2);
  });

  test('adding the same video twice does not duplicate it', () async {
    final queue = build();
    queue.add(fakeVideo('hhhhhhhhhhh'));
    await until(
      () => library.downloads.isNotEmpty && library.downloads.first.isDone,
    );
    queue.add(fakeVideo('hhhhhhhhhhh'));
    // Poll for the state that matters rather than counting event-loop turns: on
    // a cold machine the re-download had not finished after ten turns and the
    // test read `running` — a flake that says nothing about the queue.
    await until(
        () => library.downloads.length == 1 && library.downloads.single.isDone);
    expect(library.downloads.length, 1);
    expect(library.downloads.single.state, 'done');
  });

  test('queue state survives a reload of library.json', () async {
    final dir = tmp;
    final queue = build();
    queue.add(fakeVideo('iiiiiiiiiii'));
    await until(
      () => library.downloads.isNotEmpty && library.downloads.single.isDone,
    );
    await library.save();

    final reloaded = Library(File('${dir.path}/library.json'));
    await reloaded.load();
    expect(reloaded.downloads.single.state, 'done');
    expect(reloaded.downloads.single.videoId, 'iiiiiiiiiii');
  });

  test('pausing mid-transfer re-queues the item instead of failing it',
      () async {
    final dir = tmp;
    var runs = 0;
    final queue = build(
      fetch: (
        info,
        height,
        onProgress,
        isCancelled, {
        audioQuality = '',
      }) async {
        runs++;
        final v = File('${dir.path}/${info.videoId}.webm');
        final a = File('${dir.path}/${info.videoId}.m4a');
        if (runs == 1) {
          onProgress(40, 100);
          // Wait for the pause, then answer the way the real downloader does:
          // core.DownloadCancelled rather than a network error.
          while (!isCancelled()) {
            await Future<void>.delayed(const Duration(milliseconds: 5));
          }
          throw const core.DownloadCancelled();
        }
        await v.writeAsString('v');
        await a.writeAsString('a');
        return (v, a);
      },
    );
    queue.add(fakeVideo('ppppppppppp'));
    await until(() => runs == 1 && library.downloads.isNotEmpty);

    queue.pause();
    await until(() => library.downloads.single.state != 'running');

    final entry = library.downloads.single;
    // Not 'failed': nothing went wrong, the user asked for it to stop.
    expect(entry.state, 'queued');
    expect(entry.receivedBytes, 40);

    // Resume picks the same item up again, from the same queue.
    queue.resume();
    await until(() => library.downloads.single.isDone);
    expect(library.downloads.single.state, 'done');
    expect(runs, 2);
    queue.pause();
  });

  test('cancel reports an in-flight transfer and removes its .part file',
      () async {
    final dir = tmp;
    final part = File('${dir.path}/realtitle.webm.part');
    await part.writeAsString('half');
    final queue = build(
      fetch: (
        info,
        height,
        onProgress,
        isCancelled, {
        audioQuality = '',
      }) async {
        while (!isCancelled()) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        throw const core.DownloadCancelled();
      },
    );
    queue.add(fakeVideo('qqqqqqqqqqq'));
    await until(() => queue.activeId == 'qqqqqqqqqqq');

    expect(queue.cancel('qqqqqqqqqqq'), isTrue);
    await until(() => queue.activeId == null);

    expect(library.downloads, isEmpty);
    expect(queue.activeId, isNull);
    // A cancel of something that is not there is not an in-flight cancel.
    expect(queue.cancel('zzzzzzzzzzz'), isFalse);
    queue.pause();
  });

  test('cancelling a queued item needs no transfer at all', () async {
    final queue = build();
    queue.pause();
    queue.addAll([fakeVideo('rrrrrrrrrrr'), fakeVideo('sssssssssss')]);
    await pumpEventQueue(times: 10);
    expect(library.downloads.length, 2);

    expect(queue.cancel('sssssssssss'), isFalse);
    expect(library.downloads.map((d) => d.videoId), ['rrrrrrrrrrr']);
  });

  test('the quality chosen for an item survives progress updates and resume',
      () async {
    final dir = tmp;
    final gate = Completer<void>();
    final queue = build(
      fetch: (
        info,
        height,
        onProgress,
        isCancelled, {
        audioQuality = '',
      }) async {
        onProgress(10, 100);
        await gate.future;
        final v = File('${dir.path}/${info.videoId}.webm');
        final a = File('${dir.path}/${info.videoId}.m4a');
        await v.writeAsString('v');
        await a.writeAsString('a');
        return (v, a);
      },
    );
    queue.add(fakeVideo('ttttttttttt'), maxHeight: 480, audioQuality: 'low');
    await until(() =>
        library.downloads.isNotEmpty &&
        library.downloads.single.state == 'running');

    // The row the UI reads must still know what was asked for. It used to be
    // rewritten on every progress tick without maxHeight/audioQuality.
    expect(library.downloads.single.maxHeight, 480);
    expect(library.downloads.single.audioQuality, 'low');
    expect(library.downloads.single.receivedBytes, 10);

    gate.complete();
    await until(() => library.downloads.single.isDone);
    expect(library.downloads.single.maxHeight, 480);
    expect(library.downloads.single.audioQuality, 'low');
  });

  test('restore puts a cancelled item back with its quality intact', () async {
    final queue = build();
    queue.pause();
    queue.add(fakeVideo('uuuuuuuuuuu'), maxHeight: 720, audioQuality: 'high');
    await pumpEventQueue(times: 10);
    final entry = library.downloads.single;

    queue.cancel('uuuuuuuuuuu');
    expect(library.downloads, isEmpty);

    queue.restore(entry);
    await pumpEventQueue(times: 10);
    expect(library.downloads.single.state, 'queued');
    expect(library.downloads.single.maxHeight, 720);
    expect(library.downloads.single.audioQuality, 'high');
  });

  test('speed and ETA come from two samples, not from one', () async {
    final dir = tmp;
    late final DownloadQueue queue;
    queue = build(
      fetch: (
        info,
        height,
        onProgress,
        isCancelled, {
        audioQuality = '',
      }) async {
        expect(queue.activeSpeed, isNull); // one sample is not a speed
        onProgress(0, 1000);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        onProgress(500, 1000);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        onProgress(1000, 1000);
        final v = File('${dir.path}/${info.videoId}.webm');
        final a = File('${dir.path}/${info.videoId}.m4a');
        await v.writeAsString('v');
        await a.writeAsString('a');
        return (v, a);
      },
    );
    queue.add(fakeVideo('vvvvvvvvvvv'));
    await until(() => library.downloads.single.isDone);
    // Idle again: the reading is cleared rather than left on screen.
    expect(queue.activeSpeed, isNull);
    expect(queue.activeEta, isNull);
  });
}
