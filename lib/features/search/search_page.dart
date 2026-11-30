import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:lt_core/lt_core.dart' as core;

import '../../data/models.dart';
import '../../data/session.dart';
import '../../design/media_widgets.dart';
import '../../design/skeleton.dart';
import '../../design/orin_glass.dart';
import '../../design/orin_icon.dart';
import '../../design/orin_icons.dart';
import '../../design/tokens.dart';
import 'suggestion_panel.dart';
import '../channel/channel_page.dart';
import '../playlist/playlist_page.dart';
import '../watch/watch_page.dart';
import '../../design/orin_overlays.dart';

/// Search: live suggestions → results, with YouTube's own type filters
/// (`params` tokens) so playlists and channels are first-class results.
class SearchPage extends StatefulWidget {
  const SearchPage({super.key, this.initialQuery});

  final String? initialQuery;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialQuery ?? '',
  );
  final _focus = FocusNode();

  /// Field and suggestion panel share one tap identity — see
  /// [OrinSearchField] for why. `onTapOutside` fires on pointer down, so
  /// without this the panel is removed under the finger and a suggestion tap
  /// never completes.
  final Object _tapGroup = Object();

  core.SearchQueryFilters _filters = const core.SearchQueryFilters();
  List<String> _suggestions = const [];
  Timer? _debounce;

  /// True while the field has focus — the suggestion panel is an overlay on the
  /// results, not a replacement for them, exactly as YouTube behaves: typing
  /// narrows the list underneath while the suggestions float above it.
  bool _focused = false;

  bool _loading = false;
  String? _error;
  List<Video> _videos = const [];
  List<core.PlaylistRef> _playlists = const [];
  List<core.ChannelRef> _channels = const [];
  String? _nextPage;
  String _lastQuery = '';

  /// Popular search terms for the landing state — an empty search page with
  /// nothing but a field is a dead end, and YouTube puts "trending searches"
  /// there. They arrive from Google Trends' daily RSS (see
  /// `OrinApi.trendingKeywords`), so this is a separate best-effort load: if
  /// the feed is unreachable the landing state is simply the field.
  List<String> _trending = const [];
  bool _trendingLoading = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChanged);
    if ((widget.initialQuery ?? '').isNotEmpty) {
      _lastQuery = widget.initialQuery!;
      WidgetsBinding.instance.addPostFrameCallback((_) => _run(_lastQuery));
    } else {
      _loadTrending();
    }
  }

  Future<void> _loadTrending() async {
    if (_trendingLoading) return;
    setState(() => _trendingLoading = true);
    final terms = await Session.api.trendingKeywords();
    if (!mounted) return;
    setState(() {
      _trending = terms;
      _trendingLoading = false;
    });
  }

  void _onFocusChanged() {
    if (!mounted) return;
    final had = _focused;
    _focused = _focus.hasFocus;
    if (had != _focused) setState(() {});
  }

  /// Puts [text] in the field without running it — the ↖ affordance on each
  /// suggestion row, which lets you edit before you commit.
  void _fill(String text) {
    _controller.text = text;
    _controller.selection =
        TextSelection.collapsed(offset: _controller.text.length);
    _onChanged(text);
    _focus.requestFocus();
    setState(() {});
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocusChanged);
    _debounce?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onChanged(String q) {
    _debounce?.cancel();
    if (q.trim().length < 2) {
      setState(() => _suggestions = const []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 220), () async {
      final s = await Session.api.suggestions(q.trim());
      if (!mounted) return;
      setState(() => _suggestions = s.take(8).toList());
    });
  }

  Future<void> _run(String query, {bool more = false}) async {
    final q = query.trim();
    if (q.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
      _suggestions = const [];
      _lastQuery = q;
      if (!more) {
        _videos = const [];
        _playlists = const [];
        _channels = const [];
        _nextPage = null;
      }
    });
    _focus.unfocus();
    if (!more) Session.library.recordSearch(q);
    try {
      final bundle = await Session.api.searchBundle(
        q,
        filters: _filters,
        page: more ? _nextPage : null,
      );
      if (!mounted) return;
      setState(() {
        _videos = [
          ..._videos,
          ...bundle.videos.map((v) => Video.fromItem(v)),
        ];
        _playlists = [..._playlists, ...bundle.playlists];
        _channels = [..._channels, ...bundle.channels];
        _nextPage = bundle.nextPage;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  /// Sort / upload date / duration, in one sheet. The type stays on the chip
  /// row because it is the thing people change most.
  Future<void> _openFilters() async {
    final next = await showOrinSheet<core.SearchQueryFilters>(
      context: context,
      maxWidth: MediaQuery.sizeOf(context).width > 760 ? 480 : null,
      surface: false,
      builder: (context) => _FilterSheet(initial: _filters),
    );
    if (!mounted || next == null || next == _filters) return;
    setState(() => _filters = next);
    if (_lastQuery.isNotEmpty) _run(_lastQuery);
  }

  void _openVideo(Video v) => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => WatchPage(videoId: v.id, initial: v)),
      );

  @override
  Widget build(BuildContext context) {
    final hasResults =
        _videos.isNotEmpty || _playlists.isNotEmpty || _channels.isNotEmpty;

    return Scaffold(
      backgroundColor: OrinColor.bg0,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                OrinSpace.x2,
                OrinSpace.x2,
                OrinSpace.x4,
                OrinSpace.x3,
              ),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () => Navigator.of(context).maybePop(),
                    child: const SizedBox(
                      width: 40,
                      height: 40,
                      child: Center(
                        child: OrinIcon(OrinIcons.back, size: 20),
                      ),
                    ),
                  ),
                  Expanded(
                    // A search field is a plate, not frosted glass: it sits over
                    // a page that is not moving, so a full-width backdrop blur
                    // buys nothing and costs a backdrop pass per frame. It also
                    // rendered as a half-width smear under Impeller here.
                    child: AnimatedContainer(
                      duration: OrinMotion.fast,
                      height: 44,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: OrinColor.fillSoft,
                        borderRadius: BorderRadius.circular(OrinRadius.pill),
                        border: Border.all(
                          color:
                              _focused ? OrinColor.brand1 : OrinColor.glassEdge,
                        ),
                      ),
                      child: Row(
                        children: [
                          OrinIcon(
                            OrinIcons.search,
                            size: 16,
                            color: _focused ? OrinColor.brand1 : OrinColor.ink3,
                          ),
                          const SizedBox(width: OrinSpace.x2),
                          Expanded(
                            child: TextField(
                              controller: _controller,
                              focusNode: _focus,
                              groupId: _tapGroup,
                              autofocus: widget.initialQuery == null,
                              textInputAction: TextInputAction.search,
                              style: OrinType.body.copyWith(fontSize: 14),
                              cursorColor: OrinColor.brand1,
                              decoration: InputDecoration(
                                isDense: true,
                                border: InputBorder.none,
                                hintText: 'Search Orin Tube',
                                hintStyle: OrinType.body.copyWith(
                                  color: OrinColor.ink3,
                                  fontSize: 14,
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                              ),
                              onChanged: _onChanged,
                              onSubmitted: _run,
                              onEditingComplete: () => _run(_controller.text),
                              onTapOutside: (_) => _focus.unfocus(),
                            ),
                          ),
                          if (_controller.text.isNotEmpty)
                            GestureDetector(
                              onTap: () {
                                _controller.clear();
                                setState(() {
                                  _videos = const [];
                                  _playlists = const [];
                                  _channels = const [];
                                  _suggestions = const [];
                                });
                              },
                              child: OrinIcon(
                                OrinIcons.x,
                                size: 15,
                                color: OrinColor.ink3,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Results. Suggestions are an overlay on top of this (see
            // `_SuggestionPanel` below), so the list underneath keeps its data
            // and its scroll position while you type.
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: CustomScrollView(
                      slivers: [
                        // Landing state: what people are actually searching for
                        // today. Only shown before the first search, because
                        // once there are results the page has a job to do.
                        if (_lastQuery.isEmpty &&
                            (_trending.isNotEmpty || _trendingLoading))
                          SliverToBoxAdapter(
                            child: _TrendingSearches(
                              terms: _trending,
                              loading: _trendingLoading,
                              region: Session.api.client.region,
                              onTap: (term) {
                                _controller.text = term;
                                _run(term);
                              },
                            ),
                          ),
                        // Chip row with its own gap: it used to sit flush on the
                        // first result row.
                        SliverChipStrip(
                          children: [
                            for (final f in const [
                              (core.SearchFilter.videos, 'Videos'),
                              (core.SearchFilter.playlists, 'Playlists'),
                              (core.SearchFilter.channels, 'Channels'),
                              (core.SearchFilter.live, 'Live'),
                              (core.SearchFilter.movies, 'Movies'),
                            ])
                              _FilterChip(
                                label: f.$2,
                                on: _filters.type == f.$1,
                                onTap: () {
                                  setState(() {
                                    _filters = _filters.copyWith(type: f.$1);
                                  });
                                  if (_lastQuery.isNotEmpty) _run(_lastQuery);
                                },
                              ),
                            _FilterChip(
                              label: _filters.activeCount > 1
                                  ? 'Filters · ${_filters.activeCount}'
                                  : 'Filters',
                              on: _filters.activeCount > 0,
                              icon: OrinIcons.sliders,
                              onTap: _openFilters,
                            ),
                          ],
                        ),
                        if (_loading && !hasResults)
                          const SliverSkeletonGrid(count: 6)
                        else if (_error != null)
                          SliverToBoxAdapter(
                            child: ErrorState(
                              message: 'Search failed',
                              detail: _error,
                              onRetry: () => _run(_lastQuery),
                            ),
                          )
                        else ...[
                          if (_channels.isNotEmpty)
                            SliverList.separated(
                              itemCount: _channels.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: OrinSpace.x3),
                              itemBuilder: (context, i) {
                                final c = _channels[i];
                                return ListTile(
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: OrinSpace.x4,
                                  ),
                                  leading: ChannelDot(
                                    name: c.title,
                                    thumbnail: c.thumbnail,
                                    size: 44,
                                  ),
                                  title: Text(
                                    c.title,
                                    style: OrinType.body.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: Text(
                                    [
                                      if (c.handle.isNotEmpty) c.handle,
                                      c.subscriberText,
                                    ].join(' · '),
                                    style: OrinType.caption,
                                  ),
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => ChannelPage(
                                        channelId: c.id,
                                        name: c.title,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          if (_playlists.isNotEmpty)
                            SliverList.separated(
                              itemCount: _playlists.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: OrinSpace.x4),
                              itemBuilder: (context, i) {
                                final p = _playlists[i];
                                return GestureDetector(
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => PlaylistPage(
                                        playlistId: p.id,
                                        title: p.title,
                                      ),
                                    ),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: OrinSpace.x4,
                                    ),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        SizedBox(
                                          width: 132,
                                          child: ClipRRect(
                                            borderRadius: BorderRadius.circular(
                                              OrinRadius.sm,
                                            ),
                                            child: AspectRatio(
                                              aspectRatio: 16 / 9,
                                              child: Stack(
                                                fit: StackFit.expand,
                                                children: [
                                                  DecoratedBox(
                                                    decoration: BoxDecoration(
                                                      color: OrinColor.bg2,
                                                    ),
                                                  ),
                                                  if (p.thumbnail.isNotEmpty)
                                                    Image.network(
                                                      p.thumbnail,
                                                      fit: BoxFit.cover,
                                                      errorBuilder:
                                                          (_, __, ___) =>
                                                              const SizedBox
                                                                  .shrink(),
                                                    ),
                                                  Positioned(
                                                    right: 6,
                                                    bottom: 6,
                                                    child: OrinGlass(
                                                      tier: OrinGlassTier.sm,
                                                      radius: 6,
                                                      sweep: false,
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                        horizontal: 6,
                                                        vertical: 2,
                                                      ),
                                                      child: OrinIcon(
                                                        OrinIcons.queue,
                                                        size: 12,
                                                        color: OrinColor.ink,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: OrinSpace.x3),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                p.title,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: OrinType.body.copyWith(
                                                  fontSize: 13.5,
                                                ),
                                              ),
                                              const SizedBox(height: 4),
                                              Text(
                                                [
                                                  p.author,
                                                  p.videoCountText,
                                                ]
                                                    .where((s) => s.isNotEmpty)
                                                    .join(' · '),
                                                style: OrinType.caption,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          VideoGrid(
                            videos: _videos,
                            onTap: _openVideo,
                            padding: const EdgeInsets.symmetric(
                              horizontal: OrinSpace.x4,
                            ),
                          ),
                          if (_nextPage != null)
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.all(OrinSpace.x4),
                                child: Center(
                                  child: TextButton(
                                    onPressed: _loading
                                        ? null
                                        : () => _run(_lastQuery, more: true),
                                    child: Text(
                                      _loading ? 'Loading…' : 'Load more',
                                      style: OrinType.caption.copyWith(
                                        color: OrinColor.brand1,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (!_loading && !hasResults && _lastQuery.isNotEmpty)
                            const SliverToBoxAdapter(
                              child: EmptyState(
                                icon: OrinIcons.search,
                                title: 'Nothing found',
                                body:
                                    'Try a different phrase, or switch the filter '
                                    'above to search playlists or channels.',
                              ),
                            ),
                        ],
                        const SliverToBoxAdapter(child: SizedBox(height: 60)),
                      ],
                    ),
                  ),
                  // No tap-swallowing scrim here any more.
                  //
                  // There used to be a full-bleed opaque `GestureDetector` that
                  // unfocused the field while the panel was open, which meant a
                  // click on anything underneath — a result, a trending chip,
                  // the tab bar — was eaten by the scrim and only did the
                  // unfocusing. The field's own `onTapOutside` already closes
                  // the panel on the same pointer-down, so the scrim was pure
                  // loss: it turned every click on a landing-page chip into a
                  // two-click gesture.
                  // The suggestion panel: floats over the results, closes on
                  // Escape, on a run, or when the field loses focus.
                  if (_focused && _controller.text.trim().isNotEmpty)
                    Positioned(
                      left: OrinSpace.x4,
                      right: OrinSpace.x4,
                      top: 0,
                      child: TapRegion(
                        groupId: _tapGroup,
                        child: SearchSuggestPanel(
                          query: _controller.text.trim(),
                          suggestions: _suggestions,
                          recents: Session.library.searchHistory,
                          onRun: (q) {
                            _controller.text = q;
                            _run(q);
                          },
                          onFill: _fill,
                          onRemoveRecent: (q) {
                            Session.library.removeSearch(q);
                            setState(() {});
                          },
                          onClearRecents: () {
                            Session.library.clearSearchHistory();
                            setState(() {});
                          },
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.on,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool on;
  final VoidCallback onTap;
  final String? icon;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: OrinMotion.fast,
        curve: OrinMotion.out,
        padding: const EdgeInsets.symmetric(horizontal: 13),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(OrinRadius.pill),
          gradient: on ? OrinColor.brandGradient : null,
          color: on ? null : OrinColor.fillSoft,
          border: Border.all(
            color: on ? Colors.transparent : OrinColor.glassEdge,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              OrinIcon(
                icon!,
                size: 13,
                color: on ? OrinColor.onBrand : OrinColor.ink2,
              ),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: OrinType.caption.copyWith(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: on ? OrinColor.onBrand : OrinColor.ink2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Sort / upload date / duration. Returns the new filter set, or null when the
/// sheet is dismissed — the caller then leaves the query alone.
///
/// The type chip row is deliberately not repeated here: it is always visible
/// under the search field, and two controls for one value invites them to
/// disagree.
class _FilterSheet extends StatefulWidget {
  const _FilterSheet({required this.initial});

  final core.SearchQueryFilters initial;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late core.SearchQueryFilters _draft = widget.initial;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width > 760;
    return Align(
      alignment: wide ? Alignment.center : Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: wide ? 480 : double.infinity),
        child: OrinPopupSurface(
          padding: const EdgeInsets.fromLTRB(
            OrinSpace.x5,
            OrinSpace.x3,
            OrinSpace.x5,
            OrinSpace.x4,
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: OrinColor.fillStrong,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: OrinSpace.x4),
                  Text(
                    'Search filters',
                    style: OrinType.title.copyWith(fontSize: 17),
                  ),
                  const SizedBox(height: OrinSpace.x4),
                  _section('Sort by'),
                  for (final s in core.SearchSort.values)
                    _option(
                      label: s.label,
                      selected: _draft.sort == s,
                      onTap: () => setState(
                        () => _draft = _draft.copyWith(sort: s),
                      ),
                    ),
                  const SizedBox(height: OrinSpace.x3),
                  _section('Upload date'),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final d in core.SearchDate.values)
                        _pill(
                          d.label,
                          _draft.date == d,
                          () => setState(
                            () => _draft = _draft.copyWith(date: d),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: OrinSpace.x4),
                  _section('Duration'),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final d in core.SearchDuration.values)
                        _pill(
                          d.label,
                          _draft.duration == d,
                          () => setState(
                            () => _draft = _draft.copyWith(duration: d),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: OrinSpace.x5),
                  Row(
                    children: [
                      TextButton(
                        onPressed: () => setState(
                          () => _draft = const core.SearchQueryFilters(
                            type: core.SearchFilter.videos,
                          ),
                        ),
                        child: Text(
                          'Reset',
                          style: OrinType.caption.copyWith(
                            color: OrinColor.ink2,
                          ),
                        ),
                      ),
                      const Spacer(),
                      FilledButton(
                        onPressed: () => Navigator.of(context).pop(_draft),
                        child: const Text('Apply'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _section(String title) => Padding(
        padding: const EdgeInsets.only(bottom: OrinSpace.x2, top: 2),
        child: Text(
          title.toUpperCase(),
          style: OrinType.caption.copyWith(
            fontSize: 10,
            letterSpacing: 1.3,
            fontWeight: FontWeight.w700,
            color: OrinColor.ink3,
          ),
        ),
      );

  Widget _option({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) =>
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            gradient: selected ? OrinColor.brandGradient : null,
            color: selected ? null : OrinColor.fillSoft,
            borderRadius: BorderRadius.circular(OrinRadius.sm),
            border: Border.all(
              color: selected ? Colors.transparent : OrinColor.glassEdge,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: OrinType.body.copyWith(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? OrinColor.onBrand : OrinColor.ink,
                  ),
                ),
              ),
              if (selected)
                OrinIcon(OrinIcons.check, size: 15, color: OrinColor.onBrand),
            ],
          ),
        ),
      );

  Widget _pill(String label, bool selected, VoidCallback onTap) =>
      GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? OrinColor.brand1 : OrinColor.fillSoft,
            borderRadius: BorderRadius.circular(OrinRadius.pill),
            border: Border.all(
              color: selected ? Colors.transparent : OrinColor.glassEdge,
            ),
          ),
          child: Text(
            label,
            style: OrinType.caption.copyWith(
              fontSize: 11.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? OrinColor.onBrand : OrinColor.ink2,
            ),
          ),
        ),
      );
}

/// "Trending searches" — the landing block on an empty search page.
///
/// YouTube puts a list of today's popular queries here; this app gets them from
/// Google Trends' daily RSS (see `TrendingKeywords`), so the block is
/// best-effort: while the feed is in flight there are skeleton pills, and if it
/// never arrives the block removes itself rather than showing an empty frame.
class _TrendingSearches extends StatelessWidget {
  const _TrendingSearches({
    required this.terms,
    required this.loading,
    required this.region,
    required this.onTap,
  });

  final List<String> terms;
  final bool loading;

  /// Region code of the current session (`AE`, `US`, …) — named in the header
  /// because "trending" without a place is meaningless: the same minute in
  /// Dubai and Detroit is a different list.
  final String region;

  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        OrinSpace.x4,
        OrinSpace.x2,
        OrinSpace.x4,
        OrinSpace.x3,
      ),
      // A plate, not frosted glass — the same reasoning as the field above it:
      // nothing behind this panel moves, so a backdrop blur buys nothing, and on
      // this page it painted a visible seam under the software renderer.
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        decoration: BoxDecoration(
          color: OrinColor.fillSoft,
          borderRadius: BorderRadius.circular(OrinRadius.md),
          border: Border.all(color: OrinColor.glassEdge),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                OrinIcon(
                  OrinIcons.trending,
                  size: 14,
                  color: OrinColor.brand1,
                ),
                const SizedBox(width: OrinSpace.x2),
                Text(
                  'Trending searches',
                  style: OrinType.caption.copyWith(
                    fontSize: 11,
                    letterSpacing: 0.9,
                    fontWeight: FontWeight.w700,
                    color: OrinColor.ink2,
                  ),
                ),
                const SizedBox(width: OrinSpace.x2),
                if (region.isNotEmpty)
                  Text(
                    '· ${region.toUpperCase()}',
                    style: OrinType.caption.copyWith(
                      fontSize: 11,
                      letterSpacing: 0.9,
                      color: OrinColor.ink3,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: OrinSpace.x3),
            if (loading && terms.isEmpty)
              const Wrap(
                spacing: OrinSpace.x2,
                runSpacing: OrinSpace.x2,
                children: [
                  SkeletonBox(width: 132, height: 32, radius: 16),
                  SkeletonBox(width: 96, height: 32, radius: 16),
                  SkeletonBox(width: 148, height: 32, radius: 16),
                  SkeletonBox(width: 110, height: 32, radius: 16),
                ],
              )
            else
              Wrap(
                spacing: OrinSpace.x2,
                runSpacing: OrinSpace.x2,
                children: [
                  for (final t in terms)
                    GestureDetector(
                      onTap: () => onTap(t),
                      behavior: HitTestBehavior.opaque,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          // No fill: these sit inside a glass panel, and a second
                          // fill would make them read as buttons on a card.
                          borderRadius: BorderRadius.circular(OrinRadius.pill),
                          border: Border.all(color: OrinColor.glassEdge),
                        ),
                        child: Text(
                          t,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: OrinType.body.copyWith(
                            fontSize: 12.5,
                            color: OrinColor.ink2,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
