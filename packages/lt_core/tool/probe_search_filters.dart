import 'package:lt_core/lt_core.dart' as core;

/// Verify the search filter tokens against live YouTube, by their *effects*.
///
/// A token that is syntactically valid but semantically wrong is the dangerous
/// case: YouTube happily returns results for a mis-encoded `sp`, they are just
/// not filtered. So nothing here trusts the encoding — each row asserts an
/// observable property of the returned page (durations inside the bucket, dates
/// inside the window, ordering that actually changed).
///
///   dart run tool/probe_search_filters.dart
Future<void> main() async {
  final client = core.InnertubeClient();
  const query = 'documentary';

  Future<core.SearchBundle> run(core.SearchQueryFilters f) =>
      client.searchFiltered(query, filters: f);

  String durations(core.SearchBundle b) => b.videos
      .take(5)
      .map((v) => v.durationText)
      .join(' ');

  String dates(core.SearchBundle b) => b.videos
      .take(4)
      .map((v) => v.publishedText)
      .join(' · ');

  /// Seconds, or -1 for "not a duration" (LIVE, empty). Handles h:mm:ss.
  int seconds(String text) {
    final parts = text.split(':').map(int.tryParse).toList();
    if (parts.isEmpty || parts.any((p) => p == null)) return -1;
    var total = 0;
    for (final p in parts) {
      total = total * 60 + p!;
    }
    return total;
  }

  /// Rough age in hours from YouTube's relative text. Null when it cannot be
  /// read (e.g. a date format we do not parse).
  double? ageHours(String text) {
    final m = RegExp(r'(\d+)\s*(second|minute|hour|day|week|month|year)')
        .firstMatch(text);
    if (m == null) return null;
    final n = double.parse(m.group(1)!);
    return switch (m.group(2)) {
      'second' => n / 3600,
      'minute' => n / 60,
      'hour' => n,
      'day' => n * 24,
      'week' => n * 168,
      'month' => n * 730,
      _ => n * 8760,
    };
  }

  print('--- sort ---');
  for (final sort in core.SearchSort.values) {
    final b = await run(core.SearchQueryFilters(sort: sort));
    print('${sort.name.padRight(12)} ${b.videos.length} videos · '
        '${dates(b)}');
  }

  // Only `viewCount` changes the order (see search_params.dart); this block
  // exists to keep that claim measurable rather than remembered.
  print('\n--- does the sort actually change the order? ---');
  for (final sort in core.SearchSort.values) {
    final b = await run(core.SearchQueryFilters(sort: sort));
    final ages = b.videos.map((v) => ageHours(v.publishedText)).toList();
    var inversions = 0;
    for (var i = 1; i < ages.length; i++) {
      final a = ages[i - 1];
      final c = ages[i];
      if (a != null && c != null && c < a - 6) inversions++;
    }
    print('${sort.name.padRight(12)} ${ages.length} ages · '
        '$inversions out-of-order pairs · '
        '${ages.take(8).map((a) => a?.toStringAsFixed(0)).join(',')}');
  }

  print('\n--- upload date (expect every row inside the window) ---');
  for (final date in core.SearchDate.values) {
    final b = await run(core.SearchQueryFilters(date: date));
    final buckets = b.videos.take(6).map((v) => v.publishedText).join(' · ');
    print('${date.name.padRight(12)} ${b.videos.length} videos · $buckets');
  }

  print('\n--- duration (expect every duration inside the bucket) ---');
  for (final d in core.SearchDuration.values) {
    final b = await run(core.SearchQueryFilters(duration: d));
    final secs = b.videos
        .map((v) => seconds(v.durationText))
        .where((s) => s >= 0)
        .toList();
    final min = secs.reduce((a, b2) => a < b2 ? a : b2);
    final max = secs.reduce((a, b2) => a > b2 ? a : b2);
    print('${d.name.padRight(12)} ${b.videos.length} videos · '
        'min ${min}s · max ${max}s · ${durations(b)}');
  }

  print('\n--- type ---');
  for (final type in core.SearchFilter.values) {
    final b = await run(core.SearchQueryFilters(type: type));
    final live = b.videos.where((v) => v.isLive).length;
    print('${type.name.padRight(12)} ${b.videos.length} videos '
        '($live live) · ${b.channels.length} channels · '
        '${b.playlists.length} playlists');
  }

  print('\n--- combined: views + this week + 4-20 min + videos ---');
  const comboFilters = core.SearchQueryFilters(
    sort: core.SearchSort.viewCount,
    date: core.SearchDate.thisWeek,
    duration: core.SearchDuration.medium,
  );
  final combo = await run(comboFilters);
  print('${comboFilters.params} → ${combo.videos.length} videos · '
      '${durations(combo)} · ${dates(combo)}');
  print('continuation: ${combo.nextPage != null}');
}
