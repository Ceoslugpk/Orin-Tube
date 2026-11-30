/// The mini player's arithmetic: where it starts, how small it may get, where a
/// thrown card lands, and what happens when the window shrinks under it.
///
/// All of it is a pure function of the window size and a rectangle, because
/// every one of these rules is a bug waiting to happen: a card that starts
/// under the tab bar, a card dragged off the right edge and lost, a resize that
/// leaves it half outside, a grip that changes the aspect ratio. None of those
/// need a video to reproduce — they need two numbers and a comparison, which is
/// what this file is.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart' show Offset, Rect, Size;

/// The width a floating card gets the first time it appears.
const double miniDefaultWidth = 400;

/// The smallest card worth having: at 240 dp the picture is still 135 dp tall
/// and the title line has room for a dozen characters.
const double miniMinWidth = 240;

/// The largest: beyond this a floating card is a window pretending not to be
/// one, and it starts covering the thing you were reading.
const double miniMaxWidth = 560;

/// The gap between the card and the edges of whatever it floats over.
const double miniMargin = 16;

/// How far a released card may be from a corner and still land in it.
///
/// A threshold, not a magnet: past this distance the card stays exactly where
/// it was dropped, because a card that always snaps to a corner cannot be put
/// in the middle of the screen next to what it is playing.
const double miniSnapDistance = 80;

/// The title strip below the picture: title, channel, clock, controls.
///
/// Measured, not invented: 6 dp above the title, two text lines, then the 26 dp
/// transport row and its 4 dp of padding. It used to be 44, which was where the
/// strip *started* — a card sized from that number overflowed by 26 dp, and the
/// only reason nobody saw it is that the card used to be as tall as its contents
/// instead of exactly as tall as its geometry.
const double miniCaptionHeight = 76;

/// The card's height for a given width: the picture's 16:9 plus the strip.
double miniHeightFor(double width) => width * 9 / 16 + miniCaptionHeight;

/// A width forced into the legal range.
double clampMiniWidth(double width) =>
    width.clamp(miniMinWidth, miniMaxWidth).toDouble();

/// Whether a width is one a card may be set to.
bool miniWidthAllowed(double width) =>
    width >= miniMinWidth && width <= miniMaxWidth;

/// Where the card first appears: bottom-right, a margin in from both edges,
/// clear of [bottomInset] (a mobile tab bar, a taskbar, a player bar).
Rect miniDefaultRect(Size window, {double bottomInset = 0}) {
  final usableWidth = math.max(0.0, window.width - miniMargin * 2);
  // A window narrower than the default card still gets a legal one: narrow
  // first, then let `clampMiniRect` be the last word.
  final width = math.min(miniDefaultWidth, usableWidth);
  final height = miniHeightFor(width);
  final left = math.max(miniMargin, window.width - miniMargin - width);
  final top = math.max(
    miniMargin,
    window.height - bottomInset - miniMargin - height,
  );
  return Rect.fromLTWH(left, top, width, height);
}

/// A rectangle pulled back inside [window] without changing its size, unless
/// the window itself is smaller than the card.
Rect clampMiniRect(Rect rect, Size window) {
  var width = rect.width;
  var height = rect.height;
  if (width > window.width) {
    width = window.width;
    height = miniHeightFor(width);
  }
  if (height > window.height) height = window.height;
  final left =
      rect.left.clamp(0.0, math.max(0.0, window.width - width)).toDouble();
  final top =
      rect.top.clamp(0.0, math.max(0.0, window.height - height)).toDouble();
  return Rect.fromLTWH(left, top, width, height);
}

/// Where a released card settles: in the nearest corner if it was let go close
/// enough to it, otherwise exactly where it was dropped — and always inside the
/// window.
Offset snapMiniOffset(Rect rect, Size window) {
  final maxLeft = math.max(0.0, window.width - rect.width - miniMargin);
  final maxTop = math.max(0.0, window.height - rect.height - miniMargin);

  var dx = rect.left;
  if ((dx - miniMargin).abs() <= miniSnapDistance) {
    dx = miniMargin;
  } else if ((dx - maxLeft).abs() <= miniSnapDistance) {
    dx = maxLeft;
  }

  var dy = rect.top;
  if ((dy - miniMargin).abs() <= miniSnapDistance) {
    dy = miniMargin;
  } else if ((dy - maxTop).abs() <= miniSnapDistance) {
    dy = maxTop;
  }

  return Offset(
    dx.clamp(0.0, maxLeft).toDouble(),
    dy.clamp(0.0, maxTop).toDouble(),
  );
}

/// A resize from the bottom-left grip: [dx] is how far the grip travelled
/// (negative grows the card), the top-right corner stays where it is, and the
/// aspect ratio never changes.
///
/// Keeping one corner fixed is what makes a resize feel like a resize rather
/// than a slide: the thing you are watching does not wander off while you make
/// it bigger.
Rect resizeMiniRect(Rect start, double dx, Size window) {
  final right = start.right;
  final top = start.top;
  var width = clampMiniWidth(start.width - dx);
  // The anchor is the right edge, so the card cannot grow past the left edge.
  width = math.min(width, math.max(right, miniMinWidth));
  final height = miniHeightFor(width);
  return Rect.fromLTWH(right - width, top, width, height);
}

/// The card as it was left, or the default corner when the remembered
/// rectangle is a sentinel (`-1, -1, 0` means "never placed") or has been
/// dragged off a smaller display.
Rect miniRestoredRect(
  Size window, {
  required double left,
  required double top,
  required double width,
}) {
  if (left < 0 || top < 0 || width <= 0) return miniDefaultRect(window);
  final w = clampMiniWidth(width);
  return clampMiniRect(
    Rect.fromLTWH(left, top, w, miniHeightFor(w)),
    window,
  );
}
