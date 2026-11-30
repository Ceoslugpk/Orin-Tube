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

class C {
  const C(this.name, this.version, this.ua, this.ctx, {this.reel = false});
  final String name;
  final String version;
  final String ua;
  final Map<String, dynamic> ctx;
  final bool reel;
}

Future<void> tryClient(core.HttpTransport transport, C c, String videoId) async {
  final headers = {
    'User-Agent': c.ua,
    'X-Goog-Api-Format-Version': '2',
    'Content-Type': 'application/json',
  };
  Map<String, dynamic> context(String? visitor) => {
        'client': {...c.ctx, 'hl': 'en', 'gl': 'US', 'utcOffsetMinutes': 0,
          if (visitor != null) 'visitorData': visitor,},
        'request': {'internalExperimentFlags': <String>[], 'useSsl': true},
        'user': {'lockedSafetyMode': false},
      };

  String? visitor;
  try {
    final vr = await transport.send(
      'POST',
      Uri.parse('https://youtubei.googleapis.com/youtubei/v1/visitor_id?prettyPrint=false'),
      headers: headers,
      body: jsonEncode({'context': context(null)}),
    );
    visitor = ((jsonDecode(vr.body) as Map)['responseContext'] as Map?)?['visitorData'] as String?;
  } catch (_) {}

  final Uri url;
  final Map<String, dynamic> body;
  if (c.reel) {
    url = Uri.parse('https://youtubei.googleapis.com/youtubei/v1/reel/reel_item_watch'
        '?prettyPrint=false&t=${_rand(12)}&id=$videoId&fields=playerResponse');
    body = {
      'context': context(visitor),
      'playerRequest': {
        'videoId': videoId,
        'cpn': _rand(16),
        'contentCheckOk': true,
        'racyCheckOk': true,
      },
      'disablePlayerResponse': false,
    };
  } else {
    url = Uri.parse('https://youtubei.googleapis.com/youtubei/v1/player'
        '?prettyPrint=false&t=${_rand(12)}&id=$videoId');
    body = {
      'context': context(visitor),
      'videoId': videoId,
      'cpn': _rand(16),
      'contentCheckOk': true,
      'racyCheckOk': true,
    };
  }

  try {
    final res = await transport.send('POST', url, headers: headers, body: jsonEncode(body));
    var json = jsonDecode(res.body) as Map<String, dynamic>;
    if (c.reel) {
      json = (json['playerResponse'] as Map<String, dynamic>?) ?? const {};
    }
    final status = json['playabilityStatus'] as Map?;
    final streaming = json['streamingData'] as Map?;
    final formats = [
      ...((streaming?['formats'] as List?) ?? const []),
      ...((streaming?['adaptiveFormats'] as List?) ?? const []),
    ].whereType<Map>();
    final withUrl = formats.where((f) => f['url'] is String).length;
    final label = '${c.name}${c.reel ? '(reel)' : ''}';
    print('$label ${res.statusCode} · ${status?['status']} · '
        'urls $withUrl/${formats.length}'
        '${status?['reason'] == null ? '' : ' · ${status?['reason']}'}');
  } catch (e) {
    print('${c.name}: $e');
  }
}

Future<void> main(List<String> args) async {
  final videoId = args.isEmpty ? 'fflkpFHrBvc' : args.first;
  final transport = core.IoHttpTransport();
  final clients = <C>[
    C('IOS', '21.03.2',
        'com.google.ios.youtube/21.03.2(iPhone16,2; U; CPU iOS 18_7_2 like Mac OS X; US)',
        {'clientName': 'IOS', 'clientVersion': '21.03.2', 'deviceMake': 'Apple',
         'deviceModel': 'iPhone16,2', 'osName': 'iPhone', 'osVersion': '18.7.2.22H124',
         'platform': 'MOBILE',}),
    C('ANDROID', '21.03.36',
        'com.google.android.youtube/21.03.36 (Linux; U; Android 15; US) gzip',
        {'clientName': 'ANDROID', 'clientVersion': '21.03.36', 'platform': 'MOBILE',
         'osName': 'Android', 'osVersion': '15', 'androidSdkVersion': 35,
         'deviceMake': 'Google', 'deviceModel': 'Pixel 9',},
        reel: true,),
    C('ANDROID', '21.03.36',
        'com.google.android.youtube/21.03.36 (Linux; U; Android 15; US) gzip',
        {'clientName': 'ANDROID', 'clientVersion': '21.03.36', 'platform': 'MOBILE',
         'osName': 'Android', 'osVersion': '15', 'androidSdkVersion': 35,
         'deviceMake': 'Google', 'deviceModel': 'Pixel 9',}),
  ];
  for (final c in clients) {
    await tryClient(transport, c, videoId);
  }
}
