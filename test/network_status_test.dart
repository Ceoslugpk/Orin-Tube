import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/data/network_status.dart';
import 'package:orintube/data/stream_policy.dart';

/// Offline used to be indistinguishable from "YouTube said no": both arrived as
/// a string in a red box. These tests pin the classification, because every
/// wrong call in either direction is a user-visible lie — "you are offline" on a
/// removed video, or a spinner forever on a train.
void main() {
  group('error classification', () {
    test('a socket failure is the network', () {
      expect(
        looksLikeNetworkError(const SocketException('Network is unreachable')),
        isTrue,
      );
    });

    test('a DNS failure is the network', () {
      expect(
        looksLikeNetworkError(const SocketException('Failed host lookup')),
        isTrue,
      );
    });

    test('a timeout is the network', () {
      expect(looksLikeNetworkError(TimeoutException('slow')), isTrue);
    });

    test('an HTTP status is YouTube, not the network', () {
      // A 403 with a body means the request arrived: the connection is fine.
      expect(looksLikeNetworkError(Exception('HTTP 403 Forbidden')), isFalse);
    });

    test('a plain exception is not assumed to be the network', () {
      expect(looksLikeNetworkError(Exception('video unavailable')), isFalse);
    });
  });

  group('state transitions', () {
    test('starts online', () {
      final s =
          NetworkStatus(probe: () async => const Duration(milliseconds: 40));
      expect(s.state, NetworkState.online);
      expect(s.online, isTrue);
      s.dispose();
    });

    test('a network failure goes offline and a success comes back', () {
      final s =
          NetworkStatus(probe: () async => const Duration(milliseconds: 40));
      s.reportFailure(const SocketException('down'));
      expect(s.state, NetworkState.offline);
      s.reportSuccess();
      expect(s.state, NetworkState.online);
      s.dispose();
    });

    test('a non-network failure does not claim to be offline', () {
      final s =
          NetworkStatus(probe: () async => const Duration(milliseconds: 40));
      s.reportFailure(Exception('HTTP 500'));
      expect(s.state, NetworkState.online);
      s.dispose();
    });

    test('three slow samples make a slow state; three fast ones clear it', () {
      final s = NetworkStatus(
        probe: () async => const Duration(milliseconds: 40),
      );
      for (var i = 0; i < 2; i++) {
        s.reportSuccess(latency: const Duration(milliseconds: 2400));
      }
      expect(s.slow, isFalse, reason: 'two slow resolutions are still noise');
      s.reportSuccess(latency: const Duration(milliseconds: 2400));
      expect(s.slow, isTrue);
      for (var i = 0; i < 3; i++) {
        s.reportSuccess(latency: const Duration(milliseconds: 90));
      }
      expect(s.slow, isFalse);
      s.dispose();
    });

    test('a merely unhurried resolution is not a slow connection', () {
      // 1.2 s for a stream resolution — BotGuard, a client ladder — on a link
      // that streams fine. Judging *this* as slow capped the picture at 480p.
      final s = NetworkStatus(
        probe: () async => const Duration(milliseconds: 40),
      );
      for (var i = 0; i < 5; i++) {
        s.reportSuccess(latency: const Duration(milliseconds: 1200));
      }
      expect(s.slow, isFalse);
      s.dispose();
    });

    test('slow is not offline', () {
      final s = NetworkStatus(
        probe: () async => const Duration(milliseconds: 40),
      );
      for (var i = 0; i < 3; i++) {
        s.reportSuccess(latency: const Duration(milliseconds: 2400));
      }
      expect(s.offline, isFalse);
      expect(s.online, isTrue);
      s.dispose();
    });

    test('a manual check reports what the probe said', () async {
      // The probe answers with a latency, or null when nothing answers.
      Duration? up;
      final s = NetworkStatus(probe: () async => up);
      s.reportFailure(const SocketException('down'));
      expect(s.offline, isTrue);

      up = const Duration(milliseconds: 30);
      await s.check(manual: true);
      expect(s.offline, isFalse);
      s.dispose();
    });
  });

  group('quality cap on a slow link', () {
    test('a fast link leaves the user cap alone', () {
      expect(capForNetwork(1080, slow: false), 1080);
    });

    test('a slow link is capped at 480', () {
      expect(capForNetwork(1080, slow: true), slowNetworkHeightCap);
    });

    test('a cap already below 480 wins', () {
      expect(capForNetwork(360, slow: true), 360);
    });

    test('auto (0) becomes 480 only when slow', () {
      expect(capForNetwork(0, slow: false), 0);
      expect(capForNetwork(0, slow: true), slowNetworkHeightCap);
    });
  });

  group('buffer health', () {
    test('plenty buffered says nothing', () {
      expect(bufferHealthLabel(const Duration(seconds: 20)), isNull);
      expect(
        bufferHealthLabel(
          const Duration(seconds: bufferHealthySeconds),
        ),
        isNull,
      );
    });

    test('a thin buffer is named in whole seconds', () {
      expect(
        bufferHealthLabel(const Duration(seconds: 4)),
        contains('4 s'),
      );
      expect(
        bufferHealthLabel(const Duration(milliseconds: 2400)),
        contains('2 s'),
      );
    });

    test('nothing buffered is a stall, and says so', () {
      expect(bufferHealthLabel(Duration.zero, slow: true), 'Waiting for data');
      expect(bufferHealthLabel(Duration.zero), 'Buffering');
    });

    test('a slow link raises the threshold so it warns earlier', () {
      // 15 s is healthy on a fast link, and is the whole margin on a slow one.
      expect(bufferHealthLabel(const Duration(seconds: 15)), isNull);
      expect(
        bufferHealthLabel(const Duration(seconds: 15), slow: true),
        '15 s ahead',
      );
    });
  });
}
