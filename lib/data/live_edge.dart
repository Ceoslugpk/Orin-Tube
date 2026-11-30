/// The live-edge rule, on its own.
///
/// It lives in this file rather than inside `player_engine.dart` so it can be
/// tested without dragging media_kit's native bindings into a unit test — that
/// import is heavy enough to make the test compiler crash at 2 GB of RAM.
library;

/// How far behind the live edge counts as "behind" rather than normal jitter.
///
/// A live manifest refreshes every few seconds, so being 2–20 s from the end is
/// ordinary playback, not a user who scrolled back. Twenty seconds is roughly
/// where people notice.
const kLiveEdgeThreshold = Duration(seconds: 20);

/// Whether [position] is far enough behind [duration] to be worth a "Go live"
/// button. False when the window is unknown.
bool isBehindLiveEdgeAt(
  Duration position,
  Duration duration, {
  Duration threshold = kLiveEdgeThreshold,
}) {
  if (duration <= Duration.zero) return false;
  final behind = duration - position;
  return behind > threshold;
}
