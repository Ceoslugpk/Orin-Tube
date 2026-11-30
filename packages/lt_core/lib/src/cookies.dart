// Cookie support: the one thing on the client side that actually clears
// YouTube's "Sign in to confirm you're not a bot" wall.
//
// The wall is IP- and session-scored, not per-video and not fixable by trying
// harder: on the same network one video resolves and the next is refused, and it
// comes back when the scoring changes. What does clear it is being signed in,
// which is why YouTube's own error message says so. A `cookies.txt` exported from
// a browser that is signed in to YouTube is enough — the same trick yt-dlp
// documents.
//
// No login flow, no password, no OAuth: the file is the user's, read-only, and it
// never leaves the machine. Expired session cookies are dropped, and a jar with
// no auth cookie is reported as "not signed in" rather than quietly failing later
// with the same error it was supposed to fix.
import 'dart:io';

/// A Netscape-format cookie file, filtered to the hosts innertube talks to.
class CookieJar {
  CookieJar._(this.cookies, this.path);

  /// name → value, in file order, deduplicated by name (last wins).
  final Map<String, String> cookies;

  /// Where it was read from, for the diagnostics row. Empty for a parsed string.
  final String path;

  static const _authCookies = {
    'SAPISID',
    '__Secure-3PAPISID',
    '__Secure-1PAPISID',
    'SID',
    '__Secure-1PSID',
    'APISID',
  };

  /// Hosts whose cookies are worth sending. innertube is a `.youtube.com`
  /// endpoint, but Google hands out the session cookies under `.google.com`;
  /// both have been required in the wild, so both are kept.
  static bool _wantedHost(String domain) {
    final d = domain.toLowerCase().replaceFirst(RegExp(r'^\.'), '');
    return d.endsWith('youtube.com') ||
        d.endsWith('youtube-nocookie.com') ||
        d == 'google.com' ||
        d.endsWith('.google.com');
  }

  /// Parses a cookies.txt body. Returns null when there is nothing usable, so a
  /// caller can tell "no jar" from "empty jar" without inspecting the map.
  static CookieJar? parse(String text, {String path = ''}) {
    final out = <String, String>{};
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    for (final raw in text.split('\n')) {
      final line = raw.trimRight();
      if (line.isEmpty || line.startsWith('#')) continue;
      final f = line.split('\t');
      if (f.length < 7) continue;
      final domain = f[0];
      final expiry = int.tryParse(f[4]) ?? 0;
      final name = f[5];
      final value = f.sublist(6).join('\t');
      if (name.isEmpty || value.isEmpty) continue;
      if (!_wantedHost(domain)) continue;
      // 0 means a session cookie, which is still valid inside this process.
      if (expiry != 0 && expiry < now) continue;
      out[name] = value;
    }
    if (out.isEmpty) return null;
    return CookieJar._(out, path);
  }

  /// Reads [path] if it exists. Never throws: a missing or unreadable file is a
  /// normal state (most people do not have one yet), not an error to surface.
  static CookieJar? fromFile(String path) {
    try {
      final file = File(path);
      if (!file.existsSync()) return null;
      return parse(file.readAsStringSync(), path: path);
    } catch (_) {
      return null;
    }
  }

  /// The first of [candidates] that parses. Lets the app look in the obvious
  /// places without asking the user to configure anything.
  static CookieJar? firstOf(List<String> candidates) {
    for (final path in candidates) {
      final jar = fromFile(path);
      if (jar != null) return jar;
    }
    return null;
  }

  /// `Cookie:` header value, or null when there is nothing to send.
  String? get header =>
      cookies.isEmpty ? null : cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');

  /// A jar with a Google auth cookie belongs to a signed-in session, which is
  /// what changes YouTube's mind about the wall. `SID` alone can be a logged-out
  /// cookie, so the SAPISID family is what counts.
  bool get signedIn => _authCookies.any(cookies.containsKey) &&
      (cookies.containsKey('SAPISID') ||
          cookies.containsKey('__Secure-3PAPISID') ||
          cookies.containsKey('__Secure-1PAPISID'));

  /// One line for the Settings screen and the diagnostics log.
  String describe() => cookies.isEmpty
      ? 'no cookies'
      : '${cookies.length} cookies, '
          '${signedIn ? 'signed in' : 'not signed in'}';
}
