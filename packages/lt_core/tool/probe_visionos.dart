import 'dart:convert';
import 'dart:math';

import 'package:lt_core/lt_core.dart' as core;

const _alphabet =
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';

String _rand(int n) {
  final rnd = Random.secure();
  return String.fromCharCodes(
    List.generate(n, (_) => _alphabet.codeUnitAt(rnd.nextInt(_alphabet.length))),
  );
}

/// Rebuilds NewPipeExtractor's visionOS player request exactly: same client
/// identity, same gapis URL, same headers, same visitorData dance.
Future<void> main(List<String> args) async {
  final videoId = args.isEmpty ? 'fflkpFHrBvc' : args.first;
  final transport = core.IoHttpTransport();

  Map<String, dynamic> clientContext(String? visitorData) => {
        'client': {
          'clientName': 'VISIONOS',
          'clientVersion': '1.02',
          'clientScreen': 'WATCH',
          'platform': 'MOBILE',
          'deviceMake': 'Apple',
          'deviceModel': 'RealityDevice14,1',
          'osName': 'visionOS',
          'osVersion': '25.6.0.23O471',
          'hl': 'en',
          'gl': 'US',
          'utcOffsetMinutes': 0,
          if (visitorData != null) 'visitorData': visitorData,
        },
        'request': {'internalExperimentFlags': <String>[], 'useSsl': true},
        'user': {'lockedSafetyMode': false},
      };

  final headers = {
    'User-Agent': 'com.google.visionos.youtube/1.02'
        '(RealityDevice14,1; U; CPU visionOS 25_6_0 like Mac OS X; US)',
    'X-Goog-Api-Format-Version': '2',
    'Content-Type': 'application/json',
  };

  final visitorRes = await transport.send(
    'POST',
    Uri.parse('https://www.youtube.com/youtubei/v1/visitor_id?prettyPrint=false'),
    headers: headers,
    body: jsonEncode({'context': clientContext(null)}),
  );
  final visitor = ((jsonDecode(visitorRes.body)
          as Map<String, dynamic>)['responseContext']
      as Map<String, dynamic>?)?['visitorData'] as String?;
  print('visitorData: ${visitor == null ? 'NONE' : '${visitor.length} chars'}');

  final cpn = _rand(16);
  final url = Uri.parse(
    'https://youtubei.googleapis.com/youtubei/v1/player'
    '?prettyPrint=false&t=${_rand(12)}&id=$videoId',
  );
  final res = await transport.send(
    'POST',
    url,
    headers: headers,
    body: jsonEncode({
      'context': clientContext(visitor),
      'videoId': videoId,
      'cpn': cpn,
      'contentCheckOk': true,
      'racyCheckOk': true,
    }),
  );
  print('HTTP ${res.statusCode}');
  final json = jsonDecode(res.body) as Map<String, dynamic>;
  final status = json['playabilityStatus'] as Map<String, dynamic>?;
  print('status: ${status?['status']} — ${status?['reason']}');
  final streaming = json['streamingData'] as Map<String, dynamic>?;
  final formats = [
    ...((streaming?['formats'] as List?) ?? const []),
    ...((streaming?['adaptiveFormats'] as List?) ?? const []),
  ].whereType<Map>();
  final withUrl = formats.where((f) => f['url'] is String).length;
  print('formats: ${formats.length} · with url: $withUrl · '
      'hls: ${streaming?['hlsManifestUrl'] != null} · '
      'sabr: ${streaming?['serverAbrStreamingUrl'] != null}');
  if (withUrl > 0) {
    final first = formats.firstWhere((f) => f['url'] is String);
    print('itag ${first['itag']} ${first['mimeType']} h=${first['height']}');
    print('url head: ${(first['url'] as String).substring(0, 90)}…');
  }
}
