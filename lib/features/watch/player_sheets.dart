import 'package:lt_core/lt_core.dart' as core;
import 'package:material_ui/material_ui.dart';

import '../../design/orin_icon.dart';
import '../../design/orin_icons.dart';
import '../../design/tokens.dart';
import '../../data/player_engine.dart';

/// The three sheets the player chrome opens: captions, sleep timer, chapters.
///
/// They are one file because they share a frame — a glass sheet that rises from
/// the bottom edge on a phone and centres on a desktop window, dismissible by
/// tapping the scrim or dragging the handle. All three are pure UI over state
/// the engine already owns, so nothing here duplicates player logic.

Future<T?> _showSheet<T>(
  BuildContext context, {
  required String title,
  required String subtitle,
  required Widget body,
}) {
  final wide = MediaQuery.sizeOf(context).width > 760;
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: OrinColor.scrim,
    isScrollControlled: true,
    builder: (context) => Align(
      alignment: wide ? Alignment.center : Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: wide ? 460 : double.infinity),
        child: Container(
          decoration: BoxDecoration(
            color: OrinColor.bg1,
            borderRadius: BorderRadius.circular(OrinRadius.lg),
            border: Border.all(color: OrinColor.glassEdge),
            boxShadow: OrinShadow.glass,
          ),
          padding: const EdgeInsets.fromLTRB(
            OrinSpace.x5,
            OrinSpace.x3,
            OrinSpace.x5,
            OrinSpace.x5,
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: OrinColor.fillStrong,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: OrinSpace.x4),
                Text(
                  title,
                  style: OrinType.title.copyWith(fontSize: 17),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: OrinType.caption.copyWith(fontSize: 11, height: 1.35),
                ),
                const SizedBox(height: OrinSpace.x4),
                body,
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

Widget _option({
  required String title,
  String? trailing,
  required bool selected,
  required VoidCallback onTap,
  Widget? leading,
}) =>
    GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(
          horizontal: OrinSpace.x3,
          vertical: 12,
        ),
        decoration: BoxDecoration(
          gradient: selected ? OrinColor.brandGradient : null,
          color: selected ? null : OrinColor.fillSoft,
          borderRadius: BorderRadius.circular(OrinRadius.sm),
          border: Border.all(
            color: selected ? Colors.transparent : OrinColor.glassEdge,
          ),
        ),
        child: Row(
          children: [
            if (leading != null) ...[leading, const SizedBox(width: 10)],
            Expanded(
              child: Text(
                title,
                style: OrinType.body.copyWith(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? OrinColor.onBrand : OrinColor.ink,
                ),
              ),
            ),
            if (trailing != null)
              Text(
                trailing,
                style: OrinType.caption.copyWith(
                  fontSize: 11,
                  color: selected ? OrinColor.onBrand : OrinColor.ink3,
                ),
              ),
            if (selected) ...[
              const SizedBox(width: 8),
              OrinIcon(
                OrinIcons.check,
                size: 15,
                color: OrinColor.onBrand,
              ),
            ],
          ],
        ),
      ),
    );

/// Subtitle picker. Options come straight from the player response, so an
/// auto-generated track is labelled as such rather than passed off as authored.
Future<core.Caption?> showCaptionsSheet(
  BuildContext context, {
  required List<core.Caption> captions,
  required core.Caption? current,
  void Function(core.Caption)? onDownload,
}) {
  if (captions.isEmpty) {
    return _showSheet<core.Caption>(
      context,
      title: 'Subtitles',
      subtitle: 'No subtitle tracks were published for this video.',
      body: Text(
        'Orin does not auto-transcribe — captions are whatever the uploader or '
        'YouTube provided.',
        style: OrinType.caption.copyWith(fontSize: 11, height: 1.4),
      ),
    );
  }
  final languages = <String>{
    for (final c in captions) c.languageCode,
  }.length;
  return _showSheet<core.Caption?>(
    context,
    title: 'Subtitles',
    subtitle: '${captions.length} track${captions.length == 1 ? '' : 's'} · '
        '$languages language${languages == 1 ? '' : 's'}',
    body: SingleChildScrollView(
      child: Column(
        children: [
          _option(
            title: 'Off',
            selected: current == null,
            onTap: () => Navigator.of(context).pop<core.Caption?>(null),
          ),
          for (final c in captions)
            _option(
              title: c.name.isEmpty ? c.languageCode : c.name,
              trailing: c.isAutoGenerated ? 'auto-generated' : null,
              selected: current?.baseUrl == c.baseUrl,
              // Downloading must not also select the track, so this is a
              // separate tap target inside the row rather than a long-press.
              leading: onDownload == null
                  ? null
                  : GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => onDownload(c),
                      child: Padding(
                        padding: const EdgeInsets.only(right: 10, top: 2),
                        child: OrinIcon(
                          OrinIcons.download,
                          size: 15,
                          color: OrinColor.ink3,
                        ),
                      ),
                    ),
              onTap: () => Navigator.of(context).pop<core.Caption?>(c),
            ),
        ],
      ),
    ),
  );
}

/// Sleep timer. Presets are the ones people actually use; "end of video" is the
/// one that matters for a long watch.
/// Playback speed. A list, not a button that cycles: on a desktop the speed is
/// something people change deliberately and want to see before they change it.
Future<double?> showSpeedSheet(
  BuildContext context, {
  required double current,
}) {
  const rates = <double>[0.5, 0.75, 1, 1.25, 1.5, 1.75, 2];
  return _showSheet<double>(
    context,
    title: 'Playback speed',
    subtitle: current == 1
        ? 'Normal speed.'
        : 'Playing at ${current.toStringAsFixed(2).replaceAll('.00', '')}×.',
    body: Wrap(
      spacing: OrinSpace.x2,
      runSpacing: OrinSpace.x2,
      children: [
        for (final r in rates)
          GestureDetector(
            onTap: () => Navigator.of(context).pop<double>(r),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
              decoration: BoxDecoration(
                color: (r - current).abs() < .001
                    ? OrinColor.brand1
                    : OrinColor.fillSoft,
                borderRadius: BorderRadius.circular(OrinRadius.pill),
                border: Border.all(
                  color: (r - current).abs() < .001
                      ? OrinColor.brand1
                      : OrinColor.glassEdge,
                ),
              ),
              child: Text(
                r == 1 ? 'Normal' : '${r.toString().replaceAll('.0', '')}×',
                style: OrinType.caption.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: (r - current).abs() < .001
                      ? OrinColor.onBrand
                      : OrinColor.ink,
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

Future<Duration?> showSleepSheet(
  BuildContext context, {
  required Duration? remaining,
}) {
  const presets = <Duration>[
    Duration(minutes: 5),
    Duration(minutes: 15),
    Duration(minutes: 30),
    Duration(minutes: 45),
    Duration(minutes: 60),
  ];
  return _showSheet<Duration?>(
    context,
    title: 'Sleep timer',
    subtitle: remaining == null
        ? 'Pauses playback when the timer runs out. Nothing keeps running in '
            'the background.'
        : 'Pausing in ${_minutes(remaining)}.',
    body: Wrap(
      spacing: OrinSpace.x2,
      runSpacing: OrinSpace.x2,
      children: [
        for (final p in presets)
          GestureDetector(
            onTap: () => Navigator.of(context).pop<Duration?>(p),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
              decoration: BoxDecoration(
                color: OrinColor.fillSoft,
                borderRadius: BorderRadius.circular(OrinRadius.pill),
                border: Border.all(color: OrinColor.glassEdge),
              ),
              child: Text(
                '${p.inMinutes} min',
                style: OrinType.caption.copyWith(fontSize: 12),
              ),
            ),
          ),
        if (remaining != null)
          GestureDetector(
            onTap: () => Navigator.of(context).pop<Duration?>(
              const Duration(seconds: 1),
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
              decoration: BoxDecoration(
                color: OrinColor.danger.withValues(alpha: .14),
                borderRadius: BorderRadius.circular(OrinRadius.pill),
                border: Border.all(
                  color: OrinColor.danger.withValues(alpha: .4),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OrinIcon(OrinIcons.x, size: 13, color: OrinColor.danger),
                  const SizedBox(width: 6),
                  Text(
                    'Cancel timer',
                    style: OrinType.caption.copyWith(
                      fontSize: 12,
                      color: OrinColor.danger,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}

/// Chapters as a list. Tapping seeks; the current chapter is highlighted so the
/// sheet doubles as "where am I".
Future<Duration?> showChaptersSheet(
  BuildContext context, {
  required List<core.Chapter> chapters,
  required Duration position,
}) =>
    _showSheet<Duration>(
      context,
      title: 'Chapters',
      subtitle: '${chapters.length} chapters · from the video description',
      body: SingleChildScrollView(
        child: Column(
          children: [
            for (var i = 0; i < chapters.length; i++)
              Builder(
                builder: (context) {
                  final c = chapters[i];
                  final start = Duration(seconds: c.startSeconds);
                  final end = i + 1 < chapters.length
                      ? Duration(seconds: chapters[i + 1].startSeconds)
                      : null;
                  final active =
                      position >= start && (end == null || position < end);
                  return _option(
                    title: c.title,
                    trailing: _clock(start),
                    selected: active,
                    onTap: () => Navigator.of(context).pop<Duration?>(start),
                    leading: Text(
                      '${i + 1}'.padLeft(2, '0'),
                      style: OrinType.caption.copyWith(
                        fontSize: 10,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: active ? OrinColor.onBrand : OrinColor.ink3,
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );

String _clock(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60).toString().padLeft(h > 0 ? 2 : 1, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return h > 0 ? '$h:$m:$s' : '$m:$s';
}

String _minutes(Duration d) {
  final m = d.inMinutes;
  final s = d.inSeconds.remainder(60);
  if (m == 0) return '$s s';
  return s == 0 ? '$m min' : '$m min $s s';
}

/// A small glass toast used by the player for "timer set", "subtitle on", etc.
void showPlayerToast(BuildContext context, String message, {String? asset}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 2),
        backgroundColor: Colors.transparent,
        elevation: 0,
        content: Row(
          children: [
            if (asset != null) ...[
              OrinIcon(asset, size: 15, color: OrinColor.brand1),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Text(
                message,
                style: OrinType.caption.copyWith(
                  fontSize: 12,
                  color: OrinColor.ink,
                ),
              ),
            ),
          ],
        ),
      ),
    );
}

/// Re-exported so the watch page does not need a second import for the engine
/// type used by these helpers.
typedef PlayerEngineRef = PlayerEngine;
