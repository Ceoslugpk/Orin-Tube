import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:media_kit_video/media_kit_video.dart' as mk;

import '../../data/models.dart';
import '../../data/player_engine.dart';
import '../../data/library.dart' show Library;
import '../../data/session.dart';
import '../../data/sponsor_skip.dart';
import '../../design/media_widgets.dart';
import '../../design/skeleton.dart';
import '../../design/orin_glass.dart';
import '../../design/orin_icon.dart';
import '../../design/orin_icons.dart';
import '../../design/tokens.dart';
import '../channel/channel_page.dart';
import '../watch/watch_page.dart';

/// Which section the Library should show, for the rail's own History, Downloads
/// and Saved rows.
///
/// A value notifier rather than a constructor argument: the Library is a tab in
/// an IndexedStack, mounted once and kept alive, so there is no constructor call
/// to pass a section to on the second visit.
final ValueNotifier<int?> librarySectionRequest = ValueNotifier<int?>(null);

/// The section that is actually on screen, so the rail can tick the right row.
final ValueNotifier<int?> librarySectionShown = ValueNotifier<int?>(null);

/// Library: everything that lives on this device — subscriptions, history and
/// offline downloads. No account, no sync server, no cloud.
class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  int _tab = 0;
  static const _tabs = ['Subscriptions', 'History', 'Saved', 'Downloads'];

  @override
  void initState() {
    super.initState();
    Session.library.addListener(_refresh);
    Session.queue.addListener(_refresh);
    librarySectionRequest.addListener(_applySectionRequest);
    librarySectionShown.value = _tab;
  }

  /// A row outside the page asked for a section. Take it, clear the request, and
  /// publish what is now on screen.
  void _applySectionRequest() {
    final wanted = librarySectionRequest.value;
    if (wanted == null) return;
    librarySectionRequest.value = null;
    if (!mounted) return;
    setState(() => _tab = wanted);
    librarySectionShown.value = wanted;
  }

  @override
  void dispose() {
    Session.library.removeListener(_refresh);
    Session.queue.removeListener(_refresh);
    librarySectionRequest.removeListener(_applySectionRequest);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final lib = Session.library;

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              OrinSpace.x4,
              OrinSpace.x3,
              OrinSpace.x4,
              OrinSpace.x2,
            ),
            child:
                Text('Library', style: OrinType.display.copyWith(fontSize: 30)),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              OrinSpace.x4,
              OrinSpace.x2,
              OrinSpace.x4,
              OrinSpace.x3,
            ),
            // four labels do not fit 360 dp, so the rail scrolls rather than
            // squeezing the type down to something unreadable
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var i = 0; i < _tabs.length; i++) ...[
                    _SegmentedTab(
                      label: _tabs[i],
                      on: _tab == i,
                      onTap: () => setState(() => _tab = i),
                    ),
                    if (i != _tabs.length - 1)
                      const SizedBox(width: OrinSpace.x2),
                  ],
                ],
              ),
            ),
          ),
        ),
        if (_tab == 0)
          _subs(lib)
        else if (_tab == 1)
          _history(lib)
        else if (_tab == 2)
          _saved(lib)
        else
          _downloads(lib),
        const SliverToBoxAdapter(child: SizedBox(height: 120)),
      ],
    );
  }

  // ───────────────────────────────────────────────────────── subscriptions ──

  Widget _subs(Library lib) {
    if (lib.subscriptions.isEmpty) {
      return const SliverToBoxAdapter(
        child: EmptyState(
          icon: OrinIcons.subs,
          title: 'No subscriptions yet',
          body: 'Subscriptions are stored on this device only. Open a channel '
              'and tap Subscribe — the app then fetches that channel\'s RSS feed '
              'to build your Home feed.',
        ),
      );
    }
    return SliverList.separated(
      itemCount: lib.subscriptions.length,
      separatorBuilder: (_, __) => const SizedBox(height: 2),
      itemBuilder: (context, i) {
        final Subscription s = lib.subscriptions[i];
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: OrinSpace.x4),
          leading: ChannelDot(name: s.name, thumbnail: s.avatar, size: 40),
          title: Text(s.name, style: OrinType.body.copyWith(fontSize: 14)),
          subtitle: Text(
            s.subscribedAt == null
                ? 'Subscribed'
                : 'Since ${s.subscribedAt!.year}-${s.subscribedAt!.month.toString().padLeft(2, '0')}',
            style: OrinType.caption.copyWith(fontSize: 11),
          ),
          trailing: GestureDetector(
            onTap: () => lib.unsubscribe(s.channelId),
            child: OrinIcon(
              OrinIcons.trash,
              size: 17,
              color: OrinColor.ink3,
            ),
          ),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => ChannelPage(channelId: s.channelId, name: s.name),
            ),
          ),
        );
      },
    );
  }

  // ─────────────────────────────────────────────────────────────── history ──

  Widget _history(Library lib) {
    final List<HistoryEntry> items = lib.history;
    if (items.isEmpty) {
      return const SliverToBoxAdapter(
        child: EmptyState(
          icon: OrinIcons.history,
          title: 'No watch history',
          body: 'History powers Continue watching and the recommendations on '
              'Home. It never leaves this device.',
        ),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: OrinSpace.x4),
      sliver: SliverList.separated(
        itemCount: items.length + 1,
        separatorBuilder: (_, __) => const SizedBox(height: OrinSpace.x4),
        itemBuilder: (context, i) {
          if (i == items.length) {
            return TextButton(
              onPressed: lib.clearHistory,
              child: Text(
                'Clear watch history',
                style: OrinType.caption.copyWith(color: OrinColor.danger),
              ),
            );
          }
          final e = items[i];
          final v = Video.fromHistory(e);
          return VideoCard(
            video: v,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => WatchPage(videoId: e.videoId, initial: v),
              ),
            ),
            onMenu: () => lib.removeFromHistory(e.videoId),
          );
        },
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────── saved ──

  Widget _saved(Library lib) {
    final items = lib.saved;
    if (items.isEmpty) {
      return const SliverToBoxAdapter(
        child: EmptyState(
          icon: OrinIcons.bookmark,
          title: 'Nothing saved',
          body:
              'Tap Save on a video to keep it here. A save is a reference, not '
              'a copy — use Download when you want the bytes offline.',
        ),
      );
    }
    return SliverList.separated(
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 2),
      itemBuilder: (context, i) {
        final v = items[i];
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: OrinSpace.x4),
          leading: SizedBox(
            width: 72,
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: v.thumbnail.isEmpty
                    ? ColoredBox(color: OrinColor.bg2)
                    : Image.network(
                        v.thumbnail,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) =>
                            ColoredBox(color: OrinColor.bg2),
                      ),
              ),
            ),
          ),
          title: Text(
            v.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: OrinType.body.copyWith(fontSize: 13.5),
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              [
                if (v.channel.isNotEmpty) v.channel,
                if (v.durationText.isNotEmpty) v.durationText,
              ].join('  ·  '),
              style: OrinType.caption.copyWith(fontSize: 11),
            ),
          ),
          trailing: GestureDetector(
            onTap: () => lib.removeSaved(v.videoId),
            child: OrinIcon(
              OrinIcons.trash,
              size: 17,
              color: OrinColor.ink3,
            ),
          ),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => WatchPage(
                videoId: v.videoId,
                initial: Video(
                  id: v.videoId,
                  title: v.title,
                  channel: v.channel,
                  views: '',
                  when: '',
                  duration: v.durationText,
                  h1: .62,
                  h2: .38,
                  thumbnail: v.thumbnail,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  // ───────────────────────────────────────────────────────────── downloads ──

  Widget _downloads(Library lib) {
    final List<DownloadEntry> items = lib.downloads;
    if (items.isEmpty) {
      return const SliverToBoxAdapter(
        child: EmptyState(
          icon: OrinIcons.download,
          title: 'Nothing downloaded',
          body: 'Orin stores the video track and the audio track as two files, '
              'side by side, and plays them in sync. No muxing, no FFmpeg, no '
              're-encode — the file is exactly what YouTube served.',
        ),
      );
    }
    final queue = Session.queue;
    final active = queue.activeId;
    final pending = items.where((d) => !d.isDone && d.state != 'failed').length;
    final failed = items.where((d) => d.state == 'failed').length;

    return SliverMainAxisGroup(
      slivers: [
        if (pending > 0 || failed > 0)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                OrinSpace.x4,
                OrinSpace.x2,
                OrinSpace.x4,
                OrinSpace.x3,
              ),
              child: OrinGlass(
                tier: OrinGlassTier.sm,
                radius: OrinRadius.md,
                sweep: false,
                padding: const EdgeInsets.symmetric(
                  horizontal: OrinSpace.x3,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    OrinIcon(
                      queue.isPaused ? OrinIcons.pause : OrinIcons.download,
                      size: 15,
                      color: OrinColor.brand1,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        queue.isPaused
                            ? 'Queue paused · $pending waiting'
                            : active != null
                                ? 'Downloading · $pending left'
                                : '$pending queued',
                        style: OrinType.caption.copyWith(fontSize: 11),
                      ),
                    ),
                    if (failed > 0)
                      _QueueButton(
                        label: 'Retry $failed',
                        onTap: queue.retryFailed,
                      ),
                    const SizedBox(width: 6),
                    _QueueButton(
                      label: queue.isPaused ? 'Resume' : 'Pause',
                      onTap: queue.isPaused ? queue.resume : queue.pause,
                    ),
                  ],
                ),
              ),
            ),
          ),
        SliverList.separated(
          itemCount: items.length,
          separatorBuilder: (_, __) => const SizedBox(height: 2),
          itemBuilder: (context, i) {
            final d = items[i];
            final exists =
                d.videoPath.isNotEmpty && File(d.videoPath).existsSync();
            return ListTile(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: OrinSpace.x4),
              leading: SizedBox(
                width: 64,
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: _DownloadThumb(entry: d),
                  ),
                ),
              ),
              title: Text(
                d.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: OrinType.body.copyWith(fontSize: 13.5),
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: d.isDone
                    ? Text(
                        exists
                            ? 'Ready offline · ${d.container}'
                            : 'File missing',
                        style: OrinType.caption.copyWith(
                          fontSize: 11,
                          color: exists ? OrinColor.brand1 : OrinColor.danger,
                        ),
                      )
                    : ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          value: d.progress == 0 ? null : d.progress,
                          minHeight: 2.5,
                          backgroundColor: OrinColor.fillMid,
                          valueColor: AlwaysStoppedAnimation(OrinColor.brand1),
                        ),
                      ),
              ),
              trailing: GestureDetector(
                // cancelling through the queue also stops an in-flight transfer and
                // removes the .part file, which a plain removeDownload would leak
                onTap: () => Session.queue.cancel(d.videoId),
                child: OrinIcon(
                  OrinIcons.trash,
                  size: 17,
                  color: OrinColor.ink3,
                ),
              ),
              onTap: exists
                  ? () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => OfflinePlayerPage(entry: d),
                        ),
                      )
                  : null,
            );
          },
        ),
      ],
    );
  }
}

class _SegmentedTab extends StatelessWidget {
  const _SegmentedTab({
    required this.label,
    required this.on,
    required this.onTap,
  });

  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: OrinMotion.fast,
        curve: OrinMotion.out,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(OrinRadius.pill),
          gradient: on ? OrinColor.brandGradient : null,
          color: on ? null : OrinColor.fillSoft,
          border: Border.all(
            color: on ? Colors.transparent : OrinColor.glassEdge,
          ),
        ),
        child: Text(
          label,
          style: OrinType.caption.copyWith(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: on ? OrinColor.onBrand : OrinColor.ink2,
          ),
        ),
      ),
    );
  }
}

/// Plays a downloaded pair straight off disk — same engine as streaming, which
/// is the point: the files are normal webm/mp4 tracks.
class OfflinePlayerPage extends StatefulWidget {
  const OfflinePlayerPage({super.key, required this.entry});

  final DownloadEntry entry;

  @override
  State<OfflinePlayerPage> createState() => _OfflinePlayerPageState();
}

class _OfflinePlayerPageState extends State<OfflinePlayerPage> {
  final _engine = PlayerEngine();
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _engine.addListener(_onEngine);
    _open();
  }

  Future<void> _open() async {
    final video = core.StreamFormat(
      itag: 0,
      url: widget.entry.videoPath,
      mimeType: 'video/webm',
      isVideo: true,
    );
    final audio = core.StreamFormat(
      itag: 0,
      url: widget.entry.audioPath,
      mimeType: 'audio/webm',
      isAudio: true,
    );
    final info = core.StreamInfo(
      videoId: widget.entry.videoId,
      title: widget.entry.title,
      author: widget.entry.channel,
      channelId: '',
      durationSeconds: 0,
      viewCount: 0,
      uploadDate: '',
      description: '',
      thumbnails: const [],
      videoStreams: [video],
      audioStreams: [audio],
      captions: const [],
      chapters: [
        for (final c in widget.entry.chapters)
          core.Chapter(title: c.title, startSeconds: c.startSeconds),
      ],
      relatedVideoIds: const [],
      isLive: false,
      clientUsed: 'local',
      serverAbrUrl: null,
      hlsUrl: null,
    );
    // The ranges were saved with the download, so a sponsor skip works with no
    // network at all — which is the only time this player is used.
    final settings = Session.library.settings;
    _engine.skipMode = settings.skipSponsor
        ? sponsorSkipModeFromId(settings.sponsorSkipMode)
        : SponsorSkipMode.off;
    await _engine.open(
      info,
      videoFormat: video,
      audioFormat: audio,
      segments: [
        for (final s in widget.entry.sponsors)
          core.SponsorSegment(
            uuid: s.uuid,
            videoId: widget.entry.videoId,
            category: s.category,
            startSeconds: s.startSeconds,
            endSeconds: s.endSeconds,
            votes: 0,
            locked: false,
            actionType: 'skip',
          ),
      ],
    );
    if (mounted) setState(() => _ready = true);
  }

  void _onEngine() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _engine.removeListener(_onEngine);
    _engine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _engine.controller;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        leading: GestureDetector(
          onTap: () => Navigator.of(context).maybePop(),
          child: const Center(child: OrinIcon(OrinIcons.back, size: 20)),
        ),
        title: Text(
          widget.entry.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: OrinType.body.copyWith(fontSize: 14),
        ),
      ),
      extendBodyBehindAppBar: true,
      body: Center(
        child: controller == null || !_ready
            // The offline player is a video: an empty 16:9 block is the honest
            // placeholder, and it does not jump when the first frame lands.
            ? const SkeletonGroup(
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: SkeletonBox(radius: 0),
                ),
              )
            : AspectRatio(
                aspectRatio: 16 / 9,
                child: mk.Video(controller: controller, controls: null),
              ),
      ),
      floatingActionButton: controller == null
          ? null
          : FloatingActionButton(
              backgroundColor: OrinColor.brand1,
              onPressed: _engine.toggle,
              child: OrinIcon(
                _engine.isPlaying ? OrinIcons.pause : OrinIcons.play,
                size: 22,
                color: OrinColor.onBrand,
              ),
            ),
    );
  }
}

/// Shared with the shell's glass tab bar so the offline page and the rest of
/// the app use the same surface treatment.
class OrinGlassBar extends StatelessWidget {
  const OrinGlassBar({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => OrinGlass(
        tier: OrinGlassTier.lg,
        radius: OrinRadius.pill,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: child,
      );
}

/// Small pill used by the queue bar and per-row actions.
class _QueueButton extends StatelessWidget {
  const _QueueButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: OrinColor.fillMid,
            borderRadius: BorderRadius.circular(OrinRadius.pill),
            border: Border.all(color: OrinColor.glassEdge),
          ),
          child: Text(
            label,
            style: OrinType.caption.copyWith(fontSize: 10.5),
          ),
        ),
      );
}

/// A download's picture: the file on disk when there is one, the remote URL
/// otherwise.
///
/// A downloaded video is meant to play with the radio off, and the library list
/// is mostly thumbnails — a row that fetches its own picture is not offline. The
/// remote URL stays as the fallback because entries queued by an older build
/// have no local copy.
class _DownloadThumb extends StatelessWidget {
  const _DownloadThumb({required this.entry});

  final DownloadEntry entry;

  @override
  Widget build(BuildContext context) {
    final local = entry.thumbnailPath;
    if (local.isNotEmpty && File(local).existsSync()) {
      return Image.file(
        File(local),
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => ColoredBox(color: OrinColor.bg2),
      );
    }
    if (entry.thumbnail.isEmpty) return ColoredBox(color: OrinColor.bg2);
    return Image.network(
      entry.thumbnail,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => ColoredBox(color: OrinColor.bg2),
    );
  }
}
