import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';
import 'deep_links.dart';
import 'shell.dart';
import 'splash_gate.dart';

/// The app. Wraps the shell in a listener on [ThemeController], so switching
/// mode or accent repaints the whole tree — and because the controller lerps the
/// palette, the change is a 420 ms cross-fade rather than a snap.
class OrinApp extends StatefulWidget {
  const OrinApp({super.key, this.initialLink, this.boot});

  /// A link from the process arguments (desktop `%U` launches). Opened once,
  /// after the first frame, so the shell exists underneath it.
  final String? initialLink;

  /// Everything `main()` has to finish before the shell is worth showing:
  /// the library on disk, the feed-preview hooks, the desktop title bar.
  ///
  /// Null means "nothing to wait for" — a widget test, a hot restart — and the
  /// shell is painted straight away, with no splash to skip through.
  final Future<void>? boot;

  @override
  State<OrinApp> createState() => _OrinAppState();
}

class _OrinAppState extends State<OrinApp> with WidgetsBindingObserver {
  final _navigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Cold start: the engine puts the launching intent's URL in the default
    // route name. Read it after the first frame so the shell and the local
    // library exist before a page is pushed on top of them.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // The argv link wins: on a desktop launch the engine's default route name
      // is '/', so without this a `%U` launch opened Home and ignored the URL.
      final fromArgs = widget.initialLink;
      if (fromArgs != null && fromArgs.isNotEmpty) {
        _open(fromArgs);
        return;
      }
      final initial =
          WidgetsBinding.instance.platformDispatcher.defaultRouteName;
      if (initial.isNotEmpty && initial != '/') _open(initial);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Warm start: Android delivers further intents to the same engine, and
  /// `singleTop` in the manifest means they land here rather than stacking a
  /// second copy of the app.
  @override
  Future<bool> didPushRouteInformation(RouteInformation routeInformation) {
    _open(routeInformation.uri.toString());
    return super.didPushRouteInformation(routeInformation);
  }

  /// Same call for both paths. Modern and legacy engines disagree about whether
  /// the link arrives as `/watch?v=…` or as the full URL with scheme, so both
  /// shapes are reconstructed before parsing.
  void _open(String raw) {
    final location = raw.startsWith('/') ? 'orintube:/$raw' : raw;
    final context = _navigatorKey.currentContext;
    if (context == null) return;
    openOrinLink(context, location);
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeController.instance;
    return AnimatedBuilder(
      animation: theme,
      builder: (context, _) {
        final palette = theme.palette;
        return MaterialApp(
          title: 'Orin Tube',
          debugShowCheckedModeBanner: false,
          navigatorKey: _navigatorKey,
          themeMode: palette.isLight ? ThemeMode.light : ThemeMode.dark,
          theme: _themeData(palette, Brightness.light),
          darkTheme: _themeData(palette, Brightness.dark),
          // Deliberately not `const`: a const child is the same widget instance
          // on every rebuild, and Flutter skips rebuilding an element whose
          // widget is identical. That silently froze the shell against the very
          // thing it was supposed to show — a theme change.
          // ignore: prefer_const_constructors
          home: SplashGate(boot: widget.boot, child: OrinShell()),
        );
      },
    );
  }

  /// Material's own widgets (switches, dropdowns, text cursors, scrollbars) get
  /// the same accent the rest of the app uses, so nothing looks third-party.
  ThemeData _themeData(OrinPalette p, Brightness brightness) {
    final scheme = ColorScheme(
      brightness: brightness,
      primary: p.brand1,
      onPrimary: p.onBrand,
      secondary: p.brand2,
      onSecondary: p.onBrand,
      tertiary: p.brand3,
      onTertiary: p.onBrand,
      error: p.danger,
      onError: Colors.white,
      surface: p.bg1,
      onSurface: p.ink,
      surfaceContainerHighest: p.bg2,
      onSurfaceVariant: p.ink2,
      outline: p.glassEdge,
      outlineVariant: p.glassEdge,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: p.bg0,
      canvasColor: p.bg1,
      splashFactory: NoSplash.splashFactory, // presses scale, they don't ripple
      highlightColor: Colors.transparent,
      visualDensity: VisualDensity.standard,
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: p.brand1,
        selectionColor: p.brand1.withValues(alpha: .3),
        selectionHandleColor: p.brand1,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: p.bg2,
        contentTextStyle: TextStyle(color: p.ink, fontSize: 13),
        behavior: SnackBarBehavior.floating,
      ),
      dividerColor: p.glassEdge,
    );
  }
}
