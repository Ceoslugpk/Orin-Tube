import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/data/updates.dart';

/// An update prompt that fires on the version you already have is worse than no
/// prompt at all, so the comparison is tested rather than eyeballed.
void main() {
  group('version comparison', () {
    test('patch, minor and major bumps are all newer', () {
      expect(Updates.isNewer('0.1.1', current: '0.1.0'), isTrue);
      expect(Updates.isNewer('0.2.0', current: '0.1.0'), isTrue);
      expect(Updates.isNewer('1.0.0', current: '0.1.0'), isTrue);
    });

    test('the same version is not newer', () {
      expect(Updates.isNewer('0.1.0', current: '0.1.0'), isFalse);
    });

    test('older versions are not newer', () {
      expect(Updates.isNewer('0.0.9', current: '0.1.0'), isFalse);
    });

    test('a leading v is tolerated', () {
      expect(Updates.isNewer('v1.2.3', current: '1.2.2'), isTrue);
    });

    test('missing components count as zero', () {
      expect(Updates.isNewer('1.2', current: '1.1.9'), isTrue);
      expect(Updates.isNewer('1.2', current: '1.2.1'), isFalse);
    });

    test('a pre-release loses to its release', () {
      expect(Updates.isNewer('1.0.0', current: '1.0.0-beta.2'), isTrue);
      expect(Updates.isNewer('1.0.0-beta.2', current: '1.0.0'), isFalse);
    });

    test('nonsense is not a version', () {
      expect(Updates.isNewer('nightly', current: '0.1.0'), isFalse);
    });
  });

  group('release info', () {
    test('parses the GitHub payload', () {
      final r = ReleaseInfo.fromJson({
        'tag_name': 'v0.2.0',
        'name': 'Orin 0.2',
        'body': 'Queue and deep links',
        'html_url': 'https://example.invalid/r',
      });
      expect(r.tag, 'v0.2.0');
      expect(r.name, 'Orin 0.2');
      expect(r.url, 'https://example.invalid/r');
      expect(r.summary('0.1.0'), contains('0.2'));
    });

    test('summarises up-to-date without claiming a download', () {
      final r = ReleaseInfo.fromJson({'tag_name': 'v0.1.0', 'name': ''});
      expect(r.summary('0.1.0'), startsWith('Up to date'));
    });

    test('a tag-less payload says so', () {
      final r = ReleaseInfo.fromJson({'name': 'weird'});
      expect(r.summary('0.1.0'), contains('no tag'));
    });
  });

  test('no feed means no network call and a null result', () async {
    expect(Updates.hasFeed, isFalse, reason: 'plain test builds set no feed');
    expect(await Updates.check(), isNull);
  });

  group('the version the app reports', () {
    test('matches pubspec.yaml, build number included', () {
      // The About row is the only place a person can check which build they
      // installed. If this constant drifts from pubspec, the app lies about
      // itself, and "nothing changed" becomes unanswerable.
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final line = RegExp(r'^version:\s*(\S+)', multiLine: true)
          .firstMatch(pubspec)!
          .group(1)!;
      final parts = line.split('+');
      expect(parts.first, Updates.version);
      expect(parts.length, 2, reason: 'pubspec needs a +build suffix');
      expect(int.parse(parts[1]), Updates.build);
      expect(Updates.label, contains('build ${Updates.build}'));
    });
  });
}
