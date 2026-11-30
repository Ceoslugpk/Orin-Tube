import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:material_ui/material_ui.dart';
import 'package:orintube/app/orin_app.dart';
import 'package:orintube/data/session.dart';
import 'package:orintube/design/tokens.dart';
import 'package:orintube/features/channel/channel_page.dart';
import 'package:orintube/features/library/library_page.dart';
import 'package:orintube/features/playlist/playlist_page.dart';
import 'package:orintube/features/search/search_page.dart';
import 'package:orintube/features/settings/settings_page.dart';
import 'package:orintube/features/watch/watch_page.dart';

import 'fake_transport.dart';

/// Responsive audit.
///
/// Every screen is rendered at three phone widths and one desktop width, in all
/// three modes. The assertion is not "it looks nice" — it is that no
/// `RenderFlex overflowed` error is raised, which is how a premium layout fails
/// once a header gains one more button.
void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('orin-layout');
    Session.ready = false;
    Session.dataDir = tmp.path;
  });

  testWidgets('every screen lays out at every width and mode', (tester) async {
    await tester.runAsync(
      () => Session.boot(
        dataOverride: tmp.path,
        client: core.InnertubeClient(transport: FakeTransport()),
      ),
    );

    final errors = <String>[];
    var where = 'boot';
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      final text = details.exceptionAsString().split('\n').first;
      final creator = details.informationCollector == null
          ? ''
          : details.informationCollector!()
              .map((n) => n.toString())
              .join(' ')
              .replaceAll('\n', ' ');
      errors.add(
        '[$where] $text :: ${creator.length > 400 ? creator.substring(0, 400) : creator}',
      );
    };
    addTearDown(() => FlutterError.onError = previous);

    const widths = [
      Size(360, 800),
      Size(390, 844),
      Size(430, 932),
      Size(1280, 900),
    ];

    for (final mode in OrinThemeMode.values) {
      ThemeController.instance.hydrate(mode: mode.name, accent: 'aurora');
      for (final size in widths) {
        await tester.binding.setSurfaceSize(size);

        where = 'shell/${mode.name}/${size.width}';
        // the shell, with whatever the Home page loaded from the fake transport
        await tester.pumpWidget(
          OrinApp(key: ValueKey('shell-${mode.name}-${size.width}')),
        );
        await tester.pump(const Duration(milliseconds: 2000)); // the splash holds the first 1.5 s
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await tester.takeException();

        for (final page in <(String, Widget Function())>[
          ('search', () => const SearchPage()),
          ('channel', () => const ChannelPage(channelId: 'UCTESTCHANNEL01')),
          ('playlist', () => const PlaylistPage(playlistId: 'PLTESTPLAYLIST01')),
          ('library', () => const LibraryPage()),
          ('settings', () => const SettingsPage()),
          ('watch', () => const WatchPage(videoId: 'VLTESTVIDEO1')),
        ]) {
          where = '${page.$1}/${mode.name}/${size.width}';
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey('${page.$1}-${mode.name}-${size.width}'),
              theme: ThemeData(
                brightness: mode.isLight ? Brightness.light : Brightness.dark,
              ),
              home: page.$2(),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 250));
          await tester.takeException();
        }
      }
    }

    // restore before asserting: a throwing expect while FlutterError.onError is
    // still overridden trips a binding assertion instead of reporting the failure
    FlutterError.onError = previous;
    for (final e in errors.toSet()) {
      // ignore: avoid_print
      print('layout: $e');
    }
    expect(errors, isEmpty, reason: errors.join('\n'));
  });
}
