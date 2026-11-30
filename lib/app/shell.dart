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
                                tabs: _tabs,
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

/// Desktop rail — same glass language, vertical, with the active plate behind.
class _Rail extends StatelessWidget {
  const _Rail({
    required this.tabs,
    required this.index,
    required this.onSelect,
  });

  final List<({String label, String icon})> tabs;
  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    // A desktop sidebar: icon and label side by side, always legible, 208 dp
    // wide. The 84 dp icon-above-label rail was a phone tab bar turned on its
    // side — on a 1180 px window it left 1100 px of rail-less space above and
    // below four tiny glyphs, and made "Subscriptions" the tightest typography
    // in the app (it had to be scaled down to fit).
    return SizedBox(
      width: 208,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < tabs.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 12),
              child: GestureDetector(
                onTap: () => onSelect(i),
                behavior: HitTestBehavior.opaque,
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: AnimatedContainer(
                    duration: OrinMotion.fast,
                    curve: OrinMotion.out,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(OrinRadius.md),
                      color:
                          i == index ? OrinColor.glassEdge : Colors.transparent,
                      border: Border.all(
                        color: i == index
                            ? OrinColor.glassEdge
                            : Colors.transparent,
                      ),
                    ),
                    child: Row(
                      children: [
                        OrinIcon(
                          tabs[i].icon,
                          size: 19,
                          color: i == index ? OrinColor.brand1 : OrinColor.ink3,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            tabs[i].label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: OrinType.body.copyWith(
                              fontSize: 13,
                              fontWeight: i == index
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color:
                                  i == index ? OrinColor.ink : OrinColor.ink2,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
