/// Small helpers for walking YouTube's deeply nested, list-heavy JSON
/// without generating 200 model classes.
List<dynamic> findAll(Object? node, String key, [int depth = 0]) {
  final out = <dynamic>[];
  if (depth > 22 || node == null) return out;
  if (node is Map) {
    for (final entry in node.entries) {
      if (entry.key == key) out.add(entry.value);
      out.addAll(findAll(entry.value, key, depth + 1));
    }
  } else if (node is List) {
    for (final item in node) {
      out.addAll(findAll(item, key, depth + 1));
    }
  }
  return out;
}

Object? firstOf(Object? node, String key) {
  final hits = findAll(node, key);
  return hits.isEmpty ? null : hits.first;
}

/// YouTube text can be `{simpleText}` or `{runs:[{text}]}` or `{content}`.
String readText(Object? node) {
  if (node == null) return '';
  if (node is String) return node;
  if (node is Map) {
    if (node['simpleText'] is String) return node['simpleText'] as String;
    // `runs[]` entries and metadata parts carry a bare `text` key — without
    // this, channel names in search results come back empty.
    if (node['text'] is String) return node['text'] as String;
    if (node['content'] is String) return node['content'] as String;
    final runs = node['runs'];
    if (runs is List) {
      return runs
          .map((r) => (r is Map ? (r['text'] as String? ?? '') : ''))
          .join();
    }
  }
  return '';
}

String pickThumbnail(Object? node, {bool largest = true}) {
  // Shorts lockups (and only them, as far as we have seen) call the list
  // `thumbnail.sources` instead of `thumbnails`. Without this fallback every
  // Short in the feed lost its poster and the first frame was all you got.
  final thumbs = findAll(node, 'thumbnails');
  if (thumbs.isEmpty) {
    final sources = findAll(node, 'sources');
    if (sources.isEmpty) return '';
  }
  final list = thumbs.isNotEmpty ? thumbs.first : findAll(node, 'sources').first;
  if (list is! List || list.isEmpty) return '';
  final urls = list
      .whereType<Map>()
      .map((t) => t['url'] as String? ?? '')
      .where((u) => u.isNotEmpty)
      // YouTube's "no avatar" placeholder. It is a real URL and it downloads
      // fine, which is exactly the problem: painting it puts a generic blue
      // person where a channel logo belongs. An unknown logo is better than a
      // wrong one, so this counts as *no* thumbnail.
      .where((u) => !u.contains('/a/default-user'))
      .toList();
  if (urls.isEmpty) return '';
  return largest ? urls.last : urls.first;
}

/// 'PT1H2M3S' → seconds
int parseIsoDuration(String? iso) {
  if (iso == null) return 0;
  final m = RegExp(r'PT(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?').firstMatch(iso);
  if (m == null) return 0;
  final h = int.tryParse(m.group(1) ?? '') ?? 0;
  final min = int.tryParse(m.group(2) ?? '') ?? 0;
  final s = int.tryParse(m.group(3) ?? '') ?? 0;
  return h * 3600 + min * 60 + s;
}

/// '1:02:03' → seconds
/// seconds → `m:ss` (or `h:mm:ss`). The inverse of [parseClock], used where a
/// surface gives a number and the UI expects the text YouTube would print.
String formatClock(int seconds) {
  final s = seconds < 0 ? 0 : seconds;
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final sec = s % 60;
  final two = sec.toString().padLeft(2, '0');
  if (h > 0) return '$h:${m.toString().padLeft(2, '0')}:$two';
  return '$m:$two';
}

int parseClock(String text) {
  final parts =
      text.split(':').map((p) => int.tryParse(p.trim()) ?? 0).toList();
  if (parts.length == 3) return parts[0] * 3600 + parts[1] * 60 + parts[2];
  if (parts.length == 2) return parts[0] * 60 + parts[1];
  return 0;
}

/// '1.2M views' → 1200000
int parseCount(String text) {
  final cleaned = text.replaceAll(RegExp(r'[^0-9.,KMBkmb]'), '');
  final numMatch = RegExp(r'([\d.,]+)').firstMatch(cleaned);
  if (numMatch == null) return 0;
  var value = double.tryParse(numMatch.group(1)!.replaceAll(',', '')) ?? 0;
  final suffix = cleaned.toUpperCase();
  if (suffix.contains('B'))
    value *= 1000000000;
  else if (suffix.contains('M'))
    value *= 1000000;
  else if (suffix.contains('K')) value *= 1000;
  return value.round();
}
