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
import '../channel/channel_page.dart';
import '../playlist/playlist_page.dart';
import '../watch/watch_page.dart';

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

  core.SearchQueryFilters _filters = const core.SearchQueryFilters();
  List<String> _suggestions = const [];
  Timer? _debounce;

  bool _loading = false;
  String? _error;
  List<Video> _videos = const [];
  List<core.PlaylistRef> _playlists = const [];
  List<core.ChannelRef> _channels = const [];
  String? _nextPage;
  String _lastQuery = '';

  @override
  void initState() {
    super.initState();
    if ((widget.initialQuery ?? '').isNotEmpty) {
      _lastQuery = widget.initialQuery!;
      WidgetsBinding.instance.addPostFrameCallback((_) => _run(_lastQuery));
    }
  }

  @override
  void dispose() {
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
    final next = await showModalBottomSheet<core.SearchQueryFilters>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: OrinColor.scrim,
      isScrollControlled: true,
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
                    child: OrinGlass(
                      tier: OrinGlassTier.md,
                      radius: OrinRadius.pill,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Row(
                        children: [
                          OrinIcon(
                            OrinIcons.search,
                            size: 16,
                            color: OrinColor.ink3,
                          ),
                          const SizedBox(width: OrinSpace.x2),
                          Expanded(
                            child: TextField(
                              controller: _controller,
                              focusNode: _focus,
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

            // Recent searches, before anything is typed. They are the fastest
            // path back to a channel you look at daily, and the only search
            // feature that needs no network.
            if (_suggestions.isEmpty &&
                _lastQuery.isEmpty &&
                _controller.text.isEmpty &&
                Session.library.searchHistory.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  OrinSpace.x4,
                  OrinSpace.x2,
                  OrinSpace.x4,
                  0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Recent',
                          style: OrinType.caption.copyWith(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: OrinColor.ink3,
                          ),
                        ),
                        const Spacer(),
                        GestureDetector(
                          onTap: () {
                            Session.library.clearSearchHistory();
                            setState(() {});
                          },
                          child: Text(
                            'Clear',
                            style: OrinType.caption.copyWith(
                              fontSize: 11,
                              color: OrinColor.brand1,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final q in Session.library.searchHistory.take(8))
                          GestureDetector(
                            onTap: () {
                              _controller.text = q;
                              _run(q);
                            },
                            onLongPress: () {
                              Session.library.removeSearch(q);
                              setState(() {});
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 7,
                              ),
                              decoration: BoxDecoration(
                                color: OrinColor.fillSoft,
                                borderRadius: BorderRadius.circular(
                                  OrinRadius.pill,
                                ),
                                border: Border.all(color: OrinColor.glassEdge),
                              ),
                              child: Text(
                                q,
                                style: OrinType.caption.copyWith(
                                  fontSize: 11.5,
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

            // suggestions
            if (_suggestions.isNotEmpty)
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: OrinSpace.x4),
                  itemCount: _suggestions.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 2),
                  itemBuilder: (context, i) => ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: OrinIcon(
                      OrinIcons.search,
                      size: 16,
                      color: OrinColor.ink3,
                    ),
                    title: Text(
                      _suggestions[i],
                      style: OrinType.body.copyWith(fontSize: 14),
                    ),
                    onTap: () {
                      _controller.text = _suggestions[i];
                      _run(_suggestions[i]);
                    },
                  ),
                ),
              )
            else
              Expanded(
                child: CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: 38,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(
                            horizontal: OrinSpace.x4,
                          ),
                          children: [
                            for (final f in const [
                              (core.SearchFilter.videos, 'Videos'),
                              (core.SearchFilter.playlists, 'Playlists'),
                              (core.SearchFilter.channels, 'Channels'),
                              (core.SearchFilter.live, 'Live'),
                              (core.SearchFilter.movies, 'Movies'),
                            ])
                              Padding(
                                padding:
                                    const EdgeInsets.only(right: OrinSpace.x2),
                                child: _FilterChip(
                                  label: f.$2,
                                  on: _filters.type == f.$1,
                                  onTap: () {
                                    setState(() {
                                      _filters = _filters.copyWith(type: f.$1);
                                    });
                                    if (_lastQuery.isNotEmpty) _run(_lastQuery);
                                  },
                                ),
                              ),
                            const SizedBox(width: 2),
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
                      ),
                    ),
                    if (_loading && !hasResults)
                      const SliverSkeletonList(count: 4)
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
                                  crossAxisAlignment: CrossAxisAlignment.start,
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
                                                  errorBuilder: (_, __, ___) =>
                                                      const SizedBox.shrink(),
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
        child: Container(
          decoration: BoxDecoration(
            color: OrinColor.bg1,
            borderRadius: BorderRadius.circular(OrinRadius.lg),
            border: Border.all(color: OrinColor.glassEdge),
            boxShadow: OrinShadow.glass,
          ),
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
