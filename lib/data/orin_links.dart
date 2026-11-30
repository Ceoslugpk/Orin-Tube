/// Deep-link parsing: what a link means, with no UI in the way.
///
/// Deliberately Flutter-free and dependency-free. Two reasons, and the second is
/// the one that bit: (1) a parser that needs a widget tree cannot be tested as a
/// parser, and (2) importing the pages from here pulled the whole app into the
/// test compile — 9 seconds of kernel for eleven lines of URL parsing, and on a
/// small machine it simply never finished. The navigation side lives next door in
/// `app/deep_links.dart`.

library;

/// Where a link wants to go.
///
/// A sealed class rather than a `Map`, because the router has to *decide*
/// something for every case and a typo in a string key is invisible until
/// somebody taps a link in a chat app and nothing happens.
sealed class OrinLink {
  const OrinLink();
}

/// A canonical watch URL, optionally at a position.
///
/// The timecode form is `t=<seconds>` — the same key [parseOrinLink] reads, so a
/// link the app produces is a link the app can open.
String watchUrl(String videoId, {Duration? at}) {
  final base = 'https://www.youtube.com/watch?v=$videoId';
  final seconds = at?.inSeconds ?? 0;
  return seconds > 0 ? '$base&t=$seconds' : base;
}

class WatchLink extends OrinLink {
  const WatchLink(this.videoId, {this.startAt});
  final String videoId;
  final Duration? startAt;
}

/// `youtube.com/shorts/ID` — opens the vertical Shorts feed at that video,
/// which is what the link promises. Everything else that carries a video id
/// (watch, youtu.be, live, embed) still opens the watch page.
class ShortsLink extends OrinLink {
  const ShortsLink(this.videoId);
  final String videoId;
}

class ChannelLink extends OrinLink {
  const ChannelLink(this.channelId);
  final String channelId;
}

class PlaylistLink extends OrinLink {
  const PlaylistLink(this.playlistId);
  final String playlistId;
}

class SearchLink extends OrinLink {
  const SearchLink(this.query);
  final String query;
}

/// Parses everything Orin claims to handle:
///
/// ```
/// orintube://watch?v=ID&t=90     orintube://channel/UC…   orintube://playlist/PL…
/// https://youtu.be/ID?t=1m30s    https://www.youtube.com/watch?v=ID&t=90
/// https://www.youtube.com/shorts/ID   …/live/ID   …/embed/ID
/// https://www.youtube.com/@handle     …/channel/UC…   …/c/name   …/user/name
/// https://www.youtube.com/playlist?list=PL…
/// ```
///
/// Returns null rather than throwing: an unknown link is not an error, it is a
/// link this app does not handle, and the shell stays where it was.
OrinLink? parseOrinLink(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;
  final uri = Uri.tryParse(trimmed);
  if (uri == null || uri.scheme.isEmpty) return null;

  final scheme = uri.scheme.toLowerCase();
  final isWeb = scheme == 'http' || scheme == 'https';
  final isOurs = scheme == 'orintube' || scheme == 'orin';
  if (!isWeb && !isOurs) return null;

  // Only YouTube's own hosts. An `example.com/watch?v=…` is not ours to open,
  // and quietly pushing a player for it would be a lie about what happened.
  const youtubeHosts = {
    'youtube.com',
    'www.youtube.com',
    'm.youtube.com',
    'music.youtube.com',
    'youtu.be',
    'www.youtu.be',
    'youtube-nocookie.com',
    'www.youtube-nocookie.com',
  };
  if (isWeb && !youtubeHosts.contains(uri.host.toLowerCase())) return null;

  // `orintube://watch?v=…` parses with host = 'watch'; `orintube:///watch?v=`
  // with an empty host and a path segment. Normalise both.
  final host = uri.host.toLowerCase();
  final segments = [
    if (host.isNotEmpty) host,
    ...uri.pathSegments.where((s) => s.isNotEmpty),
  ];
  if (segments.isEmpty) return null;

  final q = uri.queryParameters;
  final idPattern = RegExp(r'^[A-Za-z0-9_-]{11}$');

  // ── watch ────────────────────────────────────────────────────────────────
  final v = q['v'];
  if (v != null && idPattern.hasMatch(v)) {
    return WatchLink(v, startAt: _timeFromQuery(q));
  }
  if (segments.length >= 2 && segments.first == 'watch') {
    final candidate = segments[1];
    if (idPattern.hasMatch(candidate)) {
      return WatchLink(candidate, startAt: _timeFromQuery(q));
    }
  }

  // ── short forms: youtu.be/ID, /shorts/ID, /live/ID, /embed/ID ────────────
  if (segments.first == 'youtu.be' && segments.length >= 2) {
    if (idPattern.hasMatch(segments[1])) {
      return WatchLink(segments[1], startAt: _timeFromQuery(q));
    }
  }
  final shortsAt = segments.indexOf('shorts');
  if (shortsAt >= 0 &&
      shortsAt + 1 < segments.length &&
      idPattern.hasMatch(segments[shortsAt + 1])) {
    return ShortsLink(segments[shortsAt + 1]);
  }
  for (final prefix in const ['live', 'embed', 'v']) {
    final i = segments.indexOf(prefix);
    if (i >= 0 &&
        i + 1 < segments.length &&
        idPattern.hasMatch(segments[i + 1])) {
      return WatchLink(segments[i + 1], startAt: _timeFromQuery(q));
    }
  }

  // ── playlist ─────────────────────────────────────────────────────────────
  final list = q['list'];
  if (list != null && list.isNotEmpty) {
    // A watch link with a list is a watch link; the playlist is context.
    return PlaylistLink(list);
  }
  final playlistAt = segments.lastIndexOf('playlist');
  if (playlistAt >= 0 &&
      playlistAt + 1 < segments.length &&
      segments[playlistAt + 1].isNotEmpty) {
    return PlaylistLink(segments[playlistAt + 1]);
  }

  // ── channel: @handle, /channel/UC…, /c/name, /user/name ──────────────────
  final first = segments.first;
  final handle = segments.firstWhere(
    (s) => s.startsWith('@') && s.length > 1,
    orElse: () => '',
  );
  if (handle.isNotEmpty) return ChannelLink(handle);
  for (final prefix in const ['channel', 'c', 'user']) {
    final i = segments.indexOf(prefix);
    if (i >= 0 && i + 1 < segments.length && segments[i + 1].isNotEmpty) {
      return ChannelLink(segments[i + 1]);
    }
  }

  // ── search: orintube://search?q=… ────────────────────────────────────────
  if (first == 'search') {
    final query = q['q'] ?? q['query'] ?? '';
    if (query.trim().isNotEmpty) return SearchLink(query.trim());
  }
  final t = q['q'];
  if (t != null && t.trim().isNotEmpty && isOurs) return SearchLink(t.trim());

  return null;
}

/// `t=90`, `t=1m30s`, `t=90s`, or `start=90`. YouTube uses all of these.
Duration? _timeFromQuery(Map<String, String> q) {
  final raw = q['t'] ?? q['start'];
  if (raw == null || raw.isEmpty) return null;
  final plain = int.tryParse(raw);
  if (plain != null) return Duration(seconds: plain);
  if (RegExp(r'^\d+$').hasMatch(raw)) {
    return Duration(seconds: int.parse(raw));
  }
  if (RegExp(r'^\d+[hms]').hasMatch(raw)) {
    var total = 0;
    for (final match in RegExp(r'(\d+)([hms])').allMatches(raw)) {
      final value = int.parse(match.group(1)!);
      total += switch (match.group(2)) {
        'h' => value * 3600,
        'm' => value * 60,
        _ => value,
      };
    }
    return total == 0 ? null : Duration(seconds: total);
  }
  return null;
}

/// The link a desktop launch should open, taken from the process arguments.
///
/// `orin-tube orintube://watch?v=ID` is what the `.desktop` file's `Exec=… %U`
/// produces when the app is chosen from a browser, so the first argument that
/// parses is the one to open. Everything else is ignored on purpose:
///
/// * flags (`--verbose`, `-h`) are not links, and treating an unknown argument as
///   one would open a page for a typo;
/// * `flutter`/`dart` passes its own arguments through the same list, so the
///   first *parsable* argument wins rather than the first argument, full stop.
///
/// Returns null when nothing in the list is a link this app handles — the window
/// opens on Home, which is what a plain `orin-tube` launch does.
String? launchLinkFrom(List<String> args) {
  for (final arg in args) {
    final trimmed = arg.trim();
    if (trimmed.isEmpty) continue;
    if (parseOrinLink(trimmed) != null) return trimmed;
  }
  return null;
}
