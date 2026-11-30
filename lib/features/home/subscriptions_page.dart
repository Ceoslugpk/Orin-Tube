import 'package:material_ui/material_ui.dart';

import '../../data/feed_filters.dart';
import '../../data/models.dart';
import '../../data/playback_queue.dart';
import '../../app/header_bar.dart';
import '../../data/session.dart';
import '../../design/media_widgets.dart';
import '../../design/skeleton.dart';
import '../../design/orin_icons.dart';
import '../../design/tokens.dart';
import '../../design/orin_overlays.dart';
import '../watch/watch_page.dart';
import '../settings/groups_page.dart';
import 'feed_filter_sheet.dart';

/// Subscriptions tab: newest uploads across the channels saved on this device.
///
/// Built from per-channel RSS feeds because that is the only surface YouTube
/// exposes with absolute timestamps — see docs/CONTENT_PIPELINE.md §5.
class SubscriptionsPage extends StatefulWidget {
  const SubscriptionsPage({super.key, this.embedded = false});

  /// True when this is one section of the Library rather than a page of its own.
  ///
  /// Embedded it draws no header — the Library's header already says where you
  /// are — and it does not try to be the whole screen with a trailing 120 dp of
  /// breathing room, which exists to clear the phone tab bar.
  final bool embedded;

  @override
  State<SubscriptionsPage> createState() => _SubscriptionsPageState();
}

class _SubscriptionsPageState extends State<SubscriptionsPage> {
  List<Video> _videos = const [];
  String? _error;
  bool _loading = true;

  /// null = every group ("All"). Groups are views over the same subscription
  /// list, so switching one never refetches anything.
  String? _groupId;

  List<Video> get _visible {
    final filters = FeedFilters.from(Session.library.settings);
    final shown = filters.apply(
      _videos,
      watchedIds: {for (final h in Session.library.history) h.videoId},
    );
    final id = _groupId;
    if (id == null) return shown;
    final group = Session.library.groups.where((g) => g.id == id).firstOrNull;
    if (group == null) return shown;
    // Match on channel id when the feed carries it, and fall back to the
    // channel name — RSS entries do not always include the id.
    final names = {
      for (final s in Session.library.subscriptions)
        if (group.contains(s.channelId)) s.name,
    };
    return shown
        .where(
          (v) =>
              group.contains(v.channelId) ||
              (v.channelId.isEmpty && names.contains(v.channel)),
        )
        .toList();
  }

  @override
  void initState() {
    super.initState();
    _load();
    Session.library.addListener(_onLibrary);
  }

  @override
  void dispose() {
    Session.library.removeListener(_onLibrary);
    super.dispose();
  }

  void _onLibrary() {
    if (mounted) _load();
  }

  Future<List<Video>> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final feed = await Session.api.subscriptionVideos(
        Session.library.subscriptions,
      );
      if (mounted) {
        setState(() {
          _videos = feed;
          _loading = false;
        });
      }
      return feed;
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '$e';
          _loading = false;
        });
      }
      return const [];
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: () async {
        await _load();
      },
      color: OrinColor.brand1,
      backgroundColor: OrinColor.bg1,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (!widget.embedded)
            SliverToBoxAdapter(
              // Shared header, so landing here from the player does not change
              // the type size, the search field or which buttons exist.
              child: OrinHeaderBar(
                title: 'Subscriptions',
                subtitle: Session.library.subscriptions.isEmpty
                    ? null
                    : '${Session.library.subscriptions.length} channels',
                showFilters: true,
                actions: const [],
              ),
            ),
          if (Session.library.groups.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  OrinSpace.x4,
                  0,
                  OrinSpace.x4,
                  OrinSpace.x2,
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _groupChip('All', _groupId == null, () {
                        setState(() => _groupId = null);
                      }),
                      for (final g in Session.library.groups)
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: _groupChip(
                            g.name,
                            _groupId == g.id,
                            () => setState(() => _groupId = g.id),
                            onLongPress: () => _editGroups(context),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: _groupChip(
                          'Edit',
                          false,
                          () => _editGroups(context),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: _groupChip(
                          'Filter',
                          FeedFilters.from(Session.library.settings).isActive,
                          () async {
                            await showFeedFilterSheet(context);
                            if (mounted) setState(() {});
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (_loading)
            const SliverSkeletonGrid(count: 8)
          else if (_error != null)
            SliverToBoxAdapter(
              child: ErrorState(
                message: 'Cannot load your feed',
                detail: _error,
                onRetry: _load,
              ),
            )
          else if (Session.library.subscriptions.isEmpty)
            const SliverToBoxAdapter(
              child: EmptyState(
                icon: OrinIcons.subs,
                title: 'Nothing subscribed yet',
                body: 'Open any channel and tap Subscribe. Orin keeps the list '
                    'on this device and reads each channel\'s feed directly — no '
                    'account, no server, no telemetry.',
              ),
            )
          else if (_visible.isEmpty)
            const SliverToBoxAdapter(
              child: EmptyState(
                icon: OrinIcons.info,
                title: 'No recent uploads',
                body:
                    'Your channels have not posted lately, or their feeds were '
                    'unreachable. Pull down to refresh.',
              ),
            )
          else
            VideoGrid(
              videos: _visible,
              onTap: (v) => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => WatchPage(videoId: v.id, initial: v),
                ),
              ),
              onQueue: (v) {
                final next = queueVideo(v);
                showOrinToast(
                  context,
                  next ? 'Playing next: ${v.title}' : 'Added to queue',
                  asset: OrinIcons.queue,
                );
              },
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 120)),
        ],
      ),
    );
  }

  Future<void> _editGroups(BuildContext context) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const GroupsPage()),
    );
    if (mounted) setState(() {});
  }

  Widget _groupChip(
    String label,
    bool selected,
    VoidCallback onTap, {
    VoidCallback? onLongPress,
  }) =>
      GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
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
