@Tags(['live'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;

/// Live probe of the real resolve path against YouTube, no fakes.
/// Run with: flutter test test/live_visitor_test.dart --tags live
void main() {
  test(
    'what the app actually sends',
    () async {
      final client = core.InnertubeClient();
      await client.bootstrap.discover(force: true);
      _log('bootstrap.visitorData len=${client.bootstrap.visitorData?.length}');
      _log('bootstrap.clientVersion = ${client.bootstrap.clientVersion}');

      final webVisitor = await client.visitorForPlayback();
      _log('WEB visitor len=${webVisitor?.length}');
      for (final c in [core.YtClients.visionOs, core.YtClients.ios]) {
        final v = await client.visitorFor(c);
        _log('${c.name} visitor len=${v?.length} sameAsWeb=${v == webVisitor}');
      }

      const videos = [
        'jNQXAC9IVRw', // me at the zoo
        '9bZkp7q19f0', // gangnam
        'kJQP7kiw5Fk', // despacito
        '_cMxraX_5RE',
        'aqz-KE-bpKQ', // big buck bunny
        'dQw4w9WgXcQ',
        'ScMzIvxBSi4',
        'hTWKbfoikeg',
        'fJ9rUzIMcZQ',
        'OPf0YbXqDm0',
        'RgKAFK5djSk',
        'CevxZvSJLk8',
      ];
      final counts = <String, int>{};
      for (final id in videos) {
        final sw = Stopwatch()..start();
        try {
          final s = await client.getStreams(id);
          sw.stop();
          counts[s.clientUsed] = (counts[s.clientUsed] ?? 0) + 1;
          _log('$id OK   client=${s.clientUsed} v=${s.videoStreams.length} '
              'a=${s.audioStreams.length} ${sw.elapsedMilliseconds}ms '
              'trace=${client.playbackSummary}');
        } catch (e) {
          sw.stop();
          _log('$id FAIL ${sw.elapsedMilliseconds}ms $e');
        }
      }
      _log('client histogram: $counts');

      // Replay stability: the same video three times, fresh call each time.
      for (var i = 1; i <= 3; i++) {
        final sw = Stopwatch()..start();
        try {
          final s = await client.getStreams('aqz-KE-bpKQ');
          sw.stop();
          _log(
            'replay $i: OK client=${s.clientUsed} ${sw.elapsedMilliseconds}ms',
          );
        } catch (e) {
          sw.stop();
          _log('replay $i: FAIL $e');
        }
      }
    },
    timeout: const Timeout(Duration(minutes: 6)),
  );
}

void _log(String m) {
  // ignore: avoid_print
  print('[LIVE] $m');
}
