// Dumps a raw Innertube response so a parser can be fixed against reality.
//   dart run tool/dump.dart next '{"videoId":"dQw4w9WgXcQ"}' /tmp/next.json
import 'dart:convert';
import 'dart:io';

import 'package:lt_core/lt_core.dart';

Future<void> main(List<String> args) async {
  final endpoint = args.isNotEmpty ? args[0] : 'next';
  final body = args.length > 1
      ? jsonDecode(args[1]) as Map<String, dynamic>
      : <String, dynamic>{};
  final out = args.length > 2 ? args[2] : '/tmp/$endpoint.json';
  final client = InnertubeClient();
  final json = await client.postRaw(endpoint, body);
  await File(out)
      .writeAsString(const JsonEncoder.withIndent(' ').convert(json));
  stdout.writeln('$endpoint → $out (${json.length} top-level keys)');
}
