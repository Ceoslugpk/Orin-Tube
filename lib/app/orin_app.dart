import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../data/autostart.dart';
import '../data/session.dart';
import '../design/tokens.dart';
import '../features/reminder/reminder_panel.dart';
import 'deep_links.dart';
import 'shell.dart';
import 'splash_screen.dart';
import 'orin_page_transitions.dart';

/// The app. Wraps the shell in a listener on [ThemeController], so switching
/// mode or accent repaints the whole tree — and because the controller lerps the
/// palette, the change is a 420 ms cross-fade rather than a snap.
class OrinApp extends StatefulWidget {
  const OrinApp({super.key, this.initialLink});

  /// A link from the process arguments (desktop `%U` launches). Opened once,
  /// after the first frame, so the shell exists underneath it.
  final String? initialLink;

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
      // The autostart file is the truth about what will happen at login, so the
      // switch is reconciled against it at every launch — a user who deleted the
      // entry by hand should not be told the app will start on its own.
      unawaited(_reconcileAutostart());
      // The argv link wins: on a desktop launch the engine's default route name
      // is '/', so without this a `%U` launch opened Home and ignored the URL.
      final fromArgs = widget.initialLink;
      if (fromArgs != null && fromArgs.isNotEmpty) {
        _open(fromArgs);
        return;
      }
      final initial =
          WidgetsBinding.instance.platformDispatcher.defaultRouteName;
      if (initial.isNotEmpty && initial != '/') {
        _open(initial);
        return;
      }
      // Then the notice, on every launch — unless it was turned off, either by
      // its own "Never show me this again" or by the switch in Settings. It is
      // shown after any deep link has been opened, so a link still lands on the
      // video it named with the notice on top, not instead of it.
      _showReminderOnce();
    });
  }

  /// Makes the stored switch agree with what is on disk.
  static Future<void> _reconcileAutostart() async {
    if (!Platform.isLinux) return;
    final on = await startOnLoginEnabled();
    if (!Session.ready) return;
    final s = Session.library.settings;
    if (s.startOnLogin != on) {
      Session.library.updateSettings(s.copyWith(startOnLogin: on));
    }
  }

  /// Shows the notice, once per launch.
  ///
  /// The guard is per process, not per route: `initState` runs again if the app
  /// widget is rebuilt from scratch (a hot restart in development, a settings
  /// change that rebuilds the root), and a notice that reappears after the user
  /// closed it is worse than one that never appeared.
  static bool _reminderShown = false;

  void _showReminderOnce() {
    if (_reminderShown) return;
    if (!Session.ready) return;
    if (!Session.library.settings.showReminder) return;
    _reminderShown = true;
    final context = _navigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    showReminder(context);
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
    // Settings drive motion, so the app has to hear about them: without the
    // library in this merge, flipping "reduce motion" changed nothing until the
    // next theme change.
    return AnimatedBuilder(
      animation: Listenable.merge([theme, Session.library]),
      builder: (context, _) {
        final palette = theme.palette;
        return MaterialApp(
          title: 'Orin Tube',
          debugShowCheckedModeBanner: false,
          navigatorKey: _navigatorKey,
          // The window's own bar wraps the *navigator*, not the home route. It
          // used to be drawn inside OrinShell, so the drag area and the
          // minimise/close buttons vanished the moment a page was pushed — a
          // window you could not move or close while a video was open. Chrome
          // belongs to the window; routes come and go underneath it.
          builder: (context, child) {
            // Two sources, one answer: the platform's switch (GNOME's
            // enable-animations, iOS Reduce Motion) and ours. Either one on means
            // travel effects are off; every widget that animates asks
            // `OrinMotion.reduce(context)` and gets this value.
            final platform =
                MediaQuery.maybeDisableAnimationsOf(context) ?? false;
            final reduce = platform || Session.library.settings.reduceMotion;
            return _WindowChrome(
              child: MediaQuery(
                data:
                    MediaQuery.of(context).copyWith(disableAnimations: reduce),
                // A Material ancestor for *every* route, including the ones
                // pushed over the shell.
                //
                // `MaterialApp` sets the app-wide `DefaultTextStyle` to an
                // intentionally hideous error style — red, monospace, bold, yellow
                // double underline — and only a `Material` replaces it with the
                // theme's. The shell's `Scaffold` supplied one for the four tabs,
                // but a route pushed on top of it (History, Downloads, Saved,
                // Shorts, Search, Settings) had none, so every line of text on
                // those screens came out underlined in yellow: Flutter telling us
                // our widget tree was wrong, in the most visible way it has.
                // The splash sits *above* the navigator, so it covers dialogs
                // too. Hung off `home` it sat below every route: on a fresh
                // install `initState` raises the study notice, and the first
                // second of the splash played behind a dimmed barrier with the
                // notice painted on top of it. It goes inside the `Material`
                // (so it inherits the theme's text style) and inside the window
                // chrome (which belongs to the window, not to a route).
                child: Material(
                  type: MaterialType.transparency,
                  child: SplashGate(child: child ?? const SizedBox.shrink()),
                ),
              ),
            );
          },
          themeMode: palette.isLight ? ThemeMode.light : ThemeMode.dark,
          theme:
              _themeData(palette, Brightness.light, reduce: _reduce(context)),
          darkTheme:
              _themeData(palette, Brightness.dark, reduce: _reduce(context)),
          // Deliberately not `const`: a const child is the same widget instance
          // on every rebuild, and Flutter skips rebuilding an element whose
          // widget is identical. That silently froze the shell against the very
          // thing it was supposed to show — a theme change.
          // ignore: prefer_const_constructors
          home: OrinShell(),
        );
      },
    );
  }

  /// Material's own widgets (switches, dropdowns, text cursors, scrollbars) get
  /// the same accent the rest of the app uses, so nothing looks third-party.
  /// The motion answer, read where the app can see both switches.
  bool _reduce(BuildContext context) =>
      (MediaQuery.maybeDisableAnimationsOf(context) ?? false) ||
      Session.library.settings.reduceMotion;

  ThemeData _themeData(
    OrinPalette p,
    Brightness brightness, {
    bool reduce = false,
  }) {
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
      // Route transitions are travel, which is exactly what "reduce motion"
      // asks to be spared: a cross-fade instead of the zoom/slide push.
      // One transition for every push, on every platform (round 20). See
      // orin_page_transitions.dart: a 28 px slide + fade, or a plain fade when
      // the user asked for reduced motion. The builder reads the motion
      // preference itself, so `reduce` here is only kept for the comment above.
      pageTransitionsTheme: orinPageTransitions(),
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: p.bg0,
      canvasColor: p.bg1,
      splashFactory: NoSplash.splashFactory, // presses scale, they don't ripple
      highlightColor: Colors.transparent,
      visualDensity: VisualDensity.standard,
      // Skia falls back per glyph anyway; naming the usual families first is
      // what makes a script the platform's default font lacks land on the
      // intended face rather than on whatever fontconfig ranks first.
      textTheme: ThemeData(brightness: brightness).textTheme.apply(
            fontFamilyFallback: orinFontFallback,
          ),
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

/// The window, above every route.
///
/// There is no app-drawn title bar in here any more: the desktop's own title bar
/// is the header (see `window_chrome.dart` → `usesCustomChrome`). Drawing a
/// second one put a fake header under the real one and took the drag region
/// away from the window manager.
class _WindowChrome extends StatelessWidget {
  const _WindowChrome({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}
