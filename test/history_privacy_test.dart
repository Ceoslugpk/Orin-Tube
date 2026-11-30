import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/data/library.dart';
import 'package:orintube/data/models.dart';

HistoryEntry _entry(String id, {int position = 42}) => HistoryEntry(
      videoId: id,
      title: 'Video $id',
      channel: 'Channel',
      channelId: 'UC$id',
      thumbnail: '',
      positionSeconds: position,
      durationSeconds: 300,
      durationText: '5:00',
      watchedAt: DateTime.utc(2026, 11, 27),
    );

void main() {
  late Directory tmp;
  late Library lib;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('orin-history');
    lib = Library(File('${tmp.path}/library.json'));
    await lib.load();
  });

  tearDown(() async {
    lib.dispose();
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
  });

  test('history is recorded by default, with a position', () {
    lib.recordWatch(_entry('a'));
    expect(lib.history, hasLength(1));
    expect(lib.history.first.positionSeconds, 42);
  });

  test('turning history off stops recording', () {
    lib.updateSettings(lib.settings.copyWith(keepWatchHistory: false));
    lib.recordWatch(_entry('a'));
    expect(lib.history, isEmpty);
  });

  test('turning history off empties what was already there', () {
    lib.recordWatch(_entry('a'));
    lib.recordWatch(_entry('b'));
    expect(lib.history, hasLength(2));
    lib.updateSettings(lib.settings.copyWith(keepWatchHistory: false));
    expect(lib.history, isEmpty);
  });

  test('the emptied list is what gets written to disk', () async {
    lib.recordWatch(_entry('a'));
    await lib.save();
    lib.updateSettings(lib.settings.copyWith(keepWatchHistory: false));
    await lib.save();

    final reloaded = Library(File('${tmp.path}/library.json'));
    await reloaded.load();
    expect(reloaded.history, isEmpty);
    reloaded.dispose();
  });

  test('remembered positions off keeps the entry but forgets the place', () {
    lib.updateSettings(lib.settings.copyWith(rememberPositions: false));
    lib.recordWatch(_entry('a'), positionSeconds: 120);
    expect(lib.history, hasLength(1));
    expect(lib.history.first.positionSeconds, 0);
  });

  test('remembered positions off also ignores an existing position', () {
    lib.updateSettings(lib.settings.copyWith(rememberPositions: false));
    lib.recordWatch(_entry('a', position: 200));
    expect(lib.history.first.positionSeconds, 0);
  });

  test('switching off does not delete the other lists', () async {
    lib.subscribe(
      const Subscription(channelId: 'UC1', name: 'A channel'),
    );
    lib.recordWatch(_entry('a'));
    lib.updateSettings(lib.settings.copyWith(keepWatchHistory: false));
    await lib.save();

    final reloaded = Library(File('${tmp.path}/library.json'));
    await reloaded.load();
    expect(reloaded.subscriptions, hasLength(1));
    expect(reloaded.history, isEmpty);
    reloaded.dispose();
  });
}
