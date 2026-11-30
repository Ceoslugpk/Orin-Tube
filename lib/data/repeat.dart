/// Repeat, and what happens when a video ends.
///
/// The enum is `LoopMode`, not `RepeatMode`: material_ui exports its own
/// `RepeatMode` (for repeating animations) and the clash is not worth living with.
///
/// Three modes, same as every player: off, this one, everything. The only part
/// worth isolating is the decision — "the video finished, what now?" — because it
/// is the place where a queue, a recommendation list and a repeat mode all argue
/// with each other, and getting the order wrong is how a player starts playing
/// something the user did not ask for.
library;

enum LoopMode {
  /// Stop at the end; the related video is the fallback, as it always was.
  off,

  /// Play this video again from the start.
  one,

  /// Wrap around the queue instead of stopping at its end.
  all,
}

const loopModeIds = <LoopMode, String>{
  LoopMode.off: 'off',
  LoopMode.one: 'one',
  LoopMode.all: 'all',
};

String loopModeId(LoopMode mode) => loopModeIds[mode]!;

/// Parses a stored id, defaulting to [LoopMode.off] — an unknown value from a
/// newer build must not turn repeat on by accident.
LoopMode loopModeFromId(String? id) {
  for (final e in loopModeIds.entries) {
    if (e.value == id) return e.key;
  }
  return LoopMode.off;
}

/// off → one → all → off. One button, three states, the order people expect.
LoopMode nextLoopMode(LoopMode mode) => switch (mode) {
      LoopMode.off => LoopMode.one,
      LoopMode.one => LoopMode.all,
      LoopMode.all => LoopMode.off,
    };

String loopModeLabel(LoopMode mode) => switch (mode) {
      LoopMode.off => 'Repeat off',
      LoopMode.one => 'Repeat this video',
      LoopMode.all => 'Repeat the queue',
    };

/// What the page should do when playback reaches the end.
enum Advance {
  /// Seek to zero and play the same video again.
  replayThis,

  /// Start the item [PlaybackQueue.next] would give: the next queued video.
  playNext,

  /// The queue ended under [LoopMode.all]: start it again from the top.
  restartQueue,

  /// Nothing queued and nothing to recommend: stop.
  stop,
}

/// The rule, in one place.
///
/// [LoopMode.one] beats everything — it is the most specific instruction the
/// user gave. `all` only changes what happens *at the end of the queue*; while
/// there is a next item the two modes behave identically, which is why the
/// queued check comes before the repeat check.
Advance decideAdvance({
  required LoopMode mode,
  required bool queueHasNext,
  required bool queueHasItems,
}) {
  if (mode == LoopMode.one) return Advance.replayThis;
  if (queueHasNext) return Advance.playNext;
  if (mode == LoopMode.all && queueHasItems) return Advance.restartQueue;
  return Advance.playNext; // the related-video fallback lives in the caller
}
