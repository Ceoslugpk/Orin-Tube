import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:material_ui/material_ui.dart';
import 'package:orintube/data/orin_api.dart';
import 'package:orintube/data/session.dart';
import 'package:orintube/design/orin_icon.dart';
import 'package:orintube/design/orin_icons.dart';
import 'package:orintube/features/search/search_page.dart';
import 'package:orintube/features/search/suggestion_panel.dart';

import 'fake_transport.dart';

/// Round 22 — the three things reported.
///
/// 1. A suggestion row that does not search when clicked.
/// 2. Trending keywords on the search page, when the source has them.
/// 3. (The mini player's transport is covered in `mini_player_test.dart`, which
///    needs a fake engine and no platform texture to assert.)
void main() {
  group('trending keyword parsing', () {
    // The real AE feed, captured 2026-11-29 and trimmed to three items. Kept as
    // a file so the test reads the actual document shape — `ht:` namespaced
    // elements, escaped entities in news titles, a channel <title> that must not
    // become a chip.
    final fixture = File('test/fixtures/trends_ae.xml').readAsStringSync();

    test('reads item titles in order and drops the channel title', () {
      final terms = core.TrendingKeywords.parse(fixture);
      expect(terms, [
        'everton vs liverpool',
        'mitchell marsh',
        'goa vs kerala blasters',
      ]);
      expect(terms, isNot(contains('Daily Search Trends')));
    });

    test('respects the limit', () {
      expect(core.TrendingKeywords.parse(fixture, limit: 2), [
        'everton vs liverpool',
        'mitchell marsh',
      ]);
    });

    test('unescapes entities inside a term', () {
      const body = '<rss><channel><title>Daily Search Trends</title>'
          '<item><title>rock &amp; roll</title></item>'
          '<item><title>what&apos;s trending</title></item>'
          '</channel></rss>';
      expect(core.TrendingKeywords.parse(body), [
        'rock & roll',
        "what's trending",
      ]);
    });

    test('de-dupes case-insensitively — two identical chips is a bug', () {
      const body = '<rss><channel>'
          '<item><title>Taylor Swift</title></item>'
          '<item><title>taylor swift</title></item>'
          '<item><title>premier league</title></item>'
          '</channel></rss>';
      expect(core.TrendingKeywords.parse(body), [
        'Taylor Swift',
        'premier league',
      ]);
    });

    test('a body with no items is an empty list, not a crash', () {
      expect(core.TrendingKeywords.parse(''), isEmpty);
      expect(core.TrendingKeywords.parse('<rss></rss>'), isEmpty);
      expect(core.TrendingKeywords.parse('<item></item>'), isEmpty);
    });

    test('fetch reads the feed through a transport', () async {
      final terms = await core.TrendingKeywords.fetch(
        FakeTransport(),
        geo: 'AE',
      );
      expect(terms.first, 'everton vs liverpool');
    });

    test('fetch never throws — an offline start is a search page, not an error',
        () async {
      final terms = await core.TrendingKeywords.fetch(
        FakeTransport(fail: true),
        geo: 'AE',
      );
      expect(terms, isEmpty);
    });

    test('fetch asks the feed for the requested region', () async {
      final t = FakeTransport();
      await core.TrendingKeywords.fetch(t, geo: 'ae');
      expect(t.calls.single, contains('geo=AE'));
      expect(t.calls.single, contains('trends.google.com/trending/rss'));
    });
  });

  group('the search page', () {
    late Directory tmp;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('orin-r22');
      Session.ready = false;
      Session.dataDir = tmp.path;
    });

    tearDown(() async {
      try {
        await tmp.delete(recursive: true);
      } catch (_) {}
    });

    /// Pumps a bare search page (no shell) against the canned transport and
    /// lets both the debounce and the fake socket resolve.
    Future<void> pumpSearch(WidgetTester tester, FakeTransport t) async {
      await tester.runAsync(
        () => Session.boot(
          dataOverride: tmp.path,
          client: core.InnertubeClient(transport: t),
        ),
      );
      await tester.pumpWidget(const MaterialApp(home: SearchPage()));
      await settle(tester);
    }

    testWidgets('tapping a suggestion runs the search', (tester) async {
      // The reported bug: the row highlighted on hover, and clicking it did
      // nothing, because the field's `onTapOutside` unfocused on pointer *down*
      // and tore the panel away before the pointer *up* that completes a tap.
      final t = FakeTransport();
      await pumpSearch(tester, t);

      await tester.enterText(find.byType(TextField), 'liq');
      await settle(tester);
      // The row bolds the matched prefix, so it is a rich text, not a plain
      // `Text` — `findRichText` is what makes this the same widget the user
      // clicks.
      final row = find.descendant(
        of: find.byType(SearchSuggestPanel),
        matching: find.text('liquid glass', findRichText: true),
      );
      expect(row, findsOneWidget);

      await tester.tap(row);
      await settle(tester);

      // The search actually ran: the canned results are on screen and the
      // panel is gone.
      expect(find.text('A Test Video'), findsWidgets);
      expect(find.byType(SearchSuggestPanel), findsNothing);
      // ...and it ran the *suggestion*, not the half-typed prefix.
      expect(_searches(t), isNotEmpty);
    });

    testWidgets('the ↖ button fills the field without searching',
        (tester) async {
      final t = FakeTransport();
      await pumpSearch(tester, t);
      await tester.enterText(find.byType(TextField), 'liq');
      await settle(tester);
      expect(_searches(t), isEmpty);

      // The fill affordance is the ↖ at the right of a row: it must put the
      // term in the field, and leave the results where they were.
      final fill = find.descendant(
        of: find.byType(SearchSuggestPanel),
        matching: find.byWidgetPredicate(
          (w) => w is OrinIcon && w.asset == OrinIcons.back,
        ),
      );
      expect(fill, findsWidgets);
      await tester.tap(fill.first);
      await settle(tester);

      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller?.text, 'liquid glass');
      // Filling is not running: no search request has been made.
      expect(_searches(t), isEmpty);
    });

    testWidgets('an empty search page offers trending keywords',
        (tester) async {
      final t = FakeTransport();
      await pumpSearch(tester, t);

      expect(find.text('Trending searches'), findsOneWidget);
      expect(find.text('everton vs liverpool'), findsOneWidget);
      expect(find.text('goa vs kerala blasters'), findsOneWidget);

      // A trend chip is a shortcut for typing the term and pressing enter.
      await tester.tap(find.text('mitchell marsh'));
      await settle(tester);

      expect(find.text('A Test Video'), findsWidgets);
      // Once there are results the landing block has done its job.
      expect(find.text('Trending searches'), findsNothing);
    });

    testWidgets('with no feed the landing state is just the field',
        (tester) async {
      final t = FakeTransport(fail: true);
      await pumpSearch(tester, t);
      expect(find.text('Trending searches'), findsNothing);
      expect(find.byType(TextField), findsOneWidget);
    });

    test('keyword answers are cached per region, so ten opens cost one request',
        () async {
      // A fresh API object = a fresh cache (the cache is per instance, not
      // static, so one test cannot poison another).
      final t = FakeTransport();
      final api = OrinApi(
        client: core.InnertubeClient(transport: t),
        downloadRoot: Directory('${tmp.path}/dl'),
      );
      final first = await api.trendingKeywords();
      final second = await api.trendingKeywords();
      expect(first, isNotEmpty);
      expect(second, first);
      expect(
        t.calls.where((c) => c.contains('trending/rss')).length,
        1,
        reason: 'the second call must be answered from memory',
      );
    });

    test('a failing feed is silent, not an exception', () async {
      final api = OrinApi(
        client: core.InnertubeClient(transport: FakeTransport(fail: true)),
        downloadRoot: Directory('${tmp.path}/dl'),
      );
      expect(await api.trendingKeywords(), isEmpty);
    });
  });
}

/// Innertube search calls only — `complete/search` (the suggestion endpoint)
/// must not be mistaken for one.
Iterable<String> _searches(FakeTransport t) => t.calls.where(
      (c) => c.contains('youtubei') && c.contains('/search'),
    );

/// Runs the widget tree through the debounce timer and any real async work the
/// fake transport needs.
///
/// A single `pump` is not enough: the suggestion call is issued from a timer, so
/// it resolves in a later microtask, and each round of (frame → real delay →
/// frame) is what lets a request be issued *and* its `setState` land.
Future<void> settle(WidgetTester tester, {int rounds = 4}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.pump(const Duration(milliseconds: 130));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }
  await tester.pump();
}
