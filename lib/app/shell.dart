import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/playback_host.dart';
import '../data/session.dart';
import '../design/aurora.dart';
import '../design/orin_glass.dart';
import '../design/orin_icon.dart';
import '../design/orin_icons.dart';
import '../design/orin_mark.dart';
import '../design/tokens.dart';
import 'alert_runner.dart';
import 'nav_scope.dart';
import 'network_banner.dart';
import 'typing_guard.dart';
import 'shortcuts_sheet.dart';
import '../features/home/home_page.dart';
import '../features/library/library_page.dart';
import '../features/search/search_page.dart';
import '../features/settings/settings_page.dart';
import '../features/shorts/shorts_page.dart';
import '../features/trends/trends_page.dart';
import '../features/watch/mini_player.dart';

/// One destination in the rail / tab bar.
class OrinDestination {
  const OrinDestination({
    required this.label,
    required this.icon,
    this.hint,
  });

  final String label;
  final String icon;

  /// One line under the label in the expanded rail — the reason to click, not a
  /// second name for the same page. Shown only when the rail is wide.
  final String? hint;
}

/// The app shell: aurora field → page → floating glass tab bar (phone) or
/// glass sidebar (desktop/tablet ≥ 900 dp).
///
/// The sidebar is collapsible and the pages cross-fade when you switch, because
/// the old build had two of the loudest "this is a prototype" tells: a rail that
/// could not get out of the way, and an `IndexedStack` that swapped pages with a
/// hard cut, mid-scroll and all.
class OrinShell extends StatefulWidget {
  const OrinShell({super.key});

  @override
  State<OrinShell> createState() => _OrinShellState();
}

class _OrinShellState extends State<OrinShell> {
  int _index = 0;

  /// The four tabs that get a slot in the phone tab bar.
  static const _tabs = <OrinDestination>[
    OrinDestination(label: 'Home', icon: OrinIcons.home, hint: 'For you'),
    OrinDestination(
      label: 'Trends',
      icon: OrinIcons.trending,
      hint: 'Right now',
    ),
    OrinDestination(
      label: 'Library',
      icon: OrinIcons.library,
      hint: 'Subscriptions, history, offline',
    ),
  ];

  /// Everything the expanded sidebar offers, in YouTube's order: the four you
  /// live in, a rule, then the places you go on purpose.
  static const _secondary = <OrinDestination>[
    OrinDestination(
      label: 'Shorts',
      icon: OrinIcons.play,
      hint: 'Vertical feed',
    ),
    OrinDestination(
      label: 'Subscriptions',
      icon: OrinIcons.subs,
      hint: 'Channels you follow',
    ),
    OrinDestination(
      label: 'History',
      icon: OrinIcons.history,
      hint: 'What you watched',
    ),
    OrinDestination(
      label: 'Downloads',
      icon: OrinIcons.download,
      hint: 'Offline',
    ),
    OrinDestination(
      label: 'Saved',
      icon: OrinIcons.bookmark,
      hint: 'Watch later',
    ),
    OrinDestination(
      label: 'Search',
      icon: OrinIcons.search,
      hint: 'Find anything',
    ),
    OrinDestination(
      label: 'Settings',
      icon: OrinIcons.settings,
      hint: 'Everything else',
    ),
  ];

  @override
  void initState() {
    super.initState();
    // Settings are written from other pages (the Appearance section has both
    // switches), so the rail has to hear about a change to follow it.
    Session.library.addListener(_onLibrary);
    HardwareKeyboard.instance.addHandler(_onKey);
    // New-upload alerts and the offline state both need a context that outlives
    // the page: this one does.
    UploadAlertRunner.start(context);
  }

  @override
  void dispose() {
    Session.library.removeListener(_onLibrary);
    HardwareKeyboard.instance.removeHandler(_onKey);
    UploadAlertRunner.stop();
    super.dispose();
  }

  /// Shell keys, independent of which node has focus.
  ///
  /// `/` opens search, `1`–`6` switch tabs, `Ctrl+B` folds the rail. Skip while
  /// someone is typing: `/` belongs to the field then, and digits are digits.
  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (orinIsTyping()) {
      return false;
    }
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;
    final key = event.logicalKey;
    final ctrl = HardwareKeyboard.instance.isControlPressed;
    if (key == LogicalKeyboardKey.keyB && ctrl) {
      _setCollapsed(!_collapsedFor(MediaQuery.sizeOf(context).width));
      return true;
    }
    if (ctrl || HardwareKeyboard.instance.isAltPressed) return false;
    // Escape leaves a tab, the way it leaves a pushed page. The header's back
    // chevron says "Back (Esc)", so the key has to work — and a tab is only
    // escapable otherwise by clicking Home again.
    if (key == LogicalKeyboardKey.escape && _index != 0) {
      setState(() => _index = 0);
      return true;
    }
    // Shift + ? opens the cheat sheet; plain / still goes to search.
    //
    // Matched two ways on purpose. Whether the platform reports "slash with
    // shift held" or the shifted *symbol* depends on the keymap: X11 and GTK give
    // Flutter `question` for Shift+/ on a US layout, so a check for
    // `slash + isShiftPressed` alone works in a widget test and does nothing on
    // the real desktop. Both spellings are the same user intent.
    if (isShortcutSheetChord(event)) {
      unawaited(showShortcutsSheet(context));
      return true;
    }
    // `I` is the player's own "mini player" key; from the shell it means "bring
    // it back", which is the only half of the toggle a page with no video can
    // offer.
    if (key == LogicalKeyboardKey.keyI) {
      final host = PlaybackHost.instance;
      if (!host.isActive) return false;
      MiniPlayer.openWatch(context);
      return true;
    }
    if (key == LogicalKeyboardKey.slash) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const SearchPage()),
      );
      return true;
    }
    final id = key.keyId;
    for (var i = 0; i < _tabs.length; i++) {
      if (id == LogicalKeyboardKey.digit1.keyId + i) {
        setState(() => _index = i);
        return true;
      }
    }
    return false;
  }

  void _onLibrary() {
    if (mounted) setState(() {});
  }

  /// Collapsed, given the window width.
  ///
  /// Two states, not one: "auto" means follow the width, and "manual" means the
  /// user decided — a rail that springs back open the moment the window grows
  /// reads as broken, and so does one that ignores the chevron.
  bool _collapsedFor(double width) =>
      sidebarCollapsedFor(Session.library.settings, width);

  void _setCollapsed(bool value) {
    setState(() {});
    // A tap is a decision: from now on the width does not override it.
    Session.library.updateSettings(
      Session.library.settings.copyWith(
        sidebarCollapsed: value,
        sidebarAuto: false,
      ),
    );
  }

  void _openSecondary(BuildContext context, OrinDestination d) {
    switch (d.label) {
      case 'Shorts':
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const ShortsPage()),
        );
      case 'Search':
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const SearchPage()),
        );
      case 'Settings':
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const SettingsPage()),
        );
      // One screen behind all four: the Library's own sections. Deep links only
      // choose which section is showing when it opens.
      case 'Subscriptions':
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const LibraryPage(initialTab: 0)),
        );
      case 'History':
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const LibraryPage(initialTab: 1)),
        );
      case 'Downloads':
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const LibraryPage(initialTab: 3)),
        );
      case 'Saved':
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const LibraryPage(initialTab: 2)),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final windowWidth = MediaQuery.sizeOf(context).width;
    final isWide = windowWidth >= 900;
    final collapsedHere = _collapsedFor(windowWidth);

    // Not const: identical const widgets are not rebuilt, so the pages would
    // keep the old palette forever (see orin_app.dart).
    final pages = <Widget>[
      // ignore: prefer_const_constructors
      HomePage(),
      // ignore: prefer_const_constructors
      TrendsPage(),
      // ignore: prefer_const_constructors
      LibraryPage(),
    ];

    final shortcuts = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.slash): () =>
          Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const SearchPage())),
      for (var i = 0; i < _tabs.length; i++)
        SingleActivator(
          LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + i),
        ): () => setState(() => _index = i),
      // Ctrl+B toggles the sidebar — the binding every editor and IDE uses, so
      // nobody has to learn it.
      const SingleActivator(LogicalKeyboardKey.keyB, control: true): () =>
          _setCollapsed(!collapsedHere),
    };

    // Back semantics for the tabs, which are a *lateral* move, not history.
    //
    // On a phone the system back gesture must do something sensible on a tab other
    // than Home: the convention (and the Platform guidance) is "go to the start
    // destination" rather than "close the app from wherever you are"
    // ([navigation guide](https://copyprogramming.com/howto/handling-back-button-in-android-navigation-component)).
    // Deep pages are real routes and pop themselves, so this only fires when the
    // shell is the top of the stack.
    return PopScope(
      canPop: _index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_index != 0) setState(() => _index = 0);
      },
      child: Scaffold(
        backgroundColor: OrinColor.bg0,
        body: Column(
          children: [
            // The title bar is drawn once, above the whole navigator (orin_app).
            // Drawing it here too put a second 36 px strip inside the window.
            Expanded(
              child: Focus(
                autofocus: true,
                // `CallbackShortcuts` is kept for the cases Flutter routes for us
                // (a focused text field swallowing digits, for one) *and* the same
                // bindings are installed on HardwareKeyboard below: focus leaves
                // this node the moment anything else is clicked, and a shell
                // shortcut that only works before the first click is a shortcut
                // nobody can find. See _installKeyboard.
                child: CallbackShortcuts(
                  bindings: shortcuts,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      const Positioned.fill(child: AuroraField()),
                      Positioned.fill(
                        child: SafeArea(
                          bottom: false,
                          child: Row(
                            children: [
                              if (isWide)
                                OrinSidebar(
                                  tabs: _tabs,
                                  secondary: _secondary,
                                  index: _index,
                                  // Follows the window unless the user has said
                                  // otherwise — a rail that stays open on a narrow
                                  // window is what "it's stuck" means.
                                  collapsed: collapsedHere,
                                  onSelect: (i) => setState(() => _index = i),
                                  onSecondary: (d) =>
                                      _openSecondary(context, d),
                                  onToggle: () => _setCollapsed(!collapsedHere),
                                ),
                              Expanded(
                                // The tabs need to know how to leave the way
                                // the system back gesture does. A pushed route
                                // does not: `Navigator.canPop` answers it.
                                child: OrinTabScope(
                                  isHome: _index == 0,
                                  goHome: () => setState(() => _index = 0),
                                  child: AnimatedPages(
                                    index: _index,
                                    children: pages,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      // The state of the network, bottom-left so it never
                      // covers the mini player or the tab bar.
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: Align(
                          alignment: Alignment.bottomLeft,
                          child: Padding(
                            padding: const EdgeInsets.only(left: 16),
                            child: NetworkBanner(
                              bottomInset: isWide ? 0 : 96,
                            ),
                          ),
                        ),
                      ),
                      MiniPlayer(
                        onOpen: () => MiniPlayer.openWatch(context),
                        onFullscreen: () =>
                            MiniPlayer.openFullscreen(context),
                        // The phone layout has a tab bar along the bottom; the
                        // card is kept above it rather than over it.
                        bottomInset: isWide ? 0 : 96,
                      ),
                      if (!isWide)
                        Positioned(
                          left: OrinSpace.x4,
                          right: OrinSpace.x4,
                          bottom: OrinSpace.x5,
                          child: SafeArea(
                            top: false,
                            child: _GlassTabBar(
                              tabs: _tabs,
                              index: _index,
                              onSelect: (i) => setState(() => _index = i),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// M3 **fade through**, while every page stays alive.
///
/// The rule this replaces: the outgoing page faded in 260 ms with a 10 px lift,
/// which is a *shared axis* move (the in-place kind) used where M3 asks for
/// fade-through. Fade-through is two beats, not one cross-fade:
///
///   1. the outgoing destination fades out fast (90 ms, standard accelerate),
///   2. the incoming one fades in (210 ms, emphasized decelerate) growing from
///      92 %, so for a moment neither is fully opaque.
///
/// The reason it is not an `AnimatedSwitcher`: that throws the outgoing page
/// away, losing scroll position, in-flight requests and the keyboard focus — a
/// tab you have visited comes back empty. All four subtrees stay mounted
/// (`Offstage` + `TickerMode`), and only opacity and scale animate.
class AnimatedPages extends StatefulWidget {
  const AnimatedPages({
    super.key,
    required this.index,
    required this.children,
  });

  final int index;
  final List<Widget> children;

  @override
  State<AnimatedPages> createState() => _AnimatedPagesState();
}

class _AnimatedPagesState extends State<AnimatedPages> {
  late int _shown = widget.index;

  /// Which way the incoming page travels: +1 forwards, -1 back.
  ///
  /// A tab change has a direction — you went *to* Settings from Home, or came
  /// *back* to Home — and a transition that ignores it makes every move look
  /// the same, which is what made switching feel like a hard cut with a fade
  /// bolted on. Shared-axis: the destination arrives from the side you came
  /// from, 10 px and one fade long.
  int _direction = 1;

  @override
  void didUpdateWidget(AnimatedPages oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) {
      setState(() {
        _direction = widget.index > _shown ? 1 : -1;
        _shown = widget.index;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduce = OrinMotion.reduce(context);
    return Stack(
      children: [
        for (var i = 0; i < widget.children.length; i++)
          Offstage(
            offstage: i != _shown,
            child: TickerMode(
              enabled: i == _shown,
              child: IgnorePointer(
                ignoring: i != _shown,
                child: TweenAnimationBuilder<double>(
                  // `key` on the index forces the tween to restart when the tab
                  // actually changes; without it the new page appears fully
                  // faded in (its tween is already at 1) and nothing animates.
                  key: ValueKey('page-$i-${i == _shown}-$_direction'),
                  tween: Tween(begin: 0, end: 1),
                  duration: reduce
                      ? Duration.zero
                      // Shorter than a pushed route: a tab is a lateral move,
                      // and a page that takes 300 ms to arrive reads as lag
                      // rather than as motion.
                      : OrinMotion.short4,
                  curve: OrinMotion.emphasizedDecelerate,
                  builder: (context, t, child) => Opacity(
                    // The fade is the transition; the travel is the flavour.
                    opacity: reduce ? 1 : (t * 1.15).clamp(0.0, 1.0),
                    child: Transform.translate(
                      // 10 px along the axis you moved, never a zoom: a scale on
                      // a page that is also scrolling fights the scroll and is
                      // what made the old cross-fade feel rubbery.
                      offset: Offset(
                        reduce ? 0 : _direction * 10 * (1 - t),
                        0,
                      ),
                      child: child,
                    ),
                  ),
                  child: widget.children[i],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The desktop sidebar: logo, four destinations, a rule, the places you go on
/// purpose, and a collapse control.
///
/// 232 dp open / 76 dp closed. It animates on both width and text opacity, so
/// collapsing reads as one movement rather than a layout jump.
/// The width at which the nav rail folds itself to icons.
///
/// Below it the 232 dp rail and a readable content column no longer both fit on
/// a laptop screen.
const double kSidebarAutoCollapseBelow = 1080;

/// Is the rail collapsed, for these settings and this window width?
///
/// Pulled out of the widget so the rule can be tested without pumping the whole
/// app: auto mode follows the width, manual mode follows the user, and there is
/// no third state where both are ignored.
bool sidebarCollapsedFor(OrinSettings settings, double width) =>
    settings.sidebarAuto
        ? width < kSidebarAutoCollapseBelow
        : settings.sidebarCollapsed;

class OrinSidebar extends StatelessWidget {
  const OrinSidebar({
    super.key,
    required this.tabs,
    required this.secondary,
    required this.index,
    required this.collapsed,
    required this.onSelect,
    required this.onSecondary,
    required this.onToggle,
  });

  final List<OrinDestination> tabs;
  final List<OrinDestination> secondary;
  final int index;
  final bool collapsed;
  final ValueChanged<int> onSelect;
  final ValueChanged<OrinDestination> onSecondary;
  final VoidCallback onToggle;

  static const expandedWidth = 232.0;
  static const collapsedWidth = 76.0;

  @override
  Widget build(BuildContext context) {
    final width = collapsed ? collapsedWidth : expandedWidth;
    // `AnimatedContainer` and not a hand-rolled `TweenAnimationBuilder`: the
    // tween version rebuilt with `begin == end == width` on every frame driven by
    // the auto-collapse, which left the rail stuck at its collapsed width while
    // its labels were already laid out at the open width — a 76 dp column of
    // clipped text. The implicit animation here interpolates the width itself.
    return AnimatedContainer(
      duration: OrinMotion.base,
      curve: OrinMotion.out,
      width: width,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          OrinSpace.x2,
          OrinSpace.x3,
          OrinSpace.x2,
          OrinSpace.x3,
        ),
        child: OrinGlass(
          tier: OrinGlassTier.md,
          radius: OrinRadius.lg,
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              // Logo: the full lockup when open, the bare mark when collapsed.
              // Tapping the mark opens the rail again — a collapsed rail with no
              // way back is a trap.
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: collapsed ? 0 : OrinSpace.x3,
                  vertical: OrinSpace.x3,
                ),
                child: GestureDetector(
                  onTap: collapsed ? onToggle : null,
                  behavior: HitTestBehavior.opaque,
                  child: SizedBox(
                    height: 34,
                    child: Center(
                      child: AnimatedSwitcher(
                        duration: OrinMotion.fast,
                        child: collapsed
                            ? const OrinMark(key: ValueKey('mark'), size: 26)
                            : const OrinLockup(
                                key: ValueKey('lockup'),
                                markSize: 24,
                                wordmarkSize: 17,
                              ),
                      ),
                    ),
                  ),
                ),
              ),
              const _RailRule(),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(vertical: OrinSpace.x2),
                  children: [
                    for (var i = 0; i < tabs.length; i++)
                      _RailItem(
                        destination: tabs[i],
                        selected: i == index,
                        collapsed: collapsed,
                        onTap: () => onSelect(i),
                      ),
                    const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: OrinSpace.x3,
                      ),
                      child: _RailRule(),
                    ),
                    for (final d in secondary)
                      _RailItem(
                        destination: d,
                        selected: false,
                        collapsed: collapsed,
                        onTap: () => onSecondary(d),
                      ),
                  ],
                ),
              ),
              const _RailRule(),
              _RailToggle(collapsed: collapsed, onTap: onToggle),
            ],
          ),
        ),
      ),
    );
  }
}

class _RailRule extends StatelessWidget {
  const _RailRule();

  @override
  Widget build(BuildContext context) => Container(
        height: 1,
        color: OrinColor.glassEdge,
      );
}

class _RailItem extends StatefulWidget {
  const _RailItem({
    required this.destination,
    required this.selected,
    required this.collapsed,
    required this.onTap,
  });

  final OrinDestination destination;
  final bool selected;
  final bool collapsed;
  final VoidCallback onTap;

  @override
  State<_RailItem> createState() => _RailItemState();
}

class _RailItemState extends State<_RailItem> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final d = widget.destination;
    final color = widget.selected ? OrinColor.brand1 : OrinColor.ink2;

    final row = AnimatedContainer(
      duration: OrinMotion.fast,
      curve: OrinMotion.out,
      padding: EdgeInsets.symmetric(
        horizontal: widget.collapsed ? 0 : 12,
        vertical: 10,
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(OrinRadius.md),
        color: widget.selected
            ? OrinColor.glassEdge
            : (_hover ? OrinColor.fillSoft : Colors.transparent),
        border: Border.all(
          color: widget.selected ? OrinColor.glassEdge : Colors.transparent,
        ),
      ),
      child: Row(
        mainAxisAlignment: widget.collapsed
            ? MainAxisAlignment.center
            : MainAxisAlignment.start,
        children: [
          OrinIcon(d.icon, size: 19, color: color),
          if (!widget.collapsed) ...[
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    d.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: OrinType.body.copyWith(
                      fontSize: 13,
                      fontWeight:
                          widget.selected ? FontWeight.w600 : FontWeight.w500,
                      color: widget.selected ? OrinColor.ink : OrinColor.ink2,
                    ),
                  ),
                  if (d.hint != null)
                    Text(
                      d.hint!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: OrinType.caption.copyWith(
                        fontSize: 10.5,
                        color: OrinColor.ink3,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: OrinSpace.x2,
        vertical: 1,
      ),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.onTap,
          behavior: HitTestBehavior.opaque,
          child: widget.collapsed
              ? Tooltip(
                  message: d.hint == null ? d.label : '${d.label} · ${d.hint}',
                  waitDuration: const Duration(milliseconds: 350),
                  child: row,
                )
              : row,
        ),
      ),
    );
  }
}

class _RailToggle extends StatelessWidget {
  const _RailToggle({required this.collapsed, required this.onTap});

  final bool collapsed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: Tooltip(
            message: collapsed
                ? 'Expand sidebar (Ctrl+B)'
                : 'Collapse sidebar (Ctrl+B)',
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: OrinSpace.x2,
                vertical: OrinSpace.x2,
              ),
              child: Row(
                mainAxisAlignment: collapsed
                    ? MainAxisAlignment.center
                    : MainAxisAlignment.start,
                children: [
                  AnimatedRotation(
                    turns: collapsed ? .5 : 0,
                    duration: OrinMotion.base,
                    curve: OrinMotion.out,
                    child: OrinIcon(
                      OrinIcons.chevR,
                      size: 17,
                      color: OrinColor.ink3,
                    ),
                  ),
                  if (!collapsed) ...[
                    const SizedBox(width: 8),
                    Text(
                      'Collapse',
                      style: OrinType.caption.copyWith(
                        fontSize: 11.5,
                        color: OrinColor.ink3,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
}

/// The phone tab bar: one glass pill, one lens that translates *and* resizes
/// with a single spring (DESIGN.md §6).
class _GlassTabBar extends StatelessWidget {
  const _GlassTabBar({
    required this.tabs,
    required this.index,
    required this.onSelect,
  });

  final List<OrinDestination> tabs;
  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const pad = 8.0;
        final itemW = (constraints.maxWidth - pad * 2) / tabs.length;

        // The bar grows with the text size instead of clipping it: at 200 % the
        // labels would otherwise be cut to a few faded characters, which is the
        // "loss of content" WCAG 1.4.4 is about. Material's own navigation bar is
        // 80 dp; this is a floating pill, so it starts at 66 and grows.
        final scale =
            MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 2.0);
        return OrinGlassSurface(
          height: 66 + (scale - 1) * 22,
          padding: const EdgeInsets.symmetric(horizontal: pad),
          child: Stack(
            children: [
              AnimatedPositioned(
                duration: OrinMotion.base,
                curve: OrinMotion.spring,
                left: index * itemW + 6,
                top: 7,
                bottom: 7,
                width: itemW - 12,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(OrinRadius.pill),
                    gradient: LinearGradient(
                      begin: const Alignment(-.5, -1),
                      end: const Alignment(.5, 1),
                      colors: [OrinColor.fillStrong, OrinColor.fillSoft],
                    ),
                    border: Border.all(color: OrinColor.sweep),
                    boxShadow: [
                      BoxShadow(
                        color: OrinColor.brand1.withValues(alpha: .6),
                        blurRadius: 26,
                        spreadRadius: -12,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < tabs.length; i++)
                    Expanded(
                      child: _TabButton(
                        // Short labels on the bar; the full name is still the
                        // semantic label and lives in the sidebar and the page
                        // header. "Subscriptions" does not fit one tab at 360 dp,
                        // and a faded "Subscri" is worse than "Subs".
                        label: shortLabel(tabs[i].label),
                        icon: tabs[i].icon,
                        selected: i == index,
                        onTap: () => onSelect(i),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The label a bottom tab shows. Short by design; see [_TabButton].
String shortLabel(String label) => switch (label) {
      'Subscriptions' => 'Subs',
      'Downloads' => 'Files',
      _ => label,
    };

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? OrinColor.brand1 : OrinColor.ink3;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 1, end: selected ? 1.12 : 1),
          duration: OrinMotion.base,
          curve: OrinMotion.spring,
          builder: (context, scale, child) =>
              Transform.scale(scale: scale, child: child),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              OrinIcon(icon, size: 21, color: color),
              const SizedBox(height: 3),
              AnimatedDefaultTextStyle(
                duration: OrinMotion.fast,
                style: TextStyle(
                  // 11 sp, not Material's 12: this is a 66 dp pill with an icon above
                  // the label, and the label is a second line of the same target.
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: .2,
                  color: color,
                ),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  softWrap: false,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
