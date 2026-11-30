import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/data/stream_recovery.dart';

/// The rule that decides whether the user sees a video or a raw URL.
void main() {
  // The exact string from the report this fixes.
  const report = 'video: Failed to open '
      'https://rr2---sn-4g5e6nzz.googlevideo.com/videoplayback?expire=1795'
      '&ei=x&ip=1.2.3.4&itag=137&mime=video%2Fmp4';

  test('the reported googlevideo failure is a stale link', () {
    expect(isStaleStreamLink(report), isTrue);
  });

  test('the CDN host alone is enough, in any casing', () {
    expect(
      isStaleStreamLink('Unrecognized: HTTPS://RR2.GOOGLEVIDEO.COM/x'),
      isTrue,
    );
  });

  test('an expired signature is a stale link', () {
    expect(isStaleStreamLink('HTTP error 403 while reading'), isTrue);
    expect(isStaleStreamLink('403 Forbidden'), isTrue);
    expect(isStaleStreamLink('…videoplayback?expire=1'), isTrue);
  });

  test('other player failures are not', () {
    for (final message in <String?>[
      null,
      '',
      '   ',
      'stream has no audio track',
      'this response has neither a DASH pair nor an HLS manifest',
      'video: Failed to recognize file format.',
      'audio: no such audio filter: dynaudnorm',
      'No connection — the video will play when the network is back',
    ]) {
      expect(isStaleStreamLink(message), isFalse, reason: '$message');
    }
  });

  test('it retries once, not in a loop', () {
    expect(staleLinkRetries, 1);
    expect(staleLinkToast, isNotEmpty);
  });
}
