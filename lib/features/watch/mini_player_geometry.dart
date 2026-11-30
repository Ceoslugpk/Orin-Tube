/// Where the mini player may sit, how big it may be, and where it snaps to.
///
/// All of it is pure arithmetic on rectangles so the rules can be tested without
/// a window, a video or a mouse — the three things that make a floating panel's
/// placement the easiest part of a player to get subtly wrong.
///
/// The card is always 16:9 and always *fully* inside the window: a floating
/// player that can be dragged half off-screen, or under the tab bar, has to be
/// rescued by the user, and nobody drags a player back to safety twice.
library;

import 'dart:ui' show Offset, Rect, Size;

/// The smallest card worth calling a player: the transport pill needs 3 × 34 dp
/// plus the close and expand buttons, and below ~220 the title is a single
/// letter.
const double miniMinWidth = 220;

/// Big enough to watch, small enough to still be "mini". Beyond this it should
/// be the watch page.
const double miniMaxWidth = 520;

/// The default, and the size a fresh install starts at.
const double miniDefaultWidth = 340;

/// Gap between the card and the window edge, both when snapping and when
/// clamping. Also the gap used when a hands-off snap meets the tab bar.
const double miniMargin = 16;

/// The card is 16:9 down to the picture, and the caption block under it adds a
/// fixed amount. Sizing by width alone keeps the aspect locked: the height is
/// always [miniHeightFor].
double miniHeightFor(double width) => width * 9 / 16 + miniCaptionHeight;

/// The title + progress strip under the picture, and the padding around them.
const double miniCaptionHeight = 58;

/// How close to a corner or an edge counts as "put it there". Release further
/// away than this and the card stays where it was dropped.
const double miniSnapDistance = 64;

/// True when [width] is a legal card width.
bool miniWidthAllowed(double width) =>
    width >= miniMinWidth && width <= miniMaxWidth;

/// A width pulled back into the legal range.
double clampMiniWidth(double width) =>
    width.clamp(miniMinWidth, miniMaxWidth).toDouble();

/// The rect a card of [width] should have when it has no remembered position:
/// bottom-right, inside the margin, above [bottomInset].
///
/// [bottomInset] is the tab bar on a phone layout: the card sits above it rather
/// than on top of it, because a floating player covering the primary navigation
/// is a floating player that makes the app unusable.
Rect miniDefaultRect(Size window, {double bottomInset = 0}) {
  final width = clampMiniWidth(
    window.width < miniDefaultWidth + miniMargin * 2
        ? window.width - miniMargin * 2
        : miniDefaultWidth,
  );
  final height = miniHeightFor(width);
  return Rect.fromLTWH(
    window.width - width - miniMargin,
    window.height - height - miniMargin - bottomInset,
    width,
    height,
  );
}

/// [r] moved so that it is fully inside the window, keeping its size.
///
/// A window that shrinks must not leave the card half outside it, and a card
/// that is wider than the window (a very narrow phone) shrinks to fit — the one
/// case where the size is not preserved, because it has to be.
Rect clampMiniRect(Rect r, Size window, {double bottomInset = 0}) {
  final maxWidth = (window.width - miniMargin * 2)
      .clamp(miniMinWidth, miniMaxWidth)
      .toDouble();
  var width = r.width.clamp(miniMinWidth, maxWidth).toDouble();
  if (window.width - miniMargin * 2 < miniMinWidth) {
    // Window narrower than the smallest card: fit it, margins and all.
    width = window.width - miniMargin;
  }
  final height = miniHeightFor(width);
  final left = r.left.clamp(
    miniMargin,
    (window.width - width - miniMargin).clamp(miniMargin, double.infinity),
  );
  final bottomLimit = window.height - bottomInset - miniMargin;
  final top = r.top.clamp(
    miniMargin,
    (bottomLimit - height).clamp(miniMargin, double.infinity),
  );
  return Rect.fromLTWH(left, top, width, height);
}

/// Where a dropped card should land.
///
/// Two kinds of snap, both with [miniMargin]:
///
/// * a **corner**, when the card is released near one — the usual desktop case,
///   and the one that keeps it out of the way;
/// * an **edge**, when it is released near one but not near a corner, so it
///   lines up with the side it was thrown at instead of flying to a corner it
///   was not aimed at.
///
/// A release more than [miniSnapDistance] from both stays exactly where it was
/// dropped: snapping everything to a corner makes the middle of the screen
/// unreachable, which is where a card you are actually watching belongs.
Offset snapMiniOffset(
  Rect r,
  Size window, {
  double bottomInset = 0,
  double snapDistance = miniSnapDistance,
}) {
  final clamped = clampMiniRect(r, window, bottomInset: bottomInset);
  final bottomLimit = window.height - bottomInset - miniMargin;
  final leftGap = clamped.left;
  final rightGap = window.width - clamped.right;
  final topGap = clamped.top;
  final bottomGap = bottomLimit - clamped.bottom;

  final nearLeft = leftGap <= snapDistance;
  final nearRight = rightGap <= snapDistance;
  final nearTop = topGap <= snapDistance;
  final nearBottom = bottomGap <= snapDistance;

  var left = clamped.left;
  var top = clamped.top;
  if (nearLeft) left = miniMargin;
  if (nearRight) left = window.width - clamped.width - miniMargin;
  if (nearTop) top = miniMargin;
  if (nearBottom) top = bottomLimit - clamped.height;

  return Offset(left, top);
}

/// The card resized by dragging the grip at [dx] pixels.
///
/// Width only: the aspect is locked, so a drag that changes the width changes
/// the height with it, and the [miniMinWidth]/[miniMaxWidth] limits are applied
/// before the card is pushed back inside the window. The grip is on the
/// bottom-left, so dragging left makes the card *bigger* — hence the negative
/// sign on [dx].
Rect resizeMiniRect(
  Rect r,
  double dx,
  Size window, {
  double bottomInset = 0,
}) {
  final width = clampMiniWidth(r.width - dx);
  final height = miniHeightFor(width);
  // The corner opposite the grip stays put: the top-right of the card.
  final next = Rect.fromLTWH(r.right - width, r.top, width, height);
  return clampMiniRect(next, window, bottomInset: bottomInset);
}

/// A remembered rect, or the default when nothing was remembered.
///
/// A remembered width is honoured only if it is still legal: a card saved on a
/// 4K monitor must not come back 1200 px wide on a laptop.
Rect miniRestoredRect(
  Size window, {
  required double left,
  required double top,
  required double width,
  double bottomInset = 0,
}) {
  if (left < 0 || top < 0 || !miniWidthAllowed(width)) {
    return miniDefaultRect(window, bottomInset: bottomInset);
  }
  return clampMiniRect(
    Rect.fromLTWH(left, top, width, miniHeightFor(width)),
    window,
    bottomInset: bottomInset,
  );
}
