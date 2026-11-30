import 'dart:convert';
import 'dart:io';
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

/// Does the CDN care about `cpn`? Same URL, two requests.
Future<void> main(List<String> args) async {
  final videoId = args.isEmpty ? 'dQw4w9WgXcQ' : args.first;
  final transport = core.IoHttpTransport();
  final headers = {
    'User-Agent': 'com.google.visionos.youtube/1.02'
        '(RealityDevice14,1; U; CPU visionOS 25_6_0 like Mac OS X; US)',
    'X-Goog-Api-Format-Version': '2',
    'Content-Type': 'application/json',
  };
  Map<String, dynamic> ctx(String? v) => {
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
          if (v != null) 'visitorData': v,
        },
        'request': {'internalExperimentFlags': <String>[], 'useSsl': true},
        'user': {'lockedSafetyMode': false},
      };
  final vr = await transport.send(
    'POST',
    Uri.parse('https://youtubei.googleapis.com/youtubei/v1/visitor_id?prettyPrint=false'),
    headers: headers,
    body: jsonEncode({'context': ctx(null)}),
  );
  final visitor =
      ((jsonDecode(vr.body) as Map)['responseContext'] as Map?)?['visitorData'] as String?;
  final cpn = _rand(16);
  final res = await transport.send(
    'POST',
    Uri.parse('https://youtubei.googleapis.com/youtubei/v1/player'
        '?prettyPrint=false&t=${_rand(12)}&id=$videoId'),
    headers: headers,
    body: jsonEncode({
      'context': ctx(visitor),
      'videoId': videoId,
      'cpn': cpn,
      'contentCheckOk': true,
      'racyCheckOk': true,
    }),
  );
  final json = jsonDecode(res.body) as Map<String, dynamic>;
  final formats = [
    ...(((json['streamingData'] as Map?)?['adaptiveFormats'] as List?) ?? const []),
  ].whereType<Map>();
  final url = formats.firstWhere((f) => f['url'] is String)['url'] as String;
  final client = HttpClient();
  for (final label in ['no cpn', 'with cpn']) {
    final target = label == 'no cpn' ? url : '$url&cpn=$cpn';
    try {
      final req = await client.getUrl(Uri.parse(target));
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-1023');
      final response = await req.close();
      var bytes = 0;
      await for (final chunk in response) {
        bytes += chunk.length;
      }
      print('$label → HTTP ${response.statusCode} · $bytes bytes');
    } catch (e) {
      print('$label → $e');
    }
  }
  client.close(force: true);
}
