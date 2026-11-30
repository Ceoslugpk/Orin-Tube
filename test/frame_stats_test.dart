import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/data/frame_stats.dart';

/// A 120 Hz phone gives every frame 8.33 ms. The whole point of measuring frame
/// cost as a *budget* rather than a vibe is that the same 11 ms frame is fine on
/// a 60 Hz screen and a dropped one at 120 — so the numbers here are asserted
/// against both refresh rates.
void main() {
  FrameSample ms(double v) => FrameSample(
        build: (v * 1000).round(),
        raster: (v * 1000).round(),
      );

  test('percentiles are nearest-rank on the worst of the two threads', () {
    // build and raster run in parallel, so a frame costs the slower of them —
    // not the sum. Anything else over-reports every frame.
    final samples = [
      const FrameSample(build: 4000, raster: 9000),
      const FrameSample(build: 8000, raster: 2000),
      const FrameSample(build: 12000, raster: 1000),
    ];
    final s = summarizeFrames(samples, refreshHz: 60);
    expect(s.worstMs, 12);
    expect(s.p50Ms, 9);
    expect(s.frames, 3);
  });

  test('the budget follows the display', () {
    expect(FrameSummary.budgetMs(60), closeTo(16.67, .01));
    expect(FrameSummary.budgetMs(120), closeTo(8.33, .01));
    expect(FrameSummary.budgetMs(0), closeTo(16.67, .01));
  });

  test('the same frames pass at 60 Hz and fail at 120 Hz', () {
    final samples = [for (var i = 0; i < 20; i++) ms(11)];
    final sixty = summarizeFrames(samples, refreshHz: 60);
    final oneTwenty = summarizeFrames(samples, refreshHz: 120);
    expect(sixty.overBudget, 0);
    expect(sixty.holds, isTrue);
    expect(oneTwenty.overBudget, 20);
    expect(oneTwenty.holds, isFalse);
    expect(oneTwenty.overBudgetPercent, 100);
  });

  test('holds means the 99th percentile fits', () {
    final samples = [
      for (var i = 0; i < 99; i++) ms(5),
      ms(20), // one bad frame in a hundred
    ];
    final s = summarizeFrames(samples, refreshHz: 120);
    expect(s.p99Ms, closeTo(5, .01));
    expect(s.holds, isTrue);
    expect(s.overBudget, 1);
  });

  test('every display state has a headline', () {
    expect(
      summarizeFrames(const [], refreshHz: 120).headline,
      contains('No frames'),
    );
    final h = summarizeFrames([ms(4), ms(5)], refreshHz: 120).headline;
    expect(h, contains('120 Hz'));
    expect(h, contains('8.3 ms budget'));
  });

  test('the 120 Hz budget is half the 60 Hz one', () {
    final s = summarizeFrames([ms(4)], refreshHz: 120);
    expect(s.budgetRatio, closeTo(2, .001));
  });
}
