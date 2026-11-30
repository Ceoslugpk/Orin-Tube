import 'dart:convert';
import 'dart:io';

import 'library.dart';

/// Backup and restore for `library.json`.
///
/// There is no server and no account, so the only way to move a library between
/// devices is a file the user owns. This keeps that honest: one document, human
/// readable, versioned, and validated on the way back in so a truncated backup
/// cannot half-apply.
///
/// Restore has two modes:
///  * **merge** — add what is missing, keep the newer copy of anything shared
///    (the default: it can never lose a subscription),
///  * **replace** — wipe and take the backup as gospel (guarded by a confirm in
///    the UI).
class LibraryBackup {
  const LibraryBackup._();

  static const format = 'orin-library';
  static const version = 1;

  /// Serialises everything the user would miss if the phone fell in a lake.
  static String encode(Library library) {
    final doc = <String, Object?>{
      'format': format,
      'version': version,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'counts': {
        'subscriptions': library.subscriptions.length,
        'history': library.history.length,
        'saved': library.saved.length,
        'downloads': library.downloads.length,
      },
      'subscriptions': [
        for (final s in library.subscriptions) s.toJson(),
      ],
      'history': [
        for (final h in library.history) h.toJson(),
      ],
      'saved': [
        for (final v in library.saved) v.toJson(),
      ],
      'downloads': [
        for (final d in library.downloads) d.toJson(),
      ],
      'settings': library.settings.toJson(),
    };
    return const JsonEncoder.withIndent('  ').convert(doc);
  }

  /// A file name that sorts by date and never collides twice in a day.
  static String suggestedName([DateTime? now]) {
    final t = (now ?? DateTime.now());
    String two(int n) => n.toString().padLeft(2, '0');
    return 'orin-library-${t.year}${two(t.month)}${two(t.day)}'
        '-${two(t.hour)}${two(t.minute)}.json';
  }

  /// Writes the backup next to the library and returns the file.
  static Future<File> writeToDirectory(Library library, Directory dir) async {
    await dir.create(recursive: true);
    final file = File('${dir.path}${Platform.pathSeparator}${suggestedName()}');
    await file.writeAsString(encode(library), flush: true);
    return file;
  }

  /// Reads the header of a backup without applying it — the UI shows this before
  /// asking the user to confirm a restore.
  static BackupSummary summarise(String raw) {
    final map = _parse(raw);
    final counts = map['counts'];
    int read(String key) {
      if (counts is Map) {
        final v = counts[key];
        if (v is num) return v.toInt();
      }
      final list = map[key];
      return list is List ? list.length : 0;
    }

    return BackupSummary(
      exportedAt: DateTime.tryParse('${map['exportedAt'] ?? ''}'),
      subscriptions: read('subscriptions'),
      history: read('history'),
      saved: read('saved'),
      downloads: read('downloads'),
      version: map['version'] is num ? (map['version'] as num).toInt() : 0,
    );
  }

  /// Applies a backup. Throws [FormatException] if the document is not one of
  /// ours, so the caller can show a real error instead of a silent no-op.
  static Future<void> restore(
    Library library,
    String raw, {
    bool replace = false,
  }) async {
    final summary = summarise(raw);
    if (summary.version > version) {
      throw FormatException(
        'This backup was written by a newer Orin (format ${summary.version}).',
      );
    }
    await library.restoreFromJson(raw, replace: replace);
  }

  static Map<String, dynamic> _parse(String raw) {
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException catch (e) {
      throw FormatException('Not valid JSON: ${e.message}');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Expected a JSON object at the top level.');
    }
    if (decoded['format'] != null && decoded['format'] != format) {
      throw FormatException(
          'This is a "${decoded['format']}" file, not an Orin '
          'library backup.');
    }
    if (decoded['format'] == null &&
        decoded['subscriptions'] == null &&
        decoded['history'] == null) {
      throw const FormatException(
        'No subscriptions or history found — this does not look like a library.',
      );
    }
    return decoded;
  }
}

class BackupSummary {
  const BackupSummary({
    required this.exportedAt,
    required this.subscriptions,
    required this.history,
    required this.saved,
    required this.downloads,
    required this.version,
  });

  final DateTime? exportedAt;
  final int subscriptions;
  final int history;
  final int saved;
  final int downloads;
  final int version;

  String get description =>
      '$subscriptions subscriptions · $history history · $saved saved · '
      '$downloads downloads';
}
