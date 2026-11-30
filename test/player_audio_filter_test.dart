import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/data/player_engine.dart';

/// The audio-filter bug, as a test.
///
/// `0.1.0+29` shipped a player that was unusable on a phone: every video opened
/// showed "Cannot play this video / audio: Option af: dynaudnorm doesn't exist",
/// the picture never came up, and the one button on the card — "Try another
/// client" — retried the same thing and produced the same card.
///
/// Three things were wrong and each is pinned here: the filter was requested on
/// a platform that has no audio filters, mpv's complaint was treated as a
/// playback failure, and the error card had no way out other than leaving.
void main() {
  group('mpv lines that are not playback failures', () {
    test('the exact message from the phone', () {
      // Verbatim from the screenshot, including the track label the engine
      // prepends.
      expect(
        isHarmlessPlayerError("audio: Option af: dynaudnorm doesn't exist."),
        isTrue,
      );
    });

    test('the same complaint in its other wordings', () {
      for (final message in [
        "Option af: dynaudnorm doesn't exist.",
        "Option af: something does not exist.",
        "audio filter 'dynaudnorm' not found",
        'unknown filter dynaudnorm',
        'no such filter',
        "dynaudnorm doesn't exist",
        "dynaudnorm does not exist",
      ]) {
        expect(
          isHarmlessPlayerError(message),
          isTrue,
          reason: 'should be ignored: $message',
        );
      }
    });

    test('a real failure is still a failure', () {
      // The classifier must not become a blanket "ignore everything", or the
      // bot wall and a dead URL would both become silent black rectangles.
      for (final message in [
        'video: Failed to open https://rr1.googlevideo.com/videoplayback',
        'audio: HTTP error 403 Forbidden',
        'video: Sign in to confirm you are not a bot',
        'video: could not open codec',
        'Failed to recognize file format.',
      ]) {
        expect(
          isHarmlessPlayerError(message),
          isFalse,
          reason: 'should stay fatal: $message',
        );
      }
    });
  });

  group('where levelling is asked for', () {
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('not on a phone: the bundled libmpv has no filters', () {
      for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
        debugDefaultTargetPlatformOverride = platform;
        expect(
          audioLevelingAvailable,
          isFalse,
          reason: '$platform must not be asked for af=dynaudnorm',
        );
      }
    });

    test('on desktop, where libmpv has them', () {
      for (final platform in [
        TargetPlatform.linux,
        TargetPlatform.macOS,
        TargetPlatform.windows,
      ]) {
        debugDefaultTargetPlatformOverride = platform;
        expect(audioLevelingAvailable, isTrue, reason: '$platform');
      }
    });
  });
}
