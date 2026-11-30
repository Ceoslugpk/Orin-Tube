import 'dart:io';

import 'package:flutter/material.dart' show Offset, Rect, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/app/shell_nav.dart';
import 'package:orintube/data/models.dart';
import 'package:orintube/features/watch/mini_player_geometry.dart';

String flat(String path) =>
    File(path).readAsStringSync().replaceAll(RegExp(r'\s+'), ' ');

/// Round 26: the seven things the report named, held in place.
void main() {
  group('1 · the Library exists once, in the shell', () {
    test('the phone chip strip is gone; the rail is the only shape', () {
      final page = flat('lib/features/library/library_page.dart');
      expect(page, isNot(contains('_sectionStrip')));
      expect(page, isNot(contains('_SegmentedTab')));
      expect(page, contains('Widget _sectionRail('));
    });

    test('the rail narrows instead of disappearing', () {
      final page = flat('lib/features/library/library_page.dart');
      // A width that follows the window, and an icon-only mode below it.
      expect(page, contains('available < 720 ?'));
      expect(page, contains('compact: width < 180'));
    });

    test('the rail entries all land in the shell, none push a route', () {
      final shell = flat('lib/app/shell.dart');
      for (var i = 0; i < 4; i++) {
        expect(shell, contains('ShellNav.instance.openLibrary($i)'));
      }
      expect(
        RegExp(r'MaterialPageRoute\(builder: \(_\) => const LibraryPage')
            .hasMatch(shell),
        isFalse,
      );
    });

    test('the player leaves for Downloads without a second Library', () {
      final page = flat('lib/features/watch/watch_page.dart');
      expect(page, contains('Future<void> _goToDownloads()'));
      expect(page, contains('ShellNav.instance.openLibrary(3)'));
      expect(page, isNot(contains('LibraryPage(initialTab: 3)')));
    });

    test('a request switches the section, even to the one already open', () {
      ShellNav.instance.reset();
      ShellNav.instance.openLibrary(1);
      expect(ShellNav.instance.tab.value, ShellNav.libraryTab);
      expect(ShellNav.instance.librarySection.value.$2, 1);
      // The counter, not the value: asking for 1 again is still a request.
      final firstSeq = ShellNav.instance.librarySection.value.$1;
      ShellNav.instance.openLibrary(1);
      expect(ShellNav.instance.librarySection.value.$1, greaterThan(firstSeq));
      ShellNav.instance.reset();
    });
  });

  group('2 · one title, in the header', () {
    test('the watch page does not repeat the title under the player', () {
      final page = flat('lib/features/watch/watch_page.dart');
      expect(
        page,
        isNot(contains('Text(title, style: OrinType.title.copyWith')),
        reason: 'the H1 under the player duplicated the header line',
      );
    });

    test('the header still carries it, next to the back button', () {
      final page = flat('lib/features/watch/watch_page.dart');
      expect(page, contains("title: _info?.title ?? 'Watching'"));
    });

    test('the player chrome says the name only where no header exists', () {
      final page = flat('lib/features/watch/watch_page.dart');
      // The chrome's top scrim is the one place a title may still appear, and
      // only at full screen: windowed, the header is eight pixels above it.
      expect(page, contains('if (fullscreen) Padding('));
      final chrome = page.substring(page.indexOf('if (fullscreen) Padding('));
      expect(
        chrome.substring(0, 200),
        isNot(contains('if (!fullscreen)')),
      );
    });
  });

  group('3 · a failed open is retried before it is reported', () {
    test('only a healthy engine is adopted from the card', () {
      final page = flat('lib/features/watch/watch_page.dart');
      final adopt = page.substring(
        page.indexOf('final running = PlaybackHost.instance.info'),
      );
      expect(adopt, contains('_engine.hasStream'));
      expect(adopt, contains('_engine.error == null'));
    });

    test('the retry asks for a fresh stream, once', () {
      final page = flat('lib/features/watch/watch_page.dart');
      expect(page, contains('bool _retriedOpen = false;'));
      expect(page, contains('unawaited(_load(refresh: true));'));
    });

    test('the card answers a dead stream by itself, once', () {
      final card = flat('lib/features/watch/mini_player.dart');
      expect(card, contains('bool _retriedOpen = false;'));
      expect(card,
          contains("showOrinToast(context, 'Reconnecting with a fresh link')"));
      expect(card, contains('_retriedOpen = false;'));
      // The retry is the same call the overlay's own Retry makes.
      expect(card, contains('refresh: true,'));
    });

    test('the launcher can be asked for a fresh stream too', () {
      final launcher = flat('lib/data/playback_launcher.dart');
      expect(launcher, contains('bool refresh = false'));
      expect(
          launcher, contains('Session.api.streams(videoId, refresh: refresh)'));
    });
  });

  group('4 · the desktop draws the title bar, not the app', () {
    test('the window keeps the system title bar', () {
      final chrome = flat('lib/app/window_chrome.dart');
      expect(chrome, contains('TitleBarStyle.normal'));
      expect(chrome, isNot(contains('TitleBarStyle.hidden')));
    });

    test('nothing in the tree draws a second bar', () {
      final app = flat('lib/app/orin_app.dart');
      expect(app, isNot(contains('DesktopTitleBar')));
      expect(app, isNot(contains('_WindowChrome')));
    });
  });

  group('5 · thumbnails wait in grey', () {
    test('the placeholder is neutral, the same for every video', () {
      const a = Video(
        id: 'aaaaaaaaaaa',
        title: 'A',
        channel: 'C',
        views: '',
        when: '',
        duration: '1:00',
        h1: .62,
        h2: .38,
      );
      const b = Video(
        id: 'zzzzzzzzzzz',
        title: 'B',
        channel: 'C',
        views: '',
        when: '',
        duration: '1:00',
        h1: .05,
        h2: .9,
      );
      expect(
        a.art.colors,
        b.art.colors,
        reason: 'one placeholder, not a palette with forty entries',
      );
      // Grey: the three channels are within a hair of each other, and the same
      // in both stops (the second is the same colour, dimmer).
      final first = a.art.colors.first;
      expect((first.r - first.g).abs(), lessThan(.02));
      expect((first.g - first.b).abs(), lessThan(.02));
      // The second stop is the same grey at lower opacity, not a second hue.
      expect(a.art.colors.last.a, closeTo(.55, .001));
    });

    test('the decorative ring never lands on a real thumbnail', () {
      final widgets = flat('lib/design/media_widgets.dart');
      expect(widgets, contains('if (video.thumbnail.isEmpty)'));
    });
  });

  group('6 · fullscreen is the picture, with its controls', () {
    test('fullscreen renders the player alone, at the size of the box', () {
      final page = flat('lib/features/watch/watch_page.dart');
      expect(page, contains('if (_fullscreen) {'));
      expect(page, contains('SizedBox.expand( child: playerWithCountdown'));
    });

    test('the chrome never hides in fullscreen', () {
      final page = flat('lib/features/watch/watch_page.dart');
      final hide = page.substring(
        page.indexOf('void _scheduleHide()'),
        page.indexOf('void _rememberInput'),
      );
      expect(hide, contains('if (_fullscreen) {'));
      expect(hide, contains('_showChromeNow();'));
      expect(
        page.substring(page.indexOf('void _toggleChrome()')).split('void ')[1],
        contains('if (_fullscreen)'),
      );
    });

    test('the pointer leaving the picture does not take the bar with it', () {
      final page = flat('lib/features/watch/watch_page.dart');
      // Three ways to lose the chrome, three guards: the idle timer, the
      // toggle, and — the one that bit — the pointer leaving the player, which
      // hid the bar 250 ms after the mouse crossed to the second monitor.
      final exit = page.substring(
        page.indexOf('void _hideChromeSoon()'),
        page.indexOf('bool get _hideCursor'),
      );
      expect(exit, contains('if (_fullscreen) {'));
      expect(exit, contains('_showChromeNow();'));
    });
  });

  group('7b · minimise works even when the player is the first route', () {
    test('the card is adopted, then the page actually leaves', () {
      final page = flat('lib/features/watch/watch_page.dart');
      final body = page.substring(
        page.indexOf('Future<void> _minimise() async {'),
        page.indexOf('Future<void> _toggleFullscreen() async {'),
      );
      expect(body, contains('PlaybackHost.instance.adopt('));
      // `maybePop()` alone did nothing on a launch deep link: the player was
      // the first route, so the video kept playing behind a page that never left.
      expect(body, isNot(contains('maybePop()')));
      expect(body, contains('if (nav.canPop()) {'));
      expect(body, contains('pushReplacement('));
    });
  });

  group('7 · the card stays inside the box it was given', () {
    test('the card is laid out against its own constraints', () {
      final player = flat('lib/features/watch/mini_player.dart');
      expect(player, contains('Positioned.fill( child: LayoutBuilder('));
      expect(player, contains('final viewport = constraints.biggest;'));
      expect(
        player,
        isNot(contains('final window = MediaQuery.sizeOf(context);')),
        reason: 'the window is not the box the card lives in',
      );
    });

    test(
        'a card at the remembered corner of a 1080-tall window still fits '
        'in a 720-tall one', () {
      // The same arithmetic the shell now feeds: the box, not the window.
      final remembered =
          Rect.fromLTWH(1180 - 340 - 16, 1080 - 249 - 16, 340, 249);
      final box = const Size(1180, 720);
      final placed = clampMiniRect(remembered, box);
      expect(placed.bottom, lessThanOrEqualTo(box.height));
      expect(placed.right, lessThanOrEqualTo(box.width));
      expect(placed.height, miniHeightFor(340));
    });

    test('dragging cannot leave the box either', () {
      final start = miniDefaultRect(const Size(1180, 720));
      // A drag far past the bottom-right corner.
      final dragged = start.shift(const Offset(400, 400));
      final placed = clampMiniRect(dragged, const Size(1180, 720));
      expect(placed.right, lessThanOrEqualTo(1180));
      expect(placed.bottom, lessThanOrEqualTo(720));
    });
  });
}
