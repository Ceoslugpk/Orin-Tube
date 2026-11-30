import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/data/library.dart';
import 'package:orintube/data/models.dart';
import 'package:orintube/data/playback_queue.dart';

/// The queue decides what plays next, so its rules are tested directly rather
/// than through the UI: dedupe, play-next, reorder, and what "next" means when
/// nothing from the queue is playing.
void main() {
  final queue = PlaybackQueue.instance;

  QueuedVideo v(String id) =>
      QueuedVideo(videoId: id, title: 'Video $id', channel: 'C');

  setUp(queue.reset);
  tearDown(queue.reset);

  test('add appends and de-duplicates', () {
    queue.add(v('a'));
    queue.add(v('b'));
    queue.add(v('a'));
    expect(queue.items.map((e) => e.videoId), ['b', 'a']);
  });

  test('play next inserts right after the playing item', () {
    queue.addAll([v('a'), v('b'), v('c')]);
    queue.setCurrent('a');
    queue.playNext(v('x'));
    expect(queue.items.map((e) => e.videoId), ['a', 'x', 'b', 'c']);
  });

  test('play next with nothing playing goes to the head', () {
    queue.add(v('a'));
    queue.playNext(v('x'));
    expect(queue.items.map((e) => e.videoId), ['x', 'a']);
  });

  test('next follows the playing item, then runs out', () {
    queue.addAll([v('a'), v('b')]);
    expect(queue.next?.videoId, 'a', reason: 'nothing playing → head of queue');
    queue.setCurrent('a');
    expect(queue.next?.videoId, 'b');
    queue.setCurrent('b');
    expect(queue.next, isNull);
  });

  test('a video outside the queue leaves currentIndex at -1', () {
    queue.add(v('a'));
    queue.setCurrent('somewhere-else');
    expect(queue.currentIndex, -1);
    expect(queue.next?.videoId, 'a');
  });

  test('move down compensates for the removal', () {
    queue.addAll([v('a'), v('b'), v('c')]);
    queue.move(0, 2); // ReorderableListView's raw target index
    expect(queue.items.map((e) => e.videoId), ['b', 'a', 'c']);
  });

  test('move up', () {
    queue.addAll([v('a'), v('b'), v('c')]);
    queue.move(2, 0);
    expect(queue.items.map((e) => e.videoId), ['c', 'a', 'b']);
  });

  test('remove the playing item clears the pointer but not the queue', () {
    queue.addAll([v('a'), v('b')]);
    queue.setCurrent('a');
    queue.remove('a');
    expect(queue.currentId, isNull);
    expect(queue.items.map((e) => e.videoId), ['b']);
  });

  test('markPlayed keeps the item and drops the flag', () {
    queue.add(v('a'));
    queue.setCurrent('a');
    queue.markPlayed('a');
    expect(queue.items.single.isPlaying, isFalse);
    expect(queue.length, 1);
  });

  test('queue survives a save/load cycle', () async {
    final dir = await Directory.systemTemp.createTemp('orin_queue');
    final library = Library(File('${dir.path}/library.json'));
    await library.load();
    PlaybackQueue.instance.attach(library);

    queue.addAll([v('a'), v('b')]);
    queue.setCurrent('b');
    await queue.flush();

    final reloaded = Library(File('${dir.path}/library.json'));
    await reloaded.load();
    expect(reloaded.queue.map((e) => e.videoId), ['a', 'b']);

    queue.reset();
    PlaybackQueue.instance.attach(reloaded);
    expect(
      PlaybackQueue.instance.currentId,
      'b',
      reason: 'the pointer is persisted, so a restart resumes the same item',
    );
    expect(PlaybackQueue.instance.items.length, 2);

    await dir.delete(recursive: true);
  });
}
