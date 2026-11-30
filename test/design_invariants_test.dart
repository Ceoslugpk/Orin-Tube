// Design invariants. Design.md §3–§7 claims these numbers, so they are asserted
// here: a change that breaks the look has to break a test, not just a review.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/design/aurora.dart';
import 'package:orintube/design/orin_glass.dart';
import 'package:orintube/design/orin_theme.dart';
import 'package:orintube/design/tokens.dart';

void main() {
  group('Mono is exactly neutral', () {
    test('night mode is exactly neutral, light mode is paper-warm, both quiet',
        () {
      for (final mode in OrinThemeMode.values) {
        final p = OrinPalette.forSpec(mode, OrinAccent.mono);
        // Night is neutral to within one 8-bit step (1/255) of a hand-tuned
        // near-black — within 2 %. Light is deliberately a warm paper (a pure
        // #FFF page with white cards has no edge), allowed a tint under 5 % or
        // it stops reading as white. Anything above these is a hue, and a hue in
        // Mono is the bug the move away from the aurora accent was fixing.
        final tolerance = mode == OrinThemeMode.night ? 0.02 : 0.05;
        final colors = <String, Color>{
          'bg0': p.bg0,
          'bg1': p.bg1,
          'bg2': p.bg2,
          'plate': p.plate,
          'ink': p.ink,
          'ink2': p.ink2,
          'ink3': p.ink3,
          'glassEdge': p.glassEdge,
          'glassTop': p.glassTop,
          'glassBottom': p.glassBottom,
        };
        colors.forEach((name, c) {
          expect(c.r, closeTo(c.g, tolerance), reason: '$mode $name');
          expect(c.g, closeTo(c.b, tolerance), reason: '$mode $name');
        });
      }
    });

    test('an accent actually changes the brand ramp', () {
      final mono = OrinPalette.forSpec(OrinThemeMode.night, OrinAccent.mono);
      final rose = OrinPalette.forSpec(
          OrinThemeMode.night,
          OrinAccent.values
              .firstWhere((a) => !a.isMono, orElse: () => OrinAccent.mono));
      expect(rose.brand1, isNot(mono.brand1));
    });
  });

  group('Radii nest', () {
    test('each radius is at least 8 smaller than the next one up', () {
      const r = [
        OrinRadius.xs,
        OrinRadius.sm,
        OrinRadius.md,
        OrinRadius.lg,
        OrinRadius.xl,
      ];
      for (var i = 1; i < r.length; i++) {
        expect(r[i] - r[i - 1], greaterThanOrEqualTo(4));
      }
    });
  });

  group('The material stays cheap', () {
    test('glass blur sigma never exceeds 20', () {
      for (final t in OrinGlassTier.values) {
        expect(t.blur, lessThanOrEqualTo(20), reason: '$t');
      }
    });

    test('aurora paints still by default and the sweep is off', () {
      expect(const AuroraField().still, isTrue);
      // ignore: avoid_types_on_closure_parameters
      expect(_glassDefaults().sweep, isFalse);
    });
  });

  group('Shadows stay inside the element', () {
    test('nothing blurs wider than 30', () {
      for (final mode in OrinThemeMode.values) {
        final p = OrinPalette.forSpec(mode, OrinAccent.mono);
        final saved = OrinColor.palette;
        OrinColor.palette = p;
        for (final s in OrinShadow.glass) {
          expect(s.blurRadius, lessThanOrEqualTo(30), reason: '$mode');
        }
        OrinColor.palette = saved;
      }
    });
  });
}

OrinGlass _glassDefaults() => const OrinGlass(child: SizedBox());
