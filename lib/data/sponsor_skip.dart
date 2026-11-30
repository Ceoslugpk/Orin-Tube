/// When to cut a sponsored segment, and when to ask.
///
/// LibreTube offers four modes and each one is a different promise:
///
/// | Mode | What the app does |
/// |---|---|
/// | off | nothing; segments are drawn on the bar and nothing else |
/// | auto | seeks past every segment without asking |
/// | manual | shows a "Skip sponsor" button and waits |
/// | once | seeks past each segment once; scrub back in and it stays put |
///
/// The difference between `auto` and `once` is the one people actually argue
/// about: `auto` treats re-watching a sponsor as a mistake to correct, `once`
/// treats it as a decision. Both exist here, and the decision is a pure function
/// so it can be tested without a player.
library;

import 'package:lt_core/lt_core.dart' as core;

enum SponsorSkipMode {
  off,

  /// Cut every segment, every time you scrub into it.
  auto,

  /// Offer a button; never move the playhead on your behalf.
  manual,

  /// Cut each segment the first time only.
  once,
}

const sponsorSkipModeIds = <SponsorSkipMode, String>{
  SponsorSkipMode.off: 'off',
  SponsorSkipMode.auto: 'auto',
  SponsorSkipMode.manual: 'manual',
  SponsorSkipMode.once: 'once',
};

String sponsorSkipModeId(SponsorSkipMode mode) => sponsorSkipModeIds[mode]!;

/// Parses a stored id. Unknown values become [SponsorSkipMode.auto], which is
/// what this app did before the setting existed — a newer build's mode must not
/// silently stop skipping.
SponsorSkipMode sponsorSkipModeFromId(String? id) {
  for (final e in sponsorSkipModeIds.entries) {
    if (e.value == id) return e.key;
  }
  return SponsorSkipMode.auto;
}

String sponsorSkipModeLabel(SponsorSkipMode mode) => switch (mode) {
      SponsorSkipMode.off => 'Off — draw segments, never skip',
      SponsorSkipMode.auto => 'Automatic — cut every segment',
      SponsorSkipMode.manual => 'Ask — show a Skip button',
      SponsorSkipMode.once => 'Once — cut each segment the first time',
    };

/// What to do at [position].
sealed class SkipAction {
  const SkipAction();
}

/// Jump to [end]; the caller records [uuid] as handled.
class SkipNow extends SkipAction {
  const SkipNow({required this.uuid, required this.endSeconds});
  final String uuid;
  final double endSeconds;
}

/// Show a button that would skip [segment].
class SkipOffer extends SkipAction {
  const SkipOffer({required this.segment});
  final core.SponsorSegment segment;
}

/// Nothing to do.
class SkipNothing extends SkipAction {
  const SkipNothing();
}

/// The decision.
///
/// [handled] holds the uuids already skipped this session. In [SponsorSkipMode.auto]
/// the caller adds to it only to avoid seeking the same segment twice inside one
/// pass — scrubbing back into a segment still skips, which is the difference from
/// [SponsorSkipMode.once].
SkipAction decideSponsorSkip({
  required SponsorSkipMode mode,
  required Duration position,
  required List<core.SponsorSegment> segments,
  required Set<String> handled,
}) {
  if (mode == SponsorSkipMode.off || segments.isEmpty) {
    return const SkipNothing();
  }
  for (final s in segments) {
    final start = Duration(milliseconds: (s.startSeconds * 1000).round());
    final end = Duration(milliseconds: (s.endSeconds * 1000).round());
    final inside = position >= start && position < end;
    if (!inside) continue;
    if (mode == SponsorSkipMode.manual) return SkipOffer(segment: s);
    if (handled.contains(s.uuid)) {
      // Auto: already handled in this pass means we are inside it *because* we
      // seeked here (the seek lands at `end`, so this is not the case) or the
      // user scrubbed back in. Auto skips again; once does not.
      if (mode == SponsorSkipMode.auto) {
        return SkipNow(uuid: s.uuid, endSeconds: s.endSeconds);
      }
      continue;
    }
    return SkipNow(uuid: s.uuid, endSeconds: s.endSeconds);
  }
  return const SkipNothing();
}

/// The segment the manual button should offer right now, if any.
core.SponsorSegment? offeredSegment(
  List<core.SponsorSegment> segments,
  Duration position,
) {
  for (final s in segments) {
    final start = Duration(milliseconds: (s.startSeconds * 1000).round());
    final end = Duration(milliseconds: (s.endSeconds * 1000).round());
    if (position >= start && position < end) return s;
  }
  return null;
}
