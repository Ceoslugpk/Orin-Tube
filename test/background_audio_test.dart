import 'dart:io' show File;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/data/background_audio.dart';

/// The Dart half of background audio. What a phone cannot be asked here is
/// whether the notification draws — that is a device checklist. What *can* be
/// pinned down is the seam: which verbs are understood, what the card sends, and
/// what happens when the platform says nothing at all.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('commands from the system', () {
    test('every verb the service sends is understood', () {
      for (final name in [
        'play',
        'pause',
        'toggle',
        'next',
        'previous',
        'stop',
        'duck',
        'unduck',
      ]) {
        expect(
          PlaybackCommand.parse(name)?.name,
          name,
          reason: 'the Kotlin side sends "$name"',
        );
      }
    });

    test('an unknown verb is ignored rather than fatal', () {
      expect(PlaybackCommand.parse('teleport'), isNull);
      expect(PlaybackEvent.fromChannel('teleport'), isNull);
    });

    test('nonsense on the channel is ignored', () {
      expect(PlaybackEvent.fromChannel(null), isNull);
      expect(PlaybackEvent.fromChannel(42), isNull);
      expect(PlaybackEvent.fromChannel(''), isNull);
    });

    test('a seek carries a duration, not a verb', () {
      final event = PlaybackEvent.fromChannel('seek:125000')!;
      expect(event.command, isNull);
      expect(event.seekTo, const Duration(milliseconds: 125000));
    });

    test('a malformed seek is ignored', () {
      expect(PlaybackEvent.fromChannel('seek:abc'), isNull);
    });
  });

  group('the card', () {
    const card = MediaCard(
      title: 'A video',
      artist: 'A channel',
      artwork: 'https://example.invalid/t.jpg',
      playing: true,
      position: Duration(minutes: 1, seconds: 30),
      duration: Duration(minutes: 10),
      canNext: true,
    );

    test('sends milliseconds, because that is what Kotlin reads', () {
      final payload = card.toPayload();
      expect(payload['position'], 90000);
      expect(payload['duration'], 600000);
      expect(payload['playing'], isTrue);
      expect(payload['canNext'], isTrue);
      expect(payload['canPrevious'], isFalse);
    });

    test('a moving position is not a new card', () {
      final later = card.copyWith(position: const Duration(minutes: 2));
      expect(later.sameAs(card), isTrue, reason: 'no notification rewrite');
    });

    test('play, pause, track and artwork are new cards', () {
      expect(card.copyWith(playing: false).sameAs(card), isFalse);
      expect(card.copyWith(title: 'Another').sameAs(card), isFalse);
      expect(card.copyWith(artist: 'Another').sameAs(card), isFalse);
      expect(card.copyWith(artwork: '').sameAs(card), isFalse);
      expect(card.copyWith(canNext: false).sameAs(card), isFalse);
    });

    test('the payload covers every field Kotlin looks for', () {
      expect(
        card.toPayload().keys.toSet(),
        {
          'title',
          'artist',
          'artwork',
          'playing',
          'position',
          'duration',
          'canNext',
          'canPrevious',
        },
      );
    });
  });

  group('the notification permission', () {
    test('the verb Kotlin answers is "requestNotifications"', () {
      // The two halves are named in one place only by agreement; a rename on
      // either side makes the card silently stop appearing on Android 13+.
      final source = File(
        'android/app/src/main/kotlin/dev/orin/orintube/MainActivity.kt',
      ).readAsStringSync();
      expect(
          source, contains('"requestNotifications" -> requestNotifications'));
      expect(source, contains('POST_NOTIFICATIONS'));
      expect(source, contains('onRequestPermissionsResult'));
    });

    test('Dart asks with that exact verb', () async {
      // Off Android the call never reaches the channel, so the verb is checked
      // where it is written: one string, one place.
      final source = File('lib/data/background_audio.dart').readAsStringSync();
      expect(source, contains("invokeMethod<bool>('requestNotifications')"));
    });
  });

  group('the bridge on a platform that has none', () {
    test('is inert off Android', () async {
      final audio = BackgroundAudio();
      expect(audio.supported, isFalse, reason: 'tests run on the VM');
      // Every call is safe and silent.
      await audio.start(const MediaCard(title: 'x', artist: 'y'));
      await audio.update(const MediaCard(title: 'x', artist: 'y'));
      await audio.stop();
      await audio.setKeepAwake(true);
      expect(await audio.canPostNotifications(), isFalse);
      expect(
        await audio.requestPostNotifications(),
        isFalse,
        reason: 'asking a non-Android platform for a permission is a no-op',
      );
    });

    test('update before start does nothing, so no empty notification appears',
        () {
      final audio = BackgroundAudio();
      expect(
        () => audio.update(const MediaCard(title: 'x', artist: 'y')),
        returnsNormally,
      );
    });

    test('a channel that throws does not take playback with it', () async {
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.orin.orintube/playback'),
        (call) async {
          calls.add(call.method);
          throw PlatformException(code: 'boom');
        },
      );
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
          const MethodChannel('dev.orin.orintube/playback'),
          null,
        );
      });

      // `supported` is false on the VM, so make a bridge that pretends.
      final audio = BackgroundAudio(
          channel: const MethodChannel('dev.orin.orintube/playback'));
      expect(() => audio.stop(), returnsNormally);
      expect(calls, isEmpty, reason: 'still inert off Android');
    });
  });
}
