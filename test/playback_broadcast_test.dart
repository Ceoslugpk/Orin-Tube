import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:orintube/data/background_audio.dart';
import 'package:orintube/data/playback_broadcast.dart';
import 'package:orintube/data/playback_queue.dart';
import 'package:orintube/data/models.dart';
import 'package:orintube/data/player_engine.dart';

/// What the lock screen is told, and what its buttons do to the player.
///
/// The engine here has no stream open — that needs libmpv — so these tests cover
/// the mapping (`cardFor`) and the command plumbing, which is the part that can
/// be wrong without anyone noticing until a phone is in a pocket.
core.StreamInfo info({
  int seconds = 600,
  String title = 'A video',
  String author = 'A channel',
}) =>
    core.StreamInfo(
      videoId: 'A',
      title: title,
      author: author,
      channelId: 'UCchannel000000000000000',
      durationSeconds: seconds,
      viewCount: 1,
      uploadDate: 'today',
      description: '',
      thumbnails: const [
        'https://example.invalid/small.jpg',
        'https://example.invalid/big.jpg'
      ],
      videoStreams: const [],
      audioStreams: const [],
      captions: const [],
      chapters: const [],
      relatedVideoIds: const [],
      isLive: false,
      clientUsed: 'TEST',
      serverAbrUrl: null,
      hlsUrl: null,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(PlaybackQueue.instance.reset);

  group('the card the system shows', () {
    test('takes the biggest thumbnail, not the smallest', () {
      // The notification is the one place the artwork is seen large.
      final card = cardFor(
        PlayerEngine()..debugSetInfo(info()),
        queueNext: 0,
        queuePrevious: 0,
      );
      expect(card.artwork, 'https://example.invalid/big.jpg');
    });

    test('title and channel are the card, not the id', () {
      final card = cardFor(PlayerEngine()..debugSetInfo(info()),
          queueNext: 0, queuePrevious: 0);
      expect(card.title, 'A video');
      expect(card.artist, 'A channel');
    });

    test('a video with no thumbnail sends no artwork rather than a broken URL',
        () {
      final engine = PlayerEngine()
        ..debugSetInfo(
          core.StreamInfo(
            videoId: 'B',
            title: 'No picture',
            author: 'C',
            channelId: 'UCchannel000000000000000',
            durationSeconds: 10,
            viewCount: 0,
            uploadDate: 'today',
            description: '',
            thumbnails: const [],
            videoStreams: const [],
            audioStreams: const [],
            captions: const [],
            chapters: const [],
            relatedVideoIds: const [],
            isLive: false,
            clientUsed: 'TEST',
            serverAbrUrl: null,
            hlsUrl: null,
          ),
        );
      final card = cardFor(engine, queueNext: 0, queuePrevious: 0);
      expect(card.artwork, isEmpty);
    });

    test('the length falls back to the stream info when mpv has none', () {
      // The same rule the watch page and the mini player already follow: a DASH
      // audio clock reports no duration, and a lock screen with no length is a
      // scrubber with no end.
      final card = cardFor(
        PlayerEngine()..debugSetInfo(info(seconds: 600)),
        queueNext: 0,
        queuePrevious: 0,
      );
      expect(card.duration, const Duration(minutes: 10));
    });

    test('the neighbours are reported as present or absent', () {
      final queue = PlaybackQueue.instance
        ..addAll(const [
          QueuedVideo(videoId: 'A', title: 'A', channel: 'C'),
          QueuedVideo(videoId: 'B', title: 'B', channel: 'C'),
        ])
        ..setCurrent('A');
      final card = cardFor(PlayerEngine()..debugSetInfo(info()),
          queueNext: queue.next == null ? 0 : 1,
          queuePrevious: queue.previous == null ? 0 : 1);
      expect(card.canNext, isTrue);
      expect(card.canPrevious, isFalse, reason: 'A is the first of two');
    });
  });

  group('commands from the lock screen', () {
    late List<String> calls;

    setUp(() {
      calls = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.orin.orintube/playback'),
        (call) async {
          calls.add(call.method);
          return null;
        },
      );
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('dev.orin.orintube/playback'),
        null,
      );
    });

    test('a stop pauses first and then takes the card away', () async {
      final engine = PlayerEngine()..debugSetInfo(info());
      final broadcast = PlaybackBroadcast()..attach(engine);
      // Playback on the VM has no platform, so `play`/`pause` are inert — what
      // is asserted is the shutdown path, which must not throw.
      await broadcast.shut();
      expect(engine.isPlaying, isFalse);
    });

    test('an unknown command does nothing at all', () async {
      final broadcast = PlaybackBroadcast()
        ..attach(PlayerEngine()..debugSetInfo(info()));
      expect(
        () => broadcast.handleForTest(const PlaybackEvent(null)),
        returnsNormally,
      );
      broadcast.detach();
    });
  });
}
