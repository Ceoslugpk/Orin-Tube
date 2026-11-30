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

/// A real playlist page — `browse VL…`. Mixes (`RD…`) are *not* viewable through
/// this endpoint (YouTube answers "This playlist type is unviewable"), so this
/// screen is offered only for saved playlists.
class PlaylistPage extends StatefulWidget {
  const PlaylistPage({super.key, required this.playlistId, this.title = ''});

  final String playlistId;
  final String title;

  @override
  State<PlaylistPage> createState() => _PlaylistPageState();
}

class _PlaylistPageState extends State<PlaylistPage> {
  core.PlaylistInfo? _info;
  List<Video> _videos = const [];
  String? _nextPage;
  bool _loading = true;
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
      final info = await Session.api.raw.playlist(widget.playlistId);
      if (!mounted) return;
      setState(() {
        _info = info;
        _videos = Video.fromItems(info.videos);
        _nextPage = info.nextPage;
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

  int get _queuedCount => _videos
      .where(
        (v) => Session.library.downloads.any(
          (d) => d.videoId == v.id && d.state == 'queued',
        ),
      )
      .length;

  /// Queues the whole playlist. The queue transfers one at a time, so this
  /// returns immediately and the Library tab shows progress.
  void _downloadAll() {
    final added = Session.queue.addAll(_videos);
    ScaffoldMessenger.maybeOf(context)
      ?..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          backgroundColor: OrinColor.bg2,
          behavior: SnackBarBehavior.floating,
          content: Text(
            added == 0
                ? 'Everything here is already queued or downloaded'
                : 'Queued $added video${added == 1 ? '' : 's'} — see Library → Downloads',
            style: OrinType.caption.copyWith(color: OrinColor.ink),
          ),
        ),
      );
    setState(() {});
  }

  Future<void> _loadMore() async {
    final token = _nextPage;
    if (token == null) return;
    try {
      final info = await Session.api.raw.playlist(
        widget.playlistId,
        continuation: token,
      );
      if (!mounted) return;
      setState(() {
        _videos = [..._videos, ...Video.fromItems(info.videos)];
        _nextPage = info.nextPage;
      });
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    return Scaffold(
      backgroundColor: OrinColor.bg0,
      body: SafeArea(
        child: NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (n.metrics.extentAfter < 800) _loadMore();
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
                      const OrinIcon(OrinIcons.share, size: 18),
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
                    OrinSpace.x5,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 132,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(OrinRadius.md),
                          child: AspectRatio(
                            aspectRatio: 16 / 9,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: OrinColor.brandGradient,
                                  ),
                                ),
                                if ((info?.thumbnail ?? '').isNotEmpty)
                                  Image.network(
                                    info!.thumbnail,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) =>
                                        const SizedBox.shrink(),
                                  ),
                                Center(
                                  child: OrinGlass(
                                    tier: OrinGlassTier.md,
                                    radius: OrinRadius.pill,
                                    padding: const EdgeInsets.all(10),
                                    child: OrinIcon(
                                      OrinIcons.play,
                                      size: 16,
                                      color: OrinColor.ink,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: OrinSpace.x4),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              info?.title ?? widget.title,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: OrinType.title.copyWith(fontSize: 17),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              [
                                if ((info?.author ?? '').isNotEmpty)
                                  info!.author,
                                if ((info?.videoCountText ?? '').isNotEmpty)
                                  info!.videoCountText,
                                if ((info?.viewCountText ?? '').isNotEmpty)
                                  info!.viewCountText,
                              ].join('  ·  '),
                              style: OrinType.caption.copyWith(fontSize: 11.5),
                            ),
                            const SizedBox(height: OrinSpace.x3),
                            Wrap(
                              spacing: OrinSpace.x2,
                              runSpacing: OrinSpace.x2,
                              children: [
                                _Action(
                                  icon: OrinIcons.play,
                                  label: 'Play',
                                  primary: true,
                                  onTap: _videos.isEmpty
                                      ? null
                                      : () => Navigator.of(context).push(
                                            MaterialPageRoute(
                                              builder: (_) => WatchPage(
                                                videoId: _videos.first.id,
                                                initial: _videos.first,
                                              ),
                                            ),
                                          ),
                                ),
                                _Action(
                                  icon: OrinIcons.download,
                                  label: _queuedCount == 0
                                      ? 'Download all'
                                      : '$_queuedCount queued',
                                  onTap: _downloadAll,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_error != null)
                SliverToBoxAdapter(
                  child: ErrorState(
                    message: 'Cannot load this playlist',
                    detail: _error,
                    onRetry: _load,
                  ),
                )
              else if (_loading)
                const SliverSkeletonList(count: 5)
              else
                VideoGrid(
                  videos: _videos,
                  onTap: (v) => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => WatchPage(videoId: v.id, initial: v),
                    ),
                  ),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 80)),
            ],
          ),
        ),
      ),
    );
  }
}

/// A pill action in the playlist header.
class _Action extends StatelessWidget {
  const _Action({
    required this.icon,
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  final String icon;
  final String label;
  final VoidCallback? onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return GestureDetector(
      onTap: onTap,
      child: Opacity(
        opacity: enabled ? 1 : .45,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            gradient: primary ? OrinColor.brandGradient : null,
            color: primary ? null : OrinColor.fillMid,
            borderRadius: BorderRadius.circular(OrinRadius.pill),
            border: Border.all(
              color: primary ? Colors.transparent : OrinColor.glassEdge,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              OrinIcon(
                icon,
                size: 14,
                color: primary ? OrinColor.onBrand : OrinColor.ink,
              ),
              const SizedBox(width: 6),
              // the header column can be narrow on a 360 dp phone, so the label
              // ellipsises instead of pushing the pill past its parent
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: OrinType.caption.copyWith(
                    fontSize: 11.5,
                    fontWeight: primary ? FontWeight.w700 : FontWeight.w600,
                    color: primary ? OrinColor.onBrand : OrinColor.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
