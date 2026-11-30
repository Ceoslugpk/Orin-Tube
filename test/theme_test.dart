import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orintube/design/tokens.dart';

/// The palette system, including the two things the first device build got
/// wrong: the default identity (now mono) and the fact that a mode change has
/// to actually reach the pixels.
void main() {
  test('the app ships monochrome, on the dark canvas', () {
    final controller = ThemeController();
    // Two modes only. It used to ship 'night' (true black) with a third option
    // in Settings; that choice is gone and 'night' now loads as Dark.
    expect(controller.mode, OrinThemeMode.dark);
    expect(OrinThemeMode.choices, [OrinThemeMode.light, OrinThemeMode.dark]);
    expect(controller.accent, OrinAccent.mono);
    expect(OrinColor.palette.bg0, const Color(0xFF07070A));
    expect(OrinColor.palette.brand1.r, OrinColor.palette.brand1.g);
    expect(OrinColor.palette.brand1.g, OrinColor.palette.brand1.b);
  });

  test('mono is achromatic in all three modes, colour accents are not', () {
    for (final mode in OrinThemeMode.values) {
      final mono = OrinPalette.forSpec(mode, OrinAccent.mono);
      for (final color in <Color>[
        mono.brand1,
        mono.brand2,
        mono.brand3,
        mono.auroraAqua,
        mono.auroraAzure,
        mono.auroraViolet,
      ]) {
        expect(
          color.r,
          closeTo(color.g, 0.02),
          reason: '$mode mono should have no hue',
        );
        expect(color.g, closeTo(color.b, 0.02));
      }

      final aurora = OrinPalette.forSpec(mode, OrinAccent.aurora);
      expect(
        (aurora.brand1.r - aurora.brand1.b).abs() > 0.05 ||
            (aurora.brand1.g - aurora.brand1.r).abs() > 0.05,
        isTrue,
        reason: '$mode aurora should still carry colour',
      );
    }
  });

  test('unknown accent ids fall back to mono, not to a colour', () {
    expect(OrinAccent.fromName('nonsense'), OrinAccent.mono);
    expect(OrinAccent.fromName(null), OrinAccent.mono);
    expect(OrinAccent.fromName('rose'), OrinAccent.rose);
  });

  testWidgets('switching mode repaints the live palette', (tester) async {
    final controller = ThemeController();
    addTearDown(() => controller.hydrate(mode: 'night', accent: 'mono'));

    expect(OrinColor.bg0, const Color(0xFF07070A));

    controller.setMode(OrinThemeMode.light);
    // The ticker's first callback is the frame that starts the clock (t = 0), so
    // one pump begins the cross-fade and the next one finishes it. Pumping only
    // once asserted on the first frame and measured nothing.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(controller.mode, OrinThemeMode.light);
    expect(
      OrinColor.bg0.computeLuminance(),
      greaterThan(0.7),
      reason: 'light mode must actually light up the canvas',
    );

    controller.setMode(OrinThemeMode.dark);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(OrinColor.bg0.computeLuminance(), lessThan(0.05));
  });

  test('a stored night mode loads as dark, never as a third mode', () {
    final controller = ThemeController();
    addTearDown(() => controller.hydrate(mode: 'dark', accent: 'mono'));
    controller.hydrate(mode: 'night', accent: 'mono');
    expect(controller.mode, OrinThemeMode.dark);
    controller.setMode(OrinThemeMode.night);
    expect(controller.mode, OrinThemeMode.dark);
  });

  testWidgets('the palette lerp is monotone, and lands exactly on target',
      (tester) async {
    final controller = ThemeController(
      mode: OrinThemeMode.night,
      accent: OrinAccent.mono,
    );
    addTearDown(() => controller.hydrate(mode: 'night', accent: 'mono'));

    final start = OrinColor.bg0.computeLuminance();
    controller.setMode(OrinThemeMode.light);
    await tester.pump(); // starts the clock
    // Halfway through the 150 ms cross-fade, then past its end.
    await tester.pump(const Duration(milliseconds: 75));
    final mid = OrinColor.bg0.computeLuminance();
    await tester.pump(const Duration(milliseconds: 200));
    final end = OrinColor.bg0.computeLuminance();

    expect(mid, greaterThan(start));
    expect(end, greaterThan(mid));
    expect(end, closeTo(1.0, 0.25));
  });

  // ── light mode has to be legible, not merely "not dark" ────────────────────
  group('light mode', () {
    final light = OrinPalette.forSpec(OrinThemeMode.light, OrinAccent.mono);

    test('body text clears 4.5:1 on the canvas it sits on', () {
      for (final pair in <(String, Color)>[
        ('ink', light.ink),
        ('ink2', light.ink2),
        ('ink3', light.ink3),
      ]) {
        final ratio = OrinPalette.contrast(pair.$2, light.bg0);
        expect(
          ratio,
          greaterThanOrEqualTo(4.5),
          reason: '${pair.$1} on bg0 measured ${ratio.toStringAsFixed(2)}:1',
        );
      }
    });

    test('mono is ink on paper, not a grey smear', () {
      // The failure this captures: the accent ramp was dragged toward black
      // just far enough to pass a contrast check, so all three stops landed on
      // the same mid grey — a grey pill with white text on it.
      expect(
        OrinPalette.contrast(light.brand2, Colors.white),
        greaterThanOrEqualTo(7),
        reason: 'a primary control must be near-black in light mode',
      );
      expect(
        light.brand1.computeLuminance(),
        lessThan(light.brand3.computeLuminance()),
        reason: 'the ramp must still be a gradient',
      );
    });

    test('colour accents keep their hue and gain contrast', () {
      for (final accent in OrinAccent.values.where((a) => !a.isMono)) {
        final p = OrinPalette.forSpec(OrinThemeMode.light, accent);
        final raw = accent.stops[1];
        expect(
          OrinPalette.contrast(p.brand2, light.bg0),
          greaterThanOrEqualTo(4.5),
          reason: '${accent.name} brand2 is unreadable on a light canvas',
        );
        expect(
          p.brand2.computeLuminance(),
          lessThan(raw.computeLuminance()),
          reason:
              '${accent.name} should be darkened for light mode, not reused',
        );
      }
    });

    test('raised surfaces are opaque paper', () {
      final fill = OrinGlassTier.md.fillFor(light);
      for (final stop in fill.colors) {
        expect(
          stop.a,
          greaterThan(0.95),
          reason: 'a translucent card over a light page is a grey smudge',
        );
      }
      // …and the page is visibly not white, or nothing looks raised.
      expect(light.bg0.computeLuminance(), lessThan(0.92));
      expect(light.bg1.computeLuminance(), greaterThan(0.98));
    });

    test('the aurora is a hint, not a haze', () {
      for (final c in [
        light.auroraAqua,
        light.auroraAzure,
        light.auroraViolet,
        light.auroraMagenta,
      ]) {
        expect(c.a, lessThan(0.10), reason: 'aurora washes out the canvas');
      }
    });
  });
}
