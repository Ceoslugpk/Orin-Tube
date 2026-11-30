import 'dart:convert';
import 'dart:io';

/// Version and update checking.
///
/// LibreTube asks its own GitHub releases for a newer tag. Orin has no public
/// repository, so hard-coding `libre-tube/LibreTube` here would be a lie and
/// hard-coding `orin/orin` would 404 every time. The feed is therefore a
/// build-time parameter:
///
/// ```
/// flutter build apk --dart-define=ORIN_RELEASE_FEED=https://api.github.com/repos/<owner>/<repo>/releases/latest
/// ```
///
/// Without it the checker still runs and reports "no feed configured", which is
/// the truth for a local build — better than a spinner that never resolves.
class Updates {
  const Updates._();

  /// Matches `pubspec.yaml`'s `version:` field.
  static const String version = '0.1.0';

  /// The build number — the `+N` in `pubspec.yaml`.
  ///
  /// It exists because the release number is how you tell two installs apart.
  /// For fifteen rounds this app said "Orin Tube 0.1.0" no matter which build was
  /// installed, so after installing a new one there was no way to see that
  /// anything had changed — which is a bad thing for a release to be unable to
  /// answer, and the first question anyone asks when a fix "does not work".
  /// `test/updates_test.dart` reads `pubspec.yaml` and fails if the two drift.
  static const int build = 25;

  /// What the About row shows: a version you can compare against a download.
  static String get label => '$version · build $build';

  /// Empty in a plain build; set with `--dart-define`.
  static const String feed = String.fromEnvironment('ORIN_RELEASE_FEED');

  static bool get hasFeed => feed.isNotEmpty;

  /// Returns the newest published tag, or throws with a readable message. The
  /// caller decides how to show it; this layer never opens a browser or a store.
  static Future<ReleaseInfo?> check({HttpClient? http}) async {
    if (!hasFeed) return null;
    final client = http ?? HttpClient();
    try {
      final request = await client.getUrl(Uri.parse(feed));
      request.headers.set('Accept', 'application/vnd.github+json');
      request.headers.set('User-Agent', 'OrinTube/$version');
      final response = await request.close();
      if (response.statusCode != 200) {
        throw HttpException('release feed returned ${response.statusCode}');
      }
      final body = await response.transform(utf8.decoder).join();
      final raw = jsonDecode(body);
      if (raw is! Map<String, dynamic>) {
        throw const FormatException('release feed is not an object');
      }
      return ReleaseInfo.fromJson(raw);
    } finally {
      if (http == null) client.close(force: true);
    }
  }

  /// Whether [candidate] is a newer version than [current]. Deliberately simple:
  /// `major.minor.patch`, an optional leading `v`, and a `-pre` suffix that
  /// always loses to the release it precedes.
  static bool isNewer(String candidate, {String current = version}) {
    final a = _parse(candidate);
    final b = _parse(current);
    if (a == null || b == null) return false;
    for (var i = 0; i < 3; i++) {
      if (a.numbers[i] != b.numbers[i]) return a.numbers[i] > b.numbers[i];
    }
    // Same numbers: a release beats a pre-release of itself.
    return b.pre && !a.pre;
  }

  static ({List<int> numbers, bool pre})? _parse(String raw) {
    var s = raw.trim();
    if (s.startsWith('v') || s.startsWith('V')) s = s.substring(1);
    final dash = s.indexOf('-');
    final pre = dash >= 0;
    final core = (pre ? s.substring(0, dash) : s).split('.');
    if (core.isEmpty) return null;
    final numbers = <int>[];
    for (var i = 0; i < 3; i++) {
      final part = i < core.length ? int.tryParse(core[i]) : 0;
      if (part == null) return null;
      numbers.add(part);
    }
    return (numbers: numbers, pre: pre);
  }
}

/// One GitHub release, reduced to the three fields a "new version" prompt needs.
class ReleaseInfo {
  const ReleaseInfo({
    required this.tag,
    required this.name,
    required this.notes,
    this.url = '',
  });

  final String tag;
  final String name;
  final String notes;
  final String url;

  static ReleaseInfo fromJson(Map<String, dynamic> j) => ReleaseInfo(
        tag: (j['tag_name'] as String? ?? '').trim(),
        name: (j['name'] as String? ?? '').trim(),
        notes: (j['body'] as String? ?? '').trim(),
        url: (j['html_url'] as String? ?? '').trim(),
      );

  /// The line shown under "Updates" in Settings.
  String summary(String current) {
    final label = name.isNotEmpty ? name : tag;
    if (tag.isEmpty) return 'Release feed returned no tag';
    return Updates.isNewer(tag, current: current)
        ? 'Version $label is available (you have $current)'
        : 'Up to date — latest is $label';
  }
}
