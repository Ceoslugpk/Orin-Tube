import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orintube/design/skeleton.dart';

/// "Skeleton loading all over the app" is a claim about widgets, so it is tested
/// with widgets: the placeholders must render, must not throw while animating,
/// must survive the reduce-motion path, and must keep the shape of the content
/// they stand in for.
void main() {
  Widget host(Widget child, {bool disableAnimations = false}) => MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: disableAnimations),
          child: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      );

  testWidgets('a video list renders the requested number of cards', (
    tester,
  ) async {
    await tester.pumpWidget(host(const SkeletonVideoList(count: 3)));
    await tester.pump(const Duration(milliseconds: 300));

    // Three cards, each with a 16:9 thumbnail and three text bars.
    final boxes = find.byType(SkeletonBox);
    expect(boxes, findsNWidgets(3 * 4), reason: '3 cards × (thumb + 3 lines)');
    expect(tester.takeException(), isNull);
  });

  testWidgets('one group drives every placeholder beneath it', (tester) async {
    await tester.pumpWidget(
      host(
        const SkeletonGroup(
          child: Column(
            children: [
              SkeletonBox(height: 20),
              SkeletonBox(height: 20),
              SkeletonBox(height: 20),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    // A shared ticker means the animation advances without any placeholder
    // owning a controller of its own; if that were wrong this would throw on
    // dispose ("AnimationController was not disposed").
    await tester.pumpWidget(host(const SizedBox()));
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduce motion keeps the placeholders and drops the sweep', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(const SkeletonVideoList(count: 2), disableAnimations: true),
    );
    await tester.pump();
    expect(find.byType(SkeletonBox), findsNWidgets(2 * 4));
    // No sweep layer is built when motion is off: only the base boxes remain.
    expect(
      find.descendant(
        of: find.byType(SkeletonBox).first,
        matching: find.byType(FractionallySizedBox),
      ),
      findsNothing,
    );
  });

  testWidgets('the watch skeleton keeps the 16:9 player shape', (tester) async {
    await tester.pumpWidget(host(const SkeletonWatchPage()));
    await tester.pump(const Duration(milliseconds: 200));
    final ratio = tester.getSize(find.byType(AspectRatio).first);
    expect(ratio.width / ratio.height, closeTo(16 / 9, .01));
  });

  testWidgets('channel, comment and history skeletons all build', (
    tester,
  ) async {
    for (final w in const <Widget>[
      SkeletonChannelHeader(),
      SkeletonComments(count: 2),
      SkeletonHistoryList(count: 2),
      SkeletonRail(count: 2),
    ]) {
      await tester.pumpWidget(host(w));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull, reason: '$w');
    }
  });
}
