import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/features/watch/chrome_visibility.dart';

/// The bar's hiding rules. Each clause here was a visible bug at some point, so
/// each gets its own case rather than one "it works" test.
void main() {
  ChromeHold? hold({
    bool playing = true,
    bool buffering = false,
    bool stalled = false,
    bool fullscreen = false,
    bool inUse = false,
  }) =>
      chromeHold(
        playing: playing,
        buffering: buffering,
        stalled: stalled,
        fullscreen: fullscreen,
        inUse: inUse,
      );

  test('a playing, healthy, windowed player may fade', () {
    expect(hold(), isNull);
  });

  test('paused holds the bar', () {
    expect(hold(playing: false), ChromeHold.paused);
  });

  test('paused outranks buffering, so a pause stays a pause', () {
    expect(hold(playing: false, buffering: true), ChromeHold.paused);
  });

  test('buffering holds the bar', () {
    expect(hold(buffering: true), ChromeHold.buffering);
  });

  test('a stall with nothing buffered ahead holds the bar', () {
    expect(hold(stalled: true), ChromeHold.stalled);
  });

  test('stalled but buffering reports buffering first', () {
    expect(hold(buffering: true, stalled: true), ChromeHold.buffering);
  });

  test('fullscreen holds the bar (round 26 rule)', () {
    expect(hold(fullscreen: true), ChromeHold.fullscreen);
  });

  test('a finger on the bar holds it even in fullscreen', () {
    expect(hold(fullscreen: true, inUse: true), ChromeHold.fullscreen);
  });

  test('in use holds the bar when nothing else does', () {
    expect(hold(inUse: true), ChromeHold.inUse);
  });

  test('the idle delay is three seconds', () {
    expect(chromeIdle, const Duration(seconds: 3));
  });

  test('every hold reason is reachable', () {
    final reasons = {
      hold(playing: false),
      hold(buffering: true),
      hold(stalled: true),
      hold(fullscreen: true),
      hold(inUse: true),
    };
    expect(reasons.length, ChromeHold.values.length);
  });
}
