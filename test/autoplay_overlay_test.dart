import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orintube/features/watch/autoplay_overlay.dart';

Widget _host({
  int secondsLeft = 5,
  int total = 5,
  VoidCallback? onPlayNow,
  VoidCallback? onCancel,
  String title = 'A very good video about trains',
  String channel = 'Trains Weekly',
}) =>
    MaterialApp(
      home: Scaffold(
        body: Stack(
          children: [
            const ColoredBox(color: Colors.black, child: SizedBox.expand()),
            AutoplayOverlay(
              title: title,
              channel: channel,
              secondsLeft: secondsLeft,
              totalSeconds: total,
              onPlayNow: onPlayNow ?? () {},
              onCancel: onCancel ?? () {},
            ),
          ],
        ),
      ),
    );

void main() {
  testWidgets('says how long is left and what is next', (tester) async {
    await tester.pumpWidget(_host(secondsLeft: 4));
    expect(find.text('UP NEXT IN 4'), findsOneWidget);
    expect(find.text('A very good video about trains'), findsOneWidget);
    expect(find.text('Trains Weekly'), findsOneWidget);
  });

  testWidgets('the bar shrinks as the count falls', (tester) async {
    await tester.pumpWidget(_host(secondsLeft: 5, total: 5));
    double barValue() => tester
        .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
        .value!;
    expect(barValue(), 1.0);

    await tester.pumpWidget(_host(secondsLeft: 2, total: 5));
    expect(barValue(), closeTo(0.4, .001));

    await tester.pumpWidget(_host(secondsLeft: 0, total: 5));
    expect(barValue(), 0.0);
  });

  testWidgets('seconds beyond the total are clamped, not drawn as >1', (
    tester,
  ) async {
    await tester.pumpWidget(_host(secondsLeft: 9, total: 5));
    final v = tester
        .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
        .value!;
    expect(v, lessThanOrEqualTo(1.0));
  });

  testWidgets('a zero total does not divide by zero', (tester) async {
    await tester.pumpWidget(_host(secondsLeft: 0, total: 0));
    final v = tester
        .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
        .value!;
    expect(v, 0.0);
  });

  testWidgets('Play now and Stay here each fire once', (tester) async {
    var played = 0;
    var cancelled = 0;
    await tester.pumpWidget(
      _host(onPlayNow: () => played++, onCancel: () => cancelled++),
    );
    await tester.tap(find.text('Play now'));
    await tester.pump();
    expect(played, 1);
    expect(cancelled, 0);

    await tester.tap(find.text('Stay on this video'));
    await tester.pump();
    expect(cancelled, 1);
    expect(played, 1);
  });

  testWidgets('a long title is truncated to two lines', (tester) async {
    await tester.pumpWidget(
      _host(title: 'x' * 400),
    );
    final text = tester.widget<Text>(find.text('x' * 400));
    expect(text.maxLines, 2);
    expect(text.overflow, TextOverflow.ellipsis);
  });

  testWidgets('no channel line means no empty row', (tester) async {
    await tester.pumpWidget(_host(channel: ''));
    // Up next, title, and the two buttons.
    expect(find.byType(Text), findsNWidgets(4));
  });

  testWidgets('the card sits bottom-right, not over the middle of the picture',
      (tester) async {
    tester.view.physicalSize = const Size(900, 520);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_host());
    await tester.pump(const Duration(milliseconds: 400));
    final card = tester.getRect(find.text('A very good video about trains'));
    expect(card.center.dx, greaterThan(450)); // right half
    expect(card.center.dy, greaterThan(260)); // bottom half
  });

  testWidgets('the queue badge counts what follows this video', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              const ColoredBox(color: Colors.black, child: SizedBox.expand()),
              AutoplayOverlay(
                title: 'One',
                channel: '',
                secondsLeft: 3,
                totalSeconds: 5,
                nextUpCount: 2,
                onPlayNow: () {},
                onCancel: () {},
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('· 3 in queue'), findsOneWidget);
  });
}
