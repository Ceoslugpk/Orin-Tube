/// A volume controller that does nothing, on purpose.
///
/// Orin draws its own player chrome and drives volume through libmpv
/// (`PlayerEngine.setVolume`), so it never needed the system mixer. The upstream
/// plugin is a transitive dependency of `media_kit_video` and gets registered at
/// startup regardless of use — and its Linux half aborts the process when the
/// machine has no ALSA mixer. This package keeps the import satisfied and the
/// native code out of the build.
///
/// Every method is a no-op that reports "unknown" rather than throwing, so the
/// unused media_kit material controls still compile and behave.
library;

import 'dart:async';

class VolumeController {
  VolumeController._();

  static final VolumeController _instance = VolumeController._();

  static VolumeController get instance => _instance;

  /// Upstream exposes this as a mutable field; the unused material controls read
  /// it when setting volume. Kept so the signature matches.
  bool showSystemUI = true;

  /// The stub never has a value to report, so listeners get nothing.
  StreamSubscription<double> addListener(
    void Function(double)? onData, {
    bool fetchInitialVolume = true,
    bool showSystemUI = false,
  }) => const Stream<double>.empty().listen(onData);

  Future<void> removeListener() async {}

  Future<double> getVolume() async => 0.0;

  Future<void> setVolume(double volume) async {}

  Future<bool> isMuted() async => false;

  Future<void> setMute(bool mute) async {}
}
