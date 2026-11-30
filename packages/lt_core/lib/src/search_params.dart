part of 'innertube.dart';

// The `sp` query parameter on a search: YouTube's own protobuf for filters.
//
// It is a two-field message:
//
//   message SearchParams {
//     optional int32 sort = 1;                  // 0 relevance, 1 rating, 2 upload date, 3 views
//     optional Filters filters = 2 {
//       optional int32 uploadDate = 1;           // 1 hour, 2 today, 3 week, 4 month, 5 year
//       optional int32 type = 2;                 // 1 video, 2 channel, 3 playlist, 4 movie
//       optional int32 duration = 3;             // 1 under 4 min, 2 over 20 min, 3 4–20 min
//       optional int32 hd = 4;
//       optional int32 subtitles = 5;
//       optional int32 live = 8;                 // 1 live
//     }
//   }
//
// Every value here was checked against tokens YouTube itself emits, which is the
// only reason to trust the field numbers: `EgIQAQ==` (videos) decodes to a
// filters message with type=1, and `CAMSBAgCEAE` (the view-count sort the
// Trending tab uses) decodes to sort=3 plus filters{uploadDate=2, type=1}. The
// unit test asserts those two round-trips, so a typo cannot silently start
// returning the wrong thing.

/// How search results are ordered.
///
/// Only these two do anything. The protobuf also accepts 1 (rating) and 2
/// (upload date), and YouTube returns HTTP 200 for both — but with the relevance
/// order unchanged, which is worse than an error because it looks like it
/// worked. Measured 2026-11-28 by sweeping raw `sp` tokens 1..5
/// (`tool/probe_search_filters.dart`): 3 is the only value that changes the
/// order. Recency is still reachable, via [SearchDate].
enum SearchSort {
  relevance('Relevance', 0),
  viewCount('View count', 3);

  const SearchSort(this.label, this.value);
  final String label;
  final int value;
}

/// Only results uploaded within this window.
enum SearchDate {
  any('Any time', 0),
  lastHour('Last hour', 1),
  today('Today', 2),
  thisWeek('This week', 3),
  thisMonth('This month', 4),
  thisYear('This year', 5);

  const SearchDate(this.label, this.value);
  final String label;
  final int value;
}

/// Result length buckets, as YouTube buckets them.
enum SearchDuration {
  any('Any length', 0),
  short('Under 4 min', 1),
  long('Over 20 min', 2),
  medium('4–20 min', 3);

  const SearchDuration(this.label, this.value);
  final String label;
  final int value;
}

/// The full filter set for one search. Immutable and value-comparable, so the
/// UI can ask "is this the same as what is showing?" cheaply.
class SearchQueryFilters {
  const SearchQueryFilters({
    this.type = SearchFilter.videos,
    this.sort = SearchSort.relevance,
    this.date = SearchDate.any,
    this.duration = SearchDuration.any,
  });

  final SearchFilter type;
  final SearchSort sort;
  final SearchDate date;
  final SearchDuration duration;

  bool get isDefault =>
      type == SearchFilter.videos &&
      sort == SearchSort.relevance &&
      date == SearchDate.any &&
      duration == SearchDuration.any;

  int get activeCount =>
      (sort == SearchSort.relevance ? 0 : 1) +
      (date == SearchDate.any ? 0 : 1) +
      (duration == SearchDuration.any ? 0 : 1) +
      (type == SearchFilter.videos ? 0 : 1);

  SearchQueryFilters copyWith({
    SearchFilter? type,
    SearchSort? sort,
    SearchDate? date,
    SearchDuration? duration,
  }) =>
      SearchQueryFilters(
        type: type ?? this.type,
        sort: sort ?? this.sort,
        date: date ?? this.date,
        duration: duration ?? this.duration,
      );

  /// The `sp` token. Hand-rolled protobuf: three varint fields do not justify a
  /// dependency, and `dart:convert` already gives us base64url.
  String get params {
    final filters = <int>[
      if (date != SearchDate.any) ..._varintField(1, date.value),
      if (type != SearchFilter.live) ..._varintField(2, _typeValue),
      if (duration != SearchDuration.any) ..._varintField(3, duration.value),
      // "Live" is not a type: it is a flag on a video search. That is why
      // YouTube's own live token is `EgJAAQ` (filters.live = 1) and not one of
      // the 1..4 type numbers.
      if (type == SearchFilter.live) ..._varintField(8, 1),
    ];
    final bytes = <int>[
      if (sort != SearchSort.relevance) ..._varintField(1, sort.value),
      ..._lengthDelimitedField(2, filters),
    ];
    // Unpadded base64url, exactly as YouTube emits it (`CAMSBAgCEAE`, not
    // `CAMSBAgCEAE%3D`). The padded form also works; matching theirs keeps the
    // tokens comparable with anything logged in a bug report.
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  /// The type numbers used *inside* the filters message. `SearchFilter`'s own
  /// enum values are pre-encoded base64 tokens for the type-only case, which is
  /// not the same numbering.
  int get _typeValue => switch (type) {
        SearchFilter.videos => 1,
        SearchFilter.channels => 2,
        SearchFilter.playlists => 3,
        SearchFilter.movies => 4,
        // "Live" is a separate flag (filters.live = 1) and, on its own, behaves
        // as a video search restricted to live broadcasts.
        SearchFilter.live => 1,
      };

  @override
  bool operator ==(Object other) =>
      other is SearchQueryFilters &&
      other.type == type &&
      other.sort == sort &&
      other.date == date &&
      other.duration == duration;

  @override
  int get hashCode => Object.hash(type, sort, date, duration);

  @override
  String toString() =>
      'search(${type.name}/${sort.name}/${date.name}/${duration.name})';
}

List<int> _varint(int value) {
  final out = <int>[];
  var v = value;
  while (v >= 0x80) {
    out.add((v & 0x7f) | 0x80);
    v >>= 7;
  }
  out.add(v);
  return out;
}

List<int> _varintField(int field, int value) => [
      (field << 3) | 0, // wire type 0: varint
      ..._varint(value),
    ];

List<int> _lengthDelimitedField(int field, List<int> payload) => [
      (field << 3) | 2, // wire type 2: length-delimited
      ..._varint(payload.length),
      ...payload,
    ];
