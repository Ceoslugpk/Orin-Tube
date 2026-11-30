/// The decisions behind the player's touch gestures, kept as arithmetic.
///
/// Everything in this file is a pure function of the numbers a gesture
/// produces — tap positions and clocks, drag deltas, pinch scales. None of it
/// touches a widget, an engine or a platform channel, so the rules the brief
/// asks for ("double tap accumulates to +20 s, +30 s", "sliding up while
/// dragging allows finer control", "pinch zooms to fill or restores the fit")
/// can be pinned exactly, in milliseconds, without a phone in the room.
///
/// The widget layer's job is then only to recognise the gesture and hand its
/// numbers over: no thresholds and no accumulation rules live in `build`.
library;

import 'dart:math' as math;
import 'dart:ui' show Offset, Size;

/// How long a double tap keeps accumulating before the count starts over.
///
/// The same number the ripple lives for: as long as the "+20s" bubble is on
/// screen, another tap on it means "and another ten", not "start again". Short
/// enough that a tap two seconds later is a fresh gesture, which is what a
/// person expects when they have looked away and come back.
const Duration seekTapWindow = Duration(milliseconds: 700);

/// How far a seek tap moves the playhead per tap.
const Duration seekTapStep = Duration(seconds: 10);

/// Vertical travel, in logical pixels, that turns a drag into a swipe.
///
/// 40 dp is about a thumb's width: below it the finger is still resting on the
/// picture (a tap with a shaky hand), above it the movement is unmistakably
/// deliberate. A velocity escape hatch exists too — see [resolveSwipe].
const double swipeThreshold = 40;

/// Upward speed, in dp/s, that counts as a swipe even under [swipeThreshold].
///
/// A flick is short and fast; requiring 40 dp of travel from a flick makes the
/// gesture feel sticky on a tall phone where the thumb has little room.
const double swipeVelocity = 900;

/// Vertical travel, in dp, before a bar drag turns into a fine scrub.
///
/// Chosen so it clears the height of the scrub bubble the finger is sitting on:
/// a drag that never leaves the bar's own row is still a plain scrub.
const double fineScrubThreshold = 48;

/// How much one dp of horizontal travel counts once the drag is fine.
///
/// A quarter: at 4 minutes per bar width, one dp becomes 60 ms instead of 240,
/// which is roughly the resolution a person can aim at with a thumb.
const double fineScrubFactor = .25;

/// One tap on one half of the picture, resolved into what it should do.
class SeekTap {
  const SeekTap({
    required this.delta,
    required this.totalSeconds,
    required this.taps,
    required this.forward,
  });

  /// How far to move the playhead *now* — always one [seekTapStep] on the
  /// side that was tapped, never the accumulated total. Applying the total on
  /// every tap is the bug this shape exists to prevent: three taps would seek
  /// 10 + 20 + 30 = 60 s instead of 30.
  final Duration delta;

  /// The running total for the bubble: "10s", "20s", "30s".
  final int totalSeconds;

  /// How many taps are in the current run.
  final int taps;

  /// Which half was tapped.
  final bool forward;
}

/// Counts double taps on the picture so they accumulate.
///
/// Ten seconds per tap, and a run that continues while the taps keep coming
/// inside [window] *on the same side*. Tapping the other half starts a new run
/// with the opposite sign, because "rewind" after "forward" is a correction,
/// not more of the same.
class SeekAccumulator {
  SeekAccumulator({this.window = seekTapWindow});

  final Duration window;

  int _seconds = 0;
  int _taps = 0;
  bool _forward = true;
  Duration? _lastTap;

  /// Seconds the bubble should read right now (0 when no run is open).
  int get seconds => _seconds;

  int get taps => _taps;

  bool get forward => _forward;

  /// A tap at [now] on the [forward] half.
  ///
  /// [now] is passed in rather than read from a clock so a test can tap three
  /// times inside a window without waiting for it.
  SeekTap tap({required bool forward, required Duration now}) {
    final last = _lastTap;
    final continues = last != null &&
        now - last <= window &&
        forward == _forward &&
        _taps > 0;
    if (!continues) {
      _seconds = 0;
      _taps = 0;
      _forward = forward;
    }
    _lastTap = now;
    _taps++;
    _seconds += seekTapStep.inSeconds;
    return SeekTap(
      delta: forward ? seekTapStep : -seekTapStep,
      totalSeconds: _seconds,
      taps: _taps,
      forward: forward,
    );
  }

  /// Called when the run has visibly ended (the ripple has faded), so the next
  /// tap starts a fresh run even if it arrives inside the window.
  void reset() {
    _seconds = 0;
    _taps = 0;
    _lastTap = null;
  }
}

/// What a vertical drag on the picture should do when the finger lifts.
enum SwipeIntent {
  /// Nothing: the movement was a tap with a shaky hand.
  none,

  /// Up, and the player is windowed: go fullscreen.
  enterFullscreen,

  /// Down, and the player is fullscreen: leave fullscreen.
  exitFullscreen,

  /// Down, and the player is windowed: collapse into the mini player.
  collapse,
}

/// Resolves a vertical drag that ended with [delta] at [velocity] (dp/s, up is
/// negative in Flutter's coordinate space).
///
/// Both a distance and a speed can qualify, because the two hands that do this
/// gesture are different: a slow deliberate swipe travels far, a flick covers
/// little ground quickly.
SwipeIntent resolveSwipe(
  Offset delta, {
  required bool fullscreen,
  Offset? velocity,
  double distance = swipeThreshold,
  double speed = swipeVelocity,
}) {
  final dy = delta.dy;
  final vy = velocity?.dy ?? 0;
  final upward = dy < 0 && (-dy >= distance || -vy >= speed);
  final downward = dy > 0 && (dy >= distance || vy >= speed);
  // A downward drag on an already-windowed player collapses rather than doing
  // nothing: that is the gesture the brief gives to "minimise".
  if (upward) {
    return fullscreen ? SwipeIntent.none : SwipeIntent.enterFullscreen;
  }
  if (downward) {
    return fullscreen ? SwipeIntent.exitFullscreen : SwipeIntent.collapse;
  }
  return SwipeIntent.none;
}

/// What a pinch should do: two states, not free scaling.
///
/// Two, because the brief asks for "zoom to fill or restore the fit" — the
/// picture either covers the surface or fits inside it. A continuous factor
/// would let a person leave the video at 1.37× with black bars on two sides and
/// no way back except another pinch.
enum ZoomIntent { none, fill, fit }

/// Resolves a pinch that ended at [scale] (1.0 = fingers unmoved).
///
/// The thresholds are asymmetric on purpose: pulling *out* to zoom needs more
/// intent than pinching *back* to fit, because fit is the safe state and a
/// person reaching for it is already unhappy about the crop.
ZoomIntent resolvePinch(
  double scale, {
  double fillAt = 1.25,
  double fitAt = .85,
}) {
  if (scale >= fillAt) return ZoomIntent.fill;
  if (scale <= fitAt) return ZoomIntent.fit;
  return ZoomIntent.none;
}

/// The rate a hold-to-speed gesture should restore.
///
/// 2× while held, then back to whatever the user had chosen — including a
/// chosen 1.5× or 0.5×. A gesture that snaps back to "normal" instead would
/// quietly undo a decision made in the speed menu.
double rateAfterHold(double previousRate) => previousRate;

/// Whether a bar drag has travelled far enough to count as fine scrubbing.
bool isFineScrub(double dy) => dy.abs() >= fineScrubThreshold;

/// Where the playhead should land for a drag on the seek bar.
///
/// [dx] is horizontal travel since the drag began, [dy] the vertical travel
/// (up is negative here, and a *slide up* — the brief's "finer control" — is
/// dy < 0, but both directions count: a thumb that slips down is still trying
/// to scrub precisely).
///
/// In fine mode the horizontal travel is scaled by [fineScrubFactor], so a
/// 100 dp drag that would jump 40 s moves 10 s instead, and the bubble's
/// preview stays readable while the finger is off the bar.
Duration scrubTarget({
  required Duration start,
  required double dx,
  required double dy,
  required double barWidth,
  required Duration total,
  bool fine = false,
}) {
  if (barWidth <= 0 || total <= Duration.zero) return start;
  final travelled = dx * (fine || isFineScrub(dy) ? fineScrubFactor : 1);
  final secondsPerDp = total.inMilliseconds / barWidth / 1000;
  final target =
      start + Duration(milliseconds: (travelled * secondsPerDp * 1000).round());
  if (target < Duration.zero) return Duration.zero;
  if (target > total) return total;
  return target;
}

/// Where a tap on the bar should seek to.
Duration seekTargetForFraction(double fraction, Duration total) {
  if (total <= Duration.zero) return Duration.zero;
  final f = fraction.clamp(0.0, 1.0);
  return Duration(milliseconds: (total.inMilliseconds * f).round());
}

/// The half of the picture a tap at [position] landed on.
///
/// The split is not 50/50: the centre fifth of the picture is the *single* tap
/// zone (show or hide the controls), and only taps in the outer 40 % are
/// seeks. Without a dead centre zone, every attempt to reveal the controls
/// near the middle of the screen would jump the video ten seconds, which is the
/// most common complaint about this gesture family.
bool? seekHalfFor(Offset position, Size size, {double centre = .2}) {
  if (size.width <= 0) return null;
  final f = position.dx / size.width;
  if (f < .5 - centre / 2) return false; // left: back
  if (f > .5 + centre / 2) return true; // right: forward
  return null;
}

/// Formats the bubble under a double tap: "+20s" / "−10s".
String seekLabel(SeekTap tap, {String? signOverride}) {
  final sign = signOverride ?? (tap.forward ? '+' : '−');
  return '$sign${tap.totalSeconds}s';
}

/// The scale a pinch has to reach before it counts, expressed for a hint.
double pinchProgress(double scale, {double fillAt = 1.25}) =>
    math.max(0, math.min(1, (scale - 1) / (fillAt - 1)));
