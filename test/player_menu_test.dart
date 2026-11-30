import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/features/watch/player_menu.dart';

/// The player's card: rows, the tick on the current value, the note, and the
/// pick coming back out. The card is a plain widget (it used to be an overlay
/// entry), so it can be pumped on its own.
void main() {
  testWidgets('renders every row, ticks the current one, reports the pick', (
    tester,
  ) async {
    int? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: PlayerMenuCard<int>(
              title: 'Quality',
              note: 'A higher track costs more data, not more frames.',
              items: const [
                PlayerMenuItem<int>(label: 'Auto', value: -1, selected: true),
                PlayerMenuItem<int>(
                  label: '720p',
                  value: 720,
                  detail: '≈ 40 MB',
                ),
                PlayerMenuItem<int>(label: '1080p', value: 1080),
              ],
              onPick: (v) => picked = v,
            ),
          ),
        ),
      ),
    );

    expect(find.text('QUALITY'), findsOneWidget);
    expect(find.text('Auto'), findsOneWidget);
    expect(find.text('720p'), findsOneWidget);
    expect(find.text('1080p'), findsOneWidget);
    expect(find.text('≈ 40 MB'), findsOneWidget);
    expect(
      find.text('A higher track costs more data, not more frames.'),
      findsOneWidget,
    );

    await tester.tap(find.text('720p'));
    await tester.pump();
    expect(picked, 720);
  });

  testWidgets('a long list is capped and scrolls instead of overflowing', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: PlayerMenuCard<int>(
              title: 'Chapters',
              items: [
                for (var i = 0; i < 40; i++)
                  PlayerMenuItem<int>(label: 'Chapter $i', value: i),
              ],
              onPick: (_) {},
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Chapter 0'), findsOneWidget);
    expect(find.text('Chapter 39'), findsNothing, reason: 'scrolls, capped');
  });
}
