// Downloads one storyboard sheet through the signed URL the parser builds and
// reads its real pixel size out of the JPEG header — the only honest way to
// know our spec field order is right.
import 'dart:io';
import 'dart:typed_data';

import 'package:lt_core/lt_core.dart';

(int, int)? jpegSize(Uint8List d) {
  var i = 2;
  while (i < d.length - 9) {
    if (d[i] != 0xFF) {
      i++;
      continue;
    }
    final m = d[i + 1];
    if (m == 0xC0 || m == 0xC1 || m == 0xC2) {
      final h = (d[i + 5] << 8) | d[i + 6];
      final w = (d[i + 7] << 8) | d[i + 8];
      return (w, h);
    }
    if (m == 0xD8 || m == 0xD9 || (m >= 0xD0 && m <= 0xD7)) {
      i += 2;
      continue;
    }
    final len = (d[i + 2] << 8) | d[i + 3];
    i += 2 + len;
  }
  return null;
}

Future<void> main() async {
  final client = InnertubeClient();
  final info = await client.getStreams('dQw4w9WgXcQ');
  final sb = info.storyboard;
  if (sb == null) {
    print('no storyboard');
    exit(1);
  }
  print('parsed: ${sb.levelCount} levels');
  for (final l in sb.levels) {
    print('  ${l.width}x${l.height} tile · ${l.columns}x${l.rows} grid · '
        '${l.frameCount} frames @${l.intervalMs}ms · sigh ${l.sigh.substring(0, l.sigh.length.clamp(0, 12))}…');
  }
  final http = HttpClient();
  for (var level = 0; level < sb.levelCount && level < 3; level++) {
    final url = sb.sheetUrl(level, 0);
    try {
      final req = await http.getUrl(Uri.parse(url));
      final res = await req.close();
      if (res.statusCode != 200) {
        print('L$level HTTP ${res.statusCode}');
        continue;
      }
      final bytes = Uint8List.fromList(
          await res.fold<List<int>>(<int>[], (a, b) => a..addAll(b)),);
      print(
          'L$level sheet: ${bytes.length} bytes, jpeg size ${jpegSize(bytes)}',);
    } catch (e) {
      print('L$level error $e');
    }
  }
  http.close();
}
