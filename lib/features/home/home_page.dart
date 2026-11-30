import 'package:material_ui/material_ui.dart';
import 'package:lt_core/lt_core.dart' show SearchFilter;

import '../../data/feed_filters.dart';
import '../../data/models.dart';
import '../../data/session.dart';
import '../../design/media_widgets.dart';
import '../../design/skeleton.dart';
import '../../design/orin_icon.dart';
import '../../design/orin_icons.dart';
import '../../design/orin_mark.dart';
import '../../design/tokens.dart';
import 'feed_filter_sheet.dart';
import '../search/search_page.dart';
import '../settings/settings_page.dart';
import '../shorts/shorts_page.dart';
import '../watch/watch_page.dart';

/// Home.
///
/// There is no trending feed to ask for any more (`browse FEtrending` returns 400
/// — see docs/CONTENT_PIPELINE.md §5), and a logged-out `FEwhat_to_watch` comes
/// back empty. So Home is built from what the app legitimately has: your own
/// subscriptions and history, plus real searches for the Explore chips.
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageData {
  const _HomePageData({
    required this.resumable,
    required this.feed,
    required this.explore,
    required this.subtitle,
    this.error,
  });

  final List<Video> resumable;
  final List<Video> feed;
  final List<Video> explore;
  final String subtitle;
  final String? error;
}

class _HomePageState extends State<HomePage> {
  static const _chips = ['For you', 'Subscriptions', 'Music', 'Live', 'Shorts'];
  int _chip = 0;
  late Future<_HomePageData> _future;
  final _library = Session.library;

  @override
  void initState() {
    super.initState();
    _future = _load();
    _library.addListener(_onLibraryChanged);
  }

  @override
  void dispose() {
    _library.removeListener(_onLibraryChanged);
    super.dispose();
  }

  void _onLibraryChanged() {
    if (mounted) setState(() {});
  }

  Future<_HomePageData> _load() async {
    final subs = _library.subscriptions;
    final filters = FeedFilters.from(_library.settings);
    // Every id with history at all, not just the unfinished ones: "hide watched"
    // means watched, and a video you are halfway through is watched.
    final watched = {for (final h in _library.history) h.videoId};

    List<Video> filtered(List<Video> items) =>
        filters.apply(items, watchedIds: watched);

    final resumable = filters.hideWatched
        ? <Video>[]
        : _library.resumable.take(8).map(Video.fromHistory).toList();

    final subtitle = [
      if (subs.isEmpty)
        'No subscriptions yet'
      else
        '${subs.length} subscription${subs.length == 1 ? '' : 's'}',
      if (resumable.isNotEmpty) '${resumable.length} to resume',
    ].join(' · ');

    try {
      if (_chip == 1) {
        final feed = filtered(await Session.api.subscriptionVideos(subs));
        return _HomePageData(
          resumable: resumable,
          feed: feed,
          explore: const [],
          subtitle: subtitle,
        );
      }
      if (_chip == 2) {
        final music = filtered(
          await Session.api.search('music', filter: SearchFilter.videos),
        );
        return _HomePageData(
          resumable: resumable,
          feed: const [],
          explore: music,
          subtitle: subtitle,
        );
      }
      if (_chip == 3) {
        final live = filtered(
          await Session.api.search('live now', filter: SearchFilter.live),
        );
        return _HomePageData(
          resumable: resumable,
          feed: const [],
          explore: live,
          subtitle: subtitle,
        );
      }

      // "For you": recommendations come from the last thing you watched, which
      // is the only honest signal an account-less app has.
      final feed = subs.isEmpty
          ? <Video>[]
          : filtered(await Session.api.subscriptionVideos(subs));
      final last = _library.history.firstOrNull;
      final explore = filtered(
        last == null
            ? await Session.api.search('trending this week')
            : await Session.api.related(last.videoId),
      );

      return _HomePageData(
        resumable: resumable,
        feed: feed,
        explore: explore,
        subtitle: subtitle,
      );
    } catch (e) {
      return _HomePageData(
        resumable: resumable,
        feed: const [],
        explore: const [],
        subtitle: subtitle,
        error: '$e',
      );
    }
  }

  void _reload() {
    // Not `setState(() => _future = _load())`: the arrow returns the assigned
    // Future, Flutter sees a Future coming out of setState, and asserts. Assign
    // inside a block so the closure returns void.
    setState(() {
      _future = _load();
    });
  }

  void _open(Video v) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => WatchPage(videoId: v.id, initial: v)),
    );
  }

  /// What the lockup may say under the wordmark. Empty when there is nothing
  /// worth saying: "No subscriptions yet" is an empty state, and it belongs in
  /// the body where the user can act on it.
  String? _headerSubtitle(_HomePageData? data) {
    final text = data?.subtitle ?? '';
    if (text.isEmpty) return null;
    if (text.startsWith('No subscriptions yet')) {
      final rest = text.replaceFirst('No subscriptions yet', '').trim();
      return rest.isEmpty ? null : rest.replaceFirst('·', '').trim();
    }
    return text;
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    return FutureBuilder<_HomePageData>(
      future: _future,
      builder: (context, snap) {
        final data = snap.data;
        return RefreshIndicator(
          onRefresh: () async {
            _reload();
            await _future;
          },
          color: OrinColor.brand1,
          backgroundColor: OrinColor.bg1,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    OrinSpace.x4,
                    OrinSpace.x2,
                    OrinSpace.x2,
                    OrinSpace.x3,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        // On a desktop the brand lives at the top of the rail,
                        // the way it did in round 25, so the header is the
                        // page's own name. On a phone there is no rail and the
                        // lockup is the only identity on screen, so it stays.
                        child: wide
                            ? Text(
                                'Home',
                                style: OrinType.display.copyWith(fontSize: 30),
                              )
                            : OrinLockup(
                                subtitle: _headerSubtitle(data),
                                markSize: 26,
                              ),
                      ),
                      if (wide) ...[
                        _HeaderSearch(
                          onOpen: (query) => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => SearchPage(
                                initialQuery: query.isEmpty ? null : query,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: OrinSpace.x3),
                      ],
                      // deliberately not const — a canonicalised widget is
                      // skipped when the parent rebuilds, which would leave the
                      // tap closure pointing at a stale mode
                      // ignore: prefer_const_constructors
                      _ThemeToggle(),
                      _IconButton(
                        asset: OrinIcons.sliders,
                        // Active filters get the accent colour, so a feed that
                        // is hiding things never looks like a feed that lost them.
                        highlight: FeedFilters.from(_library.settings).isActive,
                        onTap: () async {
                          await showFeedFilterSheet(context);
                          if (mounted) _reload();
                        },
                      ),
                      // On a desktop the search is a field in the header; the
                      // icon stays for the widths where a field would not fit.
                      if (!wide)
                        _IconButton(
                          asset: OrinIcons.search,
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const SearchPage(),
                            ),
                          ),
                        ),
                      _IconButton(
                        asset: OrinIcons.settings,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const SettingsPage(),
                          ),
                        ),
                      ),
                      const SizedBox(width: OrinSpace.x1),
                      const _Avatar(),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 40,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding:
                        const EdgeInsets.symmetric(horizontal: OrinSpace.x4),
                    itemCount: _chips.length,
                    separatorBuilder: (_, __) =>
                        const SizedBox(width: OrinSpace.x2),
                    itemBuilder: (context, i) {
                      final on = _chips[i] == _chips[_chip];
                      return GestureDetector(
                        onTap: () {
                          // Shorts is a destination, not a feed filter: the chip
                          // opens the vertical player instead of re-loading Home.
                          if (_chips[i] == 'Shorts') {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const ShortsPage(),
                              ),
                            );
                            return;
                          }
                          setState(() {
                            _chip = i;
                            _future = _load();
                          });
                        },
                        child: AnimatedContainer(
                          duration: OrinMotion.fast,
                          curve: OrinMotion.out,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            borderRadius:
                                BorderRadius.circular(OrinRadius.pill),
                            gradient: on ? OrinColor.brandGradient : null,
                            color: on ? null : OrinColor.fillSoft,
                            border: Border.all(
                              color:
                                  on ? Colors.transparent : OrinColor.glassEdge,
                            ),
                            boxShadow: on
                                ? [
                                    BoxShadow(
                                      color: OrinColor.brand1
                                          .withValues(alpha: .6),
                                      blurRadius: 22,
                                      spreadRadius: -10,
                                      offset: const Offset(0, 8),
                                    ),
                                  ]
                                : null,
                          ),
                          child: Text(
                            _chips[i],
                            style: OrinType.caption.copyWith(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: on ? OrinColor.onBrand : OrinColor.ink2,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              if (snap.connectionState == ConnectionState.waiting)
                const SliverSkeletonList(count: 4)
              else if (data != null && data.error != null)
                SliverToBoxAdapter(
                  child: ErrorState(
                    message: 'Cannot reach YouTube',
                    detail: data.error,
                    onRetry: _reload,
                  ),
                )
              else if (data != null) ...[
                if (data.resumable.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: SectionHeader(
                      'Continue watching',
                      action: 'History',
                      onAction: () {},
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: 208,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(
                          horizontal: OrinSpace.x4,
                        ),
                        itemCount: data.resumable.length,
                        separatorBuilder: (_, __) =>
                            const SizedBox(width: OrinSpace.x3),
                        itemBuilder: (context, i) => ContinueCard(
                          video: data.resumable[i],
                          onTap: () => _open(data.resumable[i]),
                        ),
                      ),
                    ),
                  ),
                ],
                if (data.feed.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: SectionHeader(
                      'New from your subscriptions',
                      action: 'See all',
                      onAction: () {},
                    ),
                  ),
                  VideoGrid(videos: data.feed, onTap: _open),
                ],
                if (data.explore.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: SectionHeader(
                      _chip == 0
                          ? (_library.history.isEmpty
                              ? 'Explore'
                              : 'Because you watched')
                          : _chips[_chip],
                    ),
                  ),
                  VideoGrid(videos: data.explore, onTap: _open),
                ],
                if (data.resumable.isEmpty &&
                    data.feed.isEmpty &&
                    data.explore.isEmpty)
                  SliverToBoxAdapter(
                    child: EmptyState(
                      icon: OrinIcons.subs,
                      title: 'Your feed starts with a subscription',
                      body: 'Orin has no account and no server, so there is no '
                          '"trending" feed to serve you. Subscribe to a channel '
                          'and its uploads appear here — stored on this device '
                          'only.',
                      action: 'Search for a channel',
                      onAction: () => Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const SearchPage()),
                      ),
                    ),
                  ),
              ],
              const SliverToBoxAdapter(child: SizedBox(height: 128)),
            ],
          ),
        );
      },
    );
  }
}

/// Cycles Light → Dark → Night from anywhere in the app; the Settings page has
/// the same control with labels, this is the one-tap version.
class _ThemeToggle extends StatelessWidget {
  const _ThemeToggle();

  @override
  Widget build(BuildContext context) {
    // Subscribes on its own rather than relying on the parent: a const widget
    // is skipped during parent rebuilds, so its closure would go stale.
    return AnimatedBuilder(
      animation: ThemeController.instance,
      builder: (context, _) => _button(),
    );
  }

  Widget _button() {
    final theme = ThemeController.instance;
    final (asset, next) = switch (theme.mode) {
      OrinThemeMode.light => (OrinIcons.moon, OrinThemeMode.dark),
      OrinThemeMode.dark => (OrinIcons.midnight, OrinThemeMode.night),
      OrinThemeMode.night => (OrinIcons.sun, OrinThemeMode.light),
    };
    return Semantics(
      button: true,
      label: 'Theme: ${theme.mode.label}. Switch to ${next.label}.',
      child: _IconButton(asset: asset, onTap: () => theme.setMode(next)),
    );
  }
}

class _IconButton extends StatelessWidget {
  const _IconButton({
    required this.asset,
    required this.onTap,
    this.highlight = false,
  });

  final String asset;
  final VoidCallback onTap;

  /// Draws the glyph in the accent colour — used by the filter button while a
  /// filter is on.
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 38,
        height: 38,
        child: Center(
          child: OrinIcon(
            asset,
            size: 20,
            color: highlight ? OrinColor.brand1 : null,
          ),
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: OrinColor.brandGradient,
        border: Border.all(color: OrinColor.fillStrong),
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
    );
  }
}

/// A search field that belongs in the header on a wide window.
///
/// Typing is not the point: submitting opens the search page, which owns the
/// results, the filters and the history. This is a door with a sign on it
/// rather than a second search implementation.
class _HeaderSearch extends StatefulWidget {
  const _HeaderSearch({required this.onOpen});

  final ValueChanged<String> onOpen;

  @override
  State<_HeaderSearch> createState() => _HeaderSearchState();
}

class _HeaderSearchState extends State<_HeaderSearch> {
  final _controller = TextEditingController();
  bool _focused = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 300,
      height: 38,
      child: AnimatedContainer(
        duration: OrinMotion.fast,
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
              child: Focus(
                onFocusChange: (v) => setState(() => _focused = v),
                child: TextField(
                  controller: _controller,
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
                  onSubmitted: (value) {
                    widget.onOpen(value.trim());
                    _controller.clear();
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
