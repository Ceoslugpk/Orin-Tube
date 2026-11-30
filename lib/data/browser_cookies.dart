import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:lt_core/lt_core.dart' as core;
import 'package:pointycastle/export.dart' as pc;
import 'package:sqlite3/sqlite3.dart';

/// A cookies database found on this machine.
class CookieProfile {
  const CookieProfile({
    required this.browser,
    required this.profile,
    required this.path,
    required this.firefox,
  });

  /// "Firefox", "Chrome", "Brave" — what the user calls it.
  final String browser;

  /// The profile display name: "default-release", "Default", "Profile 1".
  final String profile;

  /// Absolute path to the cookies database.
  final String path;

  /// Firefox keeps plaintext values; Chromium encrypts them.
  final bool firefox;

  String get label => '$browser · $profile';
}

/// One-click "use the session I am already signed in with".
///
/// The bot wall is cleared by being signed in, and nobody wants to install a
/// cookie-export extension to get there. Every browser on Linux already has the
/// cookies on disk, so Orin reads them:
///
///   Firefox   `~/.mozilla/firefox/<profile>/cookies.sqlite`, plaintext values
///   Chrome and its forks  `~/.config/<browser>/<profile>/Cookies`, values
///             encrypted with AES-128-CBC, key `PBKDF2('peanuts', 'saltysalt', 1)`
///             on a desktop with no keyring (the common case), or the keyring
///             password when there is one.
///
/// Read-only, offline, and the result is written as an ordinary `cookies.txt` in
/// Orin's data folder — the same file a user could have dropped there by hand, so
/// the import is a convenience and not a second code path.
///
/// What this deliberately does not do: touch the browser's database, decrypt
/// anything for a browser profile the user did not pick, or keep a copy of the
/// cookies anywhere but that one file.
class BrowserCookies {
  BrowserCookies({this.home, this.flatpakRoot});

  /// Overridable so the tests do not need a real browser.
  final String? home;
  final String? flatpakRoot;

  String get _home => home ?? Platform.environment['HOME'] ?? '';
  String get _flatpak => flatpakRoot ?? '$_home/.var/app';

  /// Every cookie store worth offering, in the order a user is likely to want
  /// them: Firefox first (it is the one that works without a keyring dance).
  List<CookieProfile> detect() {
    final found = <CookieProfile>[];

    // ── Firefox, including the Flatpak and snap layouts ──────────────────────
    for (final root in [
      '$_home/.mozilla/firefox',
      '$_flatpak/org.mozilla.firefox/.mozilla/firefox',
      '$_home/snap/firefox/common/.mozilla/firefox',
    ]) {
      for (final dir in _subdirs(root)) {
        final db = File('${dir.path}/cookies.sqlite');
        if (db.existsSync()) {
          found.add(
            CookieProfile(
              browser: 'Firefox',
              profile: dir.path.split('/').last,
              path: db.path,
              firefox: true,
            ),
          );
        }
      }
    }

    // ── Chromium family ──────────────────────────────────────────────────────
    const chromium = <(String, String)>[
      ('google-chrome', 'Chrome'),
      ('chromium', 'Chromium'),
      ('brave-browser', 'Brave'),
      ('microsoft-edge', 'Edge'),
      ('vivaldi', 'Vivaldi'),
      ('chromium-browser', 'Chromium'),
    ];
    for (final (dir, label) in chromium) {
      for (final base in [
        '$_home/.config/$dir',
        '$_flatpak/$dir/config/$dir',
      ]) {
        for (final store in _chromiumStores(base)) {
          found.add(
            CookieProfile(
              browser: label,
              profile: store.$1,
              path: store.$2,
              firefox: false,
            ),
          );
        }
      }
    }
    return found;
  }

  List<Directory> _subdirs(String path) {
    final dir = Directory(path);
    if (!dir.existsSync()) return const [];
    try {
      return dir
          .listSync(followLinks: false)
          .whereType<Directory>()
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  /// `Default/Cookies`, `Profile 1/Cookies`, or `Cookies` at the root (Opera).
  List<(String, String)> _chromiumStores(String base) {
    final out = <(String, String)>[];
    final rootCookies = File('$base/Cookies');
    if (rootCookies.existsSync()) out.add(('Default', rootCookies.path));
    for (final dir in _subdirs(base)) {
      final cookies = File('${dir.path}/Cookies');
      if (cookies.existsSync()) {
        out.add((dir.path.split('/').last, cookies.path));
      }
    }
    return out;
  }

  /// Reads [profile] and returns a jar. Throws nothing the caller has to catch:
  /// a locked or corrupt database comes back as a null jar with a reason.
  core.CookieJar? import(CookieProfile profile, {String keyringPassword = ''}) {
    final rows = _rows(profile);
    if (rows.isEmpty) return null;
    final lines = <String>['# Netscape HTTP Cookie File', '# imported by Orin'];
    for (final row in rows) {
      final value = row.value(profile, keyringPassword);
      if (value == null || value.isEmpty) continue;
      lines.add(
        [
          row.host,
          row.host.startsWith('.') ? 'TRUE' : 'FALSE',
          row.path,
          row.secure ? 'TRUE' : 'FALSE',
          '${row.expiry}',
          row.name,
          value,
        ].join('\t'),
      );
    }
    return core.CookieJar.parse(lines.join('\n'));
  }

  /// Copies the database somewhere writable first.
  ///
  /// Browsers hold their cookie store open, and Firefox runs in WAL mode, so
  /// opening the live file read-only can either fail or miss the last few rows.
  /// A copy is two milliseconds and removes both problems.
  List<_Row> _rows(CookieProfile profile) {
    Database? db;
    Directory? tmp;
    try {
      tmp = Directory.systemTemp.createTempSync('orin-cookies');
      final copy = File('${tmp.path}/cookies.sqlite');
      File(profile.path).copySync(copy.path);
      // A WAL database needs its sidecar to be complete.
      for (final ext in ['-wal', '-shm']) {
        final side = File('${profile.path}$ext');
        if (side.existsSync()) {
          try {
            side.copySync('${copy.path}$ext');
          } catch (_) {
            // A missing WAL only costs the newest rows.
          }
        }
      }
      db = sqlite3.open(copy.path, mode: OpenMode.readOnly);
      final ResultSet rs = profile.firefox
          ? db.select(
              'SELECT host, name, value, path, expiry, isSecure FROM moz_cookies',
            )
          : db.select(
              'SELECT host_key, name, value, encrypted_value, path, '
              'expires_utc, is_secure FROM cookies',
            );
      final rows = <_Row>[];
      for (final r in rs) {
        if (profile.firefox) {
          rows.add(
            _Row(
              host: '${r['host']}',
              name: '${r['name']}',
              plain: '${r['value']}',
              encrypted: '',
              path: '${r['path']}',
              expiry: (r['expiry'] as int?) ?? 0,
              secure: (r['isSecure'] as int?) == 1,
            ),
          );
        } else {
          rows.add(
            _Row(
              host: '${r['host_key']}',
              name: '${r['name']}',
              plain: '${r['value']}',
              encrypted: '${r['encrypted_value']}',
              path: '${r['path']}',
              // Chromium counts microseconds since 1601.
              expiry: _chromeExpiry(r['expires_utc']),
              secure: (r['is_secure'] as int?) == 1,
            ),
          );
        }
      }
      return rows;
    } catch (_) {
      return const [];
    } finally {
      db?.close();
      try {
        tmp?.deleteSync(recursive: true);
      } catch (_) {
        // A leftover temp file is not worth failing an import over.
      }
    }
  }

  static int _chromeExpiry(Object? raw) {
    if (raw is! int || raw == 0) return 0;
    const epochDelta = 11644473600000000; // 1601 → 1970, in microseconds
    final micros = raw - epochDelta;
    return micros <= 0 ? 0 : micros ~/ 1000000;
  }

  /// Writes the jar where `OrinApi.loadCookies` will find it, so nothing else has
  /// to know an import happened.
  File write(core.CookieJar jar, String dataDir) {
    final file = File('$dataDir/cookies.txt');
    final lines = <String>['# Netscape HTTP Cookie File', '# imported by Orin'];
    for (final e in jar.cookies.entries) {
      lines.add(
        ['.youtube.com', 'TRUE', '/', 'TRUE', '0', e.key, e.value].join('\t'),
      );
    }
    file.writeAsStringSync('${lines.join('\n')}\n');
    return file;
  }

  /// The keyring password Chrome would use, when this desktop has one. Returns
  /// an empty string when there is none, which means "peanuts" is the key.
  static String keyringPassword(String application) {
    for (final tool in ['secret-tool']) {
      try {
        final result = Process.runSync(
          tool,
          [
            'lookup',
            'application',
            application,
          ],
          stdoutEncoding: null,
        );
        if (result.exitCode == 0) {
          final text = utf8.decode(result.stdout as List<int>).trim();
          if (text.isNotEmpty) return text;
        }
      } catch (_) {
        // No keyring tool installed — the default key is the answer.
      }
    }
    return '';
  }
}

/// One cookie row, normalised across the two schema families.
class _Row {
  _Row({
    required this.host,
    required this.name,
    required this.plain,
    required this.encrypted,
    required this.path,
    required this.expiry,
    required this.secure,
  });

  final String host;
  final String name;
  final String plain;
  final String encrypted;
  final String path;
  final int expiry;
  final bool secure;

  /// Chromium stores either plaintext (`value`) or an AES blob
  /// (`encrypted_value`); Firefox stores only plaintext.
  String? value(CookieProfile profile, String keyringPassword) {
    if (plain.isNotEmpty || profile.firefox) return plain;
    return ChromiumCookieCrypt.decrypt(encrypted, keyringPassword);
  }
}

/// Chrome's cookie encryption, as it is on Linux.
///
/// `v10`/`v11` + AES-128-CBC. The key is
/// `PBKDF2-HMAC-SHA1(password, 'saltysalt', 1 iteration, 16 bytes)`, where the
/// password is the login keyring's Chrome entry — or the literal string
/// `peanuts` when there is no keyring, which is the default on a plain Linux
/// desktop and the case this exists for.
///
/// `v20` (application-bound encryption, Windows and macOS Chromium) is refused
/// rather than guessed at: it needs a key held by the OS, and pretending
/// otherwise would produce a jar that silently fails.
class ChromiumCookieCrypt {
  static const _salt = 'saltysalt';
  static const _defaultPassword = 'peanuts';
  static final _iv = Uint8List.fromList(List.filled(16, 0x20));

  static Uint8List _key(String password) {
    final derivator = pc.PBKDF2KeyDerivator(pc.HMac(pc.SHA1Digest(), 64))
      ..init(
        pc.Pbkdf2Parameters(
          Uint8List.fromList(utf8.encode(_salt)),
          1,
          16,
        ),
      );
    return derivator.process(Uint8List.fromList(utf8.encode(password)));
  }

  /// A padded CBC cipher. `CBCBlockCipher.process` handles exactly one block
  /// (it silently returns 16 bytes for a 32-byte input, which is how the first
  /// version of this produced a "valid" jar with truncated cookie values), so the
  /// padding-aware wrapper is what does the work here.
  static pc.PaddedBlockCipher _cipher(String password, bool encrypt) =>
      pc.PaddedBlockCipherImpl(
        pc.PKCS7Padding(),
        pc.CBCBlockCipher(pc.AESEngine()),
      )..init(
          encrypt,
          // The padded wrapper wants its own parameter type, with the IV for the
          // block cipher nested inside it.
          pc.PaddedBlockCipherParameters<pc.CipherParameters?,
              pc.CipherParameters?>(
            pc.ParametersWithIV(pc.KeyParameter(_key(password)), _iv),
            null,
          ),
        );

  static Uint8List? _decryptWith(Uint8List blob, String password) {
    if (blob.isEmpty || blob.length % 16 != 0) return null;
    try {
      return _cipher(password, false).process(blob);
    } catch (_) {
      // A wrong key fails the padding check, which is the signal to try the
      // next candidate rather than to give up.
      return null;
    }
  }

  /// Returns the decrypted value, or null when it cannot be read.
  static String? decrypt(String encrypted, String keyringPassword) {
    if (encrypted.isEmpty) return null;
    final bytes = Uint8List.fromList(encrypted.codeUnits);
    if (bytes.length <= 3) return null;
    final prefix = String.fromCharCodes(bytes.sublist(0, 3));
    if (prefix == 'v20') return null;
    if (prefix != 'v10' && prefix != 'v11') {
      // No version prefix: a plaintext value in the encrypted column.
      try {
        return utf8.decode(bytes);
      } catch (_) {
        return null;
      }
    }
    final body = Uint8List.sublistView(bytes, 3);
    for (final password in [
      if (keyringPassword.isNotEmpty) keyringPassword,
      _defaultPassword,
    ]) {
      final plain = _decryptWith(body, password);
      if (plain != null) {
        try {
          final text = utf8.decode(plain);
          // Linux Chrome keeps no host prefix; a leading version byte is not
          // expected, so a printable result is the value.
          return text.isEmpty || text.codeUnits.any((c) => c < 0x20)
              ? null
              : text;
        } catch (_) {
          return null;
        }
      }
    }
    return null;
  }

  /// Used by the tests to build a blob the way Chrome would.
  static String encryptForTest(
    String value, {
    String password = _defaultPassword,
  }) {
    final out = _cipher(password, true).process(
      Uint8List.fromList(utf8.encode(value)),
    );
    return String.fromCharCodes([...utf8.encode('v10'), ...out]);
  }
}
