import 'package:lt_core/lt_core.dart' as core;
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart' as mk;

import '../../data/playback_host.dart';
import '../../data/playback_queue.dart';
import '../../data/player_engine.dart';
import '../../design/orin_glass.dart';
import '../../design/orin_icon.dart';
import '../../design/orin_icons.dart';
import '../../design/tokens.dart';
import 'watch_page.dart';

/// The clock the mini player shows: `m:ss`, `h:mm:ss`.
///
/// The same shape as the watch page's, because the two are read one after the
/// other on the same video and a card that says `0:07` next to a bar that says
/// `00:07` looks like two different players.
String miniPlayerClock(Duration d) {
  final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  final minutes = d.inMinutes.remainder(60);
  if (d.inHours > 0) {
    return '${d.inHours}:${minutes.toString().padLeft(2, '0')}:$seconds';
  }
  return '$minutes:$seconds';
}

/// How long the video is, from whichever source knows.
///
/// mpv reports no duration for the audio clock of a DASH stream, and a card
/// with `--:--` on a ten-minute video looks broken — so the extracted stream
/// info is the fallback, exactly as the watch page does it.
Duration totalOf(PlayerEngine engine, core.StreamInfo? info) {
  final fromEngine = engine.duration;
  if (fromEngine > Duration.zero) return fromEngine;
  final seconds = info?.durationSeconds ?? 0;
  return seconds > 0 ? Duration(seconds: seconds) : Duration.zero;
}

/// The mini player: the same `VideoController` the watch page was using, painted
/// in a small glass card that floats above the tab bar.
///
/// It is deliberately *not* a second player. The engine keeps running, so audio
/// never stutters when the page is dismissed, and picking the card up reopens the
/// watch page at the current position (history is already written).
///
/// The card is the brief's mini player: thumbnail or live picture, title,
/// channel, elapsed and total, previous / play-pause / next, expand, close. A
/// flick away closes it; a tap anywhere on the picture expands.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key, required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: PlaybackHost.instance,
      builder: (context, _) {
        final host = PlaybackHost.instance;
        final engine = host.engine;
        // Visibility follows the *info*, not the engine: closing the card keeps
        // the engine (it is the app's only video output) and drops the info.
        if (engine == null || host.info == null) {
          // Still a Positioned, so the parent Stack keeps sizing to its fill.
          return const Positioned(left: 0, top: 0, child: SizedBox.shrink());
        }

        final info = host.info!;
        final size = MediaQuery.sizeOf(context);
        final wide = size.width >= 900;
        final total = totalOf(engine, info);
        final position = engine.position;

        // A phone does not want a floating window: it wants a bar along the
        // bottom, out of the way of the content and under the thumb. Below this
        // width the card becomes one — picture, title, transport, close, in a
        // single 56 dp row.
        if (size.width < miniBarWidth) {
          return Positioned(
            left: 8,
            right: 8,
            bottom: 8,
            child: MiniPlayerBar(
              info: info,
              position: position,
              total: total,
              playing: engine.isPlaying,
              onOpen: onOpen,
              onPlayPause: () {
                engine.toggle();
                PlaybackHost.instance.refresh();
              },
              onNext: _playNext,
              onPrevious: _playPrevious,
              onClose: () => PlaybackHost.instance.dismiss(),
              thumbnail: host.thumbnail,
              live: engine.controller,
            ),
          );
        }

        return Positioned(
          right: wide ? 24 : 12,
          bottom: wide ? 24 : 96,
          width: wide ? 320 : 248,
          child: GestureDetector(
            // A flick away closes the card, the way a phone's mini player does.
            onHorizontalDragEnd: (d) => _swipeAway(d),
            child: OrinGlass(
              tier: OrinGlassTier.md,
              radius: OrinRadius.md,
              sweep: false,
              padding: EdgeInsets.zero,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(OrinRadius.md),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    GestureDetector(
                      onTap: onOpen,
                      child: AspectRatio(
                        aspectRatio: 16 / 9,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            const ColoredBox(color: Colors.black),
                            if (engine.controller != null)
                              mk.Video(
                                controller: engine.controller!,
                                controls: null,
                              )
                            else if (host.thumbnail.isNotEmpty)
                              Image.network(
                                host.thumbnail,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) =>
                                    const ColoredBox(color: Colors.black),
                              ),
                            // No play disc over the picture: the card now has a
                            // real transport row, and a second play button that
                            // does not play is a control that lies. A tap on the
                            // picture still opens the page.
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 6, 4, 4),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: GestureDetector(
                                  onTap: onOpen,
                                  behavior: HitTestBehavior.opaque,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        info.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: OrinType.caption.copyWith(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: OrinColor.ink,
                                        ),
                                      ),
                                      const SizedBox(height: 1),
                                      Row(
                                        children: [
                                          Flexible(
                                            child: Text(
                                              info.author,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: OrinType.caption.copyWith(
                                                fontSize: 10,
                                                color: OrinColor.ink3,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            miniPlayerClock(position),
                                            style: OrinType.numeric.copyWith(
                                              fontSize: 9.5,
                                              color: OrinColor.ink3,
                                            ),
                                          ),
                                          Text(
                                            ' / ',
                                            style: OrinType.numeric.copyWith(
                                              fontSize: 9.5,
                                              color: OrinColor.ink3,
                                            ),
                                          ),
                                          Text(
                                            total > Duration.zero
                                                ? miniPlayerClock(total)
                                                : '--:--',
                                            style: OrinType.numeric.copyWith(
                                              fontSize: 9.5,
                                              color: OrinColor.ink3,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              _MiniButton(
                                icon: OrinIcons.x,
                                tooltip: 'Close player',
                                onTap: () => PlaybackHost.instance.dismiss(),
                              ),
                            ],
                          ),
                          // The transport the brief asks for: prev / play-pause /
                          // next, then the way back to the full page.
                          Row(
                            children: [
                              _MiniButton(
                                icon: OrinIcons.prev,
                                tooltip: 'Previous video',
                                // Dead, not missing: a button that comes and
                                // goes makes the pill jump about under a thumb.
                                enabled:
                                    PlaybackQueue.instance.previous != null,
                                onTap: _playPrevious,
                              ),
                              _MiniButton(
                                icon: engine.isPlaying
                                    ? OrinIcons.pause
                                    : OrinIcons.play,
                                tooltip: engine.isPlaying ? 'Pause' : 'Play',
                                onTap: () {
                                  engine.toggle();
                                  PlaybackHost.instance.refresh();
                                },
                              ),
                              _MiniButton(
                                icon: OrinIcons.next,
                                tooltip: 'Next video',
                                enabled: PlaybackQueue.instance.next != null,
                                onTap: _playNext,
                              ),
                              const Spacer(),
                              _MiniButton(
                                icon: OrinIcons.fullscreen,
                                tooltip: 'Open the player',
                                onTap: onOpen,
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
          ),
        );
      },
    );
  }

  void _swipeAway(DragEndDetails d) {
    // A flick, not a nudge: the card sits over the app, and a slow drag across
    // it should not close the video someone is listening to.
    if (d.velocity.pixelsPerSecond.dx.abs() >= 700) {
      PlaybackHost.instance.dismiss();
    }
  }

  static void _playNext() {
    final node = PlaybackQueue.instance.next;
    final host = PlaybackHost.instance;
    if (node == null || host.info == null) return;
    PlaybackQueue.instance.setCurrent(node.videoId);
    host.refresh();
  }

  static void _playPrevious() {
    final node = PlaybackQueue.instance.previous;
    final host = PlaybackHost.instance;
    if (node == null || host.info == null) return;
    PlaybackQueue.instance.setCurrent(node.videoId);
    host.refresh();
  }

  /// Opens the watch page for whatever the mini player is holding.
  static void openWatch(BuildContext context) {
    final host = PlaybackHost.instance;
    final id = host.info?.videoId;
    if (id == null) return;
    final engine = host.release();
    if (engine != null) {
      engine.close();
      engine.dispose();
    }
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => WatchPage(videoId: id)),
    );
  }
}

class _MiniButton extends StatelessWidget {
  const _MiniButton({
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.enabled = true,
  });

  final String icon;
  final VoidCallback onTap;
  final String? tooltip;

  /// False when the action has nowhere to go. The colour is the state: white on
  /// the card's dark glass when it works, and a dim ink when it does not.
  final bool enabled;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: tooltip,
        enabled: enabled,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.all(7),
            child: OrinIcon(
              icon,
              size: 15,
              color: enabled ? Colors.white : OrinColor.ink3,
            ),
          ),
        ),
      );
}

/// Below this width the mini player is a bar, not a card.
const double miniBarWidth = 640;

/// The phone mini player: one row along the bottom of the app.
///
/// It carries exactly what the brief asks of it — picture, title, play/pause,
/// close — plus previous and next, which is the difference between a mini
/// player you can drive and one you have to open to use.
class MiniPlayerBar extends StatelessWidget {
  const MiniPlayerBar({
    super.key,
    required this.info,
    required this.position,
    required this.total,
    required this.playing,
    required this.onOpen,
    required this.onPlayPause,
    required this.onClose,
    required this.thumbnail,
    this.onNext,
    this.onPrevious,
    this.live,
  });

  final core.StreamInfo info;
  final Duration position;
  final Duration total;
  final bool playing;
  final VoidCallback onOpen;
  final VoidCallback onPlayPause;
  final VoidCallback onClose;
  final String thumbnail;
  final VoidCallback? onNext;
  final VoidCallback? onPrevious;

  /// The live picture, when there is a controller to paint it with.
  final mk.VideoController? live;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      // Swipe the bar away to close, like every phone player.
      onVerticalDragEnd: (d) {
        if (d.velocity.pixelsPerSecond.dy.abs() >= 300) onClose();
      },
      onHorizontalDragEnd: (d) {
        if (d.velocity.pixelsPerSecond.dx.abs() >= 700) onClose();
      },
      child: OrinGlass(
        key: const ValueKey('mini-player-bar'),
        tier: OrinGlassTier.md,
        radius: OrinRadius.md,
        sweep: false,
        padding: EdgeInsets.zero,
        child: SizedBox(
          height: 56,
          child: Row(
            children: [
              GestureDetector(
                onTap: onOpen,
                behavior: HitTestBehavior.opaque,
                child: ClipRRect(
                  borderRadius: const BorderRadius.horizontal(
                    left: Radius.circular(OrinRadius.md),
                  ),
                  child: SizedBox(
                    width: 76,
                    height: 56,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        const ColoredBox(color: Colors.black),
                        if (live case final controller?)
                          mk.Video(controller: controller, controls: null)
                        else if (thumbnail.isNotEmpty)
                          Image.network(
                            thumbnail,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) =>
                                const ColoredBox(color: Colors.black),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: GestureDetector(
                  onTap: onOpen,
                  behavior: HitTestBehavior.opaque,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        info.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: OrinType.caption.copyWith(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: OrinColor.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        total > Duration.zero
                            ? '${miniPlayerClock(position)} / '
                                '${miniPlayerClock(total)} · ${info.author}'
                            : '${miniPlayerClock(position)} · ${info.author}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: OrinType.numeric.copyWith(
                          fontSize: 10,
                          color: OrinColor.ink3,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              _MiniButton(
                icon: OrinIcons.prev,
                tooltip: 'Previous video',
                enabled: onPrevious != null,
                onTap: onPrevious ?? () {},
              ),
              _MiniButton(
                icon: playing ? OrinIcons.pause : OrinIcons.play,
                tooltip: playing ? 'Pause' : 'Play',
                onTap: onPlayPause,
              ),
              _MiniButton(
                icon: OrinIcons.next,
                tooltip: 'Next video',
                enabled: onNext != null,
                onTap: onNext ?? () {},
              ),
              _MiniButton(
                icon: OrinIcons.x,
                tooltip: 'Close player',
                onTap: onClose,
              ),
              const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }
}
