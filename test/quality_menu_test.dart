import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/data/models.dart';
import 'package:orintube/data/quality_menu.dart';

/// The quality menu is four decisions and one rule that depends on the network.
/// All of it is arithmetic, so all of it is testable here.
void main() {
  group('which row is ticked', () {
    test('auto is the default ceiling', () {
      expect(qualityIdFor(maxVideoHeight: 1080, dataSaver: false), qualityAuto);
    });

    test('no ceiling is Higher, not Auto', () {
      expect(
        qualityIdFor(maxVideoHeight: 0, dataSaver: false),
        qualityHigher,
        reason: 'zero means "best available", which is an instruction',
      );
    });

    test('data saver wins over the height it implies', () {
      expect(qualityIdFor(maxVideoHeight: 1080, dataSaver: true), qualitySaver);
    });

    test('an explicit height is its own row', () {
      expect(qualityIdFor(maxVideoHeight: 720, dataSaver: false), 'h720');
      expect(qualityIdFor(maxVideoHeight: 2160, dataSaver: false), 'h2160');
    });
  });

  group('picking a row', () {
    test('Higher means no cap', () {
      expect(settingsForQuality(qualityHigher), (0, false));
    });

    test('Data saver caps and turns the switch on', () {
      final (height, saver) = settingsForQuality(qualitySaver);
      expect(saver, isTrue);
      expect(height, autoQualityHeight);
    });

    test('Auto caps at 1080 with saver off', () {
      expect(settingsForQuality(qualityAuto), (autoQualityHeight, false));
    });

    test('a height clears data saver, so the two cannot fight', () {
      expect(settingsForQuality('h480'), (480, false));
      expect(settingsForQuality('h2160'), (2160, false));
    });

    test('rubbish falls back to Auto instead of a zero cap', () {
      expect(settingsForQuality('nonsense'), (autoQualityHeight, false));
      expect(settingsForQuality('h0'), (autoQualityHeight, false));
    });

    test('every offered height survives a round trip', () {
      for (final height in qualityHeights) {
        final id = qualityIdFor(maxVideoHeight: height, dataSaver: false);
        final (back, _) = settingsForQuality(id);
        // 1080 has its own row, so it comes back as Auto's height — the same cap.
        expect(back, height, reason: 'height $height');
      }
    });
  });

  group('the mobile-data limit', () {
    test('a metered connection caps Auto at data-saver height', () {
      expect(
        effectiveQualityHeight(
          maxVideoHeight: 1080,
          dataSaver: false,
          onMobileData: true,
        ),
        meteredQualityHeight,
      );
    });

    test('unmetered leaves the ceiling alone', () {
      expect(
        effectiveQualityHeight(
          maxVideoHeight: 1080,
          dataSaver: false,
          onMobileData: false,
        ),
        1080,
      );
    });

    test('turning the limit off restores the ceiling', () {
      expect(
        effectiveQualityHeight(
          maxVideoHeight: 1080,
          dataSaver: false,
          onMobileData: true,
          mobileDataLimit: false,
        ),
        1080,
      );
    });

    test('a ceiling already below the cap is not raised by the cap', () {
      expect(
        effectiveQualityHeight(
          maxVideoHeight: 360,
          dataSaver: false,
          onMobileData: true,
        ),
        360,
        reason: 'the limit is a cap, never a floor',
      );
    });

    test('Higher survives a metered connection', () {
      expect(
        effectiveQualityHeight(
          maxVideoHeight: 0,
          dataSaver: false,
          onMobileData: true,
        ),
        0,
        reason: 'the person asked for the best picture; say so, do not quietly '
            'hand them 480p',
      );
    });

    test('data saver is the cap whether metered or not', () {
      expect(
        effectiveQualityHeight(maxVideoHeight: 2160, dataSaver: true),
        meteredQualityHeight,
      );
    });
  });

  group('labels', () {
    test('the three named rows read as sentences, not ids', () {
      expect(qualityLabel(qualityAuto), 'Auto');
      expect(qualityLabel(qualityHigher), contains('Higher'));
      expect(qualityLabel(qualitySaver), contains('Data saver'));
    });

    test('a height reads as a height', () {
      expect(qualityLabel('h1440'), '1440p');
      expect(qualityDetail('h1440'), contains('1440p'));
    });

    test('Higher says what it costs', () {
      expect(qualityDetail(qualityHigher).toLowerCase(), contains('data'));
    });

    test('an unknown id reads as Auto rather than leaking the id', () {
      expect(qualityLabel('???'), 'Auto');
    });

    test('advanced recognises only the heights it offers', () {
      expect(isExplicitHeight('h720'), isTrue);
      expect(isExplicitHeight('h999'), isFalse);
      expect(isExplicitHeight(qualityAuto), isFalse);
    });
  });

  group('the settings carry the new fields', () {
    test('defaults are the ones a phone player uses', () {
      const s = OrinSettings();
      expect(s.stableVolume, isTrue);
      expect(s.ambientMode, isFalse);
      expect(s.playbackInFeeds, isFalse);
      expect(s.mobileDataLimit, isTrue);
    });

    test('they survive a save and load', () {
      const s = OrinSettings(
        stableVolume: false,
        ambientMode: true,
        playbackInFeeds: true,
        mobileDataLimit: false,
      );
      final back = OrinSettings.fromJson(s.toJson());
      expect(back.stableVolume, isFalse);
      expect(back.ambientMode, isTrue);
      expect(back.playbackInFeeds, isTrue);
      expect(back.mobileDataLimit, isFalse);
    });

    test('an older library file gets the defaults, not false', () {
      final back = OrinSettings.fromJson(const {});
      expect(back.stableVolume, isTrue);
      expect(back.mobileDataLimit, isTrue);
    });

    test('copyWith changes one field and keeps the rest', () {
      const s = OrinSettings();
      final next = s.copyWith(ambientMode: true);
      expect(next.ambientMode, isTrue);
      expect(next.stableVolume, s.stableVolume);
      expect(next.qualityLabelForTest(), isNotNull);
    });
  });
}

extension on OrinSettings {
  /// Nothing to assert here; the point is that an untouched field exists on the
  /// copy. Kept as an extension so the test above reads as one story.
  Object? qualityLabelForTest() => qualityIdFor(
    maxVideoHeight: maxVideoHeight,
    dataSaver: dataSaver,
  );
}
