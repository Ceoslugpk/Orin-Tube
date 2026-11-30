import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:orintube/data/feed_preview.dart';
import 'package:orintube/data/player_engine.dart';

/// Feed previews are a download for a card you may only be passing over, so the
/// rule for starting one is the whole feature. Every clause gets a test.
void main() {
  PreviewBlock? block({
    bool enabled = true,
    bool hovering = true,
    bool dwelling = true,
    bool isLive = false,
    bool somethingPlaying = false,
    bool reducedMotion = false,
  }) =>
      previewBlock(
        enabled: enabled,
        hovering: hovering,
        dwelling: dwelling,
        isLive: isLive,
        somethingPlaying: somethingPlaying,
        reducedMotion: reducedMotion,
      );

  group('when a preview may play', () {
    test('the happy path: on, pointed at, waited, nothing else playing', () {
      expect(block(), isNull);
    });

    test('off by default means the setting decides, and it is off', () {
      expect(block(enabled: false), PreviewBlock.disabled);
    });

    test('a pointer passing over is not a pointer resting on', () {
      expect(block(dwelling: false), PreviewBlock.dwelling);
    });

    test('hovering something else is idle', () {
      expect(block(hovering: false), PreviewBlock.idle);
    });

    test('live streams are skipped: an expensive manifest, no end', () {
      expect(block(isLive: true), PreviewBlock.live);
    });

    test('nothing previews over a video that is already playing', () {
      expect(block(somethingPlaying: true), PreviewBlock.busy);
    });

    test('reduced motion wins before anything is downloaded', () {
      expect(block(reducedMotion: true), PreviewBlock.reducedMotion);
    });
  });

  group('the order of the excuses', () {
    // The order matters because the UI starts a timer on `dwelling` and nothing
    // on anything else: an excuse that comes first avoids a timer entirely.
    test('disabled is reported before anything else', () {
      expect(
        block(
          enabled: false,
          hovering: false,
          dwelling: false,
          isLive: true,
          somethingPlaying: true,
          reducedMotion: true,
        ),
        PreviewBlock.disabled,
      );
    });

    test('reduced motion beats hover and dwell', () {
      expect(
        block(reducedMotion: true, hovering: false, dwelling: false),
        PreviewBlock.reducedMotion,
      );
    });

    test('idle beats live and busy', () {
      expect(
        block(hovering: false, isLive: true, somethingPlaying: true),
        PreviewBlock.idle,
      );
    });

    test('a live stream under the pointer is not "busy"', () {
      expect(block(isLive: true, somethingPlaying: true), PreviewBlock.live);
    });

    test(
        'dwelling is the last excuse, because it is the only one that '
        'resolves itself', () {
      expect(block(dwelling: false), PreviewBlock.dwelling);
    });
  });

  group('the controller', () {
    test('opens one card, closes it, and never two at once', () async {
      final opened = <String>[];
      final engine = PlayerEngine();
      final controller = FeedPreviewController(
        engineFactory: () => engine,
        resolve: (id) async => _info(id),
        open: (e, info) async => opened.add(info.videoId),
      );
      addTearDown(controller.dispose);

      await controller.open('A');
      expect(opened, ['A']);
      expect(controller.isActive, isTrue);
      expect(controller.videoId, 'A');

      await controller.open('B');
      expect(opened, ['A', 'B']);
      expect(controller.videoId, 'B', reason: 'the newest hover wins');

      await controller.close();
      expect(controller.isActive, isFalse);
    });

    test('a failure drops back to idle instead of leaving a dead card',
        () async {
      final controller = FeedPreviewController(
        engineFactory: PlayerEngine.new,
        resolve: (id) async => throw StateError('no streams'),
        open: (e, info) async {},
      );
      addTearDown(controller.dispose);

      await controller.open('A');
      expect(controller.isActive, isFalse);
    });

    test('closing an already-closed controller is free', () async {
      final controller = FeedPreviewController(
        engineFactory: PlayerEngine.new,
        resolve: (id) async => _info(id),
        open: (e, info) async {},
      );
      addTearDown(controller.dispose);
      await controller.close();
      expect(controller.isActive, isFalse);
    });

    test('the dwell is long enough to cross a grid, short enough to feel quick',
        () {
      expect(feedPreviewDwell.inMilliseconds, greaterThanOrEqualTo(400));
      expect(feedPreviewDwell.inMilliseconds, lessThanOrEqualTo(900));
    });
  });
}

core.StreamInfo _info(String id) => core.StreamInfo(
      videoId: id,
      title: 'Video $id',
      author: 'Channel',
      channelId: 'UCchannel000000000000000',
      durationSeconds: 60,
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
    );
