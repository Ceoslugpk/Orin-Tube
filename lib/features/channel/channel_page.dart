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
import '../watch/watch_page.dart';

/// Channel page: header + the six real tabs (Home, Videos, Shorts, Live,
/// Playlists, Posts), each fetched with its own `params` and paged with its own
/// continuation token. See docs/CONTENT_PIPELINE.md §5.
class ChannelPage extends StatefulWidget {
  const ChannelPage({super.key, required this.channelId, this.name = ''});

  final String channelId;
  final String name;

  @override
  State<ChannelPage> createState() => _ChannelPageState();
}

class _ChannelPageState extends State<ChannelPage> {
  core.ChannelInfo? _info;
  List<core.ChannelTab> _tabs = const [];
  int _tab = 0;
  List<Video> _videos = const [];
  String? _nextPage;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        Session.api.channel(widget.channelId),
        Session.api.channelTabs(widget.channelId),
      ]);
      final info = results[0] as core.ChannelInfo;
      final tabs = results[1] as List<core.ChannelTab>;
      if (!mounted) return;
      setState(() {
        _info = info;
        _tabs = tabs;
        _videos = _withChannel(Video.fromItems(info.videos));
        _nextPage = info.nextPage;
        _loading = false;
        // "Videos" is the useful default when the caller did not ask for a tab.
        final videosIndex = tabs.indexWhere((t) => t.title == 'Videos');
        if (videosIndex >= 0) _tab = videosIndex;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  /// Every row on this page belongs to the channel being shown — the tab feeds
  /// leave the channel out, so fill it in from the header, logo included.
  List<Video> _withChannel(List<Video> videos) {
    final info = _info;
    if (info == null) return videos;
    return videos
        .map(
          (v) => v.withChannel(
            channel: info.name,
            channelId: info.id,
            channelAvatar: info.avatar,
          ),
        )
        .toList();
  }

  Future<void> _selectTab(int index) async {
    if (index == _tab) return;
    setState(() {
      _tab = index;
      _videos = const [];
      _nextPage = null;
      _loading = true;
    });
    final tab = _tabs[index];
    try {
      final feed = await Session.api.raw.channelTab(
        widget.channelId,
        params: tab.params,
        continuation: tab.params == null ? tab.continuation : null,
      );
      if (!mounted) return;
      setState(() {
        _videos = _withChannel(Video.fromItems(feed.videos));
        _nextPage = feed.nextPage;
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
    if (_loadingMore || _nextPage == null) return;
    setState(() => _loadingMore = true);
    try {
      final feed = await Session.api.raw.channelTab(
        widget.channelId,
        continuation: _nextPage,
      );
      if (!mounted) return;
      setState(() {
        _videos = [
          ..._videos,
          ..._withChannel(Video.fromItems(feed.videos)),
        ];
        _nextPage = feed.nextPage;
        _loadingMore = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _open(Video v) => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => WatchPage(videoId: v.id, initial: v)),
      );

  @override
  Widget build(BuildContext context) {
    final info = _info;
    final subscribed = Session.library.isSubscribed(widget.channelId);

    return Scaffold(
      backgroundColor: OrinColor.bg0,
      body: SafeArea(
        child: NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (n.metrics.extentAfter < 600) _loadMore();
            return false;
          },
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    OrinSpace.x2,
                    OrinSpace.x2,
                    OrinSpace.x4,
                    OrinSpace.x2,
                  ),
                  child: Row(
                    children: [
                      GestureDetector(
                        onTap: () => Navigator.of(context).maybePop(),
                        child: const SizedBox(
                          width: 40,
                          height: 40,
                          child:
                              Center(child: OrinIcon(OrinIcons.back, size: 20)),
                        ),
                      ),
                      const Spacer(),
                      const OrinIcon(OrinIcons.search, size: 19),
                      const SizedBox(width: OrinSpace.x4),
                      const OrinIcon(OrinIcons.more, size: 19),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    OrinSpace.x4,
                    0,
                    OrinSpace.x4,
                    OrinSpace.x4,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          ChannelDot(
                            name: info?.name ?? widget.name,
                            thumbnail: info?.avatar ?? '',
                            size: 68,
                          ),
                          const SizedBox(width: OrinSpace.x4),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  info?.name ?? widget.name,
                                  style: OrinType.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  [
                                    if ((info?.handle ?? '').isNotEmpty)
                                      info!.handle,
                                    if ((info?.subscriberText ?? '').isNotEmpty)
                                      info!.subscriberText,
                                  ].join('  ·  '),
                                  style: OrinType.caption,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if ((info?.description ?? '').isNotEmpty) ...[
                        const SizedBox(height: OrinSpace.x3),
                        Text(
                          info!.description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: OrinType.caption.copyWith(height: 1.45),
                        ),
                      ],
                      const SizedBox(height: OrinSpace.x4),
                      Row(
                        children: [
                          GestureDetector(
                            onTap: () {
                              Session.library.toggleSubscription(
                                Subscription(
                                  channelId: widget.channelId,
                                  name: info?.name ?? widget.name,
                                  avatar: info?.avatar ?? '',
                                ),
                              );
                              setState(() {});
                            },
                            child: AnimatedContainer(
                              duration: OrinMotion.fast,
                              curve: OrinMotion.out,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(
                                  OrinRadius.pill,
                                ),
                                gradient:
                                    subscribed ? null : OrinColor.brandGradient,
                                color: subscribed ? OrinColor.fillMid : null,
                                border: Border.all(
                                  color: subscribed
                                      ? OrinColor.glassEdge
                                      : Colors.transparent,
                                ),
                              ),
                              child: Text(
                                subscribed ? 'Subscribed' : 'Subscribe',
                                style: OrinType.caption.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: subscribed
                                      ? OrinColor.ink2
                                      : OrinColor.onBrand,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: OrinSpace.x2),
                          // The bell is real: it switches new-upload alerts
                          // for this channel, which is the per-channel half of
                          // the notification setting.
                          _AlertBell(
                            enabled: subscribed,
                            on: Session.library.subscriptionFor(
                                  widget.channelId,
                                )?.alerts ??
                                true,
                            onToggle: (v) {
                              Session.library.setChannelAlerts(
                                widget.channelId,
                                v,
                              );
                              setState(() {});
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (_tabs.isNotEmpty)
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 40,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: OrinSpace.x4,
                      ),
                      itemCount: _tabs.length,
                      separatorBuilder: (_, __) =>
                          const SizedBox(width: OrinSpace.x4),
                      itemBuilder: (context, i) {
                        final on = i == _tab;
                        return GestureDetector(
                          onTap: () => _selectTab(i),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                _tabs[i].title,
                                style: OrinType.caption.copyWith(
                                  fontSize: 13,
                                  fontWeight:
                                      on ? FontWeight.w700 : FontWeight.w500,
                                  color: on ? OrinColor.ink : OrinColor.ink3,
                                ),
                              ),
                              const SizedBox(height: 4),
                              AnimatedContainer(
                                duration: OrinMotion.fast,
                                height: 2,
                                width: on ? 22 : 0,
                                decoration: BoxDecoration(
                                  gradient: OrinColor.brandGradient,
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              if (_error != null)
                SliverToBoxAdapter(
                  child: ErrorState(
                    message: 'Cannot load this channel',
                    detail: _error,
                    onRetry: _load,
                  ),
                )
              else if (_loading)
                const SliverSkeletonList(count: 4)
              else if (_videos.isEmpty)
                const SliverToBoxAdapter(
                  child: EmptyState(
                    icon: OrinIcons.info,
                    title: 'Nothing in this tab',
                    body: 'YouTube answered this tab with no items. Shorts and '
                        'Posts are the usual suspects.',
                  ),
                )
              else
                VideoGrid(
                  videos: _videos,
                  onTap: _open,
                  padding: const EdgeInsets.fromLTRB(
                    OrinSpace.x4,
                    OrinSpace.x4,
                    OrinSpace.x4,
                    0,
                  ),
                ),
              if (_loadingMore) const SliverSkeletonList(count: 2),
              const SliverToBoxAdapter(child: SizedBox(height: 60)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The per-channel notification bell.
///
/// Disabled (and honest about it) until the channel is subscribed: an alert for
/// a channel you do not follow has nothing to alert you about.
class _AlertBell extends StatelessWidget {
  const _AlertBell({
    required this.enabled,
    required this.on,
    required this.onToggle,
  });

  final bool enabled;
  final bool on;
  final ValueChanged<bool> onToggle;

  @override
  Widget build(BuildContext context) {
    final lit = enabled && on;
    return Tooltip(
      message: !enabled
          ? 'Subscribe to get alerts for this channel'
          : (lit ? 'New uploads: on' : 'New uploads: off'),
      child: GestureDetector(
        onTap: enabled ? () => onToggle(!on) : null,
        behavior: HitTestBehavior.opaque,
        child: OrinGlass(
          tier: OrinGlassTier.sm,
          radius: OrinRadius.pill,
          sweep: false,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              OrinIcon(
                OrinIcons.bell,
                size: 14,
                color: lit
                    ? OrinColor.brand1
                    : (enabled ? OrinColor.ink3 : OrinColor.ink3.withValues(alpha: .4)),
              ),
              const SizedBox(width: 6),
              Text(
                lit ? 'Alerts on' : 'Notify',
                style: OrinType.caption.copyWith(
                  color: lit ? OrinColor.brand1 : OrinColor.ink2,
                  fontWeight: lit ? FontWeight.w700 : null,
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
