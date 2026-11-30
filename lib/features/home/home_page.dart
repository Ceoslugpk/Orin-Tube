import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:lt_core/lt_core.dart' show SearchFilter;

import '../../data/feed_filters.dart';
import '../../data/models.dart';
import '../../data/session.dart';
import '../../design/media_widgets.dart';
import '../../design/skeleton.dart';
import '../../design/orin_icons.dart';
import '../../design/tokens.dart';
import '../../app/header_bar.dart';
import 'feed_filter_sheet.dart';
import '../search/search_page.dart';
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
                // The app header, not a Home-only one: the same widget sits on
                // the player page, so the search field and the actions do not
                // move when a video opens. Feed filters ride along as a page
                // action instead of being baked into the bar.
                child: OrinHeaderBar(
                  title: wide ? 'Home' : 'Orin Tube',
                  subtitle: wide ? null : _headerSubtitle(data),
                  // The one screen with nowhere to go back to.
                  showBack: false,
                  showFilters: true,
                  actions: [
                    OrinHeaderAction(
                      asset: OrinIcons.sliders,
                      // Active filters get the accent colour, so a feed that is
                      // hiding things never looks like a feed that lost them.
                      highlight: FeedFilters.from(_library.settings).isActive,
                      tooltip: 'Feed filters',
                      onTap: () async {
                        await showFeedFilterSheet(context);
                        if (mounted) _reload();
                      },
                    ),
                  ],
                ),
              ),
              // The chip row and the grid used to touch: a 40 dp strip of pills
              // sitting on the first row of thumbnails. SliverChipStrip owns the
              // gap underneath.
              SliverChipStrip(
                children: [
                  for (var i = 0; i < _chips.length; i++)
                    GestureDetector(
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
                          borderRadius: BorderRadius.circular(OrinRadius.pill),
                          gradient: _chips[i] == _chips[_chip]
                              ? OrinColor.brandGradient
                              : null,
                          color: _chips[i] == _chips[_chip]
                              ? null
                              : OrinColor.fillSoft,
                          border: Border.all(
                            color: _chips[i] == _chips[_chip]
                                ? Colors.transparent
                                : OrinColor.glassEdge,
                          ),
                          boxShadow: _chips[i] == _chips[_chip]
                              ? [
                                  BoxShadow(
                                    color:
                                        OrinColor.brand1.withValues(alpha: .6),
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
                            color: _chips[i] == _chips[_chip]
                                ? OrinColor.onBrand
                                : OrinColor.ink2,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              if (snap.connectionState == ConnectionState.waiting)
                const SliverSkeletonGrid(count: 8)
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
