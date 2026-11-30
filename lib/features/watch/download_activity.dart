import 'package:material_ui/material_ui.dart';

import '../../data/download_queue.dart';
import '../../data/models.dart';
import '../../data/session.dart';
import '../../design/orin_icon.dart';
import '../../design/orin_icons.dart';
import '../../design/orin_overlays.dart';
import '../../design/tokens.dart';
import 'download_sheet.dart' show formatBytes;

/// What the user asked the download status sheet to do.
enum DownloadAction {
  /// Stop this download for good (the bytes already on disk are deleted).
  cancel,

  /// Delete a finished download.
  delete,

  /// Leave the player and go look at the whole queue.
  openDownloads,
}

/// The sheet behind the download pill while something is downloading.
///
/// The complaint that produced it was exact: *"when video is downloading there
/// is no way to cancel it directly"*. The queue could cancel — `cancel() had
/// existed for rounds — but the only control that reached it was a bare trash
/// glyph on the Downloads tab, two navigations away from the video you had just
/// queued, and the watch page's own pill opened the quality sheet again
/// instead, which re-queued the item it was already downloading.
///
/// So this sheet answers the three questions a download actually raises: how far
/// along is it, how long will it take, and how do I stop it. The destructive
/// action is a labelled button, not a glyph, and it does not ask "are you sure"
/// — cancelling is cheap and the caller offers an undo.
///
/// The sheet reports its intent rather than acting on it for cancel/delete,
/// because those need the player's context for the undo toast. Pausing the
/// queue it does itself: that is global state with no follow-up.
Future<DownloadAction?> showDownloadActivitySheet(
  BuildContext context, {
  required String videoId,
}) {
  return showOrinSheet<DownloadAction>(
    context: context,
    maxWidth: 480,
    builder: (sheetContext) => DownloadActivitySheet(
      videoId: videoId,
      onClose: () => Navigator.of(sheetContext).pop(),
      onAction: (action) => Navigator.of(sheetContext).pop(action),
    ),
  );
}

class DownloadActivitySheet extends StatelessWidget {
  const DownloadActivitySheet({
    super.key,
    required this.videoId,
    required this.onClose,
    required this.onAction,
  });

  final String videoId;
  final VoidCallback onClose;
  final ValueChanged<DownloadAction> onAction;

  @override
  Widget build(BuildContext context) {
    final queue = Session.queue;
    // Both notifiers: row changes arrive through the library, but pausing the
    // queue only notifies the queue itself.
    return AnimatedBuilder(
      animation: Listenable.merge([Session.library, queue]),
      builder: (context, _) {
        final entry = queue.entryOf(videoId);
        if (entry == null) {
          // The item finished or was cancelled while the sheet was open.
          return OrinSheetFrame(
            title: 'Download',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'This download is no longer in the queue.',
                  style: OrinType.body.copyWith(fontSize: 12.5),
                ),
                const SizedBox(height: OrinSpace.x4),
                _SheetButton(label: 'Close', onTap: onClose),
              ],
            ),
          );
        }

        final running = entry.state == 'running';
        final queued = entry.state == 'queued';
        final failed = entry.state == 'failed';
        final paused = queue.isPaused && queued;
        final tint = failed ? OrinColor.danger : OrinColor.brand1;

        return OrinSheetFrame(
          title: 'Download',
          subtitle: entry.title,
          trailing: GestureDetector(
            onTap: onClose,
            child: const SizedBox(
              width: 32,
              height: 32,
              child: Center(child: OrinIcon(OrinIcons.x, size: 16)),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _stateLine(
                entry,
                running: running,
                queued: queued,
                paused: paused,
                tint: tint,
              ),
              const SizedBox(height: OrinSpace.x2),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  // A queued item has no fraction to show yet, so the bar
                  // animates instead of sitting at a confident 0 %.
                  value: running || entry.isDone ? entry.progress : null,
                  minHeight: 4,
                  backgroundColor: OrinColor.fillMid,
                  valueColor: AlwaysStoppedAnimation(tint),
                ),
              ),
              const SizedBox(height: OrinSpace.x2),
              Text(
                _bytesLine(entry, queue: queue, running: running),
                style: OrinType.numeric.copyWith(
                  fontSize: 11,
                  color: OrinColor.ink3,
                ),
              ),
              const SizedBox(height: OrinSpace.x4),
              Wrap(
                spacing: OrinSpace.x2,
                runSpacing: OrinSpace.x2,
                children: [
                  if (!entry.isDone)
                    _SheetButton(
                      label: running ? 'Cancel download' : 'Remove from queue',
                      icon: OrinIcons.x,
                      danger: true,
                      onTap: () => onAction(DownloadAction.cancel),
                    ),
                  if (entry.isDone)
                    _SheetButton(
                      label: 'Delete file',
                      icon: OrinIcons.trash,
                      danger: true,
                      onTap: () => onAction(DownloadAction.delete),
                    ),
                  if (failed)
                    _SheetButton(
                      label: 'Retry',
                      icon: OrinIcons.repeat,
                      onTap: () => queue.retry(videoId),
                    ),
                  if (queued)
                    _SheetButton(
                      label: paused ? 'Resume queue' : 'Pause queue',
                      icon: paused ? OrinIcons.play : OrinIcons.pause,
                      onTap: paused ? queue.resume : queue.pause,
                    ),
                  _SheetButton(
                    label: 'Open downloads',
                    icon: OrinIcons.folder,
                    primary: true,
                    onTap: () => onAction(DownloadAction.openDownloads),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _stateLine(
    DownloadEntry entry, {
    required bool running,
    required bool queued,
    required bool paused,
    required Color tint,
  }) {
    var label = entry.state;
    var detail = '';
    var icon = OrinIcons.download;
    if (running) {
      label = 'Downloading';
      detail = '${(entry.progress * 100).clamp(0, 100).round()} %';
    } else if (queued) {
      label = paused ? 'Queue paused' : 'Waiting in the queue';
      detail = paused ? 'Nothing is downloading' : 'Next in line';
      icon = paused ? OrinIcons.pause : OrinIcons.queue;
    } else if (entry.isDone) {
      label = 'Saved for offline';
      detail = 'Ready with no network';
      icon = OrinIcons.check;
    } else if (entry.state == 'failed') {
      label = 'Download failed';
      detail = 'The transfer stopped early';
      icon = OrinIcons.info;
    }
    return Row(
      children: [
        OrinIcon(icon, size: 15, color: tint),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            style: OrinType.body.copyWith(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (detail.isNotEmpty)
          Text(
            detail,
            style: OrinType.numeric.copyWith(
              fontSize: 11.5,
              color: OrinColor.ink2,
            ),
          ),
      ],
    );
  }

  String _bytesLine(
    DownloadEntry entry, {
    required DownloadQueue queue,
    required bool running,
  }) {
    if (entry.totalBytes <= 0) {
      return entry.isDone ? formatBytes(entry.receivedBytes) : 'size unknown';
    }
    final of = '${formatBytes(entry.receivedBytes)} of '
        '${formatBytes(entry.totalBytes)}';
    if (!running) return of;
    final speed = queue.activeSpeed;
    final eta = queue.activeEta;
    if (speed == null || eta == null) return of;
    return '$of · ${formatBytes(speed.round())}/s · ${_clock(eta)} left';
  }

  static String _clock(Duration d) {
    if (d.inSeconds < 60) return '${d.inSeconds} s';
    final m = d.inMinutes;
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}

/// A pill button inside the sheet body.
class _SheetButton extends StatelessWidget {
  const _SheetButton({
    required this.label,
    required this.onTap,
    this.icon,
    this.primary = false,
    this.danger = false,
  });

  final String label;
  final VoidCallback onTap;
  final String? icon;
  final bool primary;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final Color text = primary
        ? OrinColor.onBrand
        : danger
            ? OrinColor.danger
            : OrinColor.ink;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        // A flat pill, not another glass panel: it sits *on* the sheet's own
        // blur, and a second backdrop sample for a 30 px button would cost a
        // BackdropFilter and break the one-panel rule the design doc sets.
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          gradient: primary ? OrinColor.brandGradient : null,
          color: primary
              ? null
              : danger
                  ? OrinColor.danger.withValues(alpha: .12)
                  : OrinColor.fillSoft,
          borderRadius: BorderRadius.circular(OrinRadius.pill),
          border: Border.all(
            color: primary
                ? Colors.transparent
                : danger
                    ? OrinColor.danger.withValues(alpha: .45)
                    : OrinColor.glassEdge,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              OrinIcon(
                icon!,
                size: 14,
                color: primary ? OrinColor.onBrand : text,
              ),
              const SizedBox(width: 7),
            ],
            Text(
              label,
              style: OrinType.caption.copyWith(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: text,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
