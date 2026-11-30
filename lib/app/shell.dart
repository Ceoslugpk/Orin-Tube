import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../design/aurora.dart';
import '../design/orin_glass.dart';
import '../design/orin_icon.dart';
import '../design/orin_icons.dart';
import '../design/tokens.dart';
import '../features/home/home_page.dart';
import '../features/home/subscriptions_page.dart';
import '../features/library/library_page.dart';
import '../features/search/search_page.dart';
import '../features/settings/settings_page.dart';
import '../features/shorts/shorts_page.dart';
import '../features/trends/trends_page.dart';
import '../features/watch/mini_player.dart';
import 'window_chrome.dart';

/// The app shell: aurora field → page → floating glass tab bar (phone) or
/// glass rail (desktop/tablet ≥ 900 dp). Mirrors the upstream nav model of
/// three visible tabs, state preserved per branch.
class OrinShell extends StatefulWidget {
  const OrinShell({super.key});

  @override
  State<OrinShell> createState() => _OrinShellState();
}

class _OrinShellState extends State<OrinShell> {
  int _index = 0;

  // Four tabs, in the order most people want them. Upstream ships five with
  // Trends and Downloads hidden behind a preference; Downloads lives inside
  // Library here, so Trends earns the slot.
  static const _tabs = <({String label, String icon})>[
    (label: 'Home', icon: OrinIcons.home),
    (label: 'Trends', icon: OrinIcons.trending),
    (label: 'Subscriptions', icon: OrinIcons.subs),
    (label: 'Library', icon: OrinIcons.library),
  ];

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= 900;

    // Not const either — see the note in orin_app.dart: identical const widgets
    // are not rebuilt, so the pages would keep the old palette forever.
    final pages = <Widget>[
      // ignore: prefer_const_constructors
      HomePage(),
      // ignore: prefer_const_constructors
      TrendsPage(),
      // ignore: prefer_const_constructors
      SubscriptionsPage(),
      // ignore: prefer_const_constructors
      LibraryPage(),
    ];

    // Desktop keyboard map for the shell: `/` is search (the convention every
    // list app shares), `1`–`3` jump between tabs. The player has its own,
    // richer map and takes precedence while it is on top of the stack.
    final shortcuts = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.slash): () =>
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const SearchPage()),
          ),
      for (var i = 0; i < _tabs.length; i++)
        SingleActivator(
          LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + i),
        ): () => setState(() => _index = i),
    };

    return Scaffold(
      backgroundColor: OrinColor.bg0,
      body: Column(
        children: [
          // Desktop only: our own title bar — the system one is the wrong
          // colour and cannot host the drag region the app wants. Empty on
          // Android and iOS (see usesCustomChrome).
          const DesktopTitleBar(),
          Expanded(
            child: Focus(
              autofocus: true,
              child: CallbackShortcuts(
                bindings: shortcuts,
                child: Stack(
                  // explicit expand: the mini player contributes a zero-size
                  // child when idle, and a loose Stack would size itself to
                  // that instead of the window.
                  fit: StackFit.expand,
                  children: [
                    // 1 · aurora field
                    const Positioned.fill(child: AuroraField()),

                    // 2 · page + rail
                    Positioned.fill(
                      child: SafeArea(
                        bottom: false,
                        child: Row(
                          children: [
                            if (isWide)
                              _Rail(
                                index: _index,
                                onSelect: (i) => setState(() => _index = i),
                              ),
                            Expanded(
                              child:
                                  IndexedStack(index: _index, children: pages),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // 3 · mini player — only when playback was minimised and the watch
                    // page is gone. The card owns the same VideoController the page used.
                    MiniPlayer(onOpen: () => MiniPlayer.openWatch(context)),

                    // 4 · floating glass tab bar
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
    );
  }
}

/// The tab bar: one glass pill, one lens that translates *and* resizes with a
/// single spring (DESIGN.md §6).
class _GlassTabBar extends StatelessWidget {
  const _GlassTabBar({
    required this.tabs,
    required this.index,
    required this.onSelect,
  });

  final List<({String label, String icon})> tabs;
  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const pad = 8.0;
        final itemW = (constraints.maxWidth - pad * 2) / tabs.length;

        return OrinGlassSurface(
          height: 66,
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
                        label: tabs[i].label,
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
    return GestureDetector(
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
                fontSize: 9.5,
                fontWeight: FontWeight.w600,
                letterSpacing: .2,
                color: color,
              ),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.fade,
                softWrap: false,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One row of the desktop rail.
///
/// Round 25's sidebar had ten of these, each with a hint under the label —
/// "History / What you watched", "Downloads / Offline". Round 26 consolidated
/// Subscriptions, History, Saved and Downloads *into* the Library tab and the
/// rail shrank to four bare words in the middle of a 900 px column. This puts
/// the ten back, wired to what exists now: a shell tab, a pushed page, or a
/// Library section.
class _RailEntry {
  const _RailEntry({
    required this.label,
    required this.hint,
    required this.icon,
    this.tab,
    this.section,
    this.open,
  });

  final String label;
  final String hint;
  final String icon;

  /// Shell tab to switch to.
  final int? tab;

  /// Library section to open, when this row lives inside the Library.
  final int? section;

  /// A page to push, for the rows that are not tabs.
  final WidgetBuilder? open;
}

/// Desktop rail: the brand at the top, then every destination the app has, then
/// the control that folds it away.
class _Rail extends StatefulWidget {
  const _Rail({required this.index, required this.onSelect});

  final int index;
  final ValueChanged<int> onSelect;

  @override
  State<_Rail> createState() => _RailState();
}

class _RailState extends State<_Rail> {
  bool _collapsed = false;

  /// Library's sections, in the order `LibraryPage` holds them.
  static const _libraryTab = 3;
  static const _subsTab = 2;

  @override
  Widget build(BuildContext context) {
    final entries = <_RailEntry>[
      const _RailEntry(
        label: 'Home',
        hint: 'For you',
        icon: OrinIcons.home,
        tab: 0,
      ),
      const _RailEntry(
        label: 'Trends',
        hint: 'Right now',
        icon: OrinIcons.trending,
        tab: 1,
      ),
      const _RailEntry(
        label: 'Library',
        hint: 'Subscriptions, history, offline',
        icon: OrinIcons.library,
        tab: _libraryTab,
      ),
      _RailEntry(
        label: 'Shorts',
        hint: 'Vertical feed',
        icon: OrinIcons.play,
        open: (_) => const ShortsPage(),
      ),
      const _RailEntry(
        label: 'Subscriptions',
        hint: 'Channels you follow',
        icon: OrinIcons.subs,
        tab: _subsTab,
      ),
      const _RailEntry(
        label: 'History',
        hint: 'What you watched',
        icon: OrinIcons.history,
        tab: _libraryTab,
        section: 1,
      ),
      const _RailEntry(
        label: 'Downloads',
        hint: 'Offline',
        icon: OrinIcons.download,
        tab: _libraryTab,
        section: 3,
      ),
      const _RailEntry(
        label: 'Saved',
        hint: 'Watch later',
        icon: OrinIcons.bookmark,
        tab: _libraryTab,
        section: 2,
      ),
      _RailEntry(
        label: 'Search',
        hint: 'Find anything',
        icon: OrinIcons.search,
        open: (_) => const SearchPage(),
      ),
      _RailEntry(
        label: 'Settings',
        hint: 'Everything else',
        icon: OrinIcons.settings,
        open: (_) => const SettingsPage(),
      ),
    ];

    // A divider between the destinations and the rest, the way the round-25
    // sidebar had one: the eye groups "browse" apart from "your stuff".
    const dividerAfter = {2, 7};

    final width = _collapsed ? 74.0 : 216.0;

    return SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(OrinSpace.x3, 0, 0, OrinSpace.x3),
        child: OrinGlass(
          tier: OrinGlassTier.lg,
          radius: OrinRadius.lg,
          sweep: true,
          fill: OrinColor.chromeFill,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // the brand, at the top of the sidebar where it belongs
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 16, 12, 12),
                child: Row(
                  children: [
                    Image.asset(
                      'assets/brand/orin_mark.png',
                      width: 22,
                      height: 22,
                      filterQuality: FilterQuality.medium,
                    ),
                    if (!_collapsed) ...[
                      const SizedBox(width: 9),
                      Flexible(
                        child: Text.rich(
                          TextSpan(
                            children: [
                              const TextSpan(text: 'Orin'),
                              TextSpan(
                                text: ' Tube',
                                style: TextStyle(
                                  color: OrinColor.brand1,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: OrinType.body.copyWith(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: OrinColor.ink,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                  children: [
                    for (var i = 0; i < entries.length; i++) ...[
                      _RailRow(
                        entry: entries[i],
                        selected: _isSelected(entries[i]),
                        collapsed: _collapsed,
                        onTap: () => _go(entries[i]),
                      ),
                      if (dividerAfter.contains(i))
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          child: Container(
                            height: 1,
                            color: OrinColor.glassEdge.withValues(alpha: .55),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                child: GestureDetector(
                  onTap: () => setState(() => _collapsed = !_collapsed),
                  behavior: HitTestBehavior.opaque,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 9,
                      ),
                      child: Row(
                        children: [
                          OrinIcon(
                            _collapsed ? OrinIcons.chevR : OrinIcons.chevD,
                            size: 17,
                            color: OrinColor.ink3,
                          ),
                          if (!_collapsed) ...[
                            const SizedBox(width: 10),
                            Text(
                              'Collapse',
                              style: OrinType.caption.copyWith(
                                fontSize: 12,
                                color: OrinColor.ink3,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// A Library row is only "current" when the Library is open *and* its section
  /// is the one this row names — otherwise History would light up while Saved
  /// is on screen.
  bool _isSelected(_RailEntry entry) {
    if (entry.tab != widget.index) return false;
    if (entry.section == null) {
      // Library itself is the parent row: current only when no child section
      // claims the tab.
      if (entry.tab != _libraryTab) return true;
      return librarySectionShown.value == null;
    }
    return librarySectionShown.value == entry.section;
  }

  void _go(_RailEntry entry) {
    final tab = entry.tab;
    if (tab != null) {
      widget.onSelect(tab);
      if (entry.section != null) {
        librarySectionRequest.value = entry.section;
      }
      return;
    }
    final open = entry.open;
    if (open == null) return;
    Navigator.of(context).push(MaterialPageRoute(builder: open));
  }
}

/// The row itself: icon, label, hint — the shape round 25's sidebar had.
class _RailRow extends StatelessWidget {
  const _RailRow({
    required this.entry,
    required this.selected,
    required this.collapsed,
    required this.onTap,
  });

  final _RailEntry entry;
  final bool selected;
  final bool collapsed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final plate = AnimatedContainer(
      duration: OrinMotion.fast,
      curve: OrinMotion.out,
      padding: EdgeInsets.symmetric(
        horizontal: collapsed ? 0 : 11,
        vertical: 9,
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(OrinRadius.md),
        color: selected ? OrinColor.glassEdge : Colors.transparent,
        border: Border.all(
          color: selected ? OrinColor.glassEdge : Colors.transparent,
        ),
      ),
      child: collapsed
          ? Center(
              child: OrinIcon(
                entry.icon,
                size: 19,
                color: selected ? OrinColor.brand1 : OrinColor.ink3,
              ),
            )
          : Row(
              children: [
                OrinIcon(
                  entry.icon,
                  size: 19,
                  color: selected ? OrinColor.brand1 : OrinColor.ink3,
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        entry.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: OrinType.body.copyWith(
                          fontSize: 13,
                          fontWeight:
                              selected ? FontWeight.w600 : FontWeight.w500,
                          color: selected ? OrinColor.ink : OrinColor.ink2,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        entry.hint,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: OrinType.caption.copyWith(
                          fontSize: 10.5,
                          height: 1.25,
                          color: OrinColor.ink3,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: collapsed
              ? Tooltip(message: '${entry.label} · ${entry.hint}', child: plate)
              : plate,
        ),
      ),
    );
  }
}
