import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/data/repeat.dart';

/// "The video finished, what now?" is the one place a queue, a recommendation
/// list and a repeat mode all argue with each other. These tests pin the order:
/// the most specific instruction wins, and the queue is only consulted after it.
void main() {
  group('the cycle', () {
    test('off → one → all → off', () {
      expect(nextLoopMode(LoopMode.off), LoopMode.one);
      expect(nextLoopMode(LoopMode.one), LoopMode.all);
      expect(nextLoopMode(LoopMode.all), LoopMode.off);
    });

    test('ids round-trip, and junk is off', () {
      for (final mode in LoopMode.values) {
        expect(loopModeFromId(loopModeId(mode)), mode);
      }
      expect(loopModeFromId(null), LoopMode.off);
      expect(loopModeFromId('sideways'), LoopMode.off);
    });

    test('every mode has a label', () {
      for (final mode in LoopMode.values) {
        expect(loopModeLabel(mode), isNotEmpty);
      }
    });
  });

  group('what happens at the end', () {
    test('repeat one wins over a full queue', () {
      expect(
        decideAdvance(
          mode: LoopMode.one,
          queueHasNext: true,
          queueHasItems: true,
        ),
        Advance.replayThis,
      );
    });

    test('repeat off follows the queue, then stops', () {
      expect(
        decideAdvance(
          mode: LoopMode.off,
          queueHasNext: true,
          queueHasItems: true,
        ),
        Advance.playNext,
      );
      expect(
        decideAdvance(
          mode: LoopMode.off,
          queueHasNext: false,
          queueHasItems: true,
        ),
        Advance.playNext,
        reason: 'the caller falls back to a related video — repeat off never '
            'wraps the queue',
      );
    });

    test('repeat all wraps the queue at its end', () {
      expect(
        decideAdvance(
          mode: LoopMode.all,
          queueHasNext: false,
          queueHasItems: true,
        ),
        Advance.restartQueue,
      );
    });

    test('repeat all with an empty queue has nothing to wrap', () {
      expect(
        decideAdvance(
          mode: LoopMode.all,
          queueHasNext: false,
          queueHasItems: false,
        ),
        Advance.playNext,
      );
    });

    test('a queue with a next item behaves the same in off and all', () {
      final off = decideAdvance(
        mode: LoopMode.off,
        queueHasNext: true,
        queueHasItems: true,
      );
      final all = decideAdvance(
        mode: LoopMode.all,
        queueHasNext: true,
        queueHasItems: true,
      );
      expect(off, all);
    });
  });
}
