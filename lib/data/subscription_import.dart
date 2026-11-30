/// Importing a subscription list somebody already has.
///
/// Nobody arrives with an empty subscription list: they arrive from YouTube,
/// FreeTube, NewPipe or a previous Orin install, holding a file. LibreTube
/// accepts six formats; this module covers the four that are actually
/// well-defined and that people have in a Downloads folder:
///
/// | Format | Shape | Why it matters |
/// |---|---|---|
/// | YouTube CSV | `Channel ID,Channel URL,Channel title` | the only export YouTube still offers |
/// | NewPipe JSON | `{"subscriptions":[{"url","name"}]}` | the largest libre-YouTube audience |
/// | FreeTube OPML | `<outline type="rss" xmlUrl=…>` | FreeTube exports OPML like an RSS reader |
/// | Plain list | one URL, `@handle`, or `UC…` per line | what a person actually pastes |
///
/// A subscription is only useful with a channel id, so anything that cannot
/// yield one is reported rather than silently dropped — a silent drop is how an
/// import "works" and still loses half the list.
library;

import 'dart:convert';

/// One channel found in an import file.
class ImportedChannel {
  const ImportedChannel({required this.channelId, required this.name});

  /// `UC…`, or a handle (`@name`) that the caller can resolve.
  final String channelId;
  final String name;

  /// A handle has to be resolved to a `UC…` id before it can be subscribed to.
  bool get needsResolution => !channelId.startsWith('UC');

  @override
  String toString() => '$channelId ($name)';
}

/// The outcome of reading an import file.
class ImportResult {
  const ImportResult({
    required this.channels,
    required this.format,
    this.skipped = 0,
  });

  final List<ImportedChannel> channels;

  /// `youtube-csv`, `newpipe-json`, `freetube-opml`, `urls` or `unknown`.
  final String format;

  /// Lines or entries that carried no usable channel.
  final int skipped;

  bool get isEmpty => channels.isEmpty;

  String get summary {
    final n = channels.length;
    final ch = n == 1 ? 'channel' : 'channels';
    final sk = skipped == 0 ? '' : ' · $skipped unreadable';
    return '$n $ch from $format$sk';
  }
}

// ─────────────────────────────────────────────────────────────────── export ──

/// Writes the subscription list in YouTube's Takeout shape.
///
/// Exporting in a format the app also imports is not a round trip for its own
/// sake: it is the only way out if somebody decides to leave, and the only way
/// to hand a list to a friend who uses something else.
String exportYoutubeCsv(List<ImportedChannel> channels) {
  final buffer = StringBuffer('Channel ID,Channel URL,Channel title\n');
  for (final c in channels) {
    final title = c.name.replaceAll('"', '""');
    buffer.writeln(
      '${c.channelId},'
      'http://www.youtube.com/channel/${c.channelId},'
      '"$title"',
    );
  }
  return buffer.toString();
}

/// NewPipe's `subscriptions.json` shape.
String exportNewPipeJson(List<ImportedChannel> channels) {
  return const JsonEncoder.withIndent('  ').convert({
    'app_version': 'orin',
    'app_version_int': 0,
    'subscriptions': [
      for (final c in channels)
        {
          'service_id': 0,
          'url': 'https://www.youtube.com/channel/${c.channelId}',
          'name': c.name,
        },
    ],
  });
}

final _idPattern = RegExp(r'(UC[A-Za-z0-9_-]{22})');
final _handlePattern = RegExp(r'(?:youtube\.com/)?@([A-Za-z0-9._-]{3,})');
const _idLen = 24;

/// Reads [content] as whichever of the four formats it looks like.
///
/// Sniffing rather than asking: the file extension lies often enough (people
/// rename `subscriptions.json` and `.csv` freely), and every format has a
/// fingerprint that cannot be mistaken for another.
ImportResult parseSubscriptions(String content) {
  final trimmed = content.trimLeft();
  if (trimmed.isEmpty) {
    return const ImportResult(channels: [], format: 'unknown');
  }

  if (trimmed.startsWith('<') && trimmed.contains('<opml')) {
    return _parseOpml(content);
  }
  if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
    final json = _tryJson(content);
    if (json != null) return _parseJson(json);
    return const ImportResult(channels: [], format: 'unknown', skipped: 1);
  }
  if (_looksLikeCsv(content)) return _parseYoutubeCsv(content);
  return _parseUrls(content);
}

Object? _tryJson(String content) {
  try {
    return jsonDecode(content);
  } catch (_) {
    return null;
  }
}

// ─────────────────────────────────────────────────────────────── YouTube CSV ──

bool _looksLikeCsv(String content) {
  final first =
      const LineSplitter().convert(content).first.trim().toLowerCase();
  return first.contains('channel id') || first.contains('channel url');
}

/// `Channel ID,Channel URL,Channel title` — the header YouTube ships.
///
/// The title can contain commas, so the id is taken from the URL (or the first
/// column) and the title is everything after the second comma, unquoted. A
/// naive `split(',')` truncates every channel named like `Foo, Bar & Baz`.
ImportResult _parseYoutubeCsv(String content) {
  final lines = const LineSplitter().convert(content);
  final out = <ImportedChannel>[];
  var skipped = 0;
  final seen = <String>{};
  for (final raw in lines.skip(1)) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    final id = _idPattern.firstMatch(line)?.group(1);
    if (id == null) {
      skipped++;
      continue;
    }
    // Title: everything after the second comma, with one layer of CSV quoting
    // removed and doubled quotes unescaped, so an export/import round trip is
    // lossless for titles that contain commas or quotes.
    final parts = line.split(',');
    final title = parts.length > 2 ? _csvField(parts.sublist(2).join(',')) : '';
    if (!seen.add(id)) continue;
    out.add(ImportedChannel(channelId: id, name: title));
  }
  return ImportResult(
    channels: out,
    format: 'youtube-csv',
    skipped: skipped,
  );
}

/// One CSV field: trim, drop one layer of quoting, unescape doubled quotes.
String _csvField(String raw) {
  var v = raw.trim();
  if (v.length >= 2 && v.startsWith('"') && v.endsWith('"')) {
    v = v.substring(1, v.length - 1);
  }
  return v.replaceAll('""', '"').trim();
}

// ──────────────────────── NewPipe / FreeTube / Orin / Piped JSON & OPML ──────

ImportResult _parseJson(Object? json) {
  final out = <ImportedChannel>[];
  final seen = <String>{};
  var skipped = 0;
  var format = 'json';

  void take(Object? entry) {
    if (entry is String) {
      final c = _channelFromText(entry);
      if (c == null) {
        skipped++;
        return;
      }
      if (seen.add(c.channelId)) out.add(c);
      return;
    }
    if (entry is Map) {
      final m = entry.cast<Object?, Object?>();
      // NewPipe: {"url": "...", "name": "..."} · FreeTube-ish: {"channelId": ...}
      // · Orin backup: {"channelId", "name", "avatar"}.
      final idField = (m['channelId'] ?? m['id'] ?? '') as Object?;
      final urlField = (m['url'] ?? m['channelUrl'] ?? '') as Object?;
      final id = _idPattern.firstMatch('$idField')?.group(1) ??
          _idPattern.firstMatch('$urlField')?.group(1) ??
          _handleFromText('$urlField') ??
          _handleFromText('$idField');
      if (id == null) {
        skipped++;
        return;
      }
      final name =
          (m['name'] ?? m['title'] ?? m['channelName'] ?? '') as Object?;
      if (seen.add(id)) {
        out.add(ImportedChannel(channelId: id, name: '$name'.trim()));
      }
      return;
    }
    skipped++;
  }

  if (json is List) {
    format = 'json-list';
    json.forEach(take);
  } else if (json is Map) {
    final map = json.cast<String, Object?>();
    // NewPipe and Piped both nest under a key that names the thing.
    for (final key in const [
      'subscriptions',
      'channels',
      'feeds',
      'subscriptionList',
    ]) {
      final list = map[key];
      if (list is List) {
        format = key == 'subscriptions' ? 'newpipe-json' : 'json';
        list.forEach(take);
        break;
      }
    }
    if (out.isEmpty && map.containsKey('channelId')) {
      // An Orin backup: the whole library object.
      take(map);
    }
  }

  return ImportResult(channels: out, format: format, skipped: skipped);
}

ImportResult _parseOpml(String content) {
  final out = <ImportedChannel>[];
  final seen = <String>{};
  var skipped = 0;
  // Not a real XML parser on purpose: an OPML subscription file is one attribute
  // shape repeated, and pulling in a parser (and its failure modes) for that is
  // more code than it saves.
  for (final m in RegExp(r'<outline\b[^>]*>').allMatches(content)) {
    final tag = m.group(0)!;
    final url = RegExp(r'xmlUrl="([^"]+)"').firstMatch(tag)?.group(1) ??
        RegExp(r'htmlUrl="([^"]+)"').firstMatch(tag)?.group(1) ??
        '';
    final title =
        RegExp(r'(?:title|text)="([^"]*)"').firstMatch(tag)?.group(1) ?? '';
    final id = _idPattern.firstMatch(url)?.group(1) ??
        _handleFromText(url) ??
        _handleFromText(title);
    if (id == null) {
      skipped++;
      continue;
    }
    if (seen.add(id)) out.add(ImportedChannel(channelId: id, name: title));
  }
  return ImportResult(
    channels: out,
    format: 'freetube-opml',
    skipped: skipped,
  );
}

// ─────────────────────────────────────────────────────── plain list of URLs ──

ImportResult _parseUrls(String content) {
  final out = <ImportedChannel>[];
  final seen = <String>{};
  var skipped = 0;
  for (final line in const LineSplitter().convert(content)) {
    final t = line.trim();
    if (t.isEmpty) continue;
    final c = _channelFromText(t);
    if (c == null) {
      skipped++;
      continue;
    }
    if (seen.add(c.channelId)) out.add(c);
  }
  return ImportResult(channels: out, format: 'urls', skipped: skipped);
}

/// A channel id or handle out of one line of text, with the name inferred from
/// the URL when the file gives none.
ImportedChannel? _channelFromText(String text) {
  final id = _idPattern.firstMatch(text)?.group(1);
  if (id != null) {
    return ImportedChannel(channelId: id, name: _nameFromUrl(text));
  }
  final handle = _handleFromText(text);
  if (handle != null) {
    return ImportedChannel(channelId: handle, name: _nameFromUrl(text));
  }
  return null;
}

String? _handleFromText(String text) {
  final m = _handlePattern.firstMatch(text);
  if (m == null) return null;
  return '@${m.group(1)}';
}

String _nameFromUrl(String text) {
  // `/c/Name`, `/@handle`, `/channel/UC…` — the last path segment that is not a
  // known prefix reads better as a placeholder name than an empty string does.
  final path = Uri.tryParse(text)?.pathSegments.where((s) => s.isNotEmpty);
  if (path == null || path.isEmpty) return '';
  final last = path.last;
  if (last.startsWith('UC') && last.length == _idLen) return '';
  return last.replaceAll('@', '');
}
