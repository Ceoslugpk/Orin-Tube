import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/session.dart';
import '../design/orin_icon.dart';
import 'nav_scope.dart';
import '../design/orin_icons.dart';
import '../design/tokens.dart';
import '../features/search/search_page.dart';
import '../features/search/suggestion_panel.dart';
import '../features/settings/device_popover.dart';
import '../features/settings/settings_page.dart';

/// The one header the whole app shares.
///
/// Every page used to build its own: Home had the search field and the icon
/// actions, the player page had nothing at all, search had a field, the library
/// had a title. The result was a header that vanished the moment you opened a
/// video — the search box disappeared from under the pointer and came back with
/// a different set of buttons when you returned.
///
/// The conventions this follows are the ones every desktop video app already
/// taught the user (YouTube's masthead, Netflix's top bar, a browser toolbar):
/// the *app* chrome stays put while the page changes, the page title changes
/// with it, and the header never covers the thing you are watching.
///
/// * The header is page chrome, not player chrome: it does not auto-hide with the
///   player controls, and the player's own chrome lives inside the picture.
/// * Actions are 44 dp square with a hover tint and a keyboard focus ring
///   (`kOrinHeaderTarget`), because Material's 48 dp / HIG's 44 pt both say the
///   hit area, not the glyph, is what has to be reachable.
/// * Tapping an action takes focus away from a text field first, so the keyboard
///   shortcuts it advertises in its tooltip actually reach the player.
class OrinHeaderBar extends StatelessWidget {
  const OrinHeaderBar({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.showBack = true,
    this.onBack,
    this.actions = const [],
    this.showSearch = true,
    this.showFilters = false,
    this.dense = false,
  });

  /// The page heading. Kept short — it is a location, not a summary.
  final String title;

  /// One muted line under the title; the channel name on the player page.
  final String? subtitle;

  /// Optional leading widget, e.g. a back chevron.
  final Widget? leading;

  /// Whether this screen can be left. False only on Home, the start destination.
  ///
  /// Every other screen gets a chevron: a pushed route pops, a tab returns to
  /// Home. Without it the only way off Downloads on a phone-shaped window was the
  /// Esc key or the system gesture, neither of which is visible.
  final bool showBack;

  /// Overrides the default destination. Rarely needed — see [showBack].
  final VoidCallback? onBack;

  /// Page-specific actions, painted before the app-wide ones.
  final List<Widget> actions;

  final bool showSearch;

  /// The feed-filter button only makes sense where there is a feed.
  final bool showFilters;

  /// A tighter header for the player page, where vertical pixels are the video's.
  final bool dense;

  @override
  Widget build(BuildContext context) {
    // The header's own width, not the window's.
    //
    // `MediaQuery.sizeOf` is the *screen*, which is not the space this row has:
    // the header sits beside a 232 dp rail on a desktop and inside a 360 dp page
    // on a phone-shaped window, and it is also pumped at 360 dp inside an 800 dp
    // test surface. Reading the window made the 300 dp search field appear in a
    // 360 dp header and overflow it by 156 px.
    return LayoutBuilder(
      builder: (context, box) {
        // 620 dp is where a 300 dp field plus the actions stops fitting next to a
        // page title; below it the field collapses to its icon, which is the same
        // trade every responsive masthead makes.
        final wide = box.maxWidth >= 620;
        final back = _backAction(context);
        final hasLeading = leading != null || back != null;

        return Padding(
          padding: EdgeInsets.fromLTRB(
            OrinSpace.x4,
            dense ? OrinSpace.x1 : OrinSpace.x2,
            OrinSpace.x2,
            dense ? OrinSpace.x2 : OrinSpace.x3,
          ),
          child: Row(
            children: [
              if (hasLeading) ...[
                leading ?? OrinBackButton(onTap: back!),
                const SizedBox(width: OrinSpace.x2),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: OrinType.title.copyWith(
                          fontSize: dense ? 16 : 19,
                        ),
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: OrinType.caption.copyWith(
                            fontSize: 11.5,
                            color: OrinColor.ink3,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (showSearch) ...[
                if (wide) ...[
                  OrinSearchField(onOpen: (q) => _openSearch(context, q)),
                  const SizedBox(width: OrinSpace.x3),
                ] else
                  OrinHeaderButton(
                    asset: OrinIcons.search,
                    tooltip: 'Search',
                    shortcut: '/',
                    onTap: () => _openSearch(context, ''),
                  ),
              ],
              ...actions,
              const OrinThemeToggle(),
              const OrinHeaderButton(
                asset: OrinIcons.settings,
                tooltip: 'Settings',
                shortcut: 'Ctrl+,',
                page: OrinHeaderPage.settings,
              ),
              const SizedBox(width: OrinSpace.x1),
              const OrinAccountButton(),
            ],
          ),
        );
      },
    );
  }

  void _openSearch(BuildContext context, String query) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SearchPage(initialQuery: query.isEmpty ? null : query),
      ),
    );
  }
}

/// Which page a header button opens, for the two that are always there.
enum OrinHeaderPage { settings }

/// The app's icon button: 44 dp of hit area around a 20 dp glyph.
const double kOrinHeaderTarget = 44;

extension _HeaderBack on OrinHeaderBar {
  /// Where the chevron goes, or null when there is nowhere to go.
  ///
  /// Two kinds of "back" in one app: a pushed route pops, a tab returns to Home.
  /// The page never has to know which it is, which is why every page can keep
  /// using the same header unchanged.
  VoidCallback? _backAction(BuildContext context) {
    if (!showBack) return null;
    if (onBack != null) return onBack;
    final nav = Navigator.maybeOf(context);
    if (nav != null && nav.canPop()) return () => nav.maybePop();
    final scope = OrinTabScope.maybeOf(context);
    if (scope != null && !scope.isHome) return scope.goHome;
    return null;
  }
}

/// The header's back chevron: 44 dp, tooltip names the shortcut.
class OrinBackButton extends StatefulWidget {
  const OrinBackButton({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  State<OrinBackButton> createState() => _OrinBackButtonState();
}

class _OrinBackButtonState extends State<OrinBackButton> {
  bool _hover = false;
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Back',
      child: Tooltip(
        message: 'Back (Esc)',
        waitDuration: const Duration(milliseconds: 400),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() {
            _hover = false;
            _down = false;
          }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => setState(() => _down = true),
            onTapCancel: () => setState(() => _down = false),
            onTapUp: (_) => setState(() => _down = false),
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: OrinMotion.fast,
              curve: OrinMotion.out,
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _hover
                    ? OrinColor.fillStrong
                    : (_down ? OrinColor.fillSoft : Colors.transparent),
                border: Border.all(
                  color: _hover ? OrinColor.glassEdge : Colors.transparent,
                ),
              ),
              child: Center(
                child: OrinIcon(
                  OrinIcons.back,
                  size: 18,
                  color: _hover ? OrinColor.ink : OrinColor.ink2,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class OrinHeaderButton extends StatefulWidget {
  const OrinHeaderButton({
    super.key,
    required this.asset,
    required this.tooltip,
    this.onTap,
    this.shortcut,
    this.highlight = false,
    this.page,
  });

  final String asset;
  final String tooltip;

  /// Where the button goes; [page] is the shortcut for the app-wide ones.
  final VoidCallback? onTap;
  final OrinHeaderPage? page;

  /// Shown in the tooltip after the label — Material asks for the key to be
  /// discoverable on hover, and a shortcut nobody can find is not a shortcut.
  final String? shortcut;

  /// Draws the glyph in the accent colour, e.g. while a filter is on.
  final bool highlight;

  @override
  State<OrinHeaderButton> createState() => _OrinHeaderButtonState();
}

class _OrinHeaderButtonState extends State<OrinHeaderButton> {
  bool _hover = false;

  void _run() {
    // A header action is a deliberate move away from the field: drop the caret
    // so the player's keys are not swallowed by a focused search box.
    FocusManager.instance.primaryFocus?.unfocus();
    final page = widget.page;
    if (page != null) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const SettingsPage()),
      );
      return;
    }
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.shortcut == null
        ? widget.tooltip
        : '${widget.tooltip} (${widget.shortcut})';
    // Rebuild with the theme, not with the parent.
    //
    // Most of these buttons are `const` — `const OrinHeaderButton(asset:
    // OrinIcons.settings, …)` — and a const child is skipped when the header
    // rebuilds, so on a theme change the gear kept the glyph colour it was built
    // with: white, on a light header. The theme change is the one event these
    // buttons *must* answer, so they listen for it themselves.
    return AnimatedBuilder(
      animation: ThemeController.instance,
      builder: (context, _) => _body(context, label),
    );
  }

  Widget _body(BuildContext context, String label) {
    final reduce = OrinMotion.reduce(context);
    return Tooltip(
      message: label,
      waitDuration: const Duration(milliseconds: 500),
      child: Semantics(
        button: true,
        label: label,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            onTap: _run,
            behavior: HitTestBehavior.opaque,
            child: AnimatedContainer(
              duration: reduce ? Duration.zero : OrinMotion.fast,
              width: kOrinHeaderTarget,
              height: kOrinHeaderTarget,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _hover ? OrinColor.fillSoft : Colors.transparent,
              ),
              child: Center(
                child: OrinIcon(
                  widget.asset,
                  size: 20,
                  // Explicit, not null: `OrinIcon` falls back to `OrinColor.ink`
                  // at paint time, which is the same colour — but this reads it in
                  // the build that the theme change just triggered, rather than
                  // leaving the fallback to be re-evaluated somewhere else.
                  color: widget.highlight
                      ? OrinColor.brand1
                      : (_hover ? OrinColor.ink : OrinColor.ink2),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Light/dark, in the header of every page.
class OrinThemeToggle extends StatelessWidget {
  const OrinThemeToggle({super.key});

  @override
  Widget build(BuildContext context) {
    // Subscribes on its own rather than relying on the parent: a const widget is
    // skipped during parent rebuilds, so its closure would go stale.
    return AnimatedBuilder(
      animation: ThemeController.instance,
      builder: (context, _) {
        final theme = ThemeController.instance;
        final (asset, next) = theme.isLight
            ? (OrinIcons.moon, OrinThemeMode.dark)
            : (OrinIcons.sun, OrinThemeMode.light);
        return Semantics(
          label: 'Theme: ${theme.mode.label}. Switch to ${next.label}.',
          child: OrinHeaderButton(
            asset: asset,
            tooltip: 'Theme: ${next.label}',
            onTap: () => theme.setMode(next),
          ),
        );
      },
    );
  }
}

/// The account dot. Same 44 dp target as every other header action.
class OrinAccountButton extends StatefulWidget {
  const OrinAccountButton({super.key});

  @override
  State<OrinAccountButton> createState() => _OrinAccountButtonState();
}

class _OrinAccountButtonState extends State<OrinAccountButton> {
  final _key = GlobalKey();
  bool _hover = false;

  /// The popover is anchored to this button's own box, so it opens under the
  /// pointer wherever the header happens to be.
  void _open() {
    final box = _key.currentContext?.findRenderObject();
    if (box is! RenderBox) return;
    final origin = box.localToGlobal(Offset.zero);
    showDevicePopover(
      context,
      // Under the button, right-aligned to it: the header lives in the top-right
      // corner, and a card opening to the right of it would hang off the window.
      anchor: Offset(
        origin.dx + box.size.width,
        origin.dy + box.size.height + 8,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = Session.api.cookies?.signedIn ?? false;
    final label =
        signedIn ? 'Account: browser session imported' : 'Account and network';
    return Tooltip(
      message: label,
      waitDuration: const Duration(milliseconds: 500),
      child: Semantics(
        button: true,
        label: label,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            onTap: _open,
            behavior: HitTestBehavior.opaque,
            child: SizedBox(
              key: _key,
              width: kOrinHeaderTarget,
              height: kOrinHeaderTarget,
              child: Center(
                child: AnimatedContainer(
                  duration: OrinMotion.fast,
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: OrinColor.brandGradient,
                    border: Border.all(
                      // A quiet dot when the browser session is in place, so the
                      // one piece of state that decides whether videos play is
                      // visible without opening anything.
                      color: signedIn ? OrinColor.mint : OrinColor.fillStrong,
                      width: signedIn ? 2 : 1,
                    ),
                    boxShadow: _hover
                        ? [
                            BoxShadow(
                              color: OrinColor.brand1.withValues(alpha: .28),
                              blurRadius: 12,
                            ),
                          ]
                        : null,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    'OT',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: OrinColor.onBrand,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The header search field, with its completion list.
///
/// Shared by every page that shows a header: typing in the field on Home and
/// then opening a video must not make the field disappear.
class OrinSearchField extends StatefulWidget {
  const OrinSearchField({super.key, required this.onOpen, this.width = 300});

  final ValueChanged<String> onOpen;
  final double width;

  @override
  State<OrinSearchField> createState() => _OrinSearchFieldState();
}

class _OrinSearchFieldState extends State<OrinSearchField> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  final _link = LayerLink();
  final _overlay = OverlayPortalController();
  bool _focused = false;

  /// One identity for the field *and* the panel under it.
  ///
  /// `TextField.onTapOutside` fires on pointer **down**, which is why clicking a
  /// suggestion did nothing: the press that landed on a row was "outside the
  /// field", the field unfocused, the overlay was removed, and the tap never
  /// got its pointer **up** — so the row's handler never ran. Putting the panel
  /// in the field's own [TapRegion] group means a press on a suggestion counts
  /// as inside, and the field still unfocuses when you click real background.
  final Object _tapGroup = Object();

  /// The live completions, and the debounce that keeps a fast typist from
  /// firing a request per keystroke.
  List<String> _suggestions = const [];
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  void _onFocus() {
    if (_focused == _focus.hasFocus) return;
    setState(() => _focused = _focus.hasFocus);
    // Leaving the field closes the list; the text stays, so a half-typed query
    // is not lost when someone clicks a thumbnail.
    if (!_focus.hasFocus) setState(() => _suggestions = const []);
    _syncOverlay();
  }

  /// Show the completion list exactly while the field has focus and holds a
  /// query.
  void _syncOverlay() {
    final show = _focused && _controller.text.trim().isNotEmpty;
    if (show == _overlay.isShowing) return;
    if (show) {
      _overlay.show();
    } else {
      _overlay.hide();
    }
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {});
    _syncOverlay();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _focus.removeListener(_onFocus);
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// Two characters minimum, 220 ms of quiet, and a dropped response must not
  /// overwrite a newer one.
  void _onChanged(String q) {
    _debounce?.cancel();
    final query = q.trim();
    if (query.length < 2) {
      if (_suggestions.isNotEmpty) setState(() => _suggestions = const []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 220), () async {
      final s = await Session.api.suggestions(query);
      if (!mounted || _controller.text.trim() != query) return;
      setState(() => _suggestions = s.take(8).toList());
    });
    _syncOverlay();
  }

  void _run(String q) {
    final query = q.trim();
    if (query.isEmpty) return;
    widget.onOpen(query);
    _controller.clear();
    setState(() => _suggestions = const []);
    _focus.unfocus();
    _syncOverlay();
  }

  @override
  Widget build(BuildContext context) {
    // The list has to leave the 38 dp the field occupies, so it is an overlay
    // pinned to the field with a LayerLink — inside a Stack it would be painted
    // but never hit, because a Stack only hit-tests its own box.
    return OverlayPortal(
      controller: _overlay,
      overlayChildBuilder: (context) => CompositedTransformFollower(
        link: _link,
        targetAnchor: Alignment.bottomLeft,
        followerAnchor: Alignment.topLeft,
        offset: const Offset(0, 8),
        child: Align(
          alignment: Alignment.topLeft,
          child: TapRegion(
            groupId: _tapGroup,
            child: SizedBox(
              width: widget.width,
              child: SearchSuggestPanel(
                query: _controller.text.trim(),
                suggestions: _suggestions,
                recents: Session.library.searchHistory,
                onRun: _run,
                onFill: (q) {
                  _controller.text = q;
                  _controller.selection =
                      TextSelection.collapsed(offset: q.length);
                  _onChanged(q);
                },
                onRemoveRecent: (q) {
                  Session.library.removeSearch(q);
                  _refresh();
                },
                onClearRecents: () {
                  Session.library.clearSearchHistory();
                  _refresh();
                },
              ),
            ),
          ),
        ),
      ),
      child: CompositedTransformTarget(
        link: _link,
        child: SizedBox(
          width: widget.width,
          height: 38,
          child: AnimatedContainer(
            duration:
                OrinMotion.reduce(context) ? Duration.zero : OrinMotion.fast,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: OrinColor.fillSoft,
              borderRadius: BorderRadius.circular(OrinRadius.pill),
              border: Border.all(
                color: _focused ? OrinColor.brand1 : OrinColor.glassEdge,
              ),
            ),
            child: Row(
              children: [
                OrinIcon(
                  OrinIcons.search,
                  size: 15,
                  color: _focused ? OrinColor.brand1 : OrinColor.ink3,
                ),
                const SizedBox(width: 8),
                Expanded(
                  // Material's text field insists on a Material ancestor; pages
                  // that paint their own background (Library) do not have one.
                  child: Material(
                    type: MaterialType.transparency,
                    child: TextField(
                      controller: _controller,
                      focusNode: _focus,
                      groupId: _tapGroup,
                      onChanged: _onChanged,
                      textInputAction: TextInputAction.search,
                      style: OrinType.caption.copyWith(
                        fontSize: 12.5,
                        color: OrinColor.ink,
                      ),
                      cursorColor: OrinColor.brand1,
                      cursorHeight: 14,
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        hintText: 'Search',
                        hintStyle: OrinType.caption.copyWith(
                          fontSize: 12.5,
                          color: OrinColor.ink3,
                        ),
                      ),
                      onSubmitted: _run,
                      onTapOutside: (_) => _focus.unfocus(),
                    ),
                  ),
                ),
                if (_controller.text.isNotEmpty)
                  Semantics(
                    label: 'Clear search',
                    child: GestureDetector(
                      onTap: () {
                        _controller.clear();
                        setState(() => _suggestions = const []);
                        _syncOverlay();
                      },
                      behavior: HitTestBehavior.opaque,
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: OrinIcon(
                          OrinIcons.x,
                          size: 13,
                          color: OrinColor.ink3,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One page-specific header action: the feed filters, on the pages that have a
/// feed. Lives here so the shared header does not have to know about feeds.
class OrinHeaderAction extends StatelessWidget {
  const OrinHeaderAction({
    super.key,
    required this.asset,
    required this.tooltip,
    required this.onTap,
    this.highlight = false,
  });

  final String asset;
  final String tooltip;
  final VoidCallback onTap;
  final bool highlight;

  @override
  Widget build(BuildContext context) => OrinHeaderButton(
        asset: asset,
        tooltip: tooltip,
        onTap: onTap,
        highlight: highlight,
      );
}

/// Settings entry point, so the header and the sidebar cannot drift apart.
void openSettings(BuildContext context) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const SettingsPage()),
  );
}

/// Everything a page needs to paint the shared header.
OrinSettings headerSettings() => Session.library.settings;
