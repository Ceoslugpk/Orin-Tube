/// The quality menu, and the arithmetic behind it.
///
/// Orin does not run an adaptive-bitrate ladder: it resolves one video track at
/// open time from the cap the settings give it (`data/stream_policy.dart`). So
/// the menu cannot offer "1080p" as a promise — it can only offer a ceiling.
/// These four ids are the choices a person actually makes, and each one is a
/// cap and nothing else:
///
/// * **Auto** — the default ceiling, 1080p. The picture every device can decode
///   and no phone has to downscale.
/// * **Higher** — no ceiling: whatever the video's best track is, up to 4K.
///   Honest about the cost: on a 4K file this is several Mbps.
/// * **Data saver** — 480p, the same cap the Data-saver switch uses elsewhere,
///   so the two screens cannot disagree.
/// * **A height** — an explicit ceiling, including heights below 480p that
///   data saver would never pick.
///
/// The mobile-data limit is the one rule that depends on something the app may
/// not know: whether the current connection is metered. It is expressed as a
/// parameter rather than a lookup for exactly that reason — the caller passes
/// what it knows, and `false` (treat as unmetered) is the safe assumption when
/// there is no connectivity source at all.
library;

import 'stream_policy.dart' show dataSaverHeightCap;

/// The ceiling Auto uses.
const autoQualityHeight = 1080;

/// Auto's ceiling when the connection is metered and the limit is on.
const meteredQualityHeight = dataSaverHeightCap;

const qualityAuto = 'auto';
const qualityHigher = 'higher';
const qualitySaver = 'saver';

/// The heights the expanded menu offers, smallest first.
const qualityHeights = <int>[144, 240, 360, 480, 720, 1080, 1440, 2160];

/// The quality the current settings describe, as an id the menu can tick.
///
/// Note the order of the questions: saver wins over a height because it is the
/// switch that already caps everything, and a height of zero — which is what
/// "best available" is stored as — is *Higher*, not Auto.
String qualityIdFor({required int maxVideoHeight, required bool dataSaver}) {
  if (dataSaver) return qualitySaver;
  if (maxVideoHeight <= 0) return qualityHigher;
  if (maxVideoHeight == autoQualityHeight) return qualityAuto;
  return 'h$maxVideoHeight';
}

/// A label for any quality id, including the ones the menu builds on the fly.
String qualityLabel(String id) => switch (id) {
      qualityAuto => 'Auto',
      qualityHigher => 'Higher picture quality',
      qualitySaver => 'Data saver',
      _ when id.startsWith('h') => '${id.substring(1)}p',
      _ => 'Auto',
    };

/// A one-line explanation for the row, because "Higher" without a cost is a
/// trap: it is the setting that spends data.
String qualityDetail(String id) => switch (id) {
      qualityAuto => 'Up to ${autoQualityHeight}p',
      qualityHigher => 'Best available — uses the most data',
      qualitySaver => 'Up to ${dataSaverHeightCap}p',
      _ when id.startsWith('h') => 'Up to ${id.substring(1)}p',
      _ => 'Up to ${autoQualityHeight}p',
    };

/// What the settings should become when [id] is picked.
///
/// `(maxVideoHeight, dataSaver)` — zero means no ceiling, which is how
/// [qualityHigher] is stored and what `pickVideo` already understands.
(int, bool) settingsForQuality(String id) {
  if (id == qualityHigher) return (0, false);
  if (id == qualitySaver) return (autoQualityHeight, true);
  if (id == qualityAuto) return (autoQualityHeight, false);
  if (id.startsWith('h')) {
    final height = int.tryParse(id.substring(1));
    if (height != null && height > 0) return (height, false);
  }
  return (autoQualityHeight, false);
}

/// The ceiling actually used, metered connections included.
///
/// This is the function the player calls: `qualityIdFor` is for ticking the
/// menu, this is for opening a stream.
int effectiveQualityHeight({
  required int maxVideoHeight,
  required bool dataSaver,
  bool onMobileData = false,
  bool mobileDataLimit = true,
}) {
  if (dataSaver) return meteredQualityHeight;
  if (maxVideoHeight <= 0) {
    // "Higher" is an explicit instruction: a person who asked for the best
    // picture meant it, and a metered connection does not change what they
    // asked for.
    return 0;
  }
  if (onMobileData &&
      mobileDataLimit &&
      maxVideoHeight > meteredQualityHeight) {
    return meteredQualityHeight;
  }
  return maxVideoHeight;
}

/// Whether the current pick is an explicit height, i.e. whether the "Advanced"
/// group should look expanded in the menu.
bool isExplicitHeight(String id) {
  if (!id.startsWith('h')) return false;
  final height = int.tryParse(id.substring(1));
  return height != null && qualityHeights.contains(height);
}

/// A readable name for an audio track: what the video calls it, or its
/// language, or its quality — whichever the response actually gave us.
String audioTrackLabel(Object track) {
  final name = _field(track, 'audioTrackName') as String?;
  if (name != null && name.isNotEmpty) return name;
  final quality = _field(track, 'audioQuality') as String?;
  if (quality != null && quality.isNotEmpty) {
    // 'AUDIO_QUALITY_MEDIUM' → 'Medium'
    final words = quality.replaceFirst('AUDIO_QUALITY_', '').toLowerCase();
    return words[0].toUpperCase() + words.substring(1);
  }
  return 'Original';
}

/// The second line for an audio track: its bitrate, or its codec.
String? audioTrackDetail(Object track) {
  final bitrate = _field(track, 'bitrate') as int?;
  if (bitrate != null && bitrate > 0) {
    return '${(bitrate / 1000).round()} kbit/s';
  }
  final codecs = _field(track, 'codecs') as String?;
  return (codecs == null || codecs.isEmpty) ? null : codecs;
}

/// Reading a field by name keeps this file free of a `lt_core` import for the
/// sake of two strings; a track that does not answer returns null.
Object? _field(Object o, String name) {
  try {
    return switch (name) {
      'audioTrackName' => (o as dynamic).audioTrackName as Object?,
      'audioQuality' => (o as dynamic).audioQuality as Object?,
      'bitrate' => (o as dynamic).bitrate as Object?,
      'codecs' => (o as dynamic).codecs as Object?,
      _ => null,
    };
  } catch (_) {
    return null;
  }
}
