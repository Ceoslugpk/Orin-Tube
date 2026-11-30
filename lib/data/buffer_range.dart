/// How much of the video is actually downloaded, as arithmetic.
///
/// libmpv reports its cache as a single "buffered up to here" time
/// (`player.stream.buffer` in media_kit), which is exactly what a seek bar
/// wants to draw behind the playhead and exactly what no widget should be
/// computing inline. Keeping it pure means the bar and the spinner can be
/// tested with three durations instead of a video and a network.
library;

/// The end of the buffered window, never past the video's own end.
Duration bufferEnd(Duration bufferedTo, Duration total) {
  if (bufferedTo.isNegative) return Duration.zero;
  if (total > Duration.zero && bufferedTo > total) return total;
  return bufferedTo;
}

/// How far ahead of the playhead the download runs.
///
/// Clamped at zero: after a seek forward the playhead can be past everything
/// that is downloaded, and a progress bar cannot draw a negative one.
Duration bufferedAhead(Duration position, Duration bufferedTo) {
  final ahead = bufferedTo - position;
  return ahead.isNegative ? Duration.zero : ahead;
}

/// The buffered window as a fraction of the whole video: the lighter band that
/// sits behind the played gradient on every player's timeline.
double bufferedFraction(
  Duration position,
  Duration total,
  Duration bufferedTo,
) {
  if (total <= Duration.zero) return 0;
  final end = bufferEnd(bufferedTo, total);
  if (end <= position) return 0;
  return (end.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
}

/// Whether a spinner is honest: no data ahead of the playhead.
///
/// A second opinion to the player's own "buffering" flag, so a stale flag
/// cannot paint a spinner over a video that is playing fine, and a missing one
/// cannot hide it when there is nothing left to play.
bool looksStuck({
  required Duration position,
  required Duration bufferedTo,
  required Duration total,
  Duration enough = const Duration(seconds: 2),
}) {
  if (total <= Duration.zero) return false;
  return bufferedAhead(position, bufferedTo) < enough;
}
