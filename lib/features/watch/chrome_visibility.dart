/// When the player's controls are allowed to fade, as one function.
///
/// The rule is short but every clause of it was a bug once: the bar vanished
/// while a video was paused (nothing moving, and no way back except a tap the
/// user did not know about), it vanished in fullscreen (where it is the only way
/// out), and it vanished while the player was buffering — the one moment when a
/// person is looking for the quality button.
///
/// Written as a pure decision so those clauses can be tested without a video, a
/// timer or a phone.
library;

/// How long the bar stays after the pointer or a finger stops.
const Duration chromeIdle = Duration(seconds: 3);

/// The reasons the chrome stays put, in the order they matter.
enum ChromeHold {
  /// Nothing is playing: the bar is the only way to start again.
  paused,

  /// The player is waiting for data, so the bar is what a person reaches for.
  buffering,

  /// Playing, but with nothing downloaded ahead of the playhead.
  stalled,

  /// Fullscreen: this is the way out, the way to scrub, and the way to change
  /// quality. It stays (round 26's rule).
  fullscreen,

  /// A pointer is on the bar, a menu is open, or a drag is in progress: hiding
  /// the thing under someone's hands is never right.
  inUse,
}

/// The single question the player asks before arming its hide timer.
///
/// Returns the first reason to keep the chrome, or null when it may fade after
/// [chromeIdle].
ChromeHold? chromeHold({
  required bool playing,
  required bool buffering,
  required bool stalled,
  required bool fullscreen,
  bool inUse = false,
}) {
  if (!playing) return ChromeHold.paused;
  if (buffering) return ChromeHold.buffering;
  if (stalled) return ChromeHold.stalled;
  if (fullscreen) return ChromeHold.fullscreen;
  if (inUse) return ChromeHold.inUse;
  return null;
}
