import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;

/// The client identities are version numbers YouTube validates, so a stale one
/// fails with HTTP 400 and a missing one fails with the bot check. These are
/// pinned in one place on purpose (`YtClients`); this test is the alarm when
/// somebody edits one half of the pair and not the other.
void main() {
  group('playback ladder', () {
    final ladder = core.YtClients.playbackLadder('2.20260120.01.00');

    test('visionOS answers first, the way NewPipe starts', () {
      expect(ladder.first.name, 'VISIONOS');
      expect(ladder.first.version, '1.02');
      expect(ladder.first.clientId, 101);
      expect(ladder.first.useGapis, isTrue);
    });

    test('the app clients carry their January 2026 identities', () {
      final ios = ladder.firstWhere((c) => c.name == 'IOS');
      final android = ladder.firstWhere((c) => c.name == 'ANDROID');
      expect(ios.version, '21.03.2');
      expect(ios.clientId, 5);
      expect(android.version, '21.03.36');
      expect(android.clientId, 3);
      // Both are served from the gapis endpoint; www.youtube.com answers 400.
      expect(ios.useGapis, isTrue);
      expect(android.useGapis, isTrue);
    });

    test('the VR client is still there as a fallback', () {
      expect(ladder.map((c) => c.name), contains('ANDROID_VR'));
    });

    test('WEB is kept out of the plain ladder', () {
      // WEB playback is poToken-gated: putting it in the plain ladder would only
      // add a guaranteed failure line to every trace.
      final web = ladder.where((c) => c.name == 'WEB');
      expect(web.every((c) => !c.supportsPlayback), isTrue);
    });

    test('the token ladder is the clients that accept a poToken', () {
      final tokens = core.YtClients.tokenLadder('2.20260120.01.00')
          .map((c) => c.name)
          .toList();
      expect(tokens, containsAll(<String>['ANDROID', 'WEB']));
    });
  });
}
