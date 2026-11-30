import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/data/playback_host.dart';

/// The video the app could not show was never a decoding problem: the track
/// played, the audio played, and the picture was a flat colour. The cause was
/// *lifecycle* — every video built a fresh `Player` and a fresh `VideoController`
/// (a new libmpv video output, a new GL texture), and the second texture in a
/// process comes up empty.
///
/// These tests pin the rule that came out of it: one engine for the process, one
/// video output inside it, and no `dispose()` on the path a page takes when it
/// closes. They are source-level because `Player` needs libmpv, which a unit test
/// does not have — the alternative is no guard at all.
void main() {
  final engine = File('lib/data/player_engine.dart').readAsStringSync();
  final host = File('lib/data/playback_host.dart').readAsStringSync();

  test('the engine is created once and then shared', () {
    final a = PlaybackHost.instance.acquire();
    final b = PlaybackHost.instance.acquire();
    expect(identical(a, b), isTrue);
  });

  test('releasing the engine does not throw it away', () {
    final first = PlaybackHost.instance.acquire();
    final released = PlaybackHost.instance.release();
    expect(identical(first, released), isTrue);
    expect(identical(PlaybackHost.instance.acquire(), first), isTrue);
  });

  test('exactly one Player is built per track, not one per video', () {
    // `Player()` appears twice: the audio player and the video player. A third
    // would mean a second video output, which is the bug.
    final builds =
        RegExp(r'(?<![A-Za-z0-9_])Player\(\)').allMatches(engine).length;
    expect(builds, 2);
  });

  test('opening a video never disposes the players', () {
    final open = _body(engine, 'Future<void> open(');
    expect(open.contains('dispose()'), isFalse);
    final single = _body(engine, 'Future<void> openSingle(');
    expect(single.contains('dispose()'), isFalse);
  });

  test('close() keeps the players, dispose() is the only teardown', () {
    final close = _body(engine, 'Future<void> close(');
    expect(close.contains('dispose()'), isFalse);
    expect(close.contains('_endPlayback()'), isTrue);
  });

  test('an adopted engine is never disposed by its host', () {
    expect(host.contains('.dispose()'), isFalse);
  });
}

/// The text of one method, from its signature to the closing brace that follows.
String _body(String source, String signature) {
  final start = source.indexOf(signature);
  if (start < 0) fail('no such method: $signature');
  var depth = 0;
  for (var i = source.indexOf('{', start); i < source.length; i++) {
    final c = source[i];
    if (c == '{') depth++;
    if (c == '}') {
      depth--;
      if (depth == 0) return source.substring(start, i);
    }
  }
  fail('unterminated method: $signature');
}
