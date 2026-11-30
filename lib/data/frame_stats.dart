/// Frame-time accounting, kept pure so it can be tested without a GPU.
library;

import 'dart:ui' show FrameTiming;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/scheduler.dart' show SchedulerBinding;

/// The question this answers is not "is the app smooth" — nobody can measure
/// that headlessly — but "does the app hit the frame budget of the display it
/// is running on". A 120 Hz panel gives 8.3 ms per frame; the same frame cost
/// that is comfortable at 60 Hz is a dropped frame there, which is exactly the
/// kind of thing a 60 Hz-only codebase never notices.

/// One frame's cost, in microseconds.
class FrameSample {
  const FrameSample({required this.build, required this.raster});

  /// Time on the UI thread (build + layout + paint).
  final int build;

  /// Time on the raster thread. Either one over budget drops the frame.
  final int raster;

  int get worst => build > raster ? build : raster;
}

/// What a run of frames cost, in the terms a person sets a budget in.
class FrameSummary {
  const FrameSummary({
    required this.frames,
    required this.refreshHz,
    required this.p50Ms,
    required this.p90Ms,
    required this.p99Ms,
    required this.worstMs,
    required this.overBudget,
  });

  final int frames;
  final double refreshHz;

  /// Frame cost percentiles, in milliseconds — the worst of build and raster.
  final double p50Ms;
  final double p90Ms;
  final double p99Ms;
  final double worstMs;

  /// Frames whose cost exceeded one refresh interval.
  final int overBudget;

  /// The budget one frame has on this display.
  static double budgetMs(double refreshHz) =>
      refreshHz <= 0 ? 1000 / 60 : 1000 / refreshHz;

  double get budget => budgetMs(refreshHz);

  double get overBudgetPercent => frames == 0 ? 0 : overBudget * 100 / frames;

  /// How this display's budget compares with the 60 Hz one the app was
  /// designed against.
  double get budgetRatio => budgetMs(60) / budget;

  /// True when the app holds this display's budget: 99 % of frames fit.
  bool get holds => frames > 0 && p99Ms <= budget;

  String get headline {
    if (frames == 0) return 'No frames measured.';
    final hz = refreshHz.round();
    final fit = holds ? 'holds' : 'misses';
    return '$hz Hz · ${budget.toStringAsFixed(1)} ms budget · '
        'p99 ${p99Ms.toStringAsFixed(1)} ms — $fit';
  }
}

/// Summarises [samples] against a display that refreshes at [refreshHz].
///
/// Percentiles are nearest-rank on the sorted worst-of-two-times, which is the
/// number that decides whether a frame was dropped.
FrameSummary summarizeFrames(
  List<FrameSample> samples, {
  required double refreshHz,
}) {
  if (samples.isEmpty) {
    return FrameSummary(
      frames: 0,
      refreshHz: refreshHz,
      p50Ms: 0,
      p90Ms: 0,
      p99Ms: 0,
      worstMs: 0,
      overBudget: 0,
    );
  }
  final worst = samples.map((s) => s.worst).toList()..sort();
  double at(double p) {
    final i = ((worst.length - 1) * p).round().clamp(0, worst.length - 1);
    return worst[i] / 1000;
  }

  final budget = FrameSummary.budgetMs(refreshHz) * 1000; // µs
  return FrameSummary(
    frames: worst.length,
    refreshHz: refreshHz,
    p50Ms: at(.50),
    p90Ms: at(.90),
    p99Ms: at(.99),
    worstMs: worst.last / 1000,
    overBudget: worst.where((w) => w > budget).length,
  );
}

/// Converts the engine's [FrameTiming]s into samples.
///
/// `buildDuration` covers the UI thread and `rasterDuration` the raster thread;
/// a frame is late if either is over budget, so the two are not summed (they
/// run in parallel on different threads).
List<FrameSample> samplesFrom(List<FrameTiming> timings) => [
      for (final t in timings)
        FrameSample(
          build: t.buildDuration.inMicroseconds,
          raster: t.rasterDuration.inMicroseconds,
        ),
    ];

/// Prints the frames that miss the budget, and which thread missed it.
///
/// "The app is laggy" is not actionable; "build 4 ms, raster 180 ms" is. The
/// split matters because the fixes are opposite: a slow build means too many
/// widgets are rebuilt, a slow raster means too much is being painted (blur,
/// shadow, oversized images, software GL). One line per second at most, so a
/// permanently bad frame cannot turn the log into the problem.
abstract final class SlowFrames {
  static const _budget = Duration(milliseconds: 32);
  static DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);

  static void install() {
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  static void _onTimings(List<FrameTiming> timings) {
    Duration worstBuild = Duration.zero;
    Duration worstRaster = Duration.zero;
    for (final t in timings) {
      if (t.buildDuration > worstBuild) worstBuild = t.buildDuration;
      if (t.rasterDuration > worstRaster) worstRaster = t.rasterDuration;
    }
    final worst = worstBuild > worstRaster ? worstBuild : worstRaster;
    if (worst < _budget) return;
    final now = DateTime.now();
    if (now.difference(_last).inMilliseconds < 1000) return;
    _last = now;
    debugPrint(
      'frame: build ${worstBuild.inMilliseconds} ms · '
      'raster ${worstRaster.inMilliseconds} ms '
      '(${timings.length} frame${timings.length == 1 ? '' : 's'} batched)',
    );
  }
}
