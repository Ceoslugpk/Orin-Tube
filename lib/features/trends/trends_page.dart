import 'package:material_ui/material_ui.dart';
import 'package:lt_core/lt_core.dart' show TrendingCategory;

import '../../data/models.dart';
import '../../data/session.dart';
import '../../design/media_widgets.dart';
import '../../design/skeleton.dart';
import '../../design/orin_icon.dart';
import '../../design/orin_icons.dart';
import '../../design/tokens.dart';
import '../search/search_page.dart';
import '../watch/watch_page.dart';

/// Trends — what everyone is watching, per category and per country.
///
/// The obvious implementation is `browse FEtrending`, and it no longer works:
/// the endpoint answers `HTTP 400 INVALID_ARGUMENT` for every logged-out client
/// (WEB, ANDROID, IOS, VISIONOS), with NewPipeExtractor's params and without
/// them, and `/feed/trending` returns an empty grid shell because it fetches
/// that same dead endpoint client-side. Measured 2026-11-27 — see
/// `docs/PARITY.md`.
///
/// So the page is built on the surface that does answer: search sorted by view
/// count (`CAMSBAgCEAE`) constrained to the last month, one query per category.
/// It is labelled for what it is, and the moment `FEtrending` returns,
/// `InnertubeSurfaces.trending` is the only thing that has to change.
class TrendsPage extends StatefulWidget {
  const TrendsPage({super.key});

  @override
  State<TrendsPage> createState() => _TrendsPageState();
}

/// Countries worth offering without a 250-row list. The value is the `gl` that
/// goes into the request context — the ranking YouTube computes for that
/// country.
const _regions = <({String code, String name})>[
  (code: 'US', name: 'United States'),
  (code: 'GB', name: 'United Kingdom'),
  (code: 'DE', name: 'Germany'),
  (code: 'FR', name: 'France'),
  (code: 'NL', name: 'Netherlands'),
  (code: 'IN', name: 'India'),
  (code: 'AE', name: 'United Arab Emirates'),
  (code: 'SA', name: 'Saudi Arabia'),
  (code: 'PK', name: 'Pakistan'),
  (code: 'BR', name: 'Brazil'),
  (code: 'JP', name: 'Japan'),
  (code: 'KR', name: 'South Korea'),
  (code: 'AU', name: 'Australia'),
  (code: 'CA', name: 'Canada'),
  (code: 'ZA', name: 'South Africa'),
];

class _TrendsPageState extends State<TrendsPage> {
  TrendingCategory _category = TrendingCategory.all;
  String _region = 'US';
  final _scroll = ScrollController();

  final List<Video> _videos = [];
  String? _next;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _load();
  }

  @override
  void dispose() {
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final remaining =
        _scroll.position.maxScrollExtent - _scroll.position.pixels;
    if (remaining < 900 && !_loadingMore && _next != null) _loadMore();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _videos.clear();
      _next = null;
    });
    try {
      final feed =
          await Session.api.trendingFeed(category: _category, region: _region);
      if (!mounted) return;
      setState(() {
        _videos
          ..clear()
          ..addAll(Video.fromItems(feed.videos));
        _next = feed.nextPage;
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

  Future<void> _loadMore() async {
    final page = _next;
    if (page == null || _loadingMore) return;
    setState(() => _loadingMore = true);
    try {
      final feed = await Session.api.trendingFeed(
        category: _category,
        page: page,
        region: _region,
      );
      if (!mounted) return;
      setState(() {
        // De-duplicate: the search surface occasionally repeats a result across
        // page boundaries, and a repeated card looks like a broken list.
        final seen = _videos.map((v) => v.id).toSet();
        _videos.addAll(
          Video.fromItems(feed.videos).where((v) => seen.add(v.id)),
        );
        _next = feed.nextPage;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
    }
  }

  void _open(Video v) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => WatchPage(videoId: v.id, initial: v)),
    );
  }

  Future<void> _pickRegion() async {
    final chosen = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: OrinColor.bg1,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: OrinSpace.x2),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                OrinSpace.x4,
                OrinSpace.x2,
                OrinSpace.x4,
                OrinSpace.x3,
              ),
              child: Text(
                'Country',
                style: OrinType.title.copyWith(fontSize: 16),
              ),
            ),
            for (final region in _regions)
              ListTile(
                dense: true,
                title: Text(region.name, style: OrinType.body),
                trailing: region.code == _region
                    ? Icon(Icons.check, size: 18, color: OrinColor.brand1)
                    : null,
                onTap: () => Navigator.of(context).pop(region.code),
              ),
          ],
        ),
      ),
    );
    if (chosen != null && chosen != _region) {
      setState(() => _region = chosen);
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final regionName = _regions.firstWhere((r) => r.code == _region).name;

    return RefreshIndicator(
      onRefresh: _load,
      color: OrinColor.brand1,
      backgroundColor: OrinColor.bg1,
      child: CustomScrollView(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          // header
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                OrinSpace.x4,
                OrinSpace.x4,
                OrinSpace.x2,
                OrinSpace.x2,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Trends',
                          style: OrinType.title.copyWith(fontSize: 26),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Most watched right now · ranked by views',
                          style: OrinType.caption.copyWith(
                            fontSize: 12,
                            color: OrinColor.ink3,
                          ),
                        ),
                      ],
                    ),
                  ),
                  GestureDetector(
                    onTap: _pickRegion,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: OrinColor.fillSoft,
                        borderRadius: BorderRadius.circular(OrinRadius.pill),
                        border: Border.all(color: OrinColor.glassEdge),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _region,
                            style: OrinType.caption.copyWith(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: OrinColor.ink2,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Icon(
                            Icons.expand_more,
                            size: 15,
                            color: OrinColor.ink3,
                          ),
                        ],
                      ),
                    ),
                  ),
                  _IconButton(
                    asset: OrinIcons.search,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const SearchPage()),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // category chips
          SliverToBoxAdapter(
            child: SizedBox(
              height: 42,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: OrinSpace.x4),
                itemCount: TrendingCategory.values.length,
                separatorBuilder: (_, __) =>
                    const SizedBox(width: OrinSpace.x2),
                itemBuilder: (context, i) {
                  final category = TrendingCategory.values[i];
                  final on = category == _category;
                  return GestureDetector(
                    onTap: () {
                      if (category == _category) return;
                      setState(() => _category = category);
                      _load();
                    },
                    child: AnimatedContainer(
                      duration: OrinMotion.fast,
                      curve: OrinMotion.out,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(OrinRadius.pill),
                        gradient: on ? OrinColor.brandGradient : null,
                        color: on ? null : OrinColor.fillSoft,
                        border: Border.all(
                          color: on ? Colors.transparent : OrinColor.glassEdge,
                        ),
                      ),
                      child: Text(
                        category.label,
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

          if (_loading)
            const SliverSkeletonList(count: 5)
          else if (_error != null)
            SliverToBoxAdapter(
              child: ErrorState(
                message: 'Cannot load Trends',
                detail: _error,
                onRetry: _load,
              ),
            )
          else if (_videos.isEmpty)
            SliverToBoxAdapter(
              child: EmptyState(
                icon: OrinIcons.trending,
                title: 'Nothing trending',
                body: 'YouTube returned no videos for ${_category.label} in '
                    '$regionName. Try another category or country.',
              ),
            )
          else ...[
            VideoGrid(
              videos: _videos,
              onTap: _open,
              padding: const EdgeInsets.fromLTRB(
                OrinSpace.x4,
                OrinSpace.x3,
                OrinSpace.x4,
                0,
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  OrinSpace.x4,
                  OrinSpace.x5,
                  OrinSpace.x4,
                  OrinSpace.x6,
                ),
                child: Center(
                  child: _loadingMore
                      // The next page is another card, so the placeholder for it
                      // is a card, not a spinner in the middle of the column.
                      ? const SkeletonVideoList(
                          count: 2,
                          padding: EdgeInsets.zero,
                        )
                      : Text(
                          _next == null
                              ? 'That is everything for this category'
                              : '$regionName · ${_category.label}',
                          style: OrinType.caption.copyWith(
                            fontSize: 11.5,
                            color: OrinColor.ink3,
                          ),
                        ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Local copy of the small glass icon button the other pages use.
class _IconButton extends StatelessWidget {
  const _IconButton({required this.asset, required this.onTap});

  final String asset;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.all(OrinSpace.x2),
        child: Container(
          width: 38,
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: OrinColor.fillSoft,
            borderRadius: BorderRadius.circular(OrinRadius.pill),
            border: Border.all(color: OrinColor.glassEdge),
          ),
          child: OrinIcon(asset, size: 17, color: OrinColor.ink2),
        ),
      ),
    );
  }
}
