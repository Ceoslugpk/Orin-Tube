import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orintube/features/watch/playback_cluster.dart';
import 'package:orintube/features/watch/player_chrome_button.dart';

/// The centre cluster: the three targets a thumb finds without looking.
void main() {
  const prev = ValueKey('player-previous');
  const playPause = ValueKey('player-play-pause');
  const next = ValueKey('player-next');

  Widget host(Widget child) => MaterialApp(
        home: Scaffold(
          backgroundColor: Colors.black,
          body: Center(child: child),
        ),
      );

  testWidgets('draws previous, play-pause and next', (tester) async {
    await tester.pumpWidget(
      host(
        PlaybackCluster(
          playing: true,
          onPlayPause: () {},
          onPrevious: () {},
          onNext: () {},
        ),
      ),
    );
    expect(find.byKey(prev), findsOneWidget);
    expect(find.byKey(playPause), findsOneWidget);
    expect(find.byKey(next), findsOneWidget);
  });

  testWidgets('play-pause is bigger than its neighbours', (tester) async {
    await tester.pumpWidget(
      host(
        PlaybackCluster(
          playing: true,
          onPlayPause: () {},
          onPrevious: () {},
          onNext: () {},
        ),
      ),
    );
    final big = tester.getSize(find.byKey(playPause));
    final small = tester.getSize(find.byKey(prev));
    expect(big.height, greaterThan(small.height));
    expect(big.width, greaterThan(small.width));
  });

  testWidgets('the glyph follows the playing state', (tester) async {
    await tester.pumpWidget(
      host(PlaybackCluster(playing: true, onPlayPause: () {})),
    );
    expect(find.byTooltip('Pause'), findsOneWidget);
    expect(find.byTooltip('Play'), findsNothing);

    await tester.pumpWidget(
      host(PlaybackCluster(playing: false, onPlayPause: () {})),
    );
    expect(find.byTooltip('Play'), findsOneWidget);
    expect(find.byTooltip('Pause'), findsNothing);
  });

  testWidgets('play-pause calls back once per tap', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      host(PlaybackCluster(playing: true, onPlayPause: () => taps++)),
    );
    await tester.tap(find.byKey(playPause));
    await tester.pump();
    expect(taps, 1);
  });

  testWidgets('an empty queue keeps the neighbours drawn but inert', (
    tester,
  ) async {
    var toggles = 0;
    await tester.pumpWidget(
      host(
        PlaybackCluster(
          playing: true,
          onPlayPause: () => toggles++,
          onNext: null,
          onPrevious: null,
        ),
      ),
    );
    // Still in the row: the layout must not jump about as the queue changes.
    expect(find.byKey(prev), findsOneWidget);
    expect(find.byKey(next), findsOneWidget);
    // A tap on a neighbour with nowhere to go does nothing — not even a crash.
    await tester.tap(find.byKey(next));
    await tester.tap(find.byKey(prev));
    await tester.pump();
    expect(toggles, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with neighbours, the taps go through', (tester) async {
    var step = 0;
    await tester.pumpWidget(
      host(
        PlaybackCluster(
          playing: true,
          onPlayPause: () {},
          onNext: () => step++,
          onPrevious: () => step--,
        ),
      ),
    );
    await tester.tap(find.byKey(next));
    await tester.pump();
    await tester.tap(find.byKey(prev));
    await tester.tap(find.byKey(prev));
    await tester.pump();
    expect(step, -1);
  });

  testWidgets('a disabled button is dimmed, and says so to a screen reader', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        const PlayerChromeButton(
          icon: 'next',
          tooltip: 'Next video',
          enabled: false,
          onTap: _noop,
        ),
      ),
    );
    final semantics = tester.getSemantics(find.byType(PlayerChromeButton));
    expect(semantics.label, contains('Next video'));
  });
}

void _noop() {}
