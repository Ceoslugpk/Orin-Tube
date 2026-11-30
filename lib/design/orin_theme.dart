import 'package:material_ui/material_ui.dart';

/// ─────────────────────────────────────────────────────────────────────────────
/// Orin Tube · theming
///
/// Two independent axes:
///
///   * **mode** — `light`, `dark`, `night`. `night` is true black for OLED
///     panels: the pixels are off, the aurora is dimmed, and the glass tints are
///     cut back so a dark room does not glow.
///   * **accent** — eight gradient identities. The accent drives the brand
///     stop set, the glow colour and the highlight; nothing structural moves.
///
/// A theme change is *animated*: the controller lerps the whole palette over
/// [transition] so surfaces cross-fade instead of snapping. That is why colours
/// are read through `OrinColor.*` at build time rather than baked into `const`
/// widgets — see DESIGN.md §3.
/// ─────────────────────────────────────────────────────────────────────────────

enum OrinThemeMode {
  light('Light', Brightness.light),
  dark('Dark', Brightness.dark),

  /// Reserved, and **not offered anywhere in the UI**: a third "Night" option
  /// asked the user to make a choice they cannot see the consequences of on a
  /// non-OLED screen. Kept as an enum member only so an older `library.json`
  /// that says `night` still parses; [normalize] folds it into [dark].
  night('Dark', Brightness.dark);

  const OrinThemeMode(this.label, this.brightness);
  final String label;
  final Brightness brightness;

  bool get isLight => this == OrinThemeMode.light;

  /// The only two modes the app offers.
  static const choices = <OrinThemeMode>[light, dark];

  /// Maps anything stored by an older build onto one of the two real modes.
  static OrinThemeMode normalize(OrinThemeMode mode) =>
      mode == OrinThemeMode.night ? OrinThemeMode.dark : mode;

  static OrinThemeMode fromName(String? name) {
    final raw = OrinThemeMode.values.firstWhere(
      (m) => m.name == name,
      orElse: () => OrinThemeMode.dark,
    );
    return normalize(raw);
  }
}

/// One accent = three gradient stops plus a legible foreground.
class OrinAccentSpec {
  const OrinAccentSpec({
    required this.label,
    required this.stops,
    this.onBrand = const Color(0xFF07100E),
  });

  final String label;
  final List<Color> stops;

  /// Text/icon colour that sits *on* the gradient.
  final Color onBrand;
}

enum OrinAccent {
  /// Black-and-white glass: the default. White → graphite gradient, neutral
  /// aurora, no colour anywhere except the semantic red/amber. Everything else
  /// in this enum is an *alternative* identity for people who want colour.
  mono(
    'Mono',
    // Exactly neutral on purpose: equal R, G and B, so no mode can tint it.
    [Color(0xFFF7F7F7), Color(0xFFB5B5B5), Color(0xFF6C6C6C)],
    onBrand: Color(0xFF080808),
  ),
  aurora('Aurora', [Color(0xFF37E0C8), Color(0xFF4F9CFF), Color(0xFFA97BFF)]),
  mint('Mint', [Color(0xFF6BF5C8), Color(0xFF37E0C8), Color(0xFF2BB6A6)]),
  azure('Azure', [Color(0xFF67C2FF), Color(0xFF4F9CFF), Color(0xFF3B6BFF)]),
  violet('Violet', [Color(0xFFC4A2FF), Color(0xFFA97BFF), Color(0xFF7A4DFF)]),
  magenta('Magenta', [Color(0xFFFF9BE0), Color(0xFFE86BD8), Color(0xFFB84DFF)]),
  lime('Lime', [Color(0xFFC9F26B), Color(0xFF9BE36B), Color(0xFF4FC98A)]),
  amber('Amber', [Color(0xFFFFD37A), Color(0xFFFFB347), Color(0xFFFF8A5C)]),
  rose('Rose', [Color(0xFFFF9C9C), Color(0xFFFF6B6B), Color(0xFFD94FA0)]);

  const OrinAccent(this.label, this.stops, {this.onBrand});

  final String label;
  final List<Color> stops;

  /// Mono needs dark text on its near-white gradient; the colour accents all
  /// want the same deep ink, so this only differs for mono.
  final Color? onBrand;

  bool get isMono => this == OrinAccent.mono;

  OrinAccentSpec get spec => OrinAccentSpec(
        label: label,
        stops: stops,
        onBrand: onBrand ?? const Color(0xFF07100E),
      );

  static OrinAccent fromName(String? name) => OrinAccent.values.firstWhere(
        (a) => a.name == name,
        orElse: () => OrinAccent.mono,
      );
}

/// Every colour the app is allowed to use. Built from (mode, accent); lerpable
/// so a switch is an animation, not a flash.
@immutable
class OrinPalette {
  const OrinPalette({
    required this.mode,
    required this.accent,
    required this.bg0,
    required this.bg1,
    required this.bg2,
    required this.plate,
    required this.ink,
    required this.ink2,
    required this.ink3,
    required this.glassEdge,
    required this.glassTop,
    required this.glassBottom,
    required this.fillSoft,
    required this.fillMid,
    required this.fillStrong,
    required this.sweep,
    required this.onBrand,
    required this.brand1,
    required this.brand2,
    required this.brand3,
    required this.mint,
    required this.violet,
    required this.warn,
    required this.danger,
    required this.auroraAqua,
    required this.auroraAzure,
    required this.auroraViolet,
    required this.auroraMagenta,
    required this.scrim,
    required this.glyph,
  });

  final OrinThemeMode mode;
  final OrinAccent accent;

  // surfaces
  final Color bg0;
  final Color bg1;
  final Color bg2;
  final Color plate;

  // ink ramp
  final Color ink;
  final Color ink2;
  final Color ink3;

  // glass
  final Color glassEdge;
  final Color glassTop;
  final Color glassBottom;
  final Color fillSoft; // 5–8 % overlays: chips, skeletons
  final Color fillMid; // 8–12 %: track backgrounds
  final Color fillStrong; // 20 %: rings, dividers on art
  final Color sweep; // specular highlight
  final Color scrim; // player chrome gradient

  // brand
  final Color onBrand;
  final Color brand1;
  final Color brand2;
  final Color brand3;

  // support
  final Color mint;
  final Color violet;
  final Color warn;
  final Color danger;

  // aurora field
  final Color auroraAqua;
  final Color auroraAzure;
  final Color auroraViolet;
  final Color auroraMagenta;

  /// Colour of the mark's inner glyph.
  final Color glyph;

  bool get isLight => mode.isLight;

  LinearGradient get brandGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [brand1, brand2, brand3],
        stops: const [0, .52, 1],
      );

  /// Softer version of the brand gradient, for glow behind a control.
  LinearGradient get brandGlow => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          brand1.withValues(alpha: .55),
          brand2.withValues(alpha: .45),
          brand3.withValues(alpha: .35),
        ],
      );

  /// The tab-bar fill: a touch more opaque than a plain glass tier so labels
  /// stay legible over bright artwork.
  LinearGradient get chromeFill => LinearGradient(
        begin: const Alignment(-.6, -1),
        end: const Alignment(.4, 1),
        colors: [glassTop, glassBottom, glassTop.withValues(alpha: .10)],
        stops: const [0, .52, 1],
      );

  /// WCAG relative contrast between two opaque colours.
  static double contrast(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    final hi = la > lb ? la : lb;
    final lo = la > lb ? lb : la;
    return (hi + .05) / (lo + .05);
  }

  /// Drag [c] toward [ink] until it reads at [ratio] against [on].
  ///
  /// Light mode cannot reuse the accent stops a dark theme paints with: a
  /// mint `#37E0C8` icon on white is 1.6:1, i.e. invisible. Darkening the stop
  /// keeps the accent recognisable while making it legible as *ink* — which is
  /// how the same field is used for progress fills, check marks and small
  /// labels, not only as a fill behind white text.
  static Color legible(Color c, Color on, Color ink, {double ratio = 4.6}) {
    if (contrast(c, on) >= ratio) return c;
    var lo = 0.0;
    var hi = 1.0;
    for (var i = 0; i < 24; i++) {
      final mid = (lo + hi) / 2;
      if (contrast(Color.lerp(c, ink, mid)!, on) >= ratio) {
        hi = mid;
      } else {
        lo = mid;
      }
    }
    return Color.lerp(c, ink, hi)!;
  }

  static OrinPalette forSpec(OrinThemeMode mode, OrinAccent accent) {
    final spec = accent.spec;
    final b1 = spec.stops[0];
    final b2 = spec.stops[1];
    final b3 = spec.stops[2];
    final mono = accent.isMono;

    switch (mode) {
      case OrinThemeMode.dark:
        return OrinPalette(
          mode: mode,
          accent: accent,
          bg0: const Color(0xFF07070A),
          bg1: const Color(0xFF0C0B10),
          bg2: const Color(0xFF121016),
          plate: const Color(0xFF0A1418),
          ink: const Color(0xFFF7F4F8),
          ink2: const Color(0xB3F7F4F8),
          ink3: const Color(0x70F7F4F8),
          glassEdge: const Color(0x24FFFFFF),
          glassTop: const Color(0x38FFFFFF),
          glassBottom: const Color(0x9416131C),
          fillSoft: const Color(0x0DFFFFFF),
          fillMid: const Color(0x14FFFFFF),
          fillStrong: const Color(0x33FFFFFF),
          sweep: const Color(0x2EFFFFFF),
          scrim: const Color(0xB3000000),
          onBrand: spec.onBrand,
          brand1: b1,
          brand2: b2,
          brand3: b3,
          mint: const Color(0xFF7DF3D9),
          violet: const Color(0xFFB08CFF),
          warn: const Color(0xFFFFCF6B),
          danger: const Color(0xFFFF6B6B),
          auroraAqua: mono
              ? const Color(0x1CFFFFFF)
              : Color(b1.toARGB32() & 0x00FFFFFF | 0x38000000),
          auroraAzure: mono
              ? const Color(0x14FFFFFF)
              : Color(b2.toARGB32() & 0x00FFFFFF | 0x66000000),
          auroraViolet: mono
              ? const Color(0x10FFFFFF)
              : Color(b3.toARGB32() & 0x00FFFFFF | 0x6B000000),
          auroraMagenta:
              mono ? const Color(0x0AFFFFFF) : const Color(0x33E86BD8),
          glyph: const Color(0xFFEAF6FF),
        );

      // Not reachable through the UI (see OrinThemeMode.night); the branch is
      // kept so a stored 'night' still paints as true black if it ever loads.
      case OrinThemeMode.night:
        // True black: OLED pixels off, aurora dimmed, glass tints cut back.
        return OrinPalette(
          mode: mode,
          accent: accent,
          bg0: const Color(0xFF000000),
          bg1: const Color(0xFF050506),
          bg2: const Color(0xFF0A0A0D),
          plate: const Color(0xFF000000),
          ink: const Color(0xFFF2F0F4),
          ink2: const Color(0xA6F2F0F4),
          ink3: const Color(0x5CF2F0F4),
          glassEdge: const Color(0x1AFFFFFF),
          glassTop: const Color(0x1FFFFFFF),
          glassBottom: const Color(0xCC000000),
          fillSoft: const Color(0x08FFFFFF),
          fillMid: const Color(0x0FFFFFFF),
          fillStrong: const Color(0x24FFFFFF),
          sweep: const Color(0x1AFFFFFF),
          scrim: const Color(0xCC000000),
          onBrand: spec.onBrand,
          brand1: b1,
          brand2: b2,
          brand3: b3,
          mint: const Color(0xFF6FE3C9),
          violet: const Color(0xFFA98CE8),
          warn: const Color(0xFFEBBE63),
          danger: const Color(0xFFE85F5F),
          auroraAqua: mono
              ? const Color(0x12FFFFFF)
              : Color(b1.toARGB32() & 0x00FFFFFF | 0x14000000),
          auroraAzure: mono
              ? const Color(0x0CFFFFFF)
              : Color(b2.toARGB32() & 0x00FFFFFF | 0x21000000),
          auroraViolet: mono
              ? const Color(0x08FFFFFF)
              : Color(b3.toARGB32() & 0x00FFFFFF | 0x24000000),
          auroraMagenta:
              mono ? const Color(0x06FFFFFF) : const Color(0x0FE86BD8),
          glyph: const Color(0xFFE6F2FA),
        );

      case OrinThemeMode.light:
        // A light page needs a *canvas*, not four shades of white. The page is
        // a cool paper grey, raised surfaces are pure white, and the accent is
        // re-derived for ink use — otherwise every brand-coloured icon, check
        // and progress fill is a pastel smear on white.
        const canvas = Color(0xFFEDEDF2);
        const inkSolid = Color(0xFF121016);
        // Mono is the default accent, and on a light page its ramp has to be
        // *ink* — the exact inverse of the white ramp it paints on black. Left
        // as pastel stops dragged just past the contrast threshold it became a
        // flat mid-grey: grey pill, white label, no gradient, no punch.
        //
        // Colour accents keep their identity, but every stop is re-derived so
        // it works as ink (icons, progress, small labels) *and* as a fill with
        // white on top.
        final Color l1;
        final Color l2;
        final Color l3;
        if (mono) {
          l1 = const Color(0xFF141414);
          l2 = const Color(0xFF242424);
          l3 = const Color(0xFF3C3C3C);
        } else {
          final anchor = legible(b2, canvas, inkSolid);
          l2 = anchor;
          l1 = legible(Color.lerp(anchor, inkSolid, .45)!, canvas, inkSolid);
          l3 = legible(
            Color.lerp(anchor, const Color(0xFFFFFFFF), .22)!,
            canvas,
            inkSolid,
          );
        }
        return OrinPalette(
          mode: mode,
          accent: accent,
          bg0: canvas,
          bg1: const Color(0xFFFFFFFF),
          bg2: const Color(0xFFE3E3EA),
          plate: const Color(0xFF0A1418),
          ink: inkSolid,
          ink2: const Color(0xCC121016),
          ink3: const Color(0x99121016),
          glassEdge: const Color(0x14121016),
          glassTop: const Color(0xFAFFFFFF),
          glassBottom: const Color(0xF4F8F8FB),
          fillSoft: const Color(0x0A121016),
          fillMid: const Color(0x12121016),
          fillStrong: const Color(0x24121016),
          sweep: const Color(0x33FFFFFF),
          scrim: const Color(0x66000000),
          // The accent now reads at 4.6:1 on the canvas, so the thing drawn on
          // top of it is white ink — the same rule the dark theme inverts.
          onBrand: const Color(0xFFFFFFFF),
          brand1: l1,
          brand2: l2,
          brand3: l3,
          mint: const Color(0xFF17836F),
          violet: const Color(0xFF6A3CE0),
          warn: const Color(0xFF8F5E00),
          danger: const Color(0xFFC01F35),
          // A white wash, not black haze: grey blobs behind white cards read as
          // dirt, light ones read as light.
          // Only a hint. A stronger white wash lifted the canvas from
          // #EDEDF2 to #F6F6F9 and left white cards with nothing to sit on —
          // the page looked like paper somebody had breathed on.
          auroraAqua: mono
              ? const Color(0x14FFFFFF)
              : Color(b1.toARGB32() & 0x00FFFFFF | 0x12FFFFFF),
          auroraAzure: mono
              ? const Color(0x0FFFFFFF)
              : Color(b2.toARGB32() & 0x00FFFFFF | 0x0FFFFFFF),
          auroraViolet: mono
              ? const Color(0x0AFFFFFF)
              : Color(b3.toARGB32() & 0x00FFFFFF | 0x0AFFFFFF),
          auroraMagenta:
              mono ? const Color(0x08FFFFFF) : const Color(0x0FFFFFFF),
          glyph: const Color(0xFF0A1418),
        );
    }
  }

  static OrinPalette lerp(OrinPalette a, OrinPalette b, double t) {
    Color c(Color x, Color y) => Color.lerp(x, y, t)!;
    return OrinPalette(
      mode: t < .5 ? a.mode : b.mode,
      accent: t < .5 ? a.accent : b.accent,
      bg0: c(a.bg0, b.bg0),
      bg1: c(a.bg1, b.bg1),
      bg2: c(a.bg2, b.bg2),
      plate: c(a.plate, b.plate),
      ink: c(a.ink, b.ink),
      ink2: c(a.ink2, b.ink2),
      ink3: c(a.ink3, b.ink3),
      glassEdge: c(a.glassEdge, b.glassEdge),
      glassTop: c(a.glassTop, b.glassTop),
      glassBottom: c(a.glassBottom, b.glassBottom),
      fillSoft: c(a.fillSoft, b.fillSoft),
      fillMid: c(a.fillMid, b.fillMid),
      fillStrong: c(a.fillStrong, b.fillStrong),
      sweep: c(a.sweep, b.sweep),
      scrim: c(a.scrim, b.scrim),
      onBrand: c(a.onBrand, b.onBrand),
      brand1: c(a.brand1, b.brand1),
      brand2: c(a.brand2, b.brand2),
      brand3: c(a.brand3, b.brand3),
      mint: c(a.mint, b.mint),
      violet: c(a.violet, b.violet),
      warn: c(a.warn, b.warn),
      danger: c(a.danger, b.danger),
      auroraAqua: c(a.auroraAqua, b.auroraAqua),
      auroraAzure: c(a.auroraAzure, b.auroraAzure),
      auroraViolet: c(a.auroraViolet, b.auroraViolet),
      auroraMagenta: c(a.auroraMagenta, b.auroraMagenta),
      glyph: c(a.glyph, b.glyph),
    );
  }
}
