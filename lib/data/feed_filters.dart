import 'models.dart';

/// What to hide from feeds.
///
/// LibreTube's feed filters are three switches people actually use: don't show
/// what I have already watched, don't show Shorts in a list of long videos, and
/// don't show live streams when I am browsing later. This is that, applied to
/// every list the Home and Subscriptions tabs build.
///
/// Kept as a pure function over [OrinSettings] + history so it can be tested
/// without a widget tree, and so the rule lives in one place instead of being
/// re-implemented per page.
class FeedFilters {
  const FeedFilters({
    this.hideWatched = false,
    this.hideShorts = false,
    this.hideLive = false,
  });

  factory FeedFilters.from(OrinSettings settings) => FeedFilters(
        hideWatched: settings.feedHideWatched,
        hideShorts: settings.feedHideShorts,
        hideLive: settings.feedHideLive,
      );

  final bool hideWatched;
  final bool hideShorts;
  final bool hideLive;

  bool get isActive => hideWatched || hideShorts || hideLive;

  int get activeCount =>
      (hideWatched ? 1 : 0) + (hideShorts ? 1 : 0) + (hideLive ? 1 : 0);

  /// [watchedIds] should be every video the user has history for at all —
  /// finished or not. "Hide watched" that still shows the video you are three
  /// minutes into is not the feature anyone asked for.
  List<Video> apply(List<Video> items, {Set<String> watchedIds = const {}}) {
    if (!isActive) return items;
    return items.where((v) {
      if (hideLive && v.isLive) return false;
      if (hideWatched && watchedIds.contains(v.id)) return false;
      if (hideShorts && isShort(v)) return false;
      return true;
    }).toList();
  }

  /// A Short is a vertical video of 60 s or less. The duration arrives as text
  /// (`0:45`), and a video whose duration we could not read is *not* hidden —
  /// silently dropping rows because of a parse failure would look like a feed
  /// that randomly loses videos.
  static bool isShort(Video v) {
    final d = parseClock(v.duration);
    return d != null && d > Duration.zero && d <= const Duration(seconds: 60);
  }

  /// `h:mm:ss` or `m:ss`, or null when the text is not a duration ("LIVE",
  /// empty, "12K views").
  static Duration? parseClock(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;
    final parts = trimmed.split(':');
    if (parts.length < 2 || parts.length > 3) return null;
    var total = 0;
    for (final part in parts) {
      final n = int.tryParse(part);
      if (n == null || n < 0) return null;
      total = total * 60 + n;
    }
    return Duration(seconds: total);
  }
}
