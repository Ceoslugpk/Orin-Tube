import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/data/library.dart';
import 'package:orintube/data/models.dart';

/// Search history is a convenience with a privacy switch: when "remember" is
/// off, nothing is written — not "written but hidden". These tests hold both
/// halves of that promise, and the ordering rule (a repeat moves to the front
/// instead of piling up).
void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('orin-search-history');
  });

  tearDown(() async {
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
  });

  Future<Library> fresh([OrinSettings settings = const OrinSettings()]) async {
    final lib = Library(File('${tmp.path}/library.json'));
    await lib.load();
    lib.updateSettings(settings);
    return lib;
  }

  test('newest first, no duplicates, repeats move to the front', () async {
    final lib = await fresh();
    lib.recordSearch('flutter');
    lib.recordSearch('dart');
    lib.recordSearch('Flutter');
    expect(lib.searchHistory, ['Flutter', 'dart']);
  });

  test('survives a reload', () async {
    final lib = await fresh();
    lib.recordSearch('chopin');
    await lib.save();

    final again = Library(File('${tmp.path}/library.json'));
    await again.load();
    expect(again.searchHistory, ['chopin']);
  });

  test('the cap holds', () async {
    final lib = await fresh();
    for (var i = 0; i < Library.searchHistoryLimit + 5; i++) {
      lib.recordSearch('q$i');
    }
    expect(lib.searchHistory.length, Library.searchHistoryLimit);
    expect(lib.searchHistory.first, 'q${Library.searchHistoryLimit + 4}');
  });

  test('remember off writes nothing at all', () async {
    final lib = await fresh(const OrinSettings(keepSearchHistory: false));
    lib.recordSearch('private');
    expect(lib.searchHistory, isEmpty);
    await lib.save();

    final raw = await File('${tmp.path}/library.json').readAsString();
    expect(
      raw.contains('private'),
      isFalse,
      reason: 'a privacy switch that still writes the query is a lie',
    );
  });

  test('single removal and clear', () async {
    final lib = await fresh();
    lib.recordSearch('a');
    lib.recordSearch('b');
    lib.removeSearch('a');
    expect(lib.searchHistory, ['b']);
    lib.clearSearchHistory();
    expect(lib.searchHistory, isEmpty);
  });

  test('blank searches are not recorded', () async {
    final lib = await fresh();
    lib.recordSearch('   ');
    expect(lib.searchHistory, isEmpty);
  });
}
