import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:orintube/data/orin_api.dart';

/// Choosing which track to hand to libmpv.
///
/// This is the difference between a picture and a black rectangle: the highest
/// quality in the response is often AV1 at 4K, which plenty of phones cannot
/// decode in hardware. The rule under test is "best height, but only among
/// codecs that are actually supported".
void main() {
  core.StreamFormat video({
    required int itag,
    required String height,
    required String codecs,
    String mime = 'video/mp4; codecs="x"',
    int bitrate = 1000000,
  }) =>
      core.StreamFormat(
        itag: itag,
        url: 'https://example.invalid/$itag',
        mimeType: mime,
        qualityLabel: height,
        codecs: codecs,
        bitrate: bitrate,
        isVideo: true,
        isAudio: false,
      );

  core.StreamFormat audio({
    required int itag,
    required String codecs,
    required String mime,
    required int bitrate,
  }) =>
      core.StreamFormat(
        itag: itag,
        url: 'https://example.invalid/$itag',
        mimeType: mime,
        codecs: codecs,
        bitrate: bitrate,
        audioQuality: 'AUDIO_QUALITY_MEDIUM',
        isVideo: false,
        isAudio: true,
      );

  core.StreamInfo info({
    List<core.StreamFormat> videos = const <core.StreamFormat>[],
    List<core.StreamFormat> audios = const <core.StreamFormat>[],
    String? hls,
  }) =>
      core.StreamInfo(
        videoId: 'TESTVIDEO01',
        title: 'Test',
        author: 'Channel',
        channelId: 'UCtest',
        durationSeconds: 200,
        viewCount: 10,
        uploadDate: '2026-01-01',
        description: '',
        thumbnails: const <String>[],
        videoStreams: videos,
        audioStreams: audios,
        captions: const <core.Caption>[],
        chapters: const <core.Chapter>[],
        relatedVideoIds: const <String>[],
        isLive: false,
        clientUsed: 'ANDROID_VR',
        serverAbrUrl: null,
        hlsUrl: hls,
      );

  final api = OrinApi(downloadRoot: null);

  test('AV1 never wins a tie at the same height', () {
    final stream = info(
      videos: <core.StreamFormat>[
        video(itag: 399, height: '1080p', codecs: 'av01.0.08M.08'),
        video(itag: 248, height: '1080p', codecs: 'vp9'),
      ],
    );
    expect(api.pickVideo(stream, 1080)!.itag, 248);
  });

  test('height beats codec — 1080p VP9 over 360p H.264', () {
    final stream = info(
      videos: <core.StreamFormat>[
        video(itag: 248, height: '1080p', codecs: 'vp9'),
        video(itag: 18, height: '360p', codecs: 'avc1.42001E'),
      ],
    );
    expect(api.pickVideo(stream, 1080)!.itag, 248);
  });

  test('the quality cap is honoured', () {
    final stream = info(
      videos: <core.StreamFormat>[
        video(itag: 313, height: '2160p', codecs: 'vp9'),
        video(itag: 248, height: '1080p', codecs: 'vp9'),
        video(itag: 247, height: '720p', codecs: 'vp9'),
      ],
    );
    expect(api.pickVideo(stream, 1080)!.itag, 248);
    expect(api.pickVideo(stream, 720)!.itag, 247);
    // 0 means "no cap", which is the only way 4K is ever chosen.
    expect(api.pickVideo(stream, 0)!.itag, 313);
  });

  test('H.264 breaks ties at equal height', () {
    final stream = info(
      videos: <core.StreamFormat>[
        video(itag: 248, height: '1080p', codecs: 'vp9', bitrate: 4000000),
        video(
          itag: 137,
          height: '1080p',
          codecs: 'avc1.640028',
          bitrate: 3000000,
        ),
      ],
    );
    expect(api.pickVideo(stream, 1080)!.itag, 137);
  });

  test('an AV1-only response still plays — slowly is better than never', () {
    final stream = info(
      videos: <core.StreamFormat>[
        video(itag: 399, height: '1080p', codecs: 'av01.0.08M.08'),
      ],
    );
    expect(api.pickVideo(stream, 1080)!.itag, 399);
  });

  group('codec preference', () {
    core.StreamInfo mixed() => info(
          videos: <core.StreamFormat>[
            video(itag: 399, height: '1080p', codecs: 'av01.0.08M.08'),
            video(itag: 248, height: '1080p', codecs: 'vp9'),
            video(itag: 137, height: '1080p', codecs: 'avc1.640028'),
            video(itag: 313, height: '2160p', codecs: 'vp9'),
          ],
        );

    test('auto keeps the existing rule', () {
      expect(api.pickVideo(mixed(), 1080)!.itag, 137);
    });

    test('H.264 wins when asked for', () {
      expect(api.pickVideo(mixed(), 1080, codec: 'h264')!.itag, 137);
    });

    test('VP9 wins when asked for, and still takes the best height', () {
      expect(api.pickVideo(mixed(), 2160, codec: 'vp9')!.itag, 313);
      expect(api.pickVideo(mixed(), 1080, codec: 'vp9')!.itag, 248);
    });

    test('AV1 wins when asked for', () {
      expect(api.pickVideo(mixed(), 1080, codec: 'av1')!.itag, 399);
    });

    test('a preference the video does not carry falls back to auto', () {
      final h264Only = info(
        videos: <core.StreamFormat>[
          video(itag: 137, height: '1080p', codecs: 'avc1.640028'),
        ],
      );
      // Asking for AV1 on an H.264-only response must still play something.
      expect(api.pickVideo(h264Only, 1080, codec: 'av1')!.itag, 137);
    });

    test(
        'a thumbnail-sized track of the wanted codec is not a reason to lose 4K',
        () {
      final tinyAv1 = info(
        videos: <core.StreamFormat>[
          video(itag: 394, height: '144p', codecs: 'av01.0.00M.08'),
          video(itag: 313, height: '2160p', codecs: 'vp9'),
        ],
      );
      expect(api.pickVideo(tinyAv1, 2160, codec: 'av1')!.itag, 313);
    });

    test('the preference reaches the download plan', () {
      final withAudio = info(
        videos: mixed().videoStreams,
        audios: <core.StreamFormat>[
          audio(
            itag: 140,
            codecs: 'mp4a.40.2',
            mime: 'audio/mp4',
            bitrate: 128000,
          ),
        ],
      );
      expect(api.describePlan(withAudio, 1080, codec: 'vp9'), contains('248'));
      expect(api.describePlan(withAudio, 1080), contains('137'));
    });
  });

  test('no video streams means null, never an exception', () {
    expect(api.pickVideo(info(), 1080), isNull);
    expect(api.pickAudio(info()), isNull);
    expect(
      api.describePlan(info(hls: 'https://example.invalid/x.m3u8'), 1080),
      'HLS manifest',
    );
    expect(api.describePlan(info(), 1080), 'nothing playable');
  });

  test('AAC audio is preferred over Opus at a lower bitrate', () {
    final stream = info(
      videos: <core.StreamFormat>[
        video(itag: 137, height: '1080p', codecs: 'avc1.640028'),
      ],
      audios: <core.StreamFormat>[
        audio(
          itag: 251,
          codecs: 'opus',
          mime: 'audio/webm; codecs="opus"',
          bitrate: 138000,
        ),
        audio(
          itag: 140,
          codecs: 'mp4a.40.2',
          mime: 'audio/mp4; codecs="mp4a.40.2"',
          bitrate: 129000,
        ),
      ],
    );
    expect(api.pickAudio(stream)!.itag, 140);
    expect(api.describePlan(stream, 1080), contains('1080p'));
  });
}
