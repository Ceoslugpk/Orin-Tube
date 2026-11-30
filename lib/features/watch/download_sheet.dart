import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:lt_core/lt_core.dart' as core;

import '../../data/session.dart';
import '../../data/stream_policy.dart';
import '../../design/orin_glass.dart';
import '../../design/orin_icon.dart';
import '../../design/orin_icons.dart';
import '../../design/tokens.dart';
import '../../design/orin_overlays.dart';

/// What the user chose for one download.
class DownloadChoice {
  const DownloadChoice({
    required this.maxHeight,
    required this.audioQuality,
    required this.videoLabel,
    required this.audioLabel,
    required this.bytes,
  });

  /// 0 means "the best available", i.e. no ceiling.
  final int maxHeight;
  final String audioQuality;
  final String videoLabel;
  final String audioLabel;
  final int bytes;

  String get sizeLabel => formatBytes(bytes);
}

String formatBytes(int bytes) {
  if (bytes <= 0) return 'size unknown';
  final mb = bytes / (1024 * 1024);
  if (mb >= 1024) return '${(mb / 1024).toStringAsFixed(1)} GB';
  if (mb >= 10) return '${mb.round()} MB';
  return '${mb.toStringAsFixed(1)} MB';
}

/// One video track choice, with the bytes it would cost.
class VideoChoice {
  const VideoChoice(this.height, this.label, this.bytes, this.format);
  final int height;
  final String label;
  final int bytes;
  final core.StreamFormat format;
}

/// The pixel height a track advertises (`'1080p'` → 1080), 0 when it has none.
int heightOf(core.StreamFormat f) {
  final m = RegExp(r'(\d+)p').firstMatch(f.qualityLabel ?? '');
  return m == null ? 0 : (int.tryParse(m.group(1) ?? '') ?? 0);
}

/// The distinct video heights a video actually offers, largest first, with the
/// size of the best track at each height. A quality list that offers 1440p for a
/// video that has none is a list that lies.
List<VideoChoice> videoChoices(core.StreamInfo info) {
  final best = <int, core.StreamFormat>{};
  for (final f in info.videoStreams) {
    final height = heightOf(f);
    if (height <= 0) continue;
    final current = best[height];
    if (current == null || (f.bitrate ?? 0) > (current.bitrate ?? 0)) {
      best[height] = f;
    }
  }
  final heights = best.keys.toList()..sort((a, b) => b.compareTo(a));
  return [
    for (final h in heights)
      VideoChoice(
        h,
        h >= 1440
            ? '${h}p (2K)'
            : h >= 2160
                ? '${h}p (4K)'
                : '${h}p',
        best[h]!.contentLength ?? 0,
        best[h]!,
      ),
  ];
}

/// Audio choices, best first, using the same ceilings the downloader applies so
/// the number shown is the number downloaded.
List<(String id, String label, int bytes)> audioChoices(core.StreamInfo info) {
  int bestBytes(String quality) {
    core.StreamFormat? pick;
    for (final f in info.audioStreams) {
      final kbps = ((f.bitrate ?? 0) / 1000).round();
      if (!audioAllowed(kbps, quality)) continue;
      if (pick == null || (f.bitrate ?? 0) > (pick.bitrate ?? 0)) pick = f;
    }
    // `high` allows everything, so it is also the "best available" fallback for
    // a video whose tracks advertise no bitrate at all.
    return pick?.contentLength ?? 0;
  }

  return [
    for (final (id, label) in audioQualityChoices)
      (
        id,
        id == 'high' ? '$label (best)' : label,
        bestBytes(id),
      ),
  ];
}

/// Asks for a quality, then hands the answer back. Cancelling gives null.
///
/// The sheet exists because the old one-tap download used the playback ceiling
/// silently: it showed no quality, no size, and gave no way to say "this one at
/// 480p, please". Video and audio are separate rows on purpose — they are
/// separate tracks, and wanting 1080p video with normal audio is a normal thing
/// to want.
Future<DownloadChoice?> showDownloadSheet(
  BuildContext context, {
  required core.StreamInfo info,
  required String title,
  required String thumbnail,
}) {
  return showOrinSheet<DownloadChoice>(
    context: context,
    maxWidth: MediaQuery.sizeOf(context).width > 760 ? 520 : null,
    surface: false,
    builder: (sheetContext) => DownloadSheet(
      info: info,
      title: title,
      // The sheet itself does not touch the navigator: it reports the choice and
      // whoever opened it decides how to close. That is what lets the body be
      // tested without a modal route.
      onConfirm: (choice) => Navigator.of(sheetContext).pop(choice),
      onCancel: () => Navigator.of(sheetContext).pop(),
    ),
  );
}

class DownloadSheet extends StatefulWidget {
  const DownloadSheet({
    super.key,
    required this.info,
    required this.title,
    required this.onConfirm,
    required this.onCancel,
  });

  final core.StreamInfo info;
  final String title;
  final ValueChanged<DownloadChoice> onConfirm;
  final VoidCallback onCancel;

  @override
  State<DownloadSheet> createState() => _DownloadSheetState();
}

class _DownloadSheetState extends State<DownloadSheet> {
  late final List<VideoChoice> _videos = videoChoices(widget.info);
  late final List<(String, String, int)> _audios = audioChoices(widget.info);

  int? _height;
  String? _audio;

  @override
  void initState() {
    super.initState();
    final settings = Session.library.settings;
    final preferred = settings.downloadVideoHeight > 0
        ? settings.downloadVideoHeight
        : effectiveMaxHeight(
            setting: settings.maxVideoHeight,
            dataSaver: settings.dataSaver,
          );
    // The closest offered height at or below the preference; the top one when
    // nothing is that small.
    _height = _videos.isEmpty
        ? null
        : _videos
                .map((v) => v.height)
                .where((h) => preferred <= 0 || h <= preferred)
                .fold<int?>(null, (a, b) => a == null ? b : (b > a ? b : a)) ??
            _videos.first.height;
    final audioPref = settings.downloadAudioQuality.isNotEmpty
        ? settings.downloadAudioQuality
        : settings.audioQuality;
    _audio = _audios.any((a) => a.$1 == audioPref) ? audioPref : 'normal';
  }

  VideoChoice? get _selectedVideo {
    for (final v in _videos) {
      if (v.height == _height) return v;
    }
    return null;
  }

  int get _totalBytes {
    final v = _selectedVideo?.bytes ?? 0;
    var a = 0;
    for (final entry in _audios) {
      if (entry.$1 == _audio) a = entry.$3;
    }
    return v + a;
  }

  @override
  Widget build(BuildContext context) {
    final video = _selectedVideo;
    final audioLabel =
        _audios.where((a) => a.$1 == _audio).map((a) => a.$2).firstOrNull ??
            'Normal';

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(OrinSpace.x3),
        child: OrinGlass(
          radius: OrinRadius.xl,
          // The sweep is a continuous animation; a sheet that never settles is a
          // sheet whose own tests cannot assert anything.
          sweep: false,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                OrinSpace.x5,
                OrinSpace.x4,
                OrinSpace.x5,
                OrinSpace.x5,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Download',
                          style: OrinType.display.copyWith(fontSize: 20),
                        ),
                      ),
                      GestureDetector(
                        onTap: widget.onCancel,
                        child: const SizedBox(
                          width: 32,
                          height: 32,
                          child: Center(
                            child: OrinIcon(OrinIcons.x, size: 18),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    widget.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: OrinType.caption.copyWith(color: OrinColor.ink2),
                  ),
                  const SizedBox(height: OrinSpace.x4),
                  _label('Video'),
                  if (_videos.isEmpty)
                    Text(
                      'This video only offers a stream Orin cannot save '
                      'separately (HLS or SABR).',
                      style: OrinType.caption.copyWith(color: OrinColor.danger),
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final v in _videos)
                          _ChoiceChip(
                            label: v.label,
                            detail: formatBytes(v.bytes),
                            selected: v.height == _height,
                            onTap: () => setState(() => _height = v.height),
                          ),
                      ],
                    ),
                  const SizedBox(height: OrinSpace.x4),
                  _label('Audio'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final a in _audios)
                        _ChoiceChip(
                          label: a.$2,
                          detail: formatBytes(a.$3),
                          selected: a.$1 == _audio,
                          onTap: () => setState(() => _audio = a.$1),
                        ),
                    ],
                  ),
                  const SizedBox(height: OrinSpace.x4),
                  Text(
                    '${video?.label ?? 'no video'} + $audioLabel · '
                    '${formatBytes(_totalBytes)} total',
                    style: OrinType.caption.copyWith(
                      fontSize: 11.5,
                      color: OrinColor.ink2,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Saved to ${Session.api.downloadFolder.path.isEmpty ? 'the downloads folder' : _prettyPath(Session.api.downloadFolder.path)}',
                    style: OrinType.caption.copyWith(
                      fontSize: 10.5,
                      color: OrinColor.ink3,
                    ),
                  ),
                  const SizedBox(height: OrinSpace.x4),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'You can change the folder in Settings · Downloads.',
                          style: OrinType.caption.copyWith(
                            fontSize: 10.5,
                            color: OrinColor.ink3,
                          ),
                        ),
                      ),
                      const SizedBox(width: OrinSpace.x3),
                      GestureDetector(
                        onTap: video == null
                            ? null
                            : () => widget.onConfirm(
                                  DownloadChoice(
                                    maxHeight: video.height,
                                    audioQuality: _audio ?? 'normal',
                                    videoLabel: video.label,
                                    audioLabel: audioLabel,
                                    bytes: _totalBytes,
                                  ),
                                ),
                        child: Opacity(
                          opacity: video == null ? .4 : 1,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 11,
                            ),
                            decoration: BoxDecoration(
                              gradient: OrinColor.brandGradient,
                              borderRadius: BorderRadius.circular(
                                OrinRadius.pill,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                OrinIcon(
                                  OrinIcons.download,
                                  size: 16,
                                  color: OrinColor.onBrand,
                                ),
                                const SizedBox(width: 7),
                                Text(
                                  'Download',
                                  style: OrinType.body.copyWith(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: OrinColor.onBrand,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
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

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          text.toUpperCase(),
          style: OrinType.caption.copyWith(
            fontSize: 10,
            letterSpacing: 1.3,
            color: OrinColor.ink3,
            fontWeight: FontWeight.w700,
          ),
        ),
      );

  static String _prettyPath(String path) {
    final home = Platform.environment['HOME'] ?? '';
    if (home.isNotEmpty && path.startsWith(home)) {
      return '~${path.substring(home.length)}';
    }
    return path;
  }
}

/// A quality pill: the name on top, the size under it.
class _ChoiceChip extends StatelessWidget {
  const _ChoiceChip({
    required this.label,
    required this.detail,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String detail;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: OrinMotion.fast,
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? OrinColor.brand1 : OrinColor.fillMid,
          borderRadius: BorderRadius.circular(OrinRadius.sm),
          border: Border.all(
            color: selected ? OrinColor.brand1 : OrinColor.glassEdge,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: OrinType.body.copyWith(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: selected ? OrinColor.onBrand : OrinColor.ink,
              ),
            ),
            const SizedBox(height: 1),
            Text(
              detail,
              style: OrinType.caption.copyWith(
                fontSize: 10,
                color: selected
                    ? OrinColor.onBrand.withValues(alpha: .75)
                    : OrinColor.ink3,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
