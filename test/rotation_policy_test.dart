import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/features/watch/rotation_policy.dart';

/// Turning the phone: when the player follows, and when it refuses to.
void main() {
  RotationAction act({
    bool landscape = false,
    String orientation = 'auto',
    bool fullscreen = false,
    bool byRotation = false,
  }) => rotationAction(
    landscape: landscape,
    orientation: orientation,
    fullscreen: fullscreen,
    byRotation: byRotation,
  );

  test('turning sideways goes fullscreen', () {
    expect(act(landscape: true), RotationAction.enterFullscreen);
  });

  test('already fullscreen sideways is a no-op', () {
    expect(act(landscape: true, fullscreen: true), RotationAction.none);
  });

  test('turning upright undoes a rotation fullscreen', () {
    expect(
      act(fullscreen: true, byRotation: true),
      RotationAction.exitFullscreen,
    );
  });

  test('turning upright leaves an asked-for fullscreen alone', () {
    expect(act(fullscreen: true, byRotation: false), RotationAction.none);
  });

  test('a portrait lock ignores the rotation', () {
    expect(
      act(landscape: true, orientation: 'portrait'),
      RotationAction.none,
      reason: 'rotation is locked: the setting wins',
    );
    expect(
      act(fullscreen: true, byRotation: true, orientation: 'portrait'),
      RotationAction.none,
    );
  });

  test('a landscape lock ignores the rotation too', () {
    expect(act(orientation: 'landscape'), RotationAction.none);
    expect(
      act(landscape: true, orientation: 'landscape', fullscreen: true),
      RotationAction.none,
    );
  });

  test('upright, windowed, nothing to do', () {
    expect(act(), RotationAction.none);
  });

  test('every action is reachable', () {
    final seen = {
      act(),
      act(landscape: true),
      act(fullscreen: true, byRotation: true),
    };
    expect(seen.length, RotationAction.values.length);
  });
}
