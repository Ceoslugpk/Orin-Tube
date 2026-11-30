import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/data/library.dart';
import 'package:orintube/data/models.dart';

/// Groups are a view over subscriptions, not a second subscription list. The
/// invariants that matter: a group cannot duplicate a channel, deleting a group
/// keeps the channels, unsubscribing prunes membership, and everything survives
/// a save/load.
void main() {
  late Directory dir;
  late Library library;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('orin_groups');
    library = Library(File('${dir.path}/library.json'));
    await library.load();
    library.subscribe(
      Subscription(channelId: 'UC1', name: 'One', subscribedAt: DateTime.now()),
    );
    library.subscribe(
      Subscription(channelId: 'UC2', name: 'Two', subscribedAt: DateTime.now()),
    );
  });

  tearDown(() async => dir.delete(recursive: true));

  test('create rejects a blank or duplicate name', () {
    expect(library.createGroup('   '), isNull);
    expect(library.createGroup('Tech'), isNotNull);
    expect(library.createGroup('tech'), isNull, reason: 'case-insensitive');
    expect(library.groups.length, 1);
  });

  test('membership is a toggle and never duplicates', () {
    final g = library.createGroup('Tech')!;
    library.toggleChannelInGroup(g.id, 'UC1');
    library.toggleChannelInGroup(g.id, 'UC1');
    expect(library.groups.single.channelIds, isEmpty);
    library.toggleChannelInGroup(g.id, 'UC1');
    library.toggleChannelInGroup(g.id, 'UC2');
    expect(library.groups.single.channelIds, ['UC1', 'UC2']);
  });

  test('a channel can sit in two groups', () {
    final a = library.createGroup('A')!;
    final b = library.createGroup('B')!;
    library.toggleChannelInGroup(a.id, 'UC1');
    library.toggleChannelInGroup(b.id, 'UC1');
    expect(library.groupsFor('UC1').map((g) => g.name), ['A', 'B']);
  });

  test('ungrouped subscriptions are the ones no group claims', () {
    final g = library.createGroup('A')!;
    library.toggleChannelInGroup(g.id, 'UC1');
    expect(library.ungroupedSubscriptions.map((s) => s.channelId), ['UC2']);
  });

  test('unsubscribing prunes group membership but keeps the group', () {
    final g = library.createGroup('A')!;
    library.toggleChannelInGroup(g.id, 'UC1');
    library.unsubscribe('UC1');
    expect(library.groups.single.channelIds, isEmpty);
    expect(library.groups.single.name, 'A');
  });

  test('delete removes the group and leaves subscriptions alone', () {
    final g = library.createGroup('A')!;
    library.toggleChannelInGroup(g.id, 'UC1');
    library.deleteGroup(g.id);
    expect(library.groups, isEmpty);
    expect(library.subscriptions.length, 2);
  });

  test('groups survive a save/load cycle', () async {
    final g = library.createGroup('Tech')!;
    library.toggleChannelInGroup(g.id, 'UC1');
    await library.save();

    final reloaded = Library(File('${dir.path}/library.json'));
    await reloaded.load();
    expect(reloaded.groups.single.name, 'Tech');
    expect(reloaded.groups.single.channelIds, ['UC1']);
  });
}
