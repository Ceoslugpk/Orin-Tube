import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:media_kit_video/media_kit_video.dart' as mk;

import '../../data/models.dart';
import '../../data/player_engine.dart';
import '../../data/library.dart' show Library;
import '../../app/header_bar.dart';
import '../../data/session.dart';
import '../../data/sponsor_skip.dart';
import '../../design/media_widgets.dart';
import '../../design/skeleton.dart';
import '../../design/orin_glass.dart';
import '../../design/orin_icon.dart';
import '../../design/orin_overlays.dart';
import '../../design/orin_icons.dart';
import '../../design/tokens.dart';
import '../home/subscriptions_page.dart';
import '../watch/player_gestures.dart';
import '../watch/watch_page.dart';

/// Library: everything that lives on this device — subscriptions, history and
/// offline downloads. No account, no sync server, no cloud.
class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key, this.initialTab = 0});

  /// 0 subscriptions · 1 history · 2 saved · 3 downloads. Exists so a control
  /// elsewhere (the player's Download pill, "already saved" toasts) can open the
  /// page on the tab that answers the question it was asked.
  final int initialTab;

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  /// The four things that live on this device, in one screen.
  ///
  /// Subscriptions used to be its own page in the nav rail and History / Saved /
  /// Downloads were this page's tabs — two screens for one idea, and the
  /// subscriptions one was reachable from a tab that looked identical to the one
  /// next to it. They are one screen now: a rail down the left on a desktop, a
  /// strip of chips on a phone, and the same four sections behind both.
  late int _tab = widget.initialTab.clamp(0, 3);

  static const _sections = <({
    String label,
    String hint,
    String icon,
  })>[
    (
      label: 'Subscriptions',
      hint: 'Channels and their uploads',
      icon: OrinIcons.subs,
    ),
    (label: 'History', hint: 'What you watched', icon: OrinIcons.history),
    (label: 'Saved', hint: 'Watch later', icon: OrinIcons.bookmark),
    (label: 'Downloads', hint: 'Offline', icon: OrinIcons.download),
  ];

  /// Wide enough for the section rail; below it the header becomes chips.
  static const _wideBreakpoint = 900.0;

  @override
  void initState() {
    super.initState();
    Session.library.addListener(_refresh);
    Session.queue.addListener(_refresh);
  }

  @override
  void dispose() {
    Session.library.removeListener(_refresh);
    Session.queue.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final lib = Session.library;
    final wide = MediaQuery.sizeOf(context).width >= _wideBreakpoint;

    // The content of the chosen section. Subscriptions is a whole page of its
    // own (RSS feeds, groups, filters) and is embedded without its header; the
    // other three are slivers of one scroll view.
    final Widget body = _tab == 0
        ? const SubscriptionsSection()
        : CustomScrollView(
            slivers: [
              if (_tab == 1)
                _history(lib, wide)
              else if (_tab == 2)
                _saved(lib, wide)
              else
                _downloads(lib, wide),
              const SliverToBoxAdapter(child: SizedBox(height: 120)),
            ],
          );

    return Column(
      children: [
        OrinHeaderBar(
          title: 'Library',
          subtitle: Session.library.subscriptions.isEmpty
              ? null
              : '${Session.library.subscriptions.length} channels · '
                  '${Session.library.history.length} watched',
          showFilters: false,
        ),
        if (!wide) _sectionStrip(),
        Expanded(
          child: wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _sectionRail(lib),
                    VerticalDivider(
                      width: 1,
                      thickness: 1,
                      color: OrinColor.glassEdge,
                    ),
                    Expanded(child: body),
                  ],
                )
              : body,
        ),
      ],
    );
  }

  /// The phone shape: the same four sections as chips.
  Widget _sectionStrip() => Padding(
        padding: const EdgeInsets.fromLTRB(
          OrinSpace.x4,
          OrinSpace.x2,
          OrinSpace.x4,
          OrinSpace.x3,
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var i = 0; i < _sections.length; i++) ...[
                _SegmentedTab(
                  label: _sections[i].label,
                  on: _tab == i,
                  onTap: () => setState(() => _tab = i),
                ),
                if (i != _sections.length - 1)
                  const SizedBox(width: OrinSpace.x2),
              ],
            ],
          ),
        ),
      );

  /// The desktop shape: a rail of the same four, with a count on each.
  ///
  /// A rail rather than more chips because this is a *page with sections*, and a
  /// desktop window has the height to say so — the chips below 900 dp are the
  /// same list folded into a strip, not a second design.
  Widget _sectionRail(Library lib) {
    return SizedBox(
      width: 236,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          OrinSpace.x3,
          OrinSpace.x2,
          OrinSpace.x3,
          OrinSpace.x6,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < _sections.length; i++)
              _RailRow(
                icon: _sections[i].icon,
                label: _sections[i].label,
                hint: _sections[i].hint,
                trailing: switch (i) {
                  0 => '${lib.subscriptions.length}',
                  1 => '${lib.history.length}',
                  2 => '${lib.saved.length}',
                  _ => '${lib.downloads.length}',
                },
                on: _tab == i,
                onTap: () => setState(() => _tab = i),
              ),
          ],
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────── history ──

  /// History, two ways round.
  ///
  /// The list version is right on a phone — one column, one thumbnail per row —
  /// and wrong on a desktop, where it left two thirds of the window empty and
  /// turned a wall of watched videos into a stack of postage stamps. Wide windows
  /// get the same card grid as Search and Home, with the same card menu, so
  /// "remove this from history" is where "remove this from Saved" is.
  Widget _history(Library lib, bool wide) {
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
    final videos = [for (final e in items) Video.fromHistory(e)];
    if (wide) {
      return SliverMainAxisGroup(
        slivers: [
          _SectionHeader(
            title: 'Watch history',
            note: '${items.length} video${items.length == 1 ? '' : 's'} · '
                'this device only',
            action: _ClearAction(
              label: 'Clear history',
              onTap: lib.clearHistory,
            ),
          ),
          VideoGrid(
            videos: videos,
            onTap: (v) => _openVideo(v),
            onMenu: (v) => lib.removeFromHistory(v.id),
          ),
        ],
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
          final v = videos[i];
          return VideoCard(
            video: v,
            onTap: () => _openVideo(v),
            onMenu: () => lib.removeFromHistory(v.id),
          );
        },
      ),
    );
  }

  void _openVideo(Video v) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => WatchPage(videoId: v.id, initial: v),
      ),
    );
  }

  // ───────────────────────────────────────────────────────────────── saved ──

  Widget _saved(Library lib, bool wide) {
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
    final videos = [for (final v in items) _savedVideo(v)];
    if (wide) {
      return SliverMainAxisGroup(
        slivers: [
          _SectionHeader(
            title: 'Saved',
            note: '${items.length} video${items.length == 1 ? '' : 's'}',
          ),
          VideoGrid(
            videos: videos,
            onTap: _openVideo,
            onMenu: (v) => lib.removeSaved(v.id),
          ),
        ],
      );
    }
    return SliverList.separated(
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 2),
      itemBuilder: (context, i) {
        final v = videos[i];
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
                if (v.duration.isNotEmpty) v.duration,
              ].join('  ·  '),
              style: OrinType.caption.copyWith(fontSize: 11),
            ),
          ),
          trailing: GestureDetector(
            onTap: () => lib.removeSaved(v.id),
            child: OrinIcon(
              OrinIcons.trash,
              size: 17,
              color: OrinColor.ink3,
            ),
          ),
          onTap: () => _openVideo(v),
        );
      },
    );
  }

  /// A saved reference turned back into something a card can draw.
  static Video _savedVideo(SavedVideo v) => Video(
        id: v.videoId,
        title: v.title,
        channel: v.channel,
        views: '',
        when: '',
        duration: v.durationText,
        h1: .62,
        h2: .38,
        thumbnail: v.thumbnail,
      );

  // ───────────────────────────────────────────────────────────── downloads ──

  Widget _downloads(Library lib, bool wide) {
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
    // A column of rows across 1600 dp of window is a spreadsheet; the download
    // list keeps a reading width and centres itself.
    final gutter = wide
        ? ((MediaQuery.sizeOf(context).width - 1040) / 2).clamp(
            OrinSpace.x4,
            400.0,
          )
        : OrinSpace.x4;

    return SliverMainAxisGroup(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 0),
          sliver: SliverMainAxisGroup(
            slivers: [
              _SectionHeader(
                title: 'Downloads',
                note: pending > 0 || failed > 0
                    ? '$pending in flight${failed > 0 ? ' · $failed failed' : ''}'
                    : '${items.length} ready offline',
              ),
              if (pending > 0 || failed > 0)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: OrinSpace.x3),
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
                            queue.isPaused
                                ? OrinIcons.pause
                                : OrinIcons.download,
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
                          if (active != null) ...[
                            const SizedBox(width: 6),
                            _QueueButton(
                              label: 'Cancel',
                              onTap: () => _confirmCancelDownload(
                                context,
                                queue.entryOf(active),
                              ),
                            ),
                          ],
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
                separatorBuilder: (_, __) => const SizedBox(height: 6),
                itemBuilder: (context, i) => _DownloadRow(entry: items[i]),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A heading above a grid of cards, with an optional action on the right.
/// The subscriptions feed, embedded as one section of the Library.
///
/// The page itself has no header of its own now: the Library's header says where
/// you are, and this is a section of it.
class SubscriptionsSection extends StatelessWidget {
  const SubscriptionsSection({super.key});

  @override
  Widget build(BuildContext context) => const SubscriptionsPage(embedded: true);
}

/// One row of the Library's section rail.
class _RailRow extends StatefulWidget {
  const _RailRow({
    required this.icon,
    required this.label,
    required this.hint,
    required this.on,
    required this.onTap,
    this.trailing,
  });

  final String icon;
  final String label;
  final String hint;
  final bool on;
  final VoidCallback onTap;
  final String? trailing;

  @override
  State<_RailRow> createState() => _RailRowState();
}

class _RailRowState extends State<_RailRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final on = widget.on;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.onTap,
          behavior: HitTestBehavior.opaque,
          child: AnimatedContainer(
            duration: OrinMotion.fast,
            padding: const EdgeInsets.symmetric(
              horizontal: OrinSpace.x3,
              vertical: 9,
            ),
            decoration: BoxDecoration(
              color: on
                  ? OrinColor.fillMid
                  : (_hover ? OrinColor.fillSoft : Colors.transparent),
              borderRadius: BorderRadius.circular(OrinRadius.md),
            ),
            child: Row(
              children: [
                OrinIcon(
                  widget.icon,
                  size: 17,
                  color: on ? OrinColor.brand1 : OrinColor.ink3,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.label,
                        style: OrinType.body.copyWith(
                          fontSize: 13,
                          fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                      Text(
                        widget.hint,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: OrinType.caption.copyWith(
                          fontSize: 10.5,
                          color: OrinColor.ink3,
                        ),
                      ),
                    ],
                  ),
                ),
                if (widget.trailing != null)
                  Text(
                    widget.trailing!,
                    style: OrinType.numeric.copyWith(
                      fontSize: 11,
                      color: on ? OrinColor.ink2 : OrinColor.ink3,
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

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    this.note,
    this.action,
  });

  final String title;
  final String? note;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          OrinSpace.x4,
          OrinSpace.x2,
          OrinSpace.x4,
          OrinSpace.x4,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: OrinType.headline.copyWith(fontSize: 17),
                  ),
                  if (note != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      note!,
                      style: OrinType.caption.copyWith(
                        fontSize: 11,
                        color: OrinColor.ink3,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (action != null) action!,
          ],
        ),
      ),
    );
  }
}

/// The small destructive text button in a section header.
class _ClearAction extends StatelessWidget {
  const _ClearAction({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Text(
          label,
          style: OrinType.caption.copyWith(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: OrinColor.danger,
          ),
        ),
      ),
    );
  }
}

/// One download: thumbnail, title, and either a progress bar or its state.
///
/// A card rather than a `ListTile`: a tile's rows are 72 dp of the theme's
/// default height, which on a desktop leaves the thumbnail the size of a stamp
/// and the title a single line. This is the same shape as the other rows in the
/// app — artwork on the left, words on the right, actions at the end.
class _DownloadRow extends StatelessWidget {
  const _DownloadRow({required this.entry});

  final DownloadEntry entry;

  @override
  Widget build(BuildContext context) {
    final exists =
        entry.videoPath.isNotEmpty && File(entry.videoPath).existsSync();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: exists
          ? () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => OfflinePlayerPage(entry: entry),
                ),
              )
          : null,
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: OrinColor.fillSoft,
          borderRadius: BorderRadius.circular(OrinRadius.md),
          border: Border.all(color: OrinColor.glassEdge),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 120,
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: _DownloadThumb(entry: entry),
                ),
              ),
            ),
            const SizedBox(width: OrinSpace.x3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    entry.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: OrinType.body.copyWith(fontSize: 13.5),
                  ),
                  const SizedBox(height: 5),
                  if (entry.isDone)
                    Text(
                      exists
                          ? 'Ready offline · ${entry.container}'
                          : 'File missing',
                      style: OrinType.caption.copyWith(
                        fontSize: 11,
                        color: exists ? OrinColor.brand1 : OrinColor.danger,
                      ),
                    )
                  else
                    ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        value: entry.progress == 0 ? null : entry.progress,
                        minHeight: 3,
                        backgroundColor: OrinColor.fillMid,
                        valueColor: AlwaysStoppedAnimation(OrinColor.brand1),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: OrinSpace.x3),
            if (entry.isDone)
              GestureDetector(
                onTap: () => _confirmCancelDownload(context, entry),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: OrinIcon(
                    OrinIcons.trash,
                    size: 17,
                    color: OrinColor.ink3,
                  ),
                ),
              )
            else
              _RowCancelButton(
                onTap: () => _confirmCancelDownload(context, entry),
              ),
          ],
        ),
      ),
    );
  }
}

/// Confirms, then stops one download.
///
/// Two different questions behind one dialog: "stop this transfer" (nothing was
/// finished, so there is nothing to keep) and "delete this file" (a finished
/// download, which is the copy that works with no network).
Future<void> _confirmCancelDownload(
  BuildContext context,
  DownloadEntry? entry,
) async {
  if (entry == null) return;
  final queue = Session.queue;
  if (!entry.isDone) {
    // A transfer in flight is cheap to stop and cheap to restart, so it goes
    // without a question — the Downloads banner and the player both say the
    // same thing, and both offer the row back through the queue.
    queue.cancel(entry.videoId);
    return;
  }
  final ok = await showOrinConfirm(
    context,
    title: 'Delete this download?',
    message: '"${entry.title}" is removed from this device. It will not play '
        'without a network until it is downloaded again.',
    confirm: 'Delete',
  );
  if (ok) queue.cancel(entry.videoId);
}

/// The "Cancel" word on a row that is still downloading.
class _RowCancelButton extends StatelessWidget {
  const _RowCancelButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: OrinColor.danger.withValues(alpha: .12),
            borderRadius: BorderRadius.circular(OrinRadius.pill),
            border: Border.all(
              color: OrinColor.danger.withValues(alpha: .4),
            ),
          ),
          child: Text(
            'Cancel',
            style: OrinType.caption.copyWith(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: OrinColor.danger,
            ),
          ),
        ),
      );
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

  /// Picture dimming, dragged on the left half exactly like the online player's.
  double _dim = 0;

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

  void _toggle() => unawaited(_engine.toggle());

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
            // The offline player is a player, so it answers like one: a click
            // is play/pause, a double click is a 10 s jump, a sideways drag
            // scrubs. It used to be a bare `mk.Video` with `controls: null` and
            // a floating button — clicking the picture did nothing at all, and
            // a downloaded video is exactly where that is noticed.
            : AspectRatio(
                aspectRatio: 16 / 9,
                child: PlayerGestureLayer(
                  position: _engine.position,
                  duration: _engine.duration,
                  volume: _engine.volume,
                  dim: _dim,
                  onSeek: _engine.seek,
                  onVolume: (v) => _engine.setVolume(v),
                  onDim: (v) => setState(() => _dim = v),
                  onTap: _toggle,
                  onSurfaceTap: (_) => _toggle(),
                  isPlaying: _engine.isPlaying,
                  seekStep: const Duration(seconds: 10),
                  systemGestureInsets:
                      MediaQuery.maybeSystemGestureInsetsOf(context) ??
                          EdgeInsets.zero,
                  child: mk.Video(controller: controller, controls: null),
                ),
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
