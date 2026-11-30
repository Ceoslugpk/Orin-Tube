import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'orin_theme.dart';

export 'orin_theme.dart';

/// ─────────────────────────────────────────────────────────────────────────────
/// Orin Tube · design tokens
///
/// One source of truth. Nothing in the app may hard-code a colour, radius,
/// duration or curve — it comes from here. See DESIGN.md §3–§6.
///
/// `OrinColor` is a *facade over the live palette*: the values are read at build
/// time so a theme change can cross-fade every surface at once. That is why they
/// are getters, not `const` — a colour cannot animate. Structural tokens
/// (radius, space, motion, type) stay `const`.
/// ─────────────────────────────────────────────────────────────────────────────

abstract final class OrinColor {
  /// The palette currently being painted. Updated by [ThemeController].
  static OrinPalette palette = OrinPalette.forSpec(
    OrinThemeMode.night,
    OrinAccent.mono,
  );

  // surfaces
  static Color get bg0 => palette.bg0;
  static Color get bg1 => palette.bg1;
  static Color get bg2 => palette.bg2;
  static Color get plate => palette.plate;

  // brand — the accent's three stops
  static Color get brand1 => palette.brand1;
  static Color get brand2 => palette.brand2;
  static Color get brand3 => palette.brand3;

  // supporting
  static Color get mint => palette.mint;
  static Color get violet => palette.violet;
  static Color get warn => palette.warn;
  static Color get danger => palette.danger;

  // ink ramp
  static Color get ink => palette.ink;
  static Color get ink2 => palette.ink2;
  static Color get ink3 => palette.ink3;

  // glass
  static Color get glassEdge => palette.glassEdge;
  static Color get glassTop => palette.glassTop;
  static Color get glassBottom => palette.glassBottom;
  static Color get fillSoft => palette.fillSoft;
  static Color get fillMid => palette.fillMid;
  static Color get fillStrong => palette.fillStrong;
  static Color get sweep => palette.sweep;
  static Color get scrim => palette.scrim;
  static Color get onBrand => palette.onBrand;
  static Color get glyph => palette.glyph;

  static LinearGradient get brandGradient => palette.brandGradient;
  static LinearGradient get brandGlow => palette.brandGlow;
  static LinearGradient get chromeFill => palette.chromeFill;

  /// Aurora field. The accent is one blob of four, never the whole field.
  static Color get auroraAqua => palette.auroraAqua;
  static Color get auroraAzure => palette.auroraAzure;
  static Color get auroraViolet => palette.auroraViolet;
  static Color get auroraMagenta => palette.auroraMagenta;

  static bool get isLight => palette.isLight;
}

abstract final class OrinRadius {
  static const xs = 10.0;
  static const sm = 14.0;
  static const md = 20.0;
  static const lg = 28.0;
  static const xl = 34.0;
  static const pill = 999.0;
}

abstract final class OrinSpace {
  static const x1 = 4.0;
  static const x2 = 8.0;
  static const x3 = 12.0;
  static const x4 = 16.0;
  static const x5 = 20.0;
  static const x6 = 24.0;
  static const x8 = 32.0;
}

abstract final class OrinMotion {
  static const fast = Duration(milliseconds: 180);
  static const base = Duration(milliseconds: 320);
  static const slow = Duration(milliseconds: 520);

  /// layout & page pushes
  static const out = Cubic(.22, 1, .36, 1);

  /// taps, lens, sheets — visible overshoot
  static const spring = Cubic(.34, 1.46, .64, 1);

  /// aurora, specular
  static const inOut = Cubic(.65, 0, .35, 1);
}

abstract final class OrinType {
  static const _tabular = [FontFeature.tabularFigures()];

  static TextStyle get display => TextStyle(
        fontSize: 28,
        fontWeight: FontWeight.w700,
        letterSpacing: -.84, // −3 %
        height: 1.15,
        color: OrinColor.ink,
      );
  static TextStyle get title => TextStyle(
        fontSize: 19,
        fontWeight: FontWeight.w800,
        letterSpacing: -.42,
        height: 1.2,
        color: OrinColor.ink,
      );
  static TextStyle get headline => TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w700,
        letterSpacing: -.2,
        height: 1.32,
        color: OrinColor.ink,
      );
  static TextStyle get body => TextStyle(
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
        height: 1.34,
        letterSpacing: -.06,
        color: OrinColor.ink,
      );
  static TextStyle get caption => TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w500,
        height: 1.35,
        color: OrinColor.ink3,
      );
  static TextStyle get micro => TextStyle(
        fontSize: 10,
        fontWeight: FontWeight.w600,
        height: 1.2,
        letterSpacing: 1.4, // +14 %
        color: OrinColor.ink3,
      );
  static TextStyle get numeric => TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        fontFeatures: _tabular,
        color: OrinColor.ink2,
      );
}

/// Glass tiers — the only three intensities allowed (DESIGN.md §4).
enum OrinGlassTier {
  sm(blur: 14, radius: OrinRadius.sm, tint: .06),
  md(blur: 22, radius: OrinRadius.md, tint: .10),
  lg(blur: 28, radius: OrinRadius.lg, tint: .16);

  const OrinGlassTier({
    required this.blur,
    required this.radius,
    required this.tint,
  });

  final double blur;
  final double radius;
  final double tint;

  /// The tint is white-on-dark and white-on-light, but a light page needs a
  /// *weaker* white so the glass reads as frosted paper rather than haze.
  LinearGradient fillFor(OrinPalette p) {
    final boost = p.isLight ? -.02 : 0.0;
    final base = (tint + boost).clamp(0.02, .30);
    return LinearGradient(
      begin: const Alignment(-.6, -1),
      end: const Alignment(.4, 1),
      colors: [
        Colors.white.withValues(alpha: base + .06),
        Colors.white.withValues(alpha: base * .35),
        Colors.white.withValues(alpha: base * .6),
      ],
      stops: const [0, .46, 1],
    );
  }

  LinearGradient get fill => fillFor(OrinColor.palette);
}

abstract final class OrinShadow {
  static List<BoxShadow> get glass => OrinColor.isLight
      ? const [
          BoxShadow(
            color: Color(0x1F1A1626),
            blurRadius: 30,
            offset: Offset(0, 12),
            spreadRadius: -14,
          ),
          BoxShadow(
            color: Color(0x141A1626),
            blurRadius: 10,
            offset: Offset(0, 3),
            spreadRadius: -6,
          ),
        ]
      : const [
          BoxShadow(
            color: Color(0xEB000000),
            blurRadius: 44,
            offset: Offset(0, 18),
            spreadRadius: -20,
          ),
          BoxShadow(
            color: Color(0xCC000000),
            blurRadius: 14,
            offset: Offset(0, 4),
            spreadRadius: -8,
          ),
        ];

  static List<BoxShadow> get lift => OrinColor.isLight
      ? const [
          BoxShadow(
            color: Color(0x1A1A1626),
            blurRadius: 24,
            offset: Offset(0, 12),
            spreadRadius: -14,
          ),
        ]
      : const [
          BoxShadow(
            color: Color(0x99000000),
            blurRadius: 30,
            offset: Offset(0, 14),
            spreadRadius: -18,
          ),
        ];

  /// Brand-coloured halo — the "this control is live" glow.
  static List<BoxShadow> glow(double opacity) => [
        BoxShadow(
          color: OrinColor.brand1.withValues(alpha: opacity),
          blurRadius: 26,
          spreadRadius: -12,
          offset: const Offset(0, 10),
        ),
      ];
}

/// Holds the live theme. `OrinColor.*` reads through this, and the app rebuilds
/// on every notification so surfaces cross-fade.
class ThemeController extends ChangeNotifier {
  ThemeController({OrinThemeMode? mode, OrinAccent? accent})
      : _mode = mode ?? OrinThemeMode.night,
        _accent = accent ?? OrinAccent.mono {
    OrinColor.palette = OrinPalette.forSpec(_mode, _accent);
  }

  static final ThemeController instance = ThemeController();

  static const transition = Duration(milliseconds: 420);
  static const _tick = Duration(milliseconds: 16);

  OrinThemeMode _mode;
  OrinAccent _accent;
  Timer? _ticker;
  void Function(OrinThemeMode, OrinAccent)? _persist;

  OrinThemeMode get mode => _mode;
  OrinAccent get accent => _accent;
  OrinPalette get palette => OrinColor.palette;
  bool get isLight => _mode.isLight;

  /// Called by the session once the library has loaded, and after every change,
  /// so the choice survives a restart.
  void onChanged(void Function(OrinThemeMode, OrinAccent) persist) =>
      _persist = persist;

  void hydrate({String? mode, String? accent}) {
    _mode = OrinThemeMode.values.firstWhere(
      (m) => m.name == mode,
      orElse: () => OrinThemeMode.night,
    );
    _accent = OrinAccent.fromName(accent);
    OrinColor.palette = OrinPalette.forSpec(_mode, _accent);
    notifyListeners();
  }

  void setMode(OrinThemeMode next) {
    if (next == _mode) return;
    _mode = next;
    _animateTo(OrinPalette.forSpec(_mode, _accent));
    _persist?.call(_mode, _accent);
  }

  void setAccent(OrinAccent next) {
    if (next == _accent) return;
    _accent = next;
    _animateTo(OrinPalette.forSpec(_mode, _accent));
    _persist?.call(_mode, _accent);
  }

  /// Toggles light ↔ the last dark variant (dark, or night if that was chosen).
  void toggleLightness() =>
      setMode(_mode.isLight ? OrinThemeMode.dark : OrinThemeMode.light);

  /// Lerps palette A → B over [transition] on a 16 ms timer.
  ///
  /// Elapsed time is counted in ticks, not read from the wall clock: that keeps
  /// the transition deterministic (and testable) and avoids a first-frame jump
  /// when the callback fires late on a busy isolate.
  void _animateTo(OrinPalette target) {
    _ticker?.cancel();
    final from = OrinColor.palette;
    final totalTicks = (transition.inMilliseconds / _tick.inMilliseconds)
        .ceil()
        .clamp(1, 1000);
    var tick = 0;

    _ticker = Timer.periodic(_tick, (timer) {
      tick++;
      final t = (tick / totalTicks).clamp(0.0, 1.0);
      OrinColor.palette = t >= 1
          ? target
          : OrinPalette.lerp(from, target, Curves.easeInOutCubic.transform(t));
      notifyListeners();
      if (t >= 1) {
        timer.cancel();
        _ticker = null;
      }
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }
}
