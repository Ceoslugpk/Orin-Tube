import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:media_kit_video/media_kit_video.dart' as mk;

import '../../data/models.dart';
import '../../data/stream_policy.dart';
import '../../data/playback_queue.dart';
import '../../data/player_engine.dart';
import '../../data/session.dart';
import '../../design/orin_icon.dart';
import '../../design/orin_icons.dart';
import '../../design/skeleton.dart';
import '../../design/tokens.dart';
import '../../design/orin_overlays.dart';
import '../channel/channel_page.dart';
import '../watch/watch_page.dart';

/// Shorts, one per screen, swiped vertically.
///
/// There is no global Shorts recommendation surface a logged-out client can
/// read (`reel/reel_watch_sequence` answers 400 — see `docs/PARITY.md`), so the
/// feed is composed from the Shorts tabs of the channels you follow. That is the
/// honest version: what the people you subscribe to posted, newest first,
/// round-robin across channels.
///
/// One [PlayerEngine] is reused and reopened per page. Two live engines would
/// mean two video decoders on a phone that has room for one.
class ShortsPage extends StatefulWidget {
  const ShortsPage({super.key, this.videoId, this.initial});

  /// Where to start. Deep links to a Short land here instead of the watch page.
  final String? videoId;
  final Video? initial;

  @override
  State<ShortsPage> createState() => _ShortsPageState();
}

class _ShortsPageState extends State<ShortsPage> {
  final _engine = PlayerEngine();
  final _pages = PageController();

  List<Video> _items = const [];
  int _index = 0;
  bool _loading = true;
  String? _error;
  String? _opening; // video id currently being opened, to ignore stale opens
  String? _readyId;
  String? _more; // sequence continuation token
  bool _loadingMore = false;

  @override
  void initState() {
    super.initState();
    _engine.addListener(_onEngine);
    _load();
  }

  @override
  void dispose() {
    _engine.removeListener(_onEngine);
    _engine.dispose();
    _pages.dispose();
    super.dispose();
  }

  void _onEngine() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final library = Session.library;
      // Channels to pull Shorts from: subscriptions first, history as fallback
      // so a fresh install without subscriptions still has something to watch.
      var channels = library.subscriptions.map((s) => s.channelId).toList();
      if (channels.isEmpty) {
        channels = {
          for (final h in library.history)
            if (h.channelId.isNotEmpty) h.channelId,
        }.toList();
      }

      // Preferred source: the recommended Shorts sequence. `sequenceParams`
      // comes off any Short, and the sequence is then a real recommendation
      // queue with its own continuation (verified live).
      core.ReelPage? page;
      if (channels.isNotEmpty) {
        page = await Session.api.shortsSequence(channels);
      }
      // Fallback: compose the Shorts tabs of the channels you follow. This is
      // what remains if no channel seeds a sequence.
      final composed = page == null || page.items.isEmpty
          ? (channels.isEmpty
              ? const core.ShortsFeed(items: [], channels: 0)
              : await Session.api.shortsFeed(
                  channels,
                  perChannel: 8,
                  maxChannels: 8,
                  exclude: {
                    if (Session.library.settings.feedHideWatched)
                      for (final h in library.history) h.videoId,
                  },
                ))
          : const core.ShortsFeed(items: [], channels: 0);
      final feed = page != null && page.items.isNotEmpty
          ? core.ShortsFeed(items: page.items, channels: channels.length)
          : composed;
      _more = page?.continuation;

      var items = feed.items.map((i) => Video.fromItem(i)).toList();
      if (items.isEmpty) {
        // Nothing to swipe: never show a blank black screen with a page
        // indicator that lies. The sheet below explains it instead.
        if (mounted) {
          setState(() {
            _items = const [];
            _loading = false;
            _error = channels.isEmpty
                ? 'Subscribe to a channel to get a Shorts feed.'
                : 'None of your channels has posted a Short yet.';
          });
        }
        return;
      }

      // Start where the caller asked, if that video is in the feed.
      final start = widget.videoId == null
          ? 0
          : items
              .indexWhere((v) => v.id == widget.videoId)
              .clamp(0, items.length - 1);
      if (start > 0) {
        final first = items[start];
        items = [first, ...items.where((v) => v.id != first.id)];
      }

      if (!mounted) return;
      setState(() {
        _items = items;
        _index = 0;
        _loading = false;
      });
      unawaited(_open(0));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  /// Opens page [i] in the shared engine.
  Future<void> _open(int i) async {
    if (i < 0 || i >= _items.length) return;
    final video = _items[i];
    if (_opening == video.id) return;
    _opening = video.id;
    setState(() => _readyId = null);
    try {
      final info = await Session.api.streams(video.id);
      if (!mounted || _opening != video.id) return;
      final settings = Session.library.settings;
      final v = Session.api.pickVideo(
        info,
        effectiveMaxHeight(
          setting: settings.maxVideoHeight,
          dataSaver: settings.dataSaver,
        ),
        codec: settings.codecPreference,
      );
      final a = Session.api.pickAudio(info, quality: settings.audioQuality);
      if (v != null && a != null) {
        await _engine.open(info, videoFormat: v, audioFormat: a);
      } else if ((info.hlsUrl ?? '').isNotEmpty) {
        await _engine.openSingle(info, url: info.hlsUrl!);
      } else {
        throw StateError('no playable stream');
      }
      if (!mounted) return;
      setState(() {
        _readyId = video.id;
        // The sequence only prefetches metadata for the first entry; the rest
        // arrive as bare ids. Opening one is the moment we learn what it is, so
        // the title, channel and duration are filled in from the player
        // response rather than left blank on screen.
        final i = _items.indexWhere((v) => v.id == video.id);
        if (i >= 0 && _items[i].title.isEmpty) {
          _items = [..._items]..[i] = Video(
              id: video.id,
              title: info.title,
              channel: info.author,
              views: _items[i].views,
              when: '',
              duration: _items[i].duration,
              h1: .5,
              h2: .6,
              channelId: info.channelId,
              thumbnail: info.thumbnails.isEmpty
                  ? _items[i].thumbnail
                  : info.thumbnails.last,
            );
        }
      });
      Session.library.recordWatch(
        HistoryEntry(
          videoId: info.videoId,
          title: info.title,
          channel: info.author,
          channelId: info.channelId,
          thumbnail: info.thumbnails.isEmpty ? '' : info.thumbnails.last,
          positionSeconds: 0,
          durationSeconds: info.durationSeconds,
          durationText: '',
          watchedAt: DateTime.now(),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e');
    }
  }

  void _onPageChanged(int i) {
    setState(() => _index = i);
    unawaited(_open(i));
    // Three from the end: the next page takes a round trip of ~1 s and the
    // swipe that needs it comes shortly after.
    if (i >= _items.length - 3) unawaited(_loadMore());
  }

  /// Appends the next page of the sequence, if there is one.
  Future<void> _loadMore() async {
    final token = _more;
    if (token == null || _loadingMore) return;
    _loadingMore = true;
    try {
      final page = await Session.api.shortsMore(token);
      if (!mounted) return;
      final known = {for (final v in _items) v.id};
      final fresh = page.items
          .map((i) => Video.fromItem(i))
          .where((v) => !known.contains(v.id))
          .toList();
      setState(() {
        _items = [..._items, ...fresh];
        _more = page.continuation;
        _loadingMore = false;
      });
    } catch (_) {
      // A failed page is not the end of the feed: keep the token and let the
      // next swipe try again.
      _loadingMore = false;
    }
  }

  void _togglePlay() {
    if (_engine.isPlaying) {
      _engine.pause();
    } else {
      _engine.play();
    }
  }

  Video? get _current => _items.isEmpty ? null : _items[_index];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          if (_items.isEmpty)
            Center(
              child: _Notice(
                error: _error,
                loading: _loading,
                onRetry: _load,
              ),
            )
          else
            PageView.builder(
              controller: _pages,
              scrollDirection: Axis.vertical,
              itemCount: _items.length,
              onPageChanged: _onPageChanged,
              itemBuilder: (context, i) => _ShortPane(
                video: _items[i],
                // Only the current page owns the video surface; the others are
                // posters. Attaching one native texture to two pages is how you
                // get a black rectangle and a very confused user.
                active: i == _index && _readyId == _items[i].id,
                controller: i == _index ? _engine.controller : null,
                playing: i == _index && _engine.isPlaying,
                poster: _items[i].thumbnail,
                onTogglePlay: _togglePlay,
                progress: i == _index && _engine.duration.inMilliseconds > 0
                    ? _engine.position.inMilliseconds /
                        _engine.duration.inMilliseconds
                    : 0,
              ),
            ),
          _TopBar(
            onFilter: null,
            subtitle:
                _items.isEmpty ? null : '${_index + 1} of ${_items.length}',
          ),
          if (_current != null)
            _Actions(
              video: _current!,
              saved: Session.library.isSaved(_current!.id),
              onSaved: () => setState(() {}),
              onOpenWatch: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => WatchPage(
                    videoId: _current!.id,
                    initial: _current,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One short: poster until the stream is ready, then the texture.
class _ShortPane extends StatelessWidget {
  const _ShortPane({
    required this.video,
    required this.active,
    required this.controller,
    required this.playing,
    required this.poster,
    required this.onTogglePlay,
    required this.progress,
  });

  final Video video;
  final bool active;
  final mk.VideoController? controller;
  final bool playing;
  final String poster;
  final VoidCallback onTogglePlay;
  final double progress;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTogglePlay,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (active && controller != null)
            mk.Video(controller: controller!, fit: BoxFit.contain)
          else
            _Poster(url: poster),
          // Legibility: the title sits on whatever frame the video happens to
          // be showing, so both ends get a scrim rather than a shadow.
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x8C000000),
                  Color(0x00000000),
                  Color(0xC9000000),
                ],
                stops: [0, .45, 1],
              ),
            ),
          ),
          if (!playing && active)
            const Center(
              child: Icon(
                Icons.play_arrow_rounded,
                size: 74,
                color: Colors.white70,
              ),
            ),
          Positioned(
            left: OrinSpace.x4,
            right: 84,
            bottom: 26,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  video.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: OrinType.body.copyWith(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    GestureDetector(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => ChannelPage(
                            channelId: video.channelId,
                            name: video.channel,
                          ),
                        ),
                      ),
                      child: Text(
                        '@${video.channel}',
                        style: OrinType.caption.copyWith(
                          fontSize: 11.5,
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (video.views.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Text(
                        video.views,
                        style: OrinType.caption.copyWith(
                          fontSize: 11,
                          color: Colors.white70,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SizedBox(
              height: 2,
              child: FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: progress.clamp(0.0, 1.0),
                child: ColoredBox(color: OrinColor.brand1),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Poster extends StatelessWidget {
  const _Poster({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) return const ColoredBox(color: Colors.black);
    return Image.network(
      url,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => const ColoredBox(color: Colors.black),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({this.subtitle, this.onFilter});

  final String? subtitle;
  final VoidCallback? onFilter;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: OrinSpace.x4,
          vertical: OrinSpace.x2,
        ),
        child: Row(
          children: [
            GestureDetector(
              onTap: () => Navigator.of(context).maybePop(),
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: OrinColor.glassBottom,
                  shape: BoxShape.circle,
                  border: Border.all(color: OrinColor.glassEdge),
                ),
                child: const Center(
                  child:
                      OrinIcon(OrinIcons.back, size: 16, color: Colors.white),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Text(
              'Shorts',
              style: OrinType.title.copyWith(
                fontSize: 16,
                color: Colors.white,
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(width: 8),
              Text(
                subtitle!,
                style: OrinType.numeric.copyWith(
                  fontSize: 11,
                  color: Colors.white70,
                ),
              ),
            ],
            const Spacer(),
          ],
        ),
      ),
    );
  }
}

/// Save, queue, share, "watch properly" — the four things worth reaching for
/// while a 40-second video plays.
class _Actions extends StatelessWidget {
  const _Actions({
    required this.video,
    required this.saved,
    required this.onSaved,
    required this.onOpenWatch,
  });

  final Video video;
  final bool saved;
  final VoidCallback onSaved;
  final VoidCallback onOpenWatch;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      right: OrinSpace.x3,
      bottom: 34,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _action(
            icon: saved ? OrinIcons.check : OrinIcons.save,
            label: saved ? 'Saved' : 'Save',
            accent: saved,
            onTap: () {
              Session.library.toggleSaved(
                SavedVideo(
                  videoId: video.id,
                  title: video.title,
                  channel: video.channel,
                  savedAt: DateTime.now(),
                  thumbnail: video.thumbnail,
                  durationText: video.duration,
                ),
              );
              onSaved();
            },
          ),
          _action(
            icon: OrinIcons.queue,
            label: 'Queue',
            onTap: () {
              PlaybackQueue.instance.add(
                QueuedVideo(
                  videoId: video.id,
                  title: video.title,
                  channel: video.channel,
                  channelId: video.channelId,
                  thumbnail: video.thumbnail,
                  durationText: video.duration,
                ),
              );
              showOrinToast(
                context,
                'Queued “${video.title}”',
                asset: OrinIcons.queue,
              );
            },
          ),
          _action(
            icon: OrinIcons.comment,
            label: 'Watch',
            onTap: onOpenWatch,
          ),
        ],
      ),
    );
  }

  Widget _action({
    required String icon,
    required String label,
    required VoidCallback onTap,
    bool accent = false,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: GestureDetector(
          onTap: onTap,
          child: Column(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: OrinColor.glassBottom,
                  shape: BoxShape.circle,
                  border: Border.all(color: OrinColor.glassEdge),
                ),
                child: Center(
                  child: OrinIcon(
                    icon,
                    size: 18,
                    color: accent ? OrinColor.brand1 : Colors.white,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                style: OrinType.caption.copyWith(
                  fontSize: 9.5,
                  color: Colors.white70,
                ),
              ),
            ],
          ),
        ),
      );
}

class _Notice extends StatelessWidget {
  const _Notice({this.error, required this.loading, required this.onRetry});

  final String? error;
  final bool loading;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    if (loading) {
      // A Short is a full screen of video, so the placeholder is a full screen
      // of nothing-in-particular rather than a spinner on black.
      return const SkeletonGroup(
        child: Padding(
          padding: EdgeInsets.all(OrinSpace.x5),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SkeletonLine(widthFactor: .8, height: 13),
              SizedBox(height: 8),
              SkeletonLine(widthFactor: .45, height: 10),
            ],
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          OrinIcon(OrinIcons.play, size: 26, color: OrinColor.ink3),
          const SizedBox(height: 14),
          Text(
            error ?? 'No Shorts right now.',
            textAlign: TextAlign.center,
            style: OrinType.caption.copyWith(
              fontSize: 12,
              color: OrinColor.ink2,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          GestureDetector(
            onTap: onRetry,
            child: Text(
              'Try again',
              style: OrinType.caption.copyWith(
                fontSize: 12,
                color: OrinColor.brand1,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
