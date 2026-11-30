import 'package:material_ui/material_ui.dart';

import '../../design/orin_glass.dart';
import '../../design/orin_icon.dart';
import '../../design/orin_icons.dart';
import '../../design/tokens.dart';

/// The Download action, as a live indicator.
///
/// Idle it is a normal pill. While a download runs the glyph becomes a ring that
/// fills clockwise with the progress, the label becomes the percentage, and the
/// whole pill tints with the accent; done it shows a check and reads "Saved".
/// The ring is drawn, not simulated: [progress] is the real byte fraction the
/// download manager reports.
/// The Download action, as a live indicator.
///
/// Idle it is a normal pill. While a download runs the glyph becomes a ring that
/// fills clockwise with the progress, the label becomes the percentage, and the
/// pill tints with the accent; done it shows a check and reads "Saved". The ring
/// is drawn from the real byte fraction the download manager reports.
class DownloadPill extends StatelessWidget {
  const DownloadPill({
    super.key,
    required this.state,
    required this.progress,
    required this.onTap,
    this.onCancel,
  });

  /// '' · 'queued' · 'running' · 'done' · 'failed'.
  final String state;
  final double progress;
  final VoidCallback onTap;

  /// Stops the download from the pill itself.
  ///
  /// The pill is the only download control on the screen where the download was
  /// started, so it is where a cancel belongs. Reported plainly: "when video is
  /// downloading there is no way to cancel it directly" — the queue could
  /// cancel, the button you were looking at could not.
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final running = state == 'running';
    final queued = state == 'queued';
    final done = state == 'done';
    final failed = state == 'failed';
    final active = running || done;
    // Cancel belongs to a download that exists and has not finished. A finished
    // download is deleted from the Downloads page, where the row and the file
    // are both visible.
    final cancellable = (running || queued) && onCancel != null;
    final tint = failed ? OrinColor.danger : OrinColor.brand1;

    final label = switch (state) {
      'done' => 'Saved',
      'queued' => 'Queued',
      'running' => '${(progress * 100).clamp(0, 100).round()}%',
      // A failed row used to read "Download", which is a button that looks idle
      // while a row sits in the queue marked failed. It says Retry now, and
      // tapping it retries.
      'failed' => 'Retry',
      _ => 'Download',
    };

    return GestureDetector(
      onTap: onTap,
      child: OrinGlass(
        tier: OrinGlassTier.sm,
        radius: OrinRadius.pill,
        sweep: false,
        fill: active ? OrinColor.brandGradient : null,
        padding: const EdgeInsets.symmetric(horizontal: 13),
        child: SizedBox(
          height: OrinSize.actionPill,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 20,
                height: 20,
                child: running || queued
                    ? CustomPaint(
                        painter: DownloadRingPainter(
                          progress: queued ? 0 : progress,
                          track: (active ? OrinColor.onBrand : OrinColor.ink3)
                              .withValues(alpha: .28),
                          fill: active ? OrinColor.onBrand : tint,
                        ),
                        child: Center(
                          child: done
                              ? Icon(
                                  Icons.check_rounded,
                                  size: 12,
                                  color: OrinColor.onBrand,
                                )
                              : OrinIcon(
                                  OrinIcons.download,
                                  size: 10,
                                  color: active ? OrinColor.onBrand : tint,
                                ),
                        ),
                      )
                    : Center(
                        child: OrinIcon(
                          done ? OrinIcons.check : OrinIcons.download,
                          size: 15,
                          color: active ? OrinColor.onBrand : tint,
                        ),
                      ),
              ),
              const SizedBox(width: 6),
              // AnimatedSwitcher: the percentage ticks once a second and a
              // label that jumps is the one thing that makes progress feel stuck.
              AnimatedSwitcher(
                duration: OrinMotion.fast,
                child: Text(
                  label,
                  key: ValueKey(label),
                  style: OrinType.caption.copyWith(
                    color: active ? OrinColor.onBrand : null,
                    fontWeight: active ? FontWeight.w600 : null,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (cancellable) ...[
                // A hairline, then the ×: one pill, two targets, no second widget
                // to lay out next to it on a crowded action row.
                const SizedBox(width: 8),
                Container(
                  width: 1,
                  height: 12,
                  color: OrinColor.onBrand.withValues(alpha: .35),
                ),
                const SizedBox(width: 4),
                GestureDetector(
                  onTap: onCancel,
                  behavior: HitTestBehavior.opaque,
                  child: Tooltip(
                    message: 'Cancel download',
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: Center(
                        child: OrinIcon(
                          OrinIcons.x,
                          size: 11,
                          color: OrinColor.onBrand,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class DownloadRingPainter extends CustomPainter {
  const DownloadRingPainter({
    required this.progress,
    required this.track,
    required this.fill,
  });

  final double progress;
  final Color track;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final stroke = size.width * .2;
    final centre = rect.center;
    final radius = (size.width - stroke) / 2;

    canvas.drawCircle(
      centre,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = track,
    );
    final sweep = (progress.clamp(0.0, 1.0)) * 2 * 3.14159265;
    if (sweep <= 0) return;
    canvas.drawArc(
      Rect.fromCircle(center: centre, radius: radius),
      -3.14159265 / 2,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = fill,
    );
  }

  @override
  bool shouldRepaint(DownloadRingPainter old) =>
      old.progress != progress || old.fill != fill || old.track != track;
}
