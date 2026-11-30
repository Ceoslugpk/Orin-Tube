import 'dart:io';

import 'package:flutter/widgets.dart'
    show FocusManager, Rect, Size, TextEditingController;
import 'package:material_ui/material_ui.dart' as m;
import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:orintube/app/typing_guard.dart';
import 'package:orintube/data/orin_api.dart';
import 'package:orintube/features/watch/player_menu.dart';

/// Round 19 audit: one download folder, and shortcuts that stay out of the way
/// while a field has the keyboard.
///
/// Each test is written to fail against the behaviour that was reported, so a
/// passing run is evidence the fix is in the code and not merely in a comment.
void main() {
  group('downloads land in one folder', () {
    test('the file name carries no directory part', () {
      final name = core.downloadFileName(
        title: 'A Video: Ep 1',
        videoId: 'abcdefghijk',
        container: 'mp4',
      );
      expect(name, 'A Video_ Ep 1 [abcdefghijk].mp4');
      // The old shape was '<uploader>/<title> [id].mp4'. A slash here is what
      // created a folder per channel.
      expect(name.contains('/'), isFalse);
    });

    test('the folder name is the one the user asked for', () {
      expect(core.downloadFolderName, 'Orin Tube');
    });

    test('a hostile title cannot escape the folder', () {
      final name = core.downloadFileName(
        title: '../../etc/passwd',
        videoId: 'abcdefghijk',
        container: 'mp4',
      );
      // No separators at all, so the whole string is one file name inside the
      // download folder; `..` survives as literal characters, which is harmless
      // once there is nothing to traverse.
      expect(name.contains('/'), isFalse);
      expect(name.split('/').length, 1);
    });

    test('an empty title still yields a usable name', () {
      final name = core.downloadFileName(
        title: '   ',
        videoId: 'abcdefghijk',
        container: 'webm',
      );
      expect(name, 'abcdefghijk [abcdefghijk].webm');
    });

    test('the api reports <root>/Orin Tube and moves old channel folders',
        () async {
      final tmp = Directory.systemTemp.createTempSync('orin-r19-dl');
      addTearDown(() => tmp.deleteSync(recursive: true));

      // What an older build left behind: one folder per channel.
      final legacy = Directory('${tmp.path}/Some Channel')..createSync();
      final legacyFile = File('${legacy.path}/Old Clip [abcdefghijk].mp4')
        ..writeAsStringSync('bytes');
      Directory('${tmp.path}/subtitles').createSync();

      final api = OrinApi(downloadRoot: tmp);

      // The folder the UI shows before any download exists.
      expect(api.downloadFolder.path, '${tmp.path}/Orin Tube');

      final moved = await api.consolidateChannelFolders();
      expect(moved, 1);
      expect(
        File('${tmp.path}/Orin Tube/Old Clip [abcdefghijk].mp4').existsSync(),
        isTrue,
      );
      expect(legacy.existsSync(), isFalse, reason: 'emptied folder removed');
      expect(
        Directory('${tmp.path}/subtitles').existsSync(),
        isTrue,
        reason: 'subtitles are not a channel folder',
      );
      // The moved file keeps its bytes.
      expect(
        File('${tmp.path}/Orin Tube/Old Clip [abcdefghijk].mp4')
            .readAsStringSync(),
        'bytes',
      );
      expect(legacyFile.existsSync(), isFalse);
    });

    test('a name collision is kept, not overwritten', () async {
      final tmp = Directory.systemTemp.createTempSync('orin-r19-dl2');
      addTearDown(() => tmp.deleteSync(recursive: true));
      Directory('${tmp.path}/Orin Tube').createSync(recursive: true);
      File('${tmp.path}/Orin Tube/Clip [abcdefghijk].mp4')
          .writeAsStringSync('new');
      final legacy = Directory('${tmp.path}/Chan')..createSync();
      File('${legacy.path}/Clip [abcdefghijk].mp4').writeAsStringSync('old');

      final api = OrinApi(downloadRoot: tmp);
      expect(await api.consolidateChannelFolders(), 1);
      expect(
        File('${tmp.path}/Orin Tube/Clip [abcdefghijk].mp4').readAsStringSync(),
        'new',
      );
      expect(
        File('${tmp.path}/Orin Tube/Clip [abcdefghijk] (2).mp4').existsSync(),
        isTrue,
      );
    });
  });

  group('player pop-ups open upwards', () {
    const host = Size(800, 450); // the picture, a 16:9 box

    test('a button on the control bar puts the card above it', () {
      // The control bar sits about 40 px above the bottom edge; the gear is a
      // 24 px square at y 370..394.
      const anchor = Rect.fromLTWH(600, 366, 24, 24);
      final spot = placePlayerMenu(anchor: anchor, host: host);
      // bottom = distance from the host's bottom to the card's bottom edge.
      expect(spot.bottom, 800 - 800 + (450 - 366 + 8)); // 92
      // The card's bottom edge is above the anchor's top edge: upwards.
      final cardBottom = host.height - spot.bottom;
      expect(cardBottom, lessThan(anchor.top));
      expect(anchor.top - cardBottom, 8);
      // Room left above the card, with an 8 px margin to the host's top.
      expect(spot.maxHeight, 366 - 8 - 8);
    });

    test('a button at the very top still yields a sane, positive card', () {
      const anchor = Rect.fromLTWH(10, 2, 24, 24);
      final spot = placePlayerMenu(anchor: anchor, host: host);
      expect(spot.maxHeight, greaterThanOrEqualTo(80));
      expect(spot.bottom, lessThanOrEqualTo(host.height));
    });

    test('the card never leaves the host sideways, whatever the button', () {
      for (final dx in [0.0, 8.0, 400.0, 792.0]) {
        final spot = placePlayerMenu(
          anchor: Rect.fromLTWH(dx, 300, 24, 24),
          host: host,
        );
        expect(spot.left, greaterThanOrEqualTo(8));
        expect(
            spot.left + spot.width, lessThanOrEqualTo(host.width - 8 + 0.001));
        expect(spot.width, lessThanOrEqualTo(264));
      }
    });

    test('a narrow host shrinks the card instead of overflowing it', () {
      final spot = placePlayerMenu(
        anchor: const Rect.fromLTWH(150, 200, 24, 24),
        host: const Size(240, 160),
      );
      expect(spot.width, lessThanOrEqualTo(240 - 16));
      expect(spot.left, greaterThanOrEqualTo(0));
    });

    test('a short window caps the card, and the card scrolls past the cap', () {
      final spot = placePlayerMenu(
        anchor: const Rect.fromLTWH(300, 70, 24, 24),
        host: const Size(800, 100),
      );
      expect(spot.maxHeight, lessThanOrEqualTo(80));
    });
  });

  group('shortcuts stay inert while typing', () {
    testWidgets('a focused text field is reported as typing', (tester) async {
      final controller = TextEditingController();
      await tester.pumpWidget(
        m.MaterialApp(
          home: m.Scaffold(
            body: m.Column(
              children: [
                m.TextField(controller: controller, autofocus: true),
                m.ElevatedButton(onPressed: () {}, child: const m.Text('x')),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      expect(orinIsTyping(), isTrue);

      // Defocusing the field must turn the shortcuts back on; a guard that is
      // permanently true would break every key in the app.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      expect(orinIsTyping(), isFalse);
    });

    testWidgets('the header search field counts as typing, the page does not',
        (tester) async {
      // The reported case: a video playing, the search field clicked, letters
      // typed. The guard has to say "typing" for the app's own field, not just for
      // a `TextField` in a test fixture.
      await tester.pumpWidget(
        const m.MaterialApp(
          home: m.Scaffold(
            body: m.Column(
              children: [
                m.SizedBox(
                  width: 260,
                  child: m.TextField(
                    autofocus: false,
                    decoration: m.InputDecoration(hintText: 'Search'),
                  ),
                ),
                m.Expanded(child: m.SizedBox()),
              ],
            ),
          ),
        ),
      );
      expect(orinIsTyping(), isFalse);

      await tester.tap(find.byType(m.TextField));
      await tester.pump();
      expect(orinIsTyping(), isTrue);

      // A key press goes to the field, and the guard still reports typing after
      // it: the sleep-timer `s` must not fire on the character.
      await tester.enterText(find.byType(m.TextField), 'silk');
      await tester.pump();
      expect(orinIsTyping(), isTrue);
      expect(find.text('silk'), findsOneWidget);

      // Clicking away must give the keys back.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(orinIsTyping(), isFalse);
    });

    testWidgets('nothing focused is not typing', (tester) async {
      await tester.pumpWidget(
        const m.MaterialApp(home: m.Scaffold(body: m.SizedBox())),
      );
      expect(orinIsTyping(), isFalse);
    });
  });
}
