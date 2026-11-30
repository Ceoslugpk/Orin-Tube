import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../design/orin_glass.dart';
import '../../design/orin_icon.dart';
import '../../design/orin_icons.dart';
import '../../design/tokens.dart';
import 'gesture_policy.dart';

/// The gesture layer that sits over the video.
///
/// The grammar, which is the one every phone player uses, decided by the first
/// few pixels of the gesture:
///
/// * **tap** → show or hide the chrome,
/// * **double tap** on either side → seek ±10 s, and repeated taps on the same
///   side accumulate (10, 20, 30…) with a ripple that says how far the run has
///   got. The centre fifth of the picture is left alone: it is where the
///   controls live, and jumping the video every time someone reaches for them
///   is the classic complaint about this gesture. The arithmetic lives in
///   `gesture_policy.dart` so the numbers can be tested without a widget.
/// * **drag sideways** → scrub with a preview clock; the seek is committed on
///   release so a wobbly thumb does not thrash the engine. Sliding up while
///   dragging drops to a quarter speed for a fine adjustment.
/// * **drag vertically in the middle** → the fullscreen swipe: up enters, down
///   leaves (or collapses a windowed player into the mini player).
/// * **drag vertically at either edge** (outer 12 %) → dim on the left, volume
///   on the right. Kept from the previous build because a phone with no
///   hardware key needs a way to change brightness, and moved to the edges so
///   it no longer fights the fullscreen swipe for the same pixels.
/// * **pinch** → zoom to fill, or pinch back to fit. Two states, not a dial.
/// * **hold** → play at 2× until release, then back to whatever rate the user
///   had chosen.
///
/// Every decision the layer makes about a *number* (how far a double tap jumps,
/// what a swipe means, when a scrub turns fine) comes from [gesture_policy] —
/// this file only recognises gestures and draws their feedback.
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
    this.enabled = true,
    this.fullscreen = false,
    this.seekStep = const Duration(seconds: 10),
    this.doubleTapSeek = true,
    this.holdToSpeedUp = true,
    this.onHoldSpeed,
    this.onSwipe,
    this.onZoom,
    this.singleTapCentre = .2,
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
  final bool enabled;

  /// Whether up/down means "leave fullscreen" or "enter it". The layer asks so
  /// the same swipe can mean three things without guessing from the layout.
  final bool fullscreen;

  /// How far one double tap jumps, and whether it jumps at all.
  final Duration seekStep;
  final bool doubleTapSeek;

  /// Hold on the picture to play at 2x. [onHoldSpeed] receives `true` on press
  /// and `false` on release, so the engine can restore whatever rate the user
  /// had chosen rather than assuming 1x.
  final bool holdToSpeedUp;
  final ValueChanged<bool>? onHoldSpeed;

  /// A vertical swipe in the middle of the picture, resolved by
  /// [resolveSwipe]. Null on a desktop, where the mouse does not swipe.
  final ValueChanged<SwipeIntent>? onSwipe;

  /// A pinch that crossed one of the two thresholds, resolved by
  /// [resolvePinch].
  final ValueChanged<ZoomIntent>? onZoom;

  /// Width of the dead centre zone where a tap toggles the chrome instead of
  /// seeking, as a fraction of the picture's width.
  final double singleTapCentre;

  @override
  State<PlayerGestureLayer> createState() => _PlayerGestureLayerState();
}

enum _Mode {
  undecided,
  seek,
  volume,
  dim,
  fullscreen,
  pinch,
}

class _PlayerGestureLayerState extends State<PlayerGestureLayer>
    with SingleTickerProviderStateMixin {
  _Mode _mode = _Mode.undecided;
  Offset _start = Offset.zero;
  double _startVolume = 1;
  double _startDim = 0;
  Duration _startPosition = Duration.zero;
  Duration _seekTarget = Duration.zero;
  double _dx = 0;
  double _dy = 0;
  double _pinch = 1;
  bool _hudVisible = false;

  /// Zero-based clock for the double-tap accumulator: `Stopwatch` because the
  /// run has to expire seven hundred milliseconds after the *last* tap, and
  /// `DateTime.now()` comparisons in a widget are a bug waiting for a system
  /// clock change.
  final Stopwatch _ticks = Stopwatch()..start();
  final SeekAccumulator _accumulator = SeekAccumulator();
  SeekTap? _bubble;
  int _bubbleSerial = 0;
  Timer? _bubbleTimer;

  late final AnimationController _ripple = AnimationController(
    vsync: this,
    duration: seekTapWindow,
  );

  /// The gesture is ignored when the drag starts on a control — the chrome is
  /// painted above this layer, but the transparent parts of it still forward
  /// hits, so we only claim a drag after a few pixels of movement.
  static const _slop = 12.0;

  /// How much of the picture's width the edge gestures own.
  static const _edge = .12;

  @override
  void dispose() {
    _bubbleTimer?.cancel();
    _ripple.dispose();
    _ticks.stop();
    super.dispose();
  }

  void _onScaleStart(ScaleStartDetails d, Size size) {
    _start = d.localFocalPoint;
    _startPosition = widget.position;
    _startVolume = widget.volume;
    _startDim = widget.dim;
    _dx = 0;
    _dy = 0;
    _pinch = 1;
    _mode = d.pointerCount >= 2 ? _Mode.pinch : _Mode.undecided;
  }

  void _onScaleUpdate(ScaleUpdateDetails d, Size size) {
    // A second finger arriving mid-drag turns the gesture into a pinch, even if
    // the first finger had already started scrubbing.
    if (d.pointerCount >= 2) {
      _mode = _Mode.pinch;
      _pinch = d.scale;
      if (!_hudVisible) setState(() => _hudVisible = true);
      return;
    }
    if (_mode == _Mode.pinch) return;

    _dx += d.focalPointDelta.dx;
    _dy += d.focalPointDelta.dy;

    if (_mode == _Mode.undecided) {
      if (Offset(_dx, _dy).distance < _slop) return;
      _mode = _decideMode(size);
      setState(() => _hudVisible = true);
    }

    switch (_mode) {
      case _Mode.seek:
        _seekTarget = scrubTarget(
          start: _startPosition,
          dx: _dx,
          dy: _dy,
          barWidth: size.width,
          total: widget.duration,
        );
        setState(() {});
      case _Mode.volume:
        final next = (_startVolume - _dy / (size.height * .8)).clamp(0.0, 1.0);
        widget.onVolume(next);
        setState(() {});
      case _Mode.dim:
        final next = (_startDim + _dy / (size.height * .8)).clamp(0.0, 1.0);
        widget.onDim(next);
        setState(() {});
      case _Mode.fullscreen:
      case _Mode.pinch:
      case _Mode.undecided:
        setState(() {});
    }
  }

  _Mode _decideMode(Size size) {
    final horizontal = _dx.abs() > _dy.abs() * 1.4;
    if (horizontal) return _Mode.seek;
    if (widget.onSwipe == null) {
      // No fullscreen swipe on this platform: keep the old edge grammar.
      return _start.dx < size.width / 2 ? _Mode.dim : _Mode.volume;
    }
    if (_start.dx < size.width * _edge) return _Mode.dim;
    if (_start.dx > size.width * (1 - _edge)) return _Mode.volume;
    return _Mode.fullscreen;
  }

  void _onScaleEnd(ScaleEndDetails d, Size size) {
    switch (_mode) {
      case _Mode.seek:
        if (widget.duration > Duration.zero) widget.onSeek(_seekTarget);
      case _Mode.fullscreen:
        final intent = resolveSwipe(
          Offset(_dx, _dy),
          fullscreen: widget.fullscreen,
          velocity: d.velocity.pixelsPerSecond,
        );
        if (intent != SwipeIntent.none) widget.onSwipe?.call(intent);
      case _Mode.pinch:
        final intent = resolvePinch(_pinch);
        if (intent != ZoomIntent.none) widget.onZoom?.call(intent);
      case _Mode.volume:
      case _Mode.dim:
      case _Mode.undecided:
        break;
    }
    setState(() {
      _mode = _Mode.undecided;
      _hudVisible = false;
      _dx = 0;
      _dy = 0;
      _pinch = 1;
    });
  }

  Size get _size {
    final box = context.findRenderObject();
    return box is RenderBox && box.hasSize ? box.size : Size.zero;
  }

  /// A double tap: seek one step, or one step more if the run is still going.
  void _onDoubleTap(TapDownDetails d) {
    if (!widget.doubleTapSeek) return;
    final size = _size;
    final half =
        seekHalfFor(d.localPosition, size, centre: widget.singleTapCentre);
    // The dead centre is the controls' own tap target; a double tap there is
    // someone trying to reveal the chrome twice, not a seek.
    if (half == null) return;

    final tap = _accumulator.tap(forward: half, now: _ticks.elapsed);
    // One step per tap, always. The running total in [tap] is for the bubble:
    // applying it would seek 10, then 20, then 30 seconds — 60 s after three
    // taps instead of 30.
    final target = half
        ? widget.position + widget.seekStep
        : widget.position - widget.seekStep;
    widget.onSeek(
      Duration(
        milliseconds: target.inMilliseconds.clamp(
          0,
          math.max(0, widget.duration.inMilliseconds),
        ),
      ),
    );

    // Feedback: a ripple on the tapped half that carries the running total.
    _bubbleTimer?.cancel();
    setState(() {
      _bubble = tap;
      _bubbleSerial++;
    });
    _ripple.forward(from: 0);
    _bubbleTimer = Timer(seekTapWindow, () {
      if (!mounted) return;
      setState(() => _bubble = null);
      _accumulator.reset();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;

    // The Stack takes its size from the video surface (the child), and the
    // gesture layer + HUD sit on top of it. Sizing from the parent would be
    // wrong: the surface is the first child of a Column and therefore gets an
    // unbounded height proposal.
    return Stack(
      children: [
        widget.child,
        // dim is painted under the chrome, over the picture
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedOpacity(
              duration: OrinMotion.fast,
              opacity: widget.dim * .82,
              child: const ColoredBox(color: Colors.black),
            ),
          ),
        ),
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: widget.onTap,
            onDoubleTapDown: _onDoubleTap,
            onDoubleTap: () {},
            onLongPressStart: widget.holdToSpeedUp && widget.onHoldSpeed != null
                ? (_) => widget.onHoldSpeed!(true)
                : null,
            onLongPressEnd: widget.holdToSpeedUp && widget.onHoldSpeed != null
                ? (_) => widget.onHoldSpeed!(false)
                : null,
            // One recogniser for drags and pinches: `onScaleUpdate` reports a
            // single-finger drag as a focal-point delta, so the old pan
            // handlers folded into these three callbacks and the two gestures
            // can no longer fight over the same pointer.
            onScaleStart: (d) => _onScaleStart(d, _size),
            onScaleUpdate: (d) => _onScaleUpdate(d, _size),
            onScaleEnd: (d) => _onScaleEnd(d, _size),
            child: const SizedBox.expand(),
          ),
        ),
        if (_bubble != null)
          Positioned.fill(
            child: IgnorePointer(
              child: _SeekRipple(
                key: ValueKey(_bubbleSerial),
                tap: _bubble!,
                animation: _ripple,
              ),
            ),
          ),
        if (_hudVisible && _mode != _Mode.pinch)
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
        if (_hudVisible && _mode == _Mode.pinch)
          Positioned.fill(
            child: IgnorePointer(
              child: Center(child: _pinchHint()),
            ),
          ),
      ],
    );
  }

  /// The pinch's own feedback: the two words the gesture can end on.
  ///
  /// A pinch has no number to show — it is not a setting, it is a destination —
  /// so the hint names the destination and fills as the fingers approach it.
  Widget _pinchHint() {
    final fill = pinchProgress(_pinch) >= 1;
    return OrinGlass(
      tier: OrinGlassTier.md,
      radius: OrinRadius.md,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          OrinIcon(
            fill ? OrinIcons.expand : OrinIcons.fullscreen,
            size: 15,
            color: OrinColor.brand1,
          ),
          const SizedBox(width: 8),
          Text(
            fill ? 'Fill the screen' : 'Fit the screen',
            style: OrinType.caption.copyWith(color: OrinColor.ink2),
          ),
        ],
      ),
    );
  }

  Widget _hudContent() {
    final (asset, value, label) = switch (_mode) {
      _Mode.seek => (
          isFineScrub(_dy) ? OrinIcons.sliders : OrinIcons.speed,
          _fractionOf(_seekTarget),
          _clock(_seekTarget),
        ),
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
      _Mode.fullscreen => (
          _dy < 0 ? OrinIcons.expand : OrinIcons.fullscreen,
          1.0,
          widget.fullscreen ? 'Swipe down to leave' : 'Swipe up for fullscreen',
        ),
      _Mode.undecided => (OrinIcons.sliders, 0.0, ''),
      _Mode.pinch => (OrinIcons.expand, 0.0, ''),
    };

    // The fine scrub says so: the same thumb travel moving a quarter as far
    // looks broken unless the bar admits what it is doing.
    final fine = _mode == _Mode.seek && isFineScrub(_dy);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            OrinIcon(asset, size: 15, color: OrinColor.brand1),
            const SizedBox(width: 8),
            Text(label, style: OrinType.numeric.copyWith(fontSize: 13)),
            if (fine) ...[
              const SizedBox(width: 8),
              Text(
                'fine',
                style: OrinType.caption.copyWith(color: OrinColor.brand2),
              ),
            ],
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

  double _fractionOf(Duration d) {
    final total = widget.duration.inMilliseconds;
    if (total <= 0) return 0;
    return (d.inMilliseconds / total).clamp(0.0, 1.0);
  }

  String _clock(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(h > 0 ? 2 : 1, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }
}

/// The answer to a double tap: a ring that expands from the tapped half and a
/// label carrying the run's total.
///
/// Both fade on the same clock as the accumulator's window, so the moment the
/// bubble disappears is the moment another tap stops meaning "and another ten".
class _SeekRipple extends StatelessWidget {
  const _SeekRipple({super.key, required this.tap, required this.animation});

  final SeekTap tap;
  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final t = animation.value;
        final opacity = t < .7 ? 1.0 : (1 - (t - .7) / .3).clamp(0.0, 1.0);
        final ringScale = .55 + .75 * Curves.easeOut.transform(t);
        final alignment =
            tap.forward ? Alignment.centerRight : Alignment.centerLeft;
        return Align(
          alignment: alignment,
          child: FractionallySizedBox(
            widthFactor: .5,
            child: Center(
              child: Opacity(
                opacity: opacity,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 96,
                      height: 96,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Transform.scale(
                            scale: ringScale,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white.withValues(
                                  alpha: .10 * (1 - t),
                                ),
                              ),
                              child: const SizedBox.expand(),
                            ),
                          ),
                          OrinIcon(
                            tap.forward ? OrinIcons.fwd10 : OrinIcons.rew10,
                            size: 26,
                            color: Colors.white.withValues(alpha: .92),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      seekLabel(tap),
                      style: OrinType.numeric.copyWith(
                        fontSize: 13,
                        color: Colors.white.withValues(alpha: .92),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
