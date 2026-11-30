import 'package:lt_core/lt_core.dart' as core;

/// Which client actually answers for a video that says "sign in to confirm
/// you're not a bot"? Tries a wide matrix and prints one line each.
Future<void> main(List<String> args) async {
  final videoId = args.isEmpty ? 'fflkpFHrBvc' : args.first;
  const desktopUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';
  final candidates = <core.YtClient>[
    core.YtClient(
      name: 'IOS',
      version: '21.10.3',
      deviceModel: 'iPhone17,2',
      userAgent: 'com.google.ios.youtube/21.10.3 (iPhone17,2; U; CPU iOS 18_6 like Mac OS X;)',
    ),
    core.YtClient(
      name: 'IOS',
      version: '20.14.4',
      deviceModel: 'iPhone16,2',
      userAgent: 'com.google.ios.youtube/20.14.4 (iPhone16,2; U; CPU iOS 18_1_0 like Mac OS X;)',
    ),
    core.YtClient(
      name: 'ANDROID',
      version: '21.10.38',
      androidSdk: 34,
      userAgent: 'com.google.android.youtube/21.10.38 (Linux; U; Android 14) gzip',
    ),
    core.YtClient(
      name: 'ANDROID',
      version: '20.14.38',
      androidSdk: 34,
      userAgent: 'com.google.android.youtube/20.14.38 (Linux; U; Android 14) gzip',
    ),
    core.YtClient(
      name: 'TVHTML5',
      version: '7.20250101.18.00',
      userAgent: desktopUa,
    ),
    core.YtClient(
      name: 'TVHTML5_SIMPLY_EMBEDDED_PLAYER',
      version: '2.0',
      userAgent: desktopUa,
    ),
    core.YtClient(
      name: 'WEB_EMBEDDED_PLAYER',
      version: '1.20261125.00.00',
      userAgent: desktopUa,
    ),
    core.YtClient(
      name: 'MWEB',
      version: '2.20261125.00.00',
      userAgent: desktopUa,
    ),
  ];
  final client = core.InnertubeClient();
  final rows = await client.probePlayback(videoId, clients: candidates);
  for (final r in rows) {
    print('${r['client']} ${r['version']}  ${r['status']}'
        '  ${r['reason'] ?? ''}'
        '  formats=${r['formats'] ?? '-'} url=${r['with_url'] ?? '-'}'
        ' cipher=${r['ciphered'] ?? '-'} hls=${r['hls'] ?? '-'}'
        ' sabr=${r['sabr'] ?? '-'}');
  }
}
