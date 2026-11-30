import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as m;
import 'package:orintube/app/orin_page_transitions.dart';
import 'package:orintube/design/orin_overlays.dart';
import 'package:orintube/design/tokens.dart';

/// Round 20 audit: one pop-up material, one page transition, M3 motion.
///
/// The three groups are the three questions that were asked — device parity,
/// pop-up consistency, navigation and animation — turned into things a build can
/// fail on. Each one is written to fail against the shape the app had before, so
/// a green run is evidence and not decoration.
void main() {
  group('every pop-up is the same material', () {
    test('nothing in lib/ opens a Material sheet or a Material dialog', () {
      final offenders = <String>[];
      for (final file in Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))) {
        final source = file.readAsStringSync();
        if (file.path.endsWith('orin_overlays.dart')) continue;
        for (final banned in const [
          'showModalBottomSheet',
          'showDialog<',
          'AlertDialog',
        ]) {
          if (source.contains(banned)) offenders.add('${file.path}: $banned');
        }
      }
      expect(
        offenders,
        isEmpty,
        reason: 'these must go through showOrinSheet / showOrinDialog, so the '
            'scrim, the glass panel and the motion are identical everywhere',
      );
    });

    testWidgets('a sheet is one glass surface, and the pick comes back',
        (tester) async {
      String? picked;
      await tester.pumpWidget(
        m.MaterialApp(
          home: m.Scaffold(
            body: m.Builder(
              builder: (context) => m.ElevatedButton(
                onPressed: () async {
                  picked = await showOrinSheet<String>(
                    context: context,
                    builder: (context) => OrinSheetFrame(
                      title: 'Quality',
                      child: OrinDialogAction(
                        label: '720p',
                        onTap: () => m.Navigator.of(context).pop('720p'),
                      ),
                    ),
                  );
                },
                child: const m.Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // Exactly one panel: a second would mean glass nested in glass.
      expect(find.byType(OrinPopupSurface), findsOneWidget);
      expect(find.text('Quality'), findsOneWidget);

      await tester.tap(find.text('720p'));
      await tester.pumpAndSettle();
      expect(picked, '720p');
    });

    testWidgets('a dialog is glass, not a Material AlertDialog',
        (tester) async {
      await tester.pumpWidget(
        m.MaterialApp(
          home: m.Scaffold(
            body: m.Builder(
              builder: (context) => m.ElevatedButton(
                onPressed: () => showOrinConfirm(
                  context,
                  title: 'Delete this?',
                  confirm: 'Delete',
                ),
                child: const m.Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(m.AlertDialog), findsNothing);
      expect(find.byType(OrinPopupSurface), findsOneWidget);
      expect(find.text('Delete this?'), findsOneWidget);
    });

    test('the glass tiers stay inside the legible range', () {
      // Three intensities, not one per call site — and inside the 12–20 px blur
      // band the research puts legibility at.
      expect(OrinGlassTier.values.length, 3);
      expect(OrinGlassTier.lg.blur, lessThanOrEqualTo(20));
      expect(OrinGlassTier.sm.blur, greaterThanOrEqualTo(10));
    });
  });

  group('motion comes from the M3 tokens', () {
    test('the token names carry the M3 numbers', () {
      expect(OrinMotion.medium2, const Duration(milliseconds: 300));
      expect(OrinMotion.short4, const Duration(milliseconds: 200));
      expect(OrinMotion.medium4, const Duration(milliseconds: 400));
      expect(OrinMotion.long2, const Duration(milliseconds: 500));
      expect(OrinMotion.fadeThroughOut, const Duration(milliseconds: 90));
      expect(OrinMotion.fadeThroughIn, const Duration(milliseconds: 210));
    });

    test('the page transition is the app’s, on every platform', () {
      final theme = orinPageTransitions();
      for (final platform in m.TargetPlatform.values) {
        expect(theme.builders[platform], isA<OrinPageTransitionsBuilder>());
      }
      expect(OrinPageTransitionsBuilder.travel, lessThanOrEqualTo(32));
    });

    test('no pop-up hard-codes a duration', () {
      final source = File('lib/design/orin_overlays.dart').readAsStringSync();
      final raw = RegExp(r'Duration\(milliseconds: (\d+)\)')
          .allMatches(source)
          .map((match) => match.group(1))
          .toList();
      expect(
        raw,
        everyElement('0'),
        reason: 'use OrinMotion tokens so one change moves every pop-up',
      );
    });
  });

  group('reduce motion means no travel', () {
    testWidgets('the app reports reduce and zeroes the durations',
        (tester) async {
      await tester.pumpWidget(
        const m.MediaQuery(
          data: m.MediaQueryData(disableAnimations: true),
          child: m.MaterialApp(home: m.SizedBox()),
        ),
      );
      final context = tester.element(find.byType(m.SizedBox));
      expect(OrinMotion.reduce(context), isTrue);
      expect(OrinMotion.of(context, OrinMotion.medium2), Duration.zero);
    });
  });

  group('player keys match the YouTube split', () {
    test('arrows are the fine step and J/L the coarse one', () {
      final source =
          File('lib/features/watch/watch_page.dart').readAsStringSync();
      expect(RegExp(r'arrowLeft\) \{\s*seekBy\(-5\)').hasMatch(source), isTrue);
      expect(RegExp(r'arrowRight\) \{\s*seekBy\(5\)').hasMatch(source), isTrue);
      expect(RegExp(r'back10\.any').hasMatch(source), isTrue);
    });

    test('the keys YouTube has and this player lacked now exist', () {
      final source =
          File('lib/features/watch/player_shortcuts.dart').readAsStringSync();
      expect(source.contains('speedUp'), isTrue);
      expect(source.contains('speedDown'), isTrue);
      expect(source.contains('miniPlayer'), isTrue);
      expect(source.contains('keyI'), isTrue);
    });

    test('the double tap says what it did', () {
      final source =
          File('lib/features/watch/player_gestures.dart').readAsStringSync();
      // The disc, its two chevrons and the seconds label.
      expect(source.contains('_TapFlash'), isTrue);
      expect(source.contains('seconds seconds'), isTrue);
    });
  });
}
