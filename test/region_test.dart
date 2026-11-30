import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;

/// The Trending tab has a country picker. Whether YouTube's ranking actually
/// changes with it turned out to be unprovable from here — US and DE returned
/// the same top video — so what *is* tested is the part under our control: the
/// country really does reach the request body, on the bootstrap page and on the
/// search call.
///
/// If this ever fails, the picker is decorative; while it passes, a flat ranking
/// is YouTube's answer and not our bug.
class _RecordingTransport implements core.HttpTransport {
  _RecordingTransport();

  final List<Uri> urls = [];
  final List<String> bodies = [];

  @override
  Future<core.HttpResponse> send(
    String method,
    Uri uri, {
    Map<String, String> headers = const {},
    String? body,
    Duration timeout = const Duration(seconds: 25),
    bool followRedirects = true,
  }) async {
    urls.add(uri);
    if (body != null) bodies.add(body);
    // The bootstrap page: enough of a watch page for the regexes to find a key,
    // a client version and visitor data.
    return const core.HttpResponse(
      200,
      '<html><script>'
      '"INNERTUBE_API_KEY":"TESTKEY123",'
      '"INNERTUBE_CLIENT_VERSION":"2.20260101.00.00",'
      '"VISITOR_DATA":"VISITOR123"'
      '</script></html>',
      {},
    );
  }

  @override
  Future<core.RangeResponse> openRange(
    Uri uri, {
    int start = 0,
    int? end,
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 25),
  }) async =>
      throw UnimplementedError();
}

void main() {
  test('the chosen country reaches the request context', () async {
    final transport = _RecordingTransport();
    final client = core.InnertubeClient(transport: transport, region: 'US');

    try {
      await client.trending(category: core.TrendingCategory.news, region: 'DE');
    } catch (_) {
      // The body is a stub, so parsing fails; the request is what matters.
    }

    expect(transport.bodies, isNotEmpty);
    final search = transport.bodies.last;
    expect(search, contains('"gl":"DE"'));

    final decoded = jsonDecode(search) as Map<String, dynamic>;
    final context = decoded['context'] as Map<String, dynamic>;
    final client_ = context['client'] as Map<String, dynamic>;
    expect(client_['gl'], 'DE');
    // The query language must not follow the country: a German country with an
    // English UI should still search in English.
    expect(client_['hl'], 'en');
  });

  test('the default region is used when none is passed', () async {
    final transport = _RecordingTransport();
    final client = core.InnertubeClient(transport: transport, region: 'JP');
    try {
      await client.trending(category: core.TrendingCategory.all);
    } catch (_) {}
    expect(transport.bodies.last, contains('"gl":"JP"'));
  });

  test('the search surface carries the same context for filters', () async {
    final transport = _RecordingTransport();
    final client = core.InnertubeClient(transport: transport, region: 'GB');
    try {
      await client.searchFiltered(
        'documentary',
        filters: const core.SearchQueryFilters(
          sort: core.SearchSort.viewCount,
          date: core.SearchDate.thisWeek,
        ),
      );
    } catch (_) {}
    final body = transport.bodies.last;
    expect(body, contains('"gl":"GB"'));
    // sort=3 (views) + uploadDate=3 (this week) + type=1 (video)
    expect(body, contains('"params":"CAMSBAgDEAE"'));
  });
}
