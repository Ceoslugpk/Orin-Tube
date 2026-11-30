import 'dart:async';

import 'package:lt_core/lt_core.dart' as core;

import 'captions.dart';
import 'player_engine.dart';
import 'session.dart';
import 'sponsor_skip.dart';
import 'stream_policy.dart';

/// Starts [videoId] in an engine that already exists, with no watch page.
///
/// The mini player's previous/next buttons are the reason this exists: pressing
/// "next" in a 248 dp card must change what is playing *there*, not drag the
/// user back into a full watch page. Nothing about the resolution differs from a
/// normal open — same stream policy, same quality caps, same sponsor setup,
/// same remembered speed — so a video started from the card and the same video
/// started from the watch page are indistinguishable once running.
///
/// Kept in step with `WatchPage._load` by hand: the watch page cannot simply
/// call this, because it also needs the info *before* the open (to restore the
/// saved position and to seed its own state) and it must survive failures with
/// an error panel rather than an exception. Two readers of one pipeline is the
/// price of that; if the plan below changes, change it in both places.
///
/// Returns the resolved [core.StreamInfo], or null when the video cannot be
/// played (no DASH pair, no HLS manifest, or the engine refused it).
Future<core.StreamInfo?> launchInEngine(
  PlayerEngine engine,
  String videoId, {
  Duration startAt = Duration.zero,
}) async {
  final info = await Session.api.streams(videoId);
  final settings = Session.library.settings;

  final segments = settings.skipSponsor
      ? await Session.api.sponsors(
          videoId,
          categories: settings.sponsorCategories,
        )
      : <core.SponsorSegment>[];
  engine.skipMode = settings.skipSponsor
      ? sponsorSkipModeFromId(settings.sponsorSkipMode)
      : SponsorSkipMode.off;

  final video = Session.api.pickVideo(
    info,
    effectiveMaxHeight(
      setting: settings.maxVideoHeight,
      dataSaver: settings.dataSaver,
    ),
    codec: settings.codecPreference,
  );
  final audio = Session.api.pickAudio(info, quality: settings.audioQuality);
  final hls = info.hlsUrl;

  if (settings.playbackSpeed > 0) engine.setSpeed(settings.playbackSpeed);

  if (video != null && audio != null) {
    await engine.open(
      info,
      videoFormat: video,
      audioFormat: audio,
      startAt: startAt,
      audioOnly: settings.audioOnly,
      segments: segments,
    );
  } else if (hls != null && hls.isNotEmpty) {
    await engine.openSingle(
      info,
      url: hls,
      startAt: startAt,
      audioOnly: settings.audioOnly,
      segments: segments,
    );
  } else {
    return null;
  }

  final wanted = pickPreferredCaption(
    info.captions,
    settings.defaultCaptionLang,
  );
  if (wanted != null) unawaited(engine.setCaption(wanted));
  return info;
}
