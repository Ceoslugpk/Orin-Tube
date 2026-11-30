import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;

import '../../design/orin_glass.dart';
import '../../design/orin_icon.dart';
import '../../design/orin_icons.dart';
import '../../design/tokens.dart';

/// The gesture layer that sits over the video.
///
/// One pan recogniser, three behaviours, decided by the first few pixels of the
/// gesture — the same grammar every mobile player uses:
///
/// * drag **sideways** → scrub, with a preview clock; the seek is committed on
///   release so a wobbly thumb does not thrash the engine,
/// * drag **up/down on the left half** → dim the picture,
/// * drag **up/down on the right half** → volume.
///
/// A tap still toggles the chrome, and a double tap on either side jumps by the
/// configured step (ten seconds unless changed), so the layer never swallows the
/// gestures the rest of the player depends on. Holding still plays at 2x until
/// release when that is enabled.
class PlayerGestureLayer extends StatefulWidget {
  const PlayerGestureLayer({
    super.key,
    required this.child,
    required this.position,
    required this.duration,
    required this.volume,
    required this.dim,
    required this.onSeek,
    required this.onVolume,
    required this.onDim,
    required this.onTap,
    this.onHover,
    this.enabled = true,
    this.dragGestures = true,
    this.seekStep = const Duration(seconds: 10),
    this.doubleTapSeek = true,
    this.holdToSpeedUp = true,
    this.onHoldSpeed,
    this.onSurfaceTap,
    this.onDoubleTapFullscreen,
    this.isPlaying,
    this.systemGestureInsets = EdgeInsets.zero,
    this.locked = false,
    this.onLockedTap,
    this.onPinchOut,
    this.onPinchIn,
    this.pinchGestures = false,
  });

  final Widget child;
  final Duration position;
  final Duration duration;
  final double volume;

  /// 0 = untouched, 1 = fully dimmed.
  final double dim;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<double> onVolume;
  final ValueChanged<double> onDim;
  final VoidCallback onTap;

  /// The pointer moved onto the picture. Desktop players reveal their controls
  /// on hover; this app only revealed them on a click, which made a playing
  /// video look like it had no controls at all.
  final VoidCallback? onHover;
  final bool enabled;

  /// Dragging across the picture seeks / changes volume / dims the picture.
  ///
  /// False on a desktop: see `WatchPage._desktopGestures`. Clicks, double
  /// clicks and the keyboard are unaffected.
  final bool dragGestures;

  /// How far one double tap jumps, and whether it jumps at all.
  final Duration seekStep;
  final bool doubleTapSeek;

  /// Hold on the picture to play at 2x. [onHoldSpeed] receives `true` on press
  /// and `false` on release, so the engine can restore whatever rate the user
  /// had chosen rather than assuming 1x.
  final bool holdToSpeedUp;
  final ValueChanged<bool>? onHoldSpeed;

  /// A single click on the picture, with the device that made it.
  ///
  /// The two input families expect different things here and both are right on
  /// their own platform: a mouse click on a desktop video means play/pause (every
  /// desktop player from YouTube to VLC), while a tap on a touch screen means
  /// "show me the controls". The layer reports the kind and the page decides.
  final ValueChanged<PointerDeviceKind>? onSurfaceTap;

  /// Double click on the picture. Desktop players make this fullscreen; on a
  /// touch screen the same double tap is the ±10 s skip below.
  final VoidCallback? onDoubleTapFullscreen;

  /// Whether the picture is currently playing.
  ///
  /// Only used to answer a click: a play/pause that happens silently is
  /// indistinguishable from a click that did nothing, which is exactly how the
  /// "clicking the video does not pause it" report read. With this the layer can
  /// flash the glyph the click is *about* to apply.
  final bool? isPlaying;

  /// The OS's gesture-navigation zones, left and right.
  ///
  /// Wherever these are non-zero, an edge swipe means "back" to the system, and a
  /// player that starts a horizontal seek there steals it: the user swipes to
  /// leave and the video jumps instead. Coincidentally the exact bug report the
  /// Nuvio player fixed in
  /// [PR #2542](https://github.com/NuvioMedia/NuvioMobile/pull/2542), and the
  /// reason mpv-android added a horizontal dead zone
  /// ([mpv-android #466](https://github.com/mpv-android/mpv-android/pull/466)).
  /// Zero on a desktop, so nothing changes here.
  final EdgeInsets systemGestureInsets;

  /// Controls are locked: nothing on the picture does anything, and a tap is
  /// answered with the hint instead of the transport.
  ///
  /// The point is a phone in a pocket or a hand holding a child: every gesture
  /// this player has — seek, volume, dim, hold-to-speed, double tap — fires on
  /// accident otherwise, and the accident is a video that jumps twenty minutes
  /// or a volume that is suddenly at 4 %.
  final bool locked;

  /// Called when the picture is tapped while [locked], so the page can point at
  /// its own unlock button. The gesture layer never unlocks anything itself.
  final VoidCallback? onLockedTap;

  /// Pinch out / pinch in. LibreTube maps these to zoom and minimise; here they
  /// are callbacks so the page decides, and nothing happens on a desktop where
  /// there is no pinch.
  final VoidCallback? onPinchOut;
  final VoidCallback? onPinchIn;

  /// Whether pinch gestures are enabled at all (a setting, and off by default on
  /// desktop where a trackpad pinch means zoom-the-window).
  final bool pinchGestures;

  @override
  State<PlayerGestureLayer> createState() => _PlayerGestureLayerState();
}

enum _Mode { undecided, seek, volume, dim }

class _PlayerGestureLayerState extends State<PlayerGestureLayer>
    with TickerProviderStateMixin {
  _Mode _mode = _Mode.undecided;
  Offset _start = Offset.zero;

  /// Where the finger actually landed.
  ///
  /// Not the same thing as where the *drag* started: `onPanStart` only fires once
  /// the pointer has travelled past the touch slop, so by then it has already
  /// moved tens of pixels inward. Judging "did this start on the screen edge?"
  /// from the drag start misses every real edge swipe — which is the entire
  /// class of bug the dead zone exists for.
  Offset _down = Offset.zero;
  bool _haveDown = false;
  double _startVolume = 1;
  double _startDim = 0;
  double _seekFraction = 0;
  bool _hudVisible = false;

  /// What pressed last, so a tap can be answered in the right dialect.
  PointerDeviceKind _kind = PointerDeviceKind.mouse;

  /// Live pointers, for the pinch.
  ///
  /// Hand-rolled rather than a `ScaleGestureRecognizer` because this layer
  /// already owns a pan recogniser for seek/volume/dim, and two recognisers
  /// competing for the same pointers is how a two-finger pinch ends up seeking.
  /// A map of pointers and one distance is enough to tell "two fingers, closing"
  /// from "one finger, dragging", and nothing has to fight.
  final Map<int, Offset> _pointers = <int, Offset>{};
  bool _pinching = false;
  double _pinchStart = 0;
  double _pinchLast = 0;

  /// The double-tap flash: which side, how many taps, and the animation that
  /// fades it back out.
  ///
  /// YouTube answers a double tap with a translucent disc on the half you hit,
  /// two chevrons and "10 seconds"; this player answered with nothing at all, so
  /// the only feedback was the video jumping. A gesture that moves the picture
  /// has to say so on the picture.
  bool _flashLeft = true;
  int _flashCount = 0;
  Duration _flashStep = const Duration(seconds: 10);

  ///
  /// One controller, no timers: the disc fades in, holds, and fades out inside a
  /// single run. A `Future.delayed` here left a pending timer in widget tests
  /// (and would keep firing after the page was disposed, if the delay outlived
  /// it). The length is composed from the motion tokens: 300 ms in, 400 ms held,
  /// 200 ms out.
  late final AnimationController _flash = AnimationController(
    vsync: this,
    duration: OrinMotion.medium2 + OrinMotion.medium4 + OrinMotion.short4,
  );

  /// The play/pause glyph a click puts on the middle of the picture.
  ///
  /// Same shape as the double-tap disc — a flat black circle, drawn, no blur —
  /// but centred, because it answers a click on the middle rather than on a
  /// side, and short: 240 ms in and out, so it reads without lingering.
  late final AnimationController _playFlash = AnimationController(
    vsync: this,
    duration: OrinMotion.short4 + OrinMotion.medium2,
  );
  bool _playGlyph = true;

  void _flashPlayGlyph() {
    final playing = widget.isPlaying;
    if (playing == null) return;
    setState(() => _playGlyph = !playing);
    _playFlash.forward(from: 0);
  }

  /// Opacity of the disc at the controller's current value: in, hold, out.
  double get _flashOpacity {
    final v = _flash.value;
    if (v <= 0) return 0;
    if (v < .34) return (v / .34).clamp(0.0, 1.0);
    if (v > .78) return ((1 - v) / .22).clamp(0.0, 1.0);
    return 1;
  }

  @override
  void dispose() {
    _flash.dispose();
    _playFlash.dispose();
    super.dispose();
  }

  /// Shows the flash for a tap on [forward]'s side. Consecutive taps on the same
  /// side add up ("+20 seconds"), the way YouTube counts them.
  void _showFlash({required bool forward, required Duration step}) {
    final active = _flash.value > 0;
    // Same side twice in a row while the disc is still up = a second skip, so
    // the label counts ("20 seconds"); the other side starts over at one.
    final sameSide = _flashLeft == !forward;
    setState(() {
      _flashCount = active && sameSide ? _flashCount + 1 : 1;
      _flashLeft = !forward;
      _flashStep = step;
    });
    _flash.forward(from: 0);
  }

  /// The gesture is ignored when the drag starts on a control — the chrome is
  /// painted above this layer, but the transparent parts of it still forward
  /// hits, so we only claim a drag after a few pixels of movement.
  static const _slop = 12.0;

  // ── pinch ───────────────────────────────────────────────────────────────

  void _beginPinch() {
    if (!widget.pinchGestures) return;
    _pinching = true;
    _pinchStart = _pinchLast = _spread();
  }

  void _updatePinch() {
    if (!_pinching || _pointers.length < 2) return;
    _pinchLast = _spread();
  }

  void _endPinch() {
    if (!_pinching) return;
    _pinching = false;
    if (_pinchStart <= 0) return;
    final ratio = _pinchLast / _pinchStart;
    // The thresholds are LibreTube's: past 20 % in either direction is a
    // deliberate pinch, anything smaller is a two-finger scroll.
    if (ratio > 1.2) {
      widget.onPinchOut?.call();
    } else if (ratio < 0.8) {
      widget.onPinchIn?.call();
    }
  }

  /// Distance between the first two pointers down.
  double _spread() {
    final points = _pointers.values.take(2).toList();
    if (points.length < 2) return 0;
    return (points[0] - points[1]).distance;
  }

  void _onStart(DragStartDetails d, Size size) {
    _start = d.localPosition;
    if (!_haveDown) _down = _start;
    _startVolume = widget.volume;
    _startDim = widget.dim;
    _seekFraction = _fraction;
    _mode = _Mode.undecided;
  }

  double get _fraction {
    final total = widget.duration.inMilliseconds;
    if (total <= 0) return 0;
    return (widget.position.inMilliseconds / total).clamp(0.0, 1.0);
  }

  void _onUpdate(DragUpdateDetails d, Size size) {
    final delta = d.localPosition - _start;

    if (_mode == _Mode.undecided) {
      if (delta.distance < _slop) return;
      if (delta.dx.abs() > delta.dy.abs() * 1.4) {
        // Leave the edges to the OS: a swipe that begins in the back-gesture
        // zone belongs to the system, not to the seek bar.
        final leftZone = widget.systemGestureInsets.left + _slop;
        final rightZone = size.width - widget.systemGestureInsets.right - _slop;
        if (widget.systemGestureInsets != EdgeInsets.zero &&
            (_down.dx < leftZone || _down.dx > rightZone)) {
          _mode = _Mode.undecided;
          return;
        }
        _mode = _Mode.seek;
      } else {
        _mode = _start.dx < size.width / 2 ? _Mode.dim : _Mode.volume;
      }
      setState(() => _hudVisible = true);
    }

    switch (_mode) {
      case _Mode.seek:
        final span = widget.duration.inMilliseconds;
        if (span <= 0) return;
        setState(() {
          _seekFraction =
              (_seekFraction + delta.dx / size.width).clamp(0.0, 1.0);
        });
      case _Mode.volume:
        final next = (_startVolume - delta.dy / (size.height * .8)).clamp(
          0.0,
          1.0,
        );
        widget.onVolume(next);
      case _Mode.dim:
        final next = (_startDim + delta.dy / (size.height * .8)).clamp(
          0.0,
          1.0,
        );
        widget.onDim(next);
      case _Mode.undecided:
        break;
    }
  }

  void _onEnd(DragEndDetails d) {
    if (_mode == _Mode.seek) {
      final span = widget.duration.inMilliseconds;
      if (span > 0) {
        widget.onSeek(Duration(milliseconds: (_seekFraction * span).round()));
      }
    }
    setState(() {
      _mode = _Mode.undecided;
      _hudVisible = false;
    });
  }

  void _onCancel() {
    setState(() {
      _mode = _Mode.undecided;
      _hudVisible = false;
    });
  }

  Size get _size {
    final box = context.findRenderObject();
    return box is RenderBox && box.hasSize ? box.size : Size.zero;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;

    // The Stack takes its size from the video surface (the child), and the
    // gesture layer + HUD sit on top of it. Sizing from the parent would be
    // wrong: the surface is the first child of a Column and therefore gets an
    // unbounded height proposal.
    // Paint order (bottom to top): child, dim, the gesture surface, the HUD.
    //
    // The child is now the picture alone — the chrome is a sibling above this
    // whole layer on the outside — so a full-size transparent gesture surface
    // here covers only the picture. It used to contain the control bar and ate
    // every press meant for a button: tapping pause toggled the chrome.
    return Stack(
      children: [
        widget.child,
        // dim is painted under the chrome, over the picture
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedOpacity(
              duration: OrinMotion.fast,
              opacity: widget.dragGestures ? widget.dim * .82 : 0,
              child: const ColoredBox(color: Colors.black),
            ),
          ),
        ),
        Positioned.fill(
          // The pointer landing on the picture is the desktop's "show me the
          // controls" gesture. MouseRegion, not a hover gesture, so a mouse
          // resting still does not keep re-arming the hide timer.
          child: MouseRegion(
            opaque: false,
            // onHover, not just onEnter: a pointer already resting on the
            // picture when the chrome hides stays entered forever, so an
            // enter-only handler can never bring the bar back.
            onEnter: (_) => widget.onHover?.call(),
            onHover: (_) => widget.onHover?.call(),
            child: Listener(
              behavior: HitTestBehavior.translucent,
              // The true press point, before the touch slop moves it. See `_down`.
              onPointerDown: (e) {
                _down = e.localPosition;
                _haveDown = true;
                _pointers[e.pointer] = e.localPosition;
                if (_pointers.length == 2) _beginPinch();
              },
              onPointerMove: (e) {
                if (!_pointers.containsKey(e.pointer)) return;
                _pointers[e.pointer] = e.localPosition;
                _updatePinch();
              },
              onPointerUp: (e) {
                _haveDown = false;
                _pointers.remove(e.pointer);
                if (_pointers.length < 2) _endPinch();
              },
              onPointerCancel: (e) {
                _haveDown = false;
                _pointers.remove(e.pointer);
                if (_pointers.length < 2) _endPinch();
              },
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTapDown: (d) => _kind = d.kind ?? PointerDeviceKind.mouse,
                onTap: () {
                  if (widget.locked) {
                    widget.onLockedTap?.call();
                    return;
                  }
                  if (_pinching) return;
                  // The glyph goes up first: the toggle is a future, and a click
                  // that waits for it before admitting it was heard is the click
                  // this fix is about.
                  _flashPlayGlyph();
                  final surface = widget.onSurfaceTap;
                  if (surface != null) {
                    surface(_kind);
                  } else {
                    widget.onTap();
                  }
                },
                onDoubleTapDown: (d) {
                  if (widget.locked || _pinching) return;
                  // Desktop: double click is fullscreen, the way it is in every
                  // browser player. Touch: double tap keeps the ±10 s skip.
                  if (d.kind != PointerDeviceKind.touch &&
                      widget.onDoubleTapFullscreen != null) {
                    widget.onDoubleTapFullscreen!();
                    return;
                  }
                  if (!widget.doubleTapSeek) return;
                  // Left third back, right third forward, middle nothing: the split
                  // YouTube and VLC both use, and the reason a double tap in the
                  // middle of a phone screen is not a surprise seek to 0:00.
                  final dx = d.localPosition.dx / _size.width;
                  if (dx >= 1 / 3 && dx <= 2 / 3) return;
                  final forward = dx > 2 / 3;
                  final delta = widget.seekStep;
                  // Taps add up: a third tap on the same side seeks twice the
                  // step, which is how the mobile player has always behaved.
                  final repeats = _flash.value > 0 && _flashLeft == !forward
                      ? _flashCount + 1
                      : 1;
                  final jump = delta * repeats;
                  final target =
                      forward ? widget.position + jump : widget.position - jump;
                  _showFlash(forward: forward, step: jump);
                  widget.onSeek(
                    Duration(
                      milliseconds: target.inMilliseconds
                          .clamp(0, widget.duration.inMilliseconds),
                    ),
                  );
                },
                onDoubleTap: () {},
                onLongPressStart: !widget.locked &&
                        widget.dragGestures &&
                        widget.holdToSpeedUp &&
                        widget.onHoldSpeed != null
                    ? (_) => widget.onHoldSpeed!(true)
                    : null,
                onLongPressEnd: !widget.locked &&
                        widget.dragGestures &&
                        widget.holdToSpeedUp &&
                        widget.onHoldSpeed != null
                    ? (_) => widget.onHoldSpeed!(false)
                    : null,
                onPanStart: widget.dragGestures && !widget.locked
                    ? (d) {
                        if (_pinching) return;
                        _onStart(d, _size);
                      }
                    : null,
                onPanUpdate: widget.dragGestures && !widget.locked
                    ? (d) {
                        if (_pinching) return;
                        _onUpdate(d, _size);
                      }
                    : null,
                onPanEnd: widget.dragGestures && !widget.locked ? _onEnd : null,
                // A cancelled drag commits nothing.
                //
                // This is the system-gesture case: the OS claims a swipe that
                // started near an edge (back on Android, the home bar below), the
                // pointer stream ends in a cancel, and a player that treats that as
                // an end-of-drag jumps the video to wherever the finger got to —
                // the user swipes to leave and the video seeks instead. `onPanEnd`
                // never fires on a cancel, so not swallowing it is the whole fix;
                // the state reset below is so the HUD does not stay stuck up.
                onPanCancel: widget.dragGestures ? _onCancel : null,
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
        // The double-tap flash sits under the drag HUD: a drag is a
        // continuous gesture and its clock wins.
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _flash,
              builder: (context, _) {
                final t = _flashOpacity;
                if (t <= 0) return const SizedBox.shrink();
                return Align(
                  alignment: Alignment(
                    _flashLeft ? -.55 : .55,
                    0,
                  ),
                  child: Opacity(
                    opacity: t.clamp(0.0, 1.0),
                    child: _TapFlash(
                      forward: !_flashLeft,
                      seconds: _flashStep.inSeconds,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        // The click's answer: the glyph the click applies.
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _playFlash,
              builder: (context, _) {
                final t = _playFlash.value;
                if (t <= 0) return const SizedBox.shrink();
                // In over the first third, out over the rest — a pop, not a fade.
                final opacity = t < .34 ? (t / .34) : ((1 - t) / .66);
                final scale = .86 +
                    .14 *
                        Curves.easeOut.transform(
                          (t / .34).clamp(0.0, 1.0),
                        );
                return Center(
                  child: Opacity(
                    opacity: opacity.clamp(0.0, 1.0),
                    child: Transform.scale(
                      scale: scale,
                      child: PlayPauseFlash(playing: !_playGlyph),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        if (_hudVisible)
          Positioned.fill(
            child: IgnorePointer(
              child: Center(
                child: OrinGlass(
                  tier: OrinGlassTier.md,
                  radius: OrinRadius.md,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: _hudContent(),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _hudContent() {
    final seekTarget = Duration(
      milliseconds: (_seekFraction * widget.duration.inMilliseconds).round(),
    );
    final (asset, value, label) = switch (_mode) {
      _Mode.seek => (OrinIcons.speed, _seekFraction, _clock(seekTarget)),
      _Mode.volume => (
          OrinIcons.audio,
          widget.volume,
          '${(widget.volume * 100).round()}%',
        ),
      _Mode.dim => (
          OrinIcons.moon,
          1 - widget.dim,
          '${((1 - widget.dim) * 100).round()}%',
        ),
      _Mode.undecided => (OrinIcons.sliders, 0.0, ''),
    };

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            OrinIcon(asset, size: 15, color: OrinColor.brand1),
            const SizedBox(width: 8),
            Text(label, style: OrinType.numeric.copyWith(fontSize: 13)),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: 120,
          height: 3,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: value.clamp(0.0, 1.0),
              backgroundColor: OrinColor.fillStrong,
              valueColor: AlwaysStoppedAnimation(OrinColor.brand1),
            ),
          ),
        ),
      ],
    );
  }

  String _clock(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(h > 0 ? 2 : 1, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }
}

/// The disc a click on the picture paints: the play/pause it just applied.
///
/// Public because it is the evidence: a test cannot see a future complete, but
/// it can see this on screen, and "the click did something" is the whole report.
class PlayPauseFlash extends StatelessWidget {
  const PlayPauseFlash({super.key, required this.playing});

  /// The state *after* the click.
  final bool playing;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        // Flat black, like the tap disc and for the same reason: blurring a
        // moving picture under a 52 px shape reads as noise, not as glass.
        color: Colors.black.withValues(alpha: .52),
        shape: BoxShape.circle,
      ),
      child: Center(
        child: OrinIcon(
          playing ? OrinIcons.pause : OrinIcons.play,
          size: 22,
          color: Colors.white.withValues(alpha: .94),
        ),
      ),
    );
  }
}

/// The disc YouTube paints on the half of the picture you double-tapped.
class _TapFlash extends StatelessWidget {
  const _TapFlash({required this.forward, required this.seconds});

  final bool forward;
  final int seconds;

  @override
  Widget build(BuildContext context) {
    // The arrows are drawn, not typed: two chevrons are the only glyph in this
    // app that has to read at 2× and mirror cleanly.
    final Widget chevron = Transform.rotate(
      angle: forward ? 0 : 3.1415926535,
      child: OrinIcon(
        OrinIcons.chevR,
        size: 18,
        color: Colors.white.withValues(alpha: .92),
      ),
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        // A flat black disc, not glass: it sits on top of a video frame, and
        // blurring moving pictures under a 60 px shape reads as noise.
        color: Colors.black.withValues(alpha: .55),
        shape: BoxShape.circle,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [chevron, chevron],
          ),
          const SizedBox(height: 4),
          Text(
            '$seconds seconds',
            style: OrinType.caption.copyWith(
              fontSize: 10.5,
              color: Colors.white.withValues(alpha: .92),
            ),
          ),
        ],
      ),
    );
  }
}
