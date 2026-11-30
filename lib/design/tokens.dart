import 'dart:async';

import 'package:flutter/scheduler.dart';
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
    OrinThemeMode.dark,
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

/// Fixed sizes that more than one widget has to agree on.
abstract final class OrinSize {
  /// The height of one pill in the player's action row.
  ///
  /// The row mixes `_Pill` (15 dp glyph, 9 dp padding) with `DownloadPill` (a
  /// 20 dp progress ring), and letting each size itself made the Download pill
  /// two pixels taller and its label sit a few pixels higher than its
  /// neighbours' — the misalignment in the report. One number, used by both.
  static const actionPill = 34.0;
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

  // ── Material 3 motion tokens (round 20) ────────────────────────────────
  //
  // The app had three private durations and three curves, which is fine until
  // every pop-up, sheet and page push picks its own: a sheet that rises in
  // 260 ms next to a dialog that swells in 180 ms next to a page that zooms in
  // 300 ms reads as three different apps. These are the M3 names, so the reason
  // for a number is written down once:
  //
  //   enter  → emphasized decelerate, 300 ms  (arrives fast, lands softly)
  //   exit   → emphasized accelerate, 200 ms  (leaves immediately)
  //   in place (no entering/leaving) → emphasized, 500 ms
  //   utility (chips, ticks) → standard, 200–300 ms
  //
  // Source: M3 "Easing and duration", which pairs emphasized decelerate with
  // 400 ms for entering and emphasized accelerate with 200 ms for exiting. 300
  // is used for entering because this app's travel distances are short (a card
  // that moves 8 px), and 400 ms makes a small move look slow.
  static const short4 = Duration(milliseconds: 200);
  static const medium2 = Duration(milliseconds: 300);
  static const medium4 = Duration(milliseconds: 400);
  static const long2 = Duration(milliseconds: 500);

  static const emphasized = Cubic(.2, 0, 0, 1);
  static const emphasizedDecelerate = Cubic(.05, .7, .1, 1);
  static const emphasizedAccelerate = Cubic(.3, 0, .8, .15);
  static const standard = Cubic(.2, 0, 0, 1);
  static const standardAccelerate = Cubic(.3, 0, 1, 1);

  /// Fade-through, the M3 move between top-level destinations: the outgoing
  /// page fades out quickly and the incoming one fades in while growing from
  /// 92 %, so the two never both look "on top". [fadeThroughOut] and
  /// [fadeThroughIn] are the two halves.
  static const fadeThroughOut = Duration(milliseconds: 90);
  static const fadeThroughIn = Duration(milliseconds: 210);

  /// The duration to actually use, given the user's motion preference.
  ///
  /// "Reduce motion" is not a style choice: for people with vestibular
  /// disorders sliding, zooming and parallax are physically uncomfortable, and
  /// every platform exposes the switch (iOS Reduce Motion, Android Remove
  /// animations, GNOME's enable-animations). Flutter surfaces it as
  /// `MediaQuery.disableAnimations`, and this app also sets it from its own
  /// Appearance switch so it is reachable without hunting through the desktop
  /// environment's settings.
  ///
  /// Fades and state feedback survive; travel and scale do not. Callers use this
  /// for decoration and skip the movement entirely, rather than shortening it.
  static bool reduce(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// [duration], or zero when the user asked for reduced motion.
  static Duration of(BuildContext context, Duration duration) =>
      reduce(context) ? Duration.zero : duration;
}

/// Script coverage for the app's type.
///
/// Orin ships no fonts: it takes the platform's. That is right for a 12 MB
/// download, but it means a script the system has no glyphs for renders as
/// empty boxes — which is what the reminder's translation into Hindi, Bengali,
/// Telugu, Tamil and Arabic is up against on a bare Linux install. Skia already
/// falls back per glyph; naming the usual suspects first makes the fallback
/// land on the intended family instead of whatever fontconfig ranks first, and
/// costs one string list.
///
/// The packaged builds recommend the matching `google-noto-sans-*-fonts`
/// packages (see packaging/rpm/orin-tube.spec).
const orinFontFallback = <String>[
  'Noto Sans',
  'Noto Sans Devanagari',
  'Noto Sans Bengali',
  'Noto Sans Telugu',
  'Noto Sans Tamil',
  'Noto Sans Arabic',
  'Noto Sans CJK SC',
  'Noto Sans Symbols 2',
  'DejaVu Sans',
  'FreeSans',
  'Arial Unicode MS',
];

abstract final class OrinType {
  static const _tabular = [FontFeature.tabularFigures()];

  /// `TextDecoration.none` on every style, deliberately.
  ///
  /// Flutter's error text style — what text gets when no `Material` ancestor sets
  /// a `DefaultTextStyle` — is red monospace with a **yellow double underline**.
  /// A style that overrides size and colour still inherits that decoration, so the
  /// underline survives into production wherever the tree is missing a Material.
  /// Naming it here means no Orin text can ever be underlined by accident, whatever
  /// it is placed under.
  static const _noDecoration = TextDecoration.none;

  static TextStyle get display => TextStyle(
        decoration: _noDecoration,
        fontSize: 28,
        fontWeight: FontWeight.w700,
        letterSpacing: -.84, // −3 %
        height: 1.15,
        color: OrinColor.ink,
      );
  static TextStyle get title => TextStyle(
        decoration: _noDecoration,
        fontSize: 19,
        fontWeight: FontWeight.w800,
        letterSpacing: -.42,
        height: 1.2,
        color: OrinColor.ink,
      );
  static TextStyle get headline => TextStyle(
        decoration: _noDecoration,
        fontSize: 15,
        fontWeight: FontWeight.w700,
        letterSpacing: -.2,
        height: 1.32,
        color: OrinColor.ink,
      );
  static TextStyle get body => TextStyle(
        decoration: _noDecoration,
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
        height: 1.34,
        letterSpacing: -.06,
        color: OrinColor.ink,
      );
  static TextStyle get caption => TextStyle(
        decoration: _noDecoration,
        fontSize: 11.5,
        fontWeight: FontWeight.w500,
        height: 1.35,
        color: OrinColor.ink3,
      );
  static TextStyle get micro => TextStyle(
        decoration: _noDecoration,
        fontSize: 10,
        fontWeight: FontWeight.w600,
        height: 1.2,
        letterSpacing: 1.4, // +14 %
        color: OrinColor.ink3,
      );
  static TextStyle get numeric => TextStyle(
        decoration: _noDecoration,
        fontSize: 11,
        fontWeight: FontWeight.w600,
        fontFeatures: _tabular,
        color: OrinColor.ink2,
      );
}

/// Glass tiers — the only three intensities allowed (DESIGN.md §4).
enum OrinGlassTier {
  sm(blur: 10, radius: OrinRadius.sm, tint: .06),
  md(blur: 16, radius: OrinRadius.md, tint: .10),
  lg(blur: 20, radius: OrinRadius.lg, tint: .16);

  const OrinGlassTier({
    required this.blur,
    required this.radius,
    required this.tint,
  });

  final double blur;
  final double radius;
  final double tint;

  /// Dark: a translucent white tint so the backdrop shows through the frost.
  /// Light: **paper**, not frost. A 10 % white film over a near-white page is
  /// how a card ends up looking like a grey smudge with no edge — so on a light
  /// page the fill is nearly opaque and the elevation comes from the hairline
  /// border and the shadow instead.
  LinearGradient fillFor(OrinPalette p) {
    if (p.isLight) {
      // Flat white, not a gradient: on a light page a two-point shift across a
      // 500 px card is a visible diagonal seam, and it reads as a smudge.
      return const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFFFFFFF), Color(0xFFFFFFFF)],
      );
    }
    final base = tint.clamp(0.02, .30);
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
            color: Color(0x14120E1C),
            blurRadius: 24,
            offset: Offset(0, 8),
            spreadRadius: -16,
          ),
          BoxShadow(
            color: Color(0x0F120E1C),
            blurRadius: 4,
            offset: Offset(0, 1),
            spreadRadius: -2,
          ),
        ]
      : const [
          // 44 → 28 and 14 → 10. A shadow is re-blurred on every repaint of
          // the surface that owns it; at these sizes the difference is invisible
          // and the cost is not.
          BoxShadow(
            color: Color(0xE0000000),
            blurRadius: 28,
            offset: Offset(0, 14),
            spreadRadius: -18,
          ),
          BoxShadow(
            color: Color(0xC0000000),
            blurRadius: 10,
            offset: Offset(0, 3),
            spreadRadius: -6,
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
      : _mode = OrinThemeMode.normalize(mode ?? OrinThemeMode.dark),
        _accent = accent ?? OrinAccent.mono {
    OrinColor.palette = OrinPalette.forSpec(_mode, _accent);
  }

  static final ThemeController instance = ThemeController();

  /// 150 ms, not 420. Every tick rebuilds the whole app — the palette is read
  /// at build time, so a theme change is a full-tree repaint. Measured on the
  /// Settings page that is ~93 ms of work per frame (bench: tool/bench_settings.dart),
  /// so 26 ticks of cross-fade was a second and a half of stutter for an effect
  /// nobody can see at that speed. Nine ticks is a cross-fade you feel as
  /// instant, at a ninth of the cost.
  static const transition = Duration(milliseconds: 150);

  OrinThemeMode _mode;
  OrinAccent _accent;
  Ticker? _ticker;
  int _frames = 0;
  Stopwatch? _started;
  void Function(OrinThemeMode, OrinAccent)? _persist;

  OrinThemeMode get mode => _mode;
  OrinAccent get accent => _accent;
  OrinPalette get palette => OrinColor.palette;
  bool get isLight => _mode.isLight;

  /// True while a mode/accent change is still cross-fading.
  bool get isAnimating => _ticker != null;

  /// Called by the session once the library has loaded, and after every change,
  /// so the choice survives a restart.
  void onChanged(void Function(OrinThemeMode, OrinAccent) persist) =>
      _persist = persist;

  void hydrate({String? mode, String? accent}) {
    // Two modes only: anything an older build stored as 'night' arrives here as
    // Dark, so nobody can be left in a mode the UI cannot show a way out of.
    _mode = OrinThemeMode.fromName(mode);
    _accent = OrinAccent.fromName(accent);
    OrinColor.palette = OrinPalette.forSpec(_mode, _accent);
    notifyListeners();
  }

  void setMode(OrinThemeMode next) {
    next = OrinThemeMode.normalize(next);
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

  /// Lerps palette A → B over [transition], one step per *frame*.
  ///
  /// This used to run on a 16 ms [Timer]. A timer is not a frame: on a busy
  /// isolate it fires late and stacks notifications, so a single change could
  /// queue up more full-tree rebuilds than the screen has frames — the machine
  /// spent the transition rebuilding and the user saw it as "stuck". A [Ticker]
  /// is driven by the scheduler, so at most one rebuild lands per frame, and it
  /// stops when the transition ends instead of asking for another frame.
  void _animateTo(OrinPalette target) {
    _stopTicker();
    final from = OrinColor.palette;
    _frames = 0;
    _started = Stopwatch()..start();
    _ticker = Ticker((elapsed) {
      final t =
          (elapsed.inMilliseconds / transition.inMilliseconds).clamp(0.0, 1.0);
      _frames++;
      if (t >= 1) {
        OrinColor.palette = target;
        notifyListeners();
        _stopTicker();
        _report();
        return;
      }
      OrinColor.palette =
          OrinPalette.lerp(from, target, Curves.easeInOutCubic.transform(t));
      notifyListeners();
    })
      ..start();
  }

  /// One line per completed transition on stderr: how many frames it took and
  /// how long that was in wall time. Diagnostics, not chrome — a theme change
  /// that takes 200 ms on a machine that should do it in 40 is the difference
  /// between "smooth" and "the app is stuck", and there is no other way to see
  /// it from outside the process.
  void _report() {
    final sw = _started;
    if (sw == null || _frames < 2) return;
    final ms = sw.elapsedMilliseconds;
    debugPrint(
      'theme: $_frames frames, $ms ms, '
      '${(ms / _frames).toStringAsFixed(1)} ms/frame',
    );
  }

  void _stopTicker() {
    _ticker?.dispose();
    _ticker = null;
  }

  @override
  void dispose() {
    _stopTicker();
    super.dispose();
  }
}
