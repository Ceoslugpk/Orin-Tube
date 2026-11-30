import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/data/library.dart';
import 'package:orintube/data/library_backup.dart';
import 'package:orintube/data/models.dart';

Library fresh(String dir) => Library(File('$dir/library.json'));

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('orin-backup');
  });

  tearDown(() async {
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
  });

  Future<Library> seeded() async {
    final lib = fresh(tmp.path);
    await lib.load();
    lib.subscribe(const Subscription(channelId: 'UCaaaa', name: 'Alpha'));
    lib.subscribe(const Subscription(channelId: 'UCbbbb', name: 'Beta'));
    lib.recordWatch(
      HistoryEntry(
        videoId: 'vid00000001',
        title: 'First',
        channel: 'Alpha',
        channelId: 'UCaaaa',
        thumbnail: '',
        positionSeconds: 30,
        durationSeconds: 100,
        durationText: '1:40',
        watchedAt: DateTime.utc(2026, 11, 20),
      ),
      positionSeconds: 30,
    );
    lib.toggleSaved(
      SavedVideo(
        videoId: 'vid00000001',
        title: 'First',
        channel: 'Alpha',
        savedAt: DateTime.utc(2026, 11, 21),
      ),
    );
    await lib.save();
    return lib;
  }

  test('export round-trips through a fresh library', () async {
    final lib = await seeded();
    final json = LibraryBackup.encode(lib);
    final summary = LibraryBackup.summarise(json);
    expect(summary.subscriptions, 2);
    expect(summary.history, 1);
    expect(summary.saved, 1);

    final other = Directory('${tmp.path}/other')..createSync();
    final restored = fresh(other.path);
    await restored.load();
    await LibraryBackup.restore(restored, json);

    expect(restored.subscriptions.length, 2);
    expect(restored.saved.single.videoId, 'vid00000001');
    expect(restored.history.single.positionSeconds, 30);
  });

  test('merge never deletes local data and keeps the newer watch position',
      () async {
    final lib = await seeded();
    final json = LibraryBackup.encode(lib);

    Directory('${tmp.path}/t').createSync(recursive: true);
    final t = fresh('${tmp.path}/t');
    await t.load();
    t.subscribe(const Subscription(channelId: 'UCcccc', name: 'Local only'));
    t.recordWatch(
      HistoryEntry(
        videoId: 'vid00000001',
        title: 'First',
        channel: 'Alpha',
        channelId: 'UCaaaa',
        thumbnail: '',
        positionSeconds: 80,
        durationSeconds: 100,
        durationText: '1:40',
        watchedAt: DateTime.utc(2026, 11, 25),
      ),
      positionSeconds: 80,
    );
    await t.save();

    await LibraryBackup.restore(t, json);

    // local-only channel survived, imported channels arrived
    expect(t.subscriptions.map((s) => s.channelId).toSet(), {
      'UCaaaa',
      'UCbbbb',
      'UCcccc',
    });
    // the newer local position won
    expect(t.history.single.positionSeconds, 80);
  });

  test('replace takes the backup as the whole truth', () async {
    final lib = await seeded();
    final json = LibraryBackup.encode(lib);

    Directory('${tmp.path}/r').createSync(recursive: true);
    final t = fresh('${tmp.path}/r');
    await t.load();
    t.subscribe(const Subscription(channelId: 'UCzzzz', name: 'Drop me'));
    await t.save();

    await LibraryBackup.restore(t, json, replace: true);
    expect(t.subscriptions.map((s) => s.channelId).toSet(), {
      'UCaaaa',
      'UCbbbb',
    });
  });

  test('junk is rejected with a readable error', () async {
    final lib = fresh(tmp.path);
    await lib.load();

    expect(
      () => LibraryBackup.summarise('not json at all'),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => LibraryBackup.summarise('{"format":"something-else"}'),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => LibraryBackup.summarise('{"hello":1}'),
      throwsA(isA<FormatException>()),
    );
  });

  test('a file written to disk can be read back', () async {
    final lib = await seeded();
    final file = await LibraryBackup.writeToDirectory(lib, tmp);
    expect(file.existsSync(), isTrue);
    expect(file.path, endsWith('.json'));

    Directory('${tmp.path}/f').createSync(recursive: true);
    final restored = fresh('${tmp.path}/f');
    await restored.load();
    await LibraryBackup.restore(restored, file.readAsStringSync());
    expect(restored.subscriptions.length, 2);
  });
}
