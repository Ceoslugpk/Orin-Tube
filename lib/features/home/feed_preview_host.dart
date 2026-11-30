import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart' as mk;

import '../../data/feed_preview.dart';
import '../../data/playback_host.dart';
import '../../data/session.dart';
import '../../design/tokens.dart';

/// Wraps a feed thumbnail so it can play a silent preview when it is pointed at.
///
/// Everything about *whether* to play lives in `data/feed_preview.dart`; this is
/// the pointer, the dwell timer and the paint. A mouse hover and keyboard focus
/// both count, because a feed you can only preview with a mouse is a feed that
/// ignores half its users.
class FeedPreviewHost extends StatefulWidget {
  const FeedPreviewHost({
    super.key,
    required this.videoId,
    required this.child,
    this.isLive = false,
    this.controller,
  });

  final String videoId;
  final Widget child;
  final bool isLive;

  /// Shared for the whole feed by the page, so twenty cards cannot each open a
  /// player. When null the card makes its own — convenient in a test, wasteful
  /// in a list.
  final FeedPreviewController? controller;

  @override
  State<FeedPreviewHost> createState() => _FeedPreviewHostState();
}

class _FeedPreviewHostState extends State<FeedPreviewHost> {
  FeedPreviewController? _own;
  Timer? _dwell;
  bool _hovering = false;
  bool _focusing = false;

  FeedPreviewController get _controller => widget.controller ?? _own!;

  @override
  void initState() {
    super.initState();
    if (widget.controller == null) {
      _own = FeedPreviewController()..addListener(_tick);
    } else {
      widget.controller!.addListener(_tick);
    }
  }

  @override
  void dispose() {
    _dwell?.cancel();
    widget.controller?.removeListener(_tick);
    _own?.removeListener(_tick);
    _own?.dispose();
    super.dispose();
  }

  void _tick() {
    if (mounted) setState(() {});
  }

  void _startDwell() {
    _dwell?.cancel();
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final blocked = previewBlock(
      enabled: Session.library.settings.playbackInFeeds,
      hovering: true,
      dwelling: false,
      isLive: widget.isLive,
      somethingPlaying: PlaybackHost.instance.isActive,
      reducedMotion: reduced,
    );
    // A dwell is only worth starting if the only thing standing in the way is
    // the dwell itself.
    if (blocked != PreviewBlock.dwelling) return;
    _dwell = Timer(feedPreviewDwell, () {
      if (!mounted || !(_hovering || _focusing)) return;
      unawaited(_controller.open(widget.videoId));
    });
  }

  @override
  Widget build(BuildContext context) {
    final previewing = _controller.videoId == widget.videoId &&
        _controller.engine?.controller != null;

    return MouseRegion(
      onEnter: (_) {
        _hovering = true;
        _startDwell();
      },
      onExit: (_) {
        _hovering = false;
        _dwell?.cancel();
        if (_controller.videoId == widget.videoId) _controller.close();
      },
      child: Focus(
        onFocusChange: (has) {
          _focusing = has;
          if (has) {
            _startDwell();
          } else {
            _dwell?.cancel();
            if (_controller.videoId == widget.videoId) _controller.close();
          }
        },
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            widget.child,
            if (previewing)
              Positioned.fill(
                child: IgnorePointer(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(OrinRadius.sm),
                    child: ColoredBox(
                      color: Colors.black,
                      child: mk.Video(
                        controller: _controller.engine!.controller!,
                        controls: null,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Wires the preview hooks to the real API and player. Called once at boot, so
/// `feed_preview.dart` stays free of session and network imports.
void wireFeedPreviews() {
  SessionStreams.resolveHook =
      (videoId) => Session.api.streams(videoId, refresh: false);
  SessionStreams.openHook = (engine, info) async {
    final video = Session.api.pickVideo(
      info,
      Session.library.settings.maxVideoHeight,
      codec: Session.library.settings.codecPreference,
    );
    final audio = Session.api.pickAudio(
      info,
      quality: Session.library.settings.audioQuality,
    );
    if (video == null || audio == null) {
      throw StateError('this video has no previewable track');
    }
    await engine.open(
      info,
      videoFormat: video,
      audioFormat: audio,
      audioOnly: false,
    );
    await engine.setVolume(0);
    await engine.play();
  };
}
