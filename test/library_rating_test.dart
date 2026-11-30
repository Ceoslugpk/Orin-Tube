import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/data/library.dart';

void main() {
  late Directory dir;
  late Library library;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('orin-rating');
    library = Library(File('${dir.path}/library.json'));
    await library.load();
  });

  tearDown(() => dir.delete(recursive: true));

  test('a video starts with no verdict', () {
    expect(library.ratingOf('abc'), isNull);
  });

  test('liking records 1, and liking again clears it', () {
    expect(library.setRating('abc', 1), 1);
    expect(library.ratingOf('abc'), 1);
    expect(library.setRating('abc', 1), isNull);
    expect(library.ratingOf('abc'), isNull);
  });

  test('disliking replaces a like rather than stacking', () {
    library.setRating('abc', 1);
    expect(library.setRating('abc', -1), -1);
    expect(library.ratingOf('abc'), -1);
  });

  test('the verdict is per video and survives a reload', () async {
    library.setRating('one', 1);
    library.setRating('two', -1);
    await library.save();
    final again = Library(File('${dir.path}/library.json'));
    await again.load();
    expect(again.ratingOf('one'), 1);
    expect(again.ratingOf('two'), -1);
    expect(again.ratingOf('three'), isNull);
  });

  test('a corrupt rating in the file is ignored, not fatal', () async {
    final file = File('${dir.path}/library.json');
    await file.writeAsString('{"ratings": {"a": 7, "b": "x", "c": -1}}');
    final again = Library(file);
    await again.load();
    expect(again.ratingOf('a'), isNull);
    expect(again.ratingOf('b'), isNull);
    expect(again.ratingOf('c'), -1);
  });
}
