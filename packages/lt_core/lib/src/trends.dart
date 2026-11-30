import 'http.dart';

/// Daily trending *search terms*, which is a different thing from trending
/// videos: titles tell you what the creators published, searches tell you what
/// people are looking for right now.
///
/// The source is Google Trends' public daily RSS feed
/// (`https://trends.google.com/trending/rss?geo=XX`), which is the one trending
/// endpoint that still answers without a token dance — the old
/// `trends/api/dailytrends` JSON path answers 404 now (checked 2026-11-29), and
/// YouTube's own `complete/search` returns nothing at all for an empty query
/// (`["",[]]`), so it cannot be seeded into a "popular searches" list.
///
/// Deliberately dependency-free: this is an RSS document with one `<item>` per
/// term, and hauling in an XML package for twelve titles would be a worse
/// trade than reading them.
class TrendingKeywords {
  const TrendingKeywords._();

  /// The feed for [geo], newest first, at most [limit] terms.
  ///
  /// Never throws: a search page that cannot show trending terms must still be
  /// a search page. An empty list is the honest answer.
  static Future<List<String>> fetch(
    HttpTransport transport, {
    required String geo,
    String locale = 'en',
    int limit = 12,
  }) async {
    final url = Uri.parse(
      'https://trends.google.com/trending/rss'
      '?geo=${Uri.encodeQueryComponent(geo.toUpperCase())}'
      '&hl=${Uri.encodeQueryComponent(locale)}',
    );
    final HttpResponse res;
    try {
      res = await transport.send(
        'GET',
        url,
        // The feed is happy to answer a plain browser-ish UA; a bare Dart agent
        // gets an empty channel instead of a 404, which would look like "no
        // trends today" rather than "blocked".
        headers: {
          'User-Agent': 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
              '(KHTML, like Gecko) Chrome/126.0 Safari/537.36',
          'Accept': 'application/rss+xml, application/xml;q=0.9, */*;q=0.8',
        },
      );
    } catch (_) {
      // Offline, DNS failure, timeout: the caller shows its field and nothing
      // else. Trending is a bonus, never a blocker.
      return const [];
    }
    if (!res.ok) return const [];
    return parse(res.body, limit: limit);
  }

  /// Pulls the `<title>` of every `<item>` out of the feed body.
  ///
  /// Split out so the parsing is testable without a transport, and so the
  /// channel's own `<title>Daily Search Trends</title>` can never leak into the
  /// list — the first `<title>` in the document belongs to the channel, not to a
  /// trend.
  static List<String> parse(String body, {int limit = 12}) {
    final items = body.split('<item>');
    if (items.length <= 1) return const [];
    final out = <String>[];
    final seen = <String>{};
    for (final item in items.skip(1)) {
      final start = item.indexOf('<title>');
      if (start < 0) continue;
      final end = item.indexOf('</title>', start);
      if (end < 0) continue;
      final text = _unescape(
        item.substring(start + '<title>'.length, end),
      ).trim();
      if (text.isEmpty) continue;
      // Case-insensitive de-dupe: the feed occasionally lists the same term
      // twice in different casing, and two identical chips is a bug.
      if (!seen.add(text.toLowerCase())) continue;
      out.add(text);
      if (out.length >= limit) break;
    }
    return out;
  }

  static String _unescape(String s) => s
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&#39;', "'")
      .replaceAll('&#x27;', "'");
}
