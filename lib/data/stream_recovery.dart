import 'diagnostics.dart';

/// The failure that is not a failure: a stream URL that went stale.
///
/// A googlevideo URL is signed and carries an `expire=` stamp. One resolved
/// while the feed was loading — minutes before the player ever used it — is dead
/// on arrival, and mpv says so in the only words it has:
///
///     video: Failed to open https://rr2---sn-….googlevideo.com/videoplayback?expire=…
///
/// Reporting that to the user as "Cannot play this video" is wrong twice over:
/// the video is fine, and the connection is fine. The URL simply has a birthday.
/// Re-resolving the stream returns a working one, so the app answers this case
/// with one automatic retry on a freshly resolved URL, and only shows the error
/// card if the fresh one fails too.
///
/// The markers are deliberately about *links*, not about playback: an audio
/// filter mpv does not have, a decoder rejecting a codec, or a video with no
/// tracks at all must still reach the user, because re-resolving those changes
/// nothing and hides what happened.
const List<String> staleLinkMarkers = <String>[
  // The signed CDN host. The single most reliable marker there is.
  'googlevideo.com',
  // mpv's own phrasing when it cannot open a URL it was handed.
  'failed to open',
  // What the CDN answers with, once the signature has expired.
  '403 forbidden',
  'http error 403',
  // Any URL that still carries its expiry in the text.
  'expire=',
];

/// Whether [message] — a player error, a caught exception, mpv's stderr — is the
/// stale-link case described in [staleLinkMarkers].
///
/// A pure function because this is exactly the rule that quietly rots: it is
/// cheap to test and it decides whether the user sees a raw URL or a video.
bool isStaleStreamLink(String? message) {
  if (message == null) return false;
  final text = message.toLowerCase().trim();
  if (text.isEmpty) return false;
  for (final marker in staleLinkMarkers) {
    if (text.contains(marker)) return true;
  }
  return false;
}

/// The one line shown while the retry happens. A toast, not a dialog: nothing
/// is required of the user, and the picture is coming back on its own.
const String staleLinkToast = 'Reconnecting with a fresh link';

/// How many automatic re-resolves a surface gets before it is allowed to show
/// the error card.
///
/// One. A loop of silent retries is a lie — if a fresh link fails too, the
/// problem is real and the user is entitled to see it.
const int staleLinkRetries = 1;

/// Puts the retry in the Diagnostics list, where the failure mode it replaces
/// used to be the only thing that showed up.
void recordStaleLinkRetry({required String where, String? error}) {
  Diagnostics.record('$where link', 'stale, re-resolved once: ${error ?? ''}');
}
