import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:orintube/app/orin_app.dart';
import 'package:orintube/data/app_dirs.dart';
import 'package:orintube/design/tokens.dart';
import 'package:orintube/data/library.dart';
import 'package:orintube/data/models.dart';
import 'package:orintube/data/orin_api.dart';
import 'package:orintube/data/session.dart';
import 'package:orintube/features/home/home_page.dart';
import 'package:orintube/features/playlist/playlist_page.dart';
import 'package:orintube/features/search/search_page.dart';
import 'package:orintube/features/settings/settings_page.dart';

import 'fake_transport.dart';

double _alpha(Color c) => c.a;

core.InnertubeClient fakeClient(FakeTransport t) => core.InnertubeClient(transport: t);

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('orin-test');
    Session.ready = false;
    Session.dataDir = tmp.path;
  });

  tearDown(() async {
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
  });

  group('content engine mapping', () {
    test('player response maps to StreamInfo + storyboard levels', () async {
      final api = OrinApi(
        client: fakeClient(FakeTransport()),
        downloadRoot: Directory('${tmp.path}/dl'),
      );
      final info = await api.streams('TESTVIDEO01');
      expect(info.title, 'A Test Video');
      expect(info.author, 'Test Channel');
      expect(info.videoStreams.length, 2);
      expect(info.audioStreams.length, 1);
      expect(info.bestVideo!.qualityLabel, '1080p');
      expect(info.captions.single.languageCode, 'en');
      expect(info.serverAbrUrl, 'https://example.com/sabr');
      // storyboard spec decoded: 3 levels, 16:9 pairs
      final sb = info.storyboard!;
      expect(sb.levelCount, 3);
      expect(
        sb.levels.map((l) => '${l.width}x${l.height}'),
        ['48x27', '80x45', '160x90'],
      );
    });

    test('quality cap picks the right stream', () async {
      final api = OrinApi(
        client: fakeClient(FakeTransport()),
        downloadRoot: Directory('${tmp.path}/dl'),
      );
      final info = await api.streams('TESTVIDEO01');
      expect(api.pickVideo(info, 1080)!.qualityLabel, '1080p');
      expect(api.pickVideo(info, 720)!.qualityLabel, '720p');
      expect(api.pickVideo(info, 0)!.qualityLabel, '1080p');
    });

    test('search + lockup + RSS all map to UI videos', () async {
      final api = OrinApi(
        client: fakeClient(FakeTransport()),
        downloadRoot: Directory('${tmp.path}/dl'),
      );
      final results = await api.search('test');
      expect(results, hasLength(1));
      expect(results.first.title, 'A Test Video');
      expect(results.first.channel, 'Test Channel');
      expect(results.first.channelId, 'UCtestchannel0000000000');

      final channel = await api.channel('UCtestchannel0000000000');
      expect(channel.name, 'Test Channel');
      expect(channel.handle, '@testchannel');
      expect(channel.subscriberText, '12K subscribers');
      expect(channel.videos.single.title, 'Lockup Video');

      final related = await api.related('TESTVIDEO01');
      expect(related.single.title, 'Related Video');

      final feed = await api.subscriptionVideos(const [
        Subscription(
          channelId: 'UCtestchannel0000000000',
          name: 'Test Channel',
        ),
      ]);
      expect(feed.single.title, 'Fresh From RSS');
      // RSS gives an absolute timestamp, so the relative label is computed
      expect(feed.single.when, contains('ago'));
    });

    test('sponsorblock segments are filtered to the video', () async {
      final api = OrinApi(
        client: fakeClient(FakeTransport()),
        downloadRoot: Directory('${tmp.path}/dl'),
      );
      final segs = await api.sponsors('TESTVIDEO01');
      expect(segs, hasLength(1));
      expect(segs.single.category, 'sponsor');
      expect(segs.single.startSeconds, 0);
      expect(segs.single.endSeconds, 12.5);
    });

    test('a dead network degrades to a typed error, not a crash', () async {
      final api = OrinApi(
        client: fakeClient(FakeTransport(fail: true)),
        downloadRoot: Directory('${tmp.path}/dl'),
      );
      // The ladder wraps what each client said into one PlaybackException, so
      // the message names every client that failed instead of only the last.
      await expectLater(
        api.streams('TESTVIDEO01'),
        throwsA(isA<PlaybackException>()),
      );
      expect(await api.suggestions('x'), isEmpty);
      expect(await api.sponsors('TESTVIDEO01'), isEmpty);
    });
  });

  group('library persistence', () {
    test('survives a save/load round trip', () async {
      final file = File('${tmp.path}/library.json');
      final lib = Library(file);
      await lib.load();
      lib.subscribe(const Subscription(channelId: 'UC1', name: 'One'));
      lib.recordWatch(
        HistoryEntry(
          videoId: 'V1',
          title: 'T1',
          channel: 'C1',
          positionSeconds: 60,
          durationSeconds: 300,
          watchedAt: DateTime.now(),
        ),
      );
      lib.updateSettings(const OrinSettings(maxVideoHeight: 720));
      await lib.save();

      final reloaded = Library(file);
      await reloaded.load();
      expect(reloaded.subscriptions.single.channelId, 'UC1');
      expect(reloaded.history.single.positionSeconds, 60);
      expect(reloaded.settings.maxVideoHeight, 720);
      expect(reloaded.resumable.single.videoId, 'V1');
    });

    test('a corrupt file does not stop the app booting', () async {
      final file = File('${tmp.path}/library.json');
      await file.writeAsString('{not json at all');
      final lib = Library(file);
      await lib.load();
      expect(lib.subscriptions, isEmpty);
      expect(lib.isLoaded, isTrue);
      expect(File('${file.path}.corrupt').existsSync(), isTrue);
    });

    test('downloads upsert by video id and cancel math is sane', () async {
      final lib = Library(File('${tmp.path}/library.json'));
      await lib.load();
      const entry = DownloadEntry(
        videoId: 'V1',
        title: 'T',
        channel: 'C',
        videoPath: '/v.webm',
        audioPath: '/a.webm',
        container: 'webm',
        state: 'running',
        receivedBytes: 50,
        totalBytes: 100,
      );
      lib.upsertDownload(entry);
      expect(lib.downloads.single.progress, .5);
      lib.upsertDownload(entry.copyWith(state: 'done'));
      expect(lib.downloads, hasLength(1));
      expect(lib.downloads.single.isDone, isTrue);
    });
  });

  group('saved videos', () {
    test('toggle, order and round-trip through library.json', () async {
      final file = File('${tmp.path}/library.json');
      final lib = Library(file);
      await lib.load();

      SavedVideo v(String id) => SavedVideo(
            videoId: id,
            title: 'Title $id',
            channel: 'Channel',
            savedAt: DateTime.utc(2026, 11, 27),
            thumbnail: 'https://example.invalid/$id.jpg',
            durationText: '4:20',
          );

      lib.toggleSaved(v('aaaaaaaaaaa'));
      lib.toggleSaved(v('bbbbbbbbbbb'));
      expect(lib.isSaved('aaaaaaaaaaa'), isTrue);
      // newest first
      expect(lib.saved.map((e) => e.videoId).first, 'bbbbbbbbbbb');

      // toggling again removes
      lib.toggleSaved(v('bbbbbbbbbbb'));
      expect(lib.isSaved('bbbbbbbbbbb'), isFalse);
      expect(lib.saved.length, 1);

      await lib.save();
      final reloaded = Library(file);
      await reloaded.load();
      expect(reloaded.saved.length, 1);
      expect(reloaded.saved.first.videoId, 'aaaaaaaaaaa');
      expect(reloaded.saved.first.durationText, '4:20');
    });
  });

  group('app shell', () {
    testWidgets('boots and renders parsed search results on Home', (tester) async {
      await tester.runAsync(
        () => Session.boot(
          dataOverride: tmp.path,
          client: fakeClient(FakeTransport()),
        ),
      );
      await tester.pumpWidget(const OrinApp());
      await tester.pump(const Duration(milliseconds: 2000)); // the splash holds the first 1.5 s
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(seconds: 2));

      // header + chips
      expect(find.text('For you'), findsOneWidget);
      // the Explore section is fed by a real parse of the canned search JSON
      expect(find.text('A Test Video'), findsWidgets);
    });

    testWidgets('search page renders results and filter chips', (tester) async {
      await tester.runAsync(
        () => Session.boot(
          dataOverride: tmp.path,
          client: fakeClient(FakeTransport()),
        ),
      );
      await tester.pumpWidget(
        const MaterialApp(home: SearchPage(initialQuery: 'test')),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Videos'), findsOneWidget);
      expect(find.text('Playlists'), findsOneWidget);
      expect(find.text('A Test Video'), findsWidgets);
    });

    testWidgets('home shows its own empty state, not fake content', (tester) async {
      await tester.runAsync(
        () => Session.boot(
          dataOverride: tmp.path,
          client: fakeClient(FakeTransport(fail: true)),
        ),
      );
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: HomePage())));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(seconds: 2));
      // with no network and no library there is nothing to show — and the app
      // says so instead of inventing a feed
      expect(find.textContaining('Cannot reach YouTube'), findsOneWidget);
    });
  });

  group('screens', () {
    test('playlist page parses header, stats and entries', () async {
      final api = OrinApi(
        client: fakeClient(FakeTransport()),
        downloadRoot: Directory('${tmp.path}/dl'),
      );
      final pl = await api.raw.playlist('PLTESTPLAYLIST01');
      expect(pl.title, 'A Test Playlist');
      expect(pl.videoCountText, '3 videos');
      expect(pl.author, 'Test Channel');
      expect(
        pl.videos.map((v) => v.title),
        ['First In Playlist', 'Second In Playlist'],
      );
      expect(pl.videos.first.durationText, '4:20');
    });

    testWidgets('playlist screen renders the parsed playlist', (tester) async {
      await tester.runAsync(
        () => Session.boot(
          dataOverride: tmp.path,
          client: fakeClient(FakeTransport()),
        ),
      );
      await tester.pumpWidget(
        const MaterialApp(
          home: PlaylistPage(playlistId: 'PLTESTPLAYLIST01'),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('A Test Playlist'), findsWidgets);
      expect(find.text('First In Playlist'), findsOneWidget);
    });

    testWidgets('every settings dropdown shows its current value', (
      tester,
    ) async {
      // Regression: the dropdowns used to append "p" to *every* option, so the
      // codec picker's value ("Auto") matched no item and DropdownButton threw
      // on build. A dropdown whose value is not in its own list is a crash on
      // any device, so this walks every one the page renders.
      await tester.runAsync(
        () => Session.boot(
          dataOverride: tmp.path,
          client: fakeClient(FakeTransport()),
        ),
      );
      await tester.pumpWidget(const MaterialApp(home: SettingsPage()));
      await tester.pump();
      // Settings is a tabbed page now: the dropdowns live in Playback and
      // Downloads, not in the Appearance panel the page opens on.
      for (final section in ['Playback', 'Downloads']) {
        await tester.tap(find.text(section).first);
        await tester.pump(const Duration(milliseconds: 200));

        final dropdowns = find.byType(DropdownButton<String>);
        expect(dropdowns, findsWidgets);
        for (var i = 0; i < dropdowns.evaluate().length; i++) {
          final w = tester.widget<DropdownButton<String>>(dropdowns.at(i));
          final values = [for (final item in w.items!) item.value];
          expect(
            values.where((v) => v == w.value).length,
            1,
            reason: 'dropdown $i value ${w.value} not exactly once in $values',
          );
        }
      }
    });

    testWidgets('settings writes through to the library', (tester) async {
      await tester.runAsync(
        () => Session.boot(
          dataOverride: tmp.path,
          client: fakeClient(FakeTransport()),
        ),
      );
      await tester.pumpWidget(const MaterialApp(home: SettingsPage()));
      await tester.pump();

      // SponsorBlock is in the Playback section, one chip away.
      await tester.tap(find.text('Playback').first);
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('PLAYBACK'), findsOneWidget);
      // The section chip row is a Scrollable too, so name the page's own list.
      await tester.scrollUntilVisible(
        find.text('SponsorBlock'),
        300,
        scrollable: find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pump();
      expect(find.text('SponsorBlock'), findsOneWidget);

      // flip the SponsorBlock switch (identified by its label row, not by
      // index — the first switch on the page is "Audio only") and confirm the
      // model and the file on disk agree
      final sponsorSwitch = find.descendant(
        of: find
            .ancestor(
              of: find.text('SponsorBlock'),
              matching: find.byType(Row),
            )
            .first,
        matching: find.byType(Switch),
      );
      await tester.tap(sponsorSwitch);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.runAsync(() => Session.library.save());

      final reloaded = Library(
        File('${tmp.path}/library.json'),
      );
      await tester.runAsync(reloaded.load);
      expect(reloaded.settings.skipSponsor, isFalse);
    });
  });

  group('theme', () {
    test('three modes are real, not recolours of each other', () {
      final light = OrinPalette.forSpec(OrinThemeMode.light, OrinAccent.aurora);
      final dark = OrinPalette.forSpec(OrinThemeMode.dark, OrinAccent.aurora);
      final night = OrinPalette.forSpec(OrinThemeMode.night, OrinAccent.aurora);

      expect(light.isLight, isTrue);
      expect(dark.isLight, isFalse);
      expect(night.isLight, isFalse);

      // Night is true black — the whole point of the mode.
      expect(night.bg0, const Color(0xFF000000));
      expect(dark.bg0, isNot(const Color(0xFF000000)));
      // Light flips the ink ramp so text stays readable.
      expect(light.ink.computeLuminance(), lessThan(.2));
      expect(dark.ink.computeLuminance(), greaterThan(.5));
      // Night cuts the aurora back so black stays black.
      expect(_alpha(night.auroraAzure), lessThan(_alpha(dark.auroraAzure)));
      expect(_alpha(light.auroraAzure), lessThan(_alpha(dark.auroraAzure)));
    });

    test('every accent produces a distinct brand ramp', () {
      final b1 = <Color>{
        for (final a in OrinAccent.values) OrinPalette.forSpec(OrinThemeMode.dark, a).brand1,
      };
      expect(b1.length, OrinAccent.values.length);
      // Mono plus eight colour accents; the count is asserted so adding a
      // tenth has to be a deliberate edit here too.
      expect(OrinAccent.values.length, 9);
    });

    test('lerp is monotone between the two endpoints', () {
      final a = OrinPalette.forSpec(OrinThemeMode.dark, OrinAccent.aurora);
      final b = OrinPalette.forSpec(OrinThemeMode.light, OrinAccent.aurora);

      expect(OrinPalette.lerp(a, b, 0).bg0, a.bg0);
      expect(OrinPalette.lerp(a, b, 1).bg0, b.bg0);

      final mid = OrinPalette.lerp(a, b, .5).bg0.computeLuminance();
      expect(mid, greaterThan(a.bg0.computeLuminance()));
      expect(mid, lessThan(b.bg0.computeLuminance()));
    });

    test('a mode change survives a restart via library.json', () async {
      await Session.boot(
        dataOverride: tmp.path,
        client: fakeClient(FakeTransport()),
      );
      // Two themes only: a stored "night" is folded into dark on the way out.
      ThemeController.instance.setMode(OrinThemeMode.night);
      ThemeController.instance.setAccent(OrinAccent.rose);

      // the persist hook writes through the library's debounced save
      final file = File('${tmp.path}/library.json');
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await Session.library.save();

      expect(file.existsSync(), isTrue);
      final raw = file.readAsStringSync();
      expect(raw, contains('"themeMode":"dark"'));
      expect(raw, contains('"accent":"rose"'));

      final reloaded = Library(File(file.path));
      await reloaded.load();
      expect(reloaded.settings.themeMode, 'dark');
      expect(reloaded.settings.accent, 'rose');

      // and the controller comes back up on that palette
      ThemeController.instance.hydrate(
        mode: reloaded.settings.themeMode,
        accent: reloaded.settings.accent,
      );
      expect(ThemeController.instance.mode, OrinThemeMode.dark);
      expect(ThemeController.instance.accent, OrinAccent.rose);
      // Dark, not the old true-black third mode.
      expect(OrinColor.palette.bg0, const Color(0xFF07070A));
    });

    testWidgets('the Settings appearance controls drive the live palette', (
      tester,
    ) async {
      await tester.runAsync(
        () => Session.boot(
          dataOverride: tmp.path,
          client: fakeClient(FakeTransport()),
        ),
      );
      ThemeController.instance.hydrate(mode: 'dark', accent: 'aurora');

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: AnimatedBuilder(
            animation: ThemeController.instance,
            builder: (_, __) => const SettingsPage(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('APPEARANCE'), findsOneWidget);
      // Two modes: the segmented control offers Light and Dark, and the third
      // one is gone for good (a stored "night" folds into dark).
      expect(find.text('Light'), findsOneWidget);
      expect(find.text('Dark'), findsOneWidget);
      expect(find.text('Night'), findsNothing);

      await tester.tap(find.text('Light'));
      expect(ThemeController.instance.mode, OrinThemeMode.light);
      // 420 ms transition at 16 ms a tick
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(OrinColor.palette.isLight, isTrue);
      expect(OrinColor.palette.bg0, const Color(0xFFEDEDF2));

      await tester.tap(find.text('Rose'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(ThemeController.instance.accent, OrinAccent.rose);
      expect(Session.library.settings.accent, 'rose');
    });
  });

  group('theme audit', () {
    /// WCAG relative luminance contrast — 4.5 is the body-text floor.
    double contrast(Color a, Color b) {
      final la = a.computeLuminance(), lb = b.computeLuminance();
      final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
      return (hi + .05) / (lo + .05);
    }

    test('ink stays readable on every mode × accent combination', () {
      for (final mode in OrinThemeMode.values) {
        for (final accent in OrinAccent.values) {
          final p = OrinPalette.forSpec(mode, accent);
          expect(
            contrast(p.ink, p.bg0),
            greaterThan(4.5),
            reason: '${mode.name}/${accent.name}: body ink on bg0',
          );
          expect(
            contrast(p.ink, p.bg1),
            greaterThan(4.5),
            reason: '${mode.name}/${accent.name}: body ink on bg1',
          );
          // captions are allowed to be softer, but not invisible
          expect(
            contrast(p.ink2, p.bg0),
            greaterThan(3.0),
            reason: '${mode.name}/${accent.name}: secondary ink',
          );
        }
      }
    });

    testWidgets('the shell renders in light, dark and night without overflow', (
      tester,
    ) async {
      await tester.runAsync(
        () => Session.boot(
          dataOverride: tmp.path,
          client: fakeClient(FakeTransport()),
        ),
      );
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      for (final mode in OrinThemeMode.values) {
        ThemeController.instance.hydrate(mode: mode.name, accent: 'aurora');
        await tester.pumpWidget(const OrinApp());
        await tester.pump(const Duration(milliseconds: 2000)); // the splash holds the first 1.5 s
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          tester.takeException(),
          isNull,
          reason: 'shell threw in ${mode.name}',
        );
        expect(find.byType(OrinApp), findsOneWidget);
      }
    });

    testWidgets('the home header toggle flips light and dark, nothing else', (
      tester,
    ) async {
      await tester.runAsync(
        () => Session.boot(
          dataOverride: tmp.path,
          client: fakeClient(FakeTransport()),
        ),
      );
      ThemeController.instance.hydrate(mode: 'light', accent: 'aurora');
      await tester.pumpWidget(const OrinApp());
      await tester.pump(const Duration(milliseconds: 2000)); // the splash holds the first 1.5 s
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      final order = <OrinThemeMode>[];
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.bySemanticsLabel(RegExp('^Theme:')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 460));
        order.add(ThemeController.instance.mode);
      }
      // Two themes, so the button is a straight flip: dark, light, dark.
      expect(order, [
        OrinThemeMode.dark,
        OrinThemeMode.light,
        OrinThemeMode.dark,
      ]);
      // and it persisted along the way
      expect(Session.library.settings.themeMode, 'dark');
    });
  });

  group('paths', () {
    test('desktop data dir resolves without a plugin', () {
      expect(AppDirs.resolve(override: '/tmp/x'), '/tmp/x');
      expect(AppDirs.resolve().isNotEmpty, isTrue);
    });
  });
}
