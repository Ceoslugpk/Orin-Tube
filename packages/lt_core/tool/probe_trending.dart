import 'package:lt_core/lt_core.dart' as core;

/// Verify the Trends surface: every category, plus a region switch.
Future<void> main(List<String> args) async {
  final client = core.InnertubeClient();
  for (final category in core.TrendingCategory.values) {
    final feed = await client.trending(category: category);
    final top = feed.videos.take(2).map((v) => '${v.viewsText} "${v.title}"').join(' · ');
    print('${category.label.padRight(9)} ${feed.videos.length} videos · next:${feed.nextPage != null}\n'
        '          $top');
  }
  final de = await client.trending(category: core.TrendingCategory.all, region: 'DE');
  print('region DE → ${de.videos.length} videos · ${de.videos.first.viewsText}');
  final more = await client.trending(continuation: (await client.trending()).nextPage);
  print('continuation → ${more.videos.length} videos');
}
