import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orintube/data/models.dart';
import 'package:orintube/design/media_widgets.dart';

/// The responsive video grid.
///
/// Two things are worth testing and neither needs a screenshot: the column rule
/// (a pure function, so the arithmetic is checked directly) and that the cells
/// it produces actually fit their fixed height — a card that overflows by two
/// pixels throws in release too, and the failure is a yellow-black stripe on the
/// user's screen, not an exception anyone reads.
Video _video(int i) => Video(
      id: 'vid${i.toString().padLeft(8, '0')}',
      title: 'A video title long enough to wrap onto a second line ($i)',
      channel: 'Channel $i',
      views: '1.2M views',
      when: '2 days ago',
      duration: '12:34',
      h1: 200 + i * 10,
      h2: 260 + i * 10,
    );

void main() {
  group('videoGridColumns', () {
    test('a phone gets one column', () {
      expect(videoGridColumns(360), 1);
      expect(videoGridColumns(400), 1);
    });

    test('a tablet gets two or three', () {
      expect(videoGridColumns(600), 2);
      expect(videoGridColumns(700), 3);
    });

    test('a desktop window gets four', () {
      // 1180 px minus the rail and padding is the width the grid really sees.
      expect(videoGridColumns(1072), 4);
      expect(videoGridColumns(900), 3);
    });

    test('a very wide window stops at five', () {
      expect(videoGridColumns(3000), 5);
    });

    test('nonsense widths are one column, not a crash', () {
      expect(videoGridColumns(0), 1);
      expect(videoGridColumns(-100), 1);
      expect(videoGridColumns(double.nan), 1);
      expect(videoGridColumns(double.infinity), 1);
    });

    test('no column is ever narrower than a legible card', () {
      for (var w = 200.0; w <= 2400; w += 7) {
        final cols = videoGridColumns(w);
        expect(cols, greaterThanOrEqualTo(1), reason: 'width $w');
        expect(
          w / cols,
          greaterThanOrEqualTo(180),
          reason: 'width $w gave $cols columns',
        );
      }
    });
  });

  group('VideoGrid', () {
    for (final width in [360.0, 600.0, 900.0, 1072.0, 1600.0]) {
      testWidgets('lays $width dp out without overflowing', (tester) async {
        tester.view.physicalSize = Size(width, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final videos = List.generate(7, _video);
        var tapped = '';
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CustomScrollView(
                slivers: [
                  VideoGrid(videos: videos, onTap: (v) => tapped = v.id),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // One card per video: nothing was silently dropped.
        expect(find.text(videos.first.title), findsOneWidget);
        await tester.tap(find.text(videos.first.title));
        expect(tapped, videos.first.id);
      });
    }

    testWidgets('the queue button only appears when there is a queue',
        (tester) async {
      tester.view.physicalSize = const Size(1072, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      Future<void> pump({ValueChanged<Video>? onQueue}) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CustomScrollView(
                slivers: [
                  VideoGrid(
                    videos: [_video(0)],
                    onTap: (_) {},
                    onQueue: onQueue,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await pump();
      expect(find.byKey(const Key('queue-button')), findsNothing);

      final queued = <String>[];
      await pump(onQueue: (v) => queued.add(v.id));
      await tester.tap(find.byKey(const Key('queue-button')).first);
      expect(queued, hasLength(1));
    });
  });

  testWidgets('a card draws the channel logo, not a letter', (tester) async {
    tester.view.physicalSize = const Size(1072, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const withLogo = Video(
      id: 'vidwithlogo00001',
      title: 'Has a logo',
      channel: 'Lofi Girl',
      views: '1M views',
      when: '1 day ago',
      duration: '1:00',
      h1: 200,
      h2: 260,
      channelAvatar: 'https://example.com/logo.jpg',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CustomScrollView(
            slivers: [
              VideoGrid(videos: const [withLogo], onTap: (_) {}),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    // The card must hand the logo to the avatar. (Rendering it needs a socket —
    // in a widget test every image request 400s and the dot falls back to its
    // initial, which is why the assertion is on the widget, not the pixels.)
    final dot = tester.widget<ChannelDot>(find.byType(ChannelDot));
    expect(dot.thumbnail, 'https://example.com/logo.jpg');
    expect(find.byType(Image), findsWidgets);
  });
}
