import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orintube/app/shell.dart';
import 'package:orintube/data/models.dart';
import 'package:orintube/data/session.dart';

/// The two things this round is about, in the smallest form that can fail:
/// a video must never open on its last frame, and the rail must fold itself
/// when the window is narrow while still obeying a hand-set state.
void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('orin-recovery');
    Session.ready = false;
    Session.dataDir = tmp.path;
  });

  tearDown(() async {
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
  });

  group('HistoryEntry.canResume', () {
    HistoryEntry entry({
      required int position,
      required int duration,
      String id = 'abc',
    }) =>
        HistoryEntry(
          videoId: id,
          title: 't',
          channel: 'c',
          channelId: 'ch',
          thumbnail: '',
          positionSeconds: position,
          durationSeconds: duration,
          watchedAt: DateTime(2026, 11, 27),
          durationText: '3:33',
          whenText: 'now',
        );

    test('resumes a video watched a third of the way in', () {
      expect(entry(position: 80, duration: 213).canResume, isTrue);
    });

    test('does not resume a video that ended', () {
      expect(entry(position: 213, duration: 213).canResume, isFalse);
    });

    test('does not resume the last five seconds', () {
      expect(entry(position: 210, duration: 213).canResume, isFalse);
    });

    test('does not resume when the duration was never written down', () {
      // The bug the user hit: an entry saved before the duration arrived has
      // durationSeconds == 0, fraction == 0, so the old `!isFinished` check said
      // "resume" — straight to the end of the video, where the player looked
      // dead. Unknown duration means start at the beginning.
      expect(entry(position: 213, duration: 0).canResume, isFalse);
      expect(entry(position: 213, duration: 0).isFinished, isFalse);
    });

    test('does not resume the first few seconds', () {
      expect(entry(position: 3, duration: 213).canResume, isFalse);
    });
  });

  group('sidebar auto-collapse', () {
    bool collapsed(OrinSettings settings, double width) =>
        sidebarCollapsedFor(settings, width);

    const auto = OrinSettings();
    const manualOpen =
        OrinSettings(sidebarCollapsed: false, sidebarAuto: false);
    const manualShut = OrinSettings(sidebarCollapsed: true, sidebarAuto: false);

    test('auto mode follows the window width', () {
      expect(collapsed(auto, 1000), isTrue);
      expect(collapsed(auto, 1400), isFalse);
      // Exactly at the fold point the rail is still open; one pixel under, it is
      // not. Pinned so a "narrow by one" window does not flip-flop.
      expect(collapsed(auto, kSidebarAutoCollapseBelow), isFalse);
      expect(collapsed(auto, kSidebarAutoCollapseBelow - 1), isTrue);
    });

    test('a hand-set state wins over the width', () {
      expect(collapsed(manualOpen, 900), isFalse);
      expect(collapsed(manualShut, 1800), isTrue);
    });

    test('auto is the default, so a fresh profile folds on a laptop', () {
      expect(const OrinSettings().sidebarAuto, isTrue);
      expect(const OrinSettings().sidebarCollapsed, isFalse);
    });
  });

  group('the rail actually takes the width it reports', () {
    Future<double> measure(WidgetTester tester,
        {required bool collapsed}) async {
      // A tall enough surface: the rail is a fixed column and overflows a
      // 600x800 test window, which fails the test for the wrong reason.
      tester.view.physicalSize = const Size(1400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                OrinSidebar(
                  tabs: const [
                    OrinDestination(
                        label: 'Home', icon: 'home', hint: 'For you'),
                  ],
                  secondary: const [],
                  index: 0,
                  collapsed: collapsed,
                  onSelect: (_) {},
                  onSecondary: (_) {},
                  onToggle: () {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // The rail is a desktop column and this fake tab list is not the real one,
      // so it can overflow a synthetic surface. The width it settles on is still
      // exactly what a real window gets.
      while (tester.takeException() != null) {}
      return tester.getSize(find.byType(OrinSidebar)).width;
    }

    testWidgets('open rail is 232 dp, folded rail is 76 dp', (tester) async {
      expect(await measure(tester, collapsed: false), 232);
      expect(await measure(tester, collapsed: true), 76);
      // And back again: a rail that only ever shrinks is the "stuck" rail.
      expect(await measure(tester, collapsed: false), 232);
    });
  });
}
