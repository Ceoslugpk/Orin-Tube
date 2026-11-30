/// What resolution and audio bitrate to open, once the user's preferences are
/// applied to a video's actual stream list.
///
/// Two knobs, both pure functions so the answer can be tested without a network:
///
/// * **Data saver** — a hard cap. It is a *cap*, not a target: on a video that
///   only offers 240p, data saver still plays 240p. What it must never do is
///   pick 1080p because the setting says 1080p.
/// * **Audio quality** — low/normal/high, expressed as a bitrate ceiling in
///   kbit/s so it applies to AAC and Opus alike.
library;

/// Video heights most people mean by "data saver" is 480p: the picture still
/// reads on a phone, and it is roughly a quarter of 1080p's bitrate.
const dataSaverHeightCap = 480;

/// Audio ceilings, in kbit/s. `high` is deliberately no ceiling — YouTube's best
/// audio is ~160 kbit/s Opus and clamping above that would be theatre.
const audioQualityCeilings = <String, int>{
  'low': 64,
  'normal': 128,
  'high': 0,
};

const audioQualityChoices = <(String, String)>[
  ('low', 'Low'),
  ('normal', 'Normal'),
  ('high', 'High'),
];

/// The height cap that should actually be used.
///
/// [setting] is the user's resolution preference; [dataSaver] caps it at
/// [dataSaverHeightCap]. A non-positive [setting] means "no cap" and is
/// preserved as such when data saver is off.
int effectiveMaxHeight({required int setting, required bool dataSaver}) {
  if (!dataSaver) return setting;
  if (setting <= 0) return dataSaverHeightCap;
  return setting < dataSaverHeightCap ? setting : dataSaverHeightCap;
}

/// The bitrate ceiling for an audio quality id, or 0 for "no ceiling".
int audioCeilingFor(String? quality) =>
    audioQualityCeilings[quality] ?? audioQualityCeilings['normal']!;

/// Whether a track at [bitrateKbps] is allowed by [quality]. A track with no
/// advertised bitrate is always allowed: refusing to play because metadata is
/// missing is a worse outcome than playing a stream a little too rich.
bool audioAllowed(int? bitrateKbps, String quality) {
  final ceiling = audioCeilingFor(quality);
  if (ceiling == 0 || bitrateKbps == null || bitrateKbps <= 0) return true;
  return bitrateKbps <= ceiling;
}

/// A short description for the settings row and the diagnostics screen.
String streamPolicySummary({
  required int maxVideoHeight,
  required bool dataSaver,
  required String audioQuality,
}) {
  final h = effectiveMaxHeight(setting: maxVideoHeight, dataSaver: dataSaver);
  final video = h <= 0 ? 'best available' : 'up to ${h}p';
  final audio = switch (audioQuality) {
    'low' => 'low audio',
    'high' => 'best audio',
    _ => 'normal audio',
  };
  return dataSaver ? '$video (data saver is on), $audio' : '$video, $audio';
}

/// The cap after the connection has had its say.
///
/// A slow link should not be handed 1080p it cannot sustain: the picture stalls,
/// the audio drops, and the app looks broken rather than slow. Capping at
/// [slowNetworkHeightCap] trades sharpness for continuity, which is the trade a
/// viewer makes every time. The user's own cap still wins when it is lower.
const slowNetworkHeightCap = 480;

int capForNetwork(int height, {required bool slow}) {
  if (!slow) return height;
  if (height <= 0) return slowNetworkHeightCap;
  return height < slowNetworkHeightCap ? height : slowNetworkHeightCap;
}
