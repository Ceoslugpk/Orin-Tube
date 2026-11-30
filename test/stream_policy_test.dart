import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:orintube/data/stream_policy.dart';

core.StreamFormat _a(int itag, int kbps, {String codec = 'mp4a.40.2'}) =>
    core.StreamFormat(
      itag: itag,
      url: 'https://example.invalid/$itag',
      mimeType: 'audio/mp4',
      codecs: codec,
      bitrate: kbps,
      isAudio: true,
    );

void main() {
  group('effectiveMaxHeight', () {
    test('data saver off leaves the setting alone', () {
      expect(effectiveMaxHeight(setting: 2160, dataSaver: false), 2160);
      expect(effectiveMaxHeight(setting: 0, dataSaver: false), 0);
    });

    test('data saver caps 1080 to 480', () {
      expect(effectiveMaxHeight(setting: 1080, dataSaver: true), 480);
    });

    test('a lower setting wins over the cap', () {
      expect(effectiveMaxHeight(setting: 360, dataSaver: true), 360);
    });

    test('"no cap" becomes the cap, not 0', () {
      expect(effectiveMaxHeight(setting: 0, dataSaver: true), 480);
    });
  });

  group('audio quality', () {
    test('ceiling ids', () {
      expect(audioCeilingFor('low'), 64);
      expect(audioCeilingFor('normal'), 128);
      expect(audioCeilingFor('high'), 0);
    });

    test('unknown quality behaves like normal, not like high', () {
      expect(audioCeilingFor('ultra'), audioCeilingFor('normal'));
    });

    test('high allows everything', () {
      expect(audioAllowed(160, 'high'), isTrue);
      expect(audioAllowed(999, 'high'), isTrue);
    });

    test('normal drops 160, keeps 128 and below', () {
      expect(audioAllowed(160, 'normal'), isFalse);
      expect(audioAllowed(128, 'normal'), isTrue);
      expect(audioAllowed(48, 'normal'), isTrue);
    });

    test('low drops 128', () {
      expect(audioAllowed(128, 'low'), isFalse);
      expect(audioAllowed(64, 'low'), isTrue);
    });

    test('a missing bitrate is allowed — metadata gaps must not silence audio',
        () {
      expect(audioAllowed(null, 'low'), isTrue);
      expect(audioAllowed(0, 'low'), isTrue);
    });
  });

  group('summary', () {
    test('data saver is stated', () {
      final t = streamPolicySummary(
        maxVideoHeight: 2160,
        dataSaver: true,
        audioQuality: 'normal',
      );
      expect(t, contains('480p'));
      expect(t.toLowerCase(), contains('data saver'));
    });

    test('off keeps the user setting', () {
      final t = streamPolicySummary(
        maxVideoHeight: 1440,
        dataSaver: false,
        audioQuality: 'high',
      );
      expect(t, contains('1440p'));
      expect(t.toLowerCase(), contains('best audio'));
    });

    test('no cap reads as best available', () {
      final t = streamPolicySummary(
        maxVideoHeight: 0,
        dataSaver: false,
        audioQuality: 'low',
      );
      expect(t, contains('best available'));
    });
  });

  test('the ceiling really filters a stream list', () {
    final streams = [_a(140, 128), _a(251, 160, codec: 'opus')];
    final allowedNormal =
        streams.where((s) => audioAllowed(s.bitrate, 'normal')).toList();
    expect(allowedNormal.map((s) => s.itag), [140]);
  });
}
