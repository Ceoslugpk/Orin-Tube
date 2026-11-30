import 'package:flutter_test/flutter_test.dart';
// Deliberately not player_engine.dart: that pulls media_kit's native bindings
// into the test frontend, which crashes the compiler on a 2 GB box.
import 'package:orintube/data/live_edge.dart';

/// Live streams have no fixed length: the end keeps moving. The rule that
/// decides when to offer "Go live" is therefore the only piece worth testing,
/// and it needs to be boring — a button that appears during normal playback is
/// an invitation to stutter on purpose.
void main() {
  const edge = Duration(hours: 2);

  test('sitting at the edge is not behind', () {
    expect(isBehindLiveEdgeAt(edge, edge), isFalse);
    expect(
      isBehindLiveEdgeAt(edge - const Duration(seconds: 5), edge),
      isFalse,
      reason: '5 s is manifest refresh, not a user behind the edge',
    );
  });

  test('exactly the threshold is not behind, one second more is', () {
    expect(isBehindLiveEdgeAt(edge - kLiveEdgeThreshold, edge), isFalse);
    expect(
      isBehindLiveEdgeAt(
        edge - kLiveEdgeThreshold - const Duration(seconds: 1),
        edge,
      ),
      isTrue,
    );
  });

  test('a DVR window of a few minutes behind counts', () {
    expect(
      isBehindLiveEdgeAt(edge - const Duration(minutes: 3), edge),
      isTrue,
    );
  });

  test('an unknown window never claims you are behind', () {
    expect(isBehindLiveEdgeAt(Duration.zero, Duration.zero), isFalse);
  });

  test('a position past the reported end is not behind', () {
    expect(
      isBehindLiveEdgeAt(edge + const Duration(seconds: 4), edge),
      isFalse,
    );
  });

  test('the engine and the chrome agree on the threshold', () {
    // The badge reads kLiveEdgeThreshold and PlayerEngine exposes the same
    // constant; a divergence would show a "Go live" button 5 s after the edge.
    expect(kLiveEdgeThreshold, const Duration(seconds: 20));
  });
}
