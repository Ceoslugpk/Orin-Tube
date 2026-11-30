/// What a rotation should do to the player.
///
/// The rule the brief asks for — "landscape goes fullscreen unless rotation is
/// locked, portrait comes back" — is three lines with one exception in them,
/// and the exception is the whole point: a fullscreen the *person* asked for
/// must not be cancelled because the phone was turned back upright. So the
/// player remembers how it got into fullscreen, and only rotation undoes
/// rotation.
library;

/// What to do when the window's aspect or the device's orientation changes.
enum RotationAction {
  /// Nothing: the setting locks rotation, or the state already matches.
  none,

  /// The device turned sideways: go fullscreen.
  enterFullscreen,

  /// The device came back upright and *rotation* was what made it fullscreen:
  /// leave fullscreen, so the details and comments come back.
  exitFullscreen,
}

/// [orientation] is the stored `fullscreenOrientation` setting: `auto` (no
/// lock), `landscape` or `portrait` (a lock).
///
/// [byRotation] is true when this page entered fullscreen because the device
/// turned, rather than because the expand button was pressed.
RotationAction rotationAction({
  required bool landscape,
  required String orientation,
  required bool fullscreen,
  required bool byRotation,
}) {
  if (orientation != 'auto') return RotationAction.none;
  if (landscape && !fullscreen) return RotationAction.enterFullscreen;
  if (!landscape && fullscreen && byRotation) {
    return RotationAction.exitFullscreen;
  }
  return RotationAction.none;
}
