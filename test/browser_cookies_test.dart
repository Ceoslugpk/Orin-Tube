import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:orintube/data/browser_cookies.dart';
import 'package:sqlite3/sqlite3.dart';

/// Browser cookie import, tested against the two real file formats rather than
/// against a mock of them: a SQLite database with the actual schemas, and a
/// Chrome blob encrypted the way Chrome encrypts one.
///
/// This is the one feature in the app that reads another application's private
/// data. Getting it wrong does not throw — it silently produces a jar YouTube
/// rejects, which looks exactly like "the bot wall is still there" — so the
/// shapes are pinned here.
void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('orin-browsers'));
  tearDown(() => tmp.deleteSync(recursive: true));

  group('ChromiumCookieCrypt', () {
    test('decrypts a v10 blob made with the default Linux key', () {
      final blob = ChromiumCookieCrypt.encryptForTest('sapisid-value-123');
      expect(blob.startsWith('v10'), isTrue);
      expect(ChromiumCookieCrypt.decrypt(blob, ''), 'sapisid-value-123');
    });

    test('a value longer than one AES block survives the padding', () {
      final value = List.filled(40, 'x').join();
      final blob = ChromiumCookieCrypt.encryptForTest(value);
      expect(ChromiumCookieCrypt.decrypt(blob, ''), value);
    });

    test('a keyring password is tried before the default', () {
      final blob =
          ChromiumCookieCrypt.encryptForTest('keyring', password: 'hunter2');
      expect(ChromiumCookieCrypt.decrypt(blob, ''), isNull);
      expect(ChromiumCookieCrypt.decrypt(blob, 'hunter2'), 'keyring');
    });

    test('v20 is refused instead of guessed at', () {
      expect(ChromiumCookieCrypt.decrypt('v20garbage', ''), isNull);
    });

    test('junk does not throw', () {
      expect(ChromiumCookieCrypt.decrypt('', ''), isNull);
      expect(ChromiumCookieCrypt.decrypt('v10', ''), isNull);
      expect(ChromiumCookieCrypt.decrypt('v10\u0000\u0001\u0002', ''), isNull);
    });
  });

  group('import', () {
    test('reads a Firefox database', () {
      final path = '${tmp.path}/cookies.sqlite';
      final db = sqlite3.open(path);
      db.execute('''
        CREATE TABLE moz_cookies (
          host TEXT, name TEXT, value TEXT, path TEXT,
          expiry INTEGER, isSecure INTEGER
        )''');
      db.execute(
        'INSERT INTO moz_cookies VALUES '
        "('.youtube.com','SAPISID','ff-sapisid','/',0,1),"
        "('.youtube.com','__Secure-3PAPISID','ff-3papisid','/',0,1),"
        "('.example.com','TRACKER','no','/',0,0)",
      );
      db.close();

      // Firefox keeps profiles under ~/.mozilla/firefox/<name>/, which is what
      // `detect()` scans — a database anywhere else is invisible on purpose.
      final profileDir = Directory('${tmp.path}/.mozilla/firefox/ff-profile')
        ..createSync(recursive: true);
      File(path).copySync('${profileDir.path}/cookies.sqlite');

      final importer = BrowserCookies(home: tmp.path);
      final found = importer.detect();
      expect(found, isNotEmpty);
      expect(found.first.firefox, isTrue);

      final jar = importer.import(found.first)!;
      expect(jar.cookies['SAPISID'], 'ff-sapisid');
      expect(
        jar.cookies.containsKey('TRACKER'),
        isFalse,
        reason: 'only YouTube/Google hosts may be sent',
      );
      expect(jar.signedIn, isTrue);
    });

    test('reads a Chromium database, decrypting encrypted_value', () {
      final dir = Directory('${tmp.path}/.config/google-chrome/Default')
        ..createSync(recursive: true);
      final db = sqlite3.open('${dir.path}/Cookies');
      db.execute('''
        CREATE TABLE cookies (
          host_key TEXT, name TEXT, value TEXT, encrypted_value TEXT,
          path TEXT, expires_utc INTEGER, is_secure INTEGER
        )''');
      // Chromium's epoch is 1601, in microseconds; 0 means "session cookie".
      db.execute(
        'INSERT INTO cookies VALUES '
        "('.youtube.com','SAPISID','',?,'/',0,1),"
        "('.youtube.com','PREF','hl=en','','/',0,0)",
        [ChromiumCookieCrypt.encryptForTest('chrome-sapisid')],
      );
      db.close();

      final importer = BrowserCookies(home: tmp.path);
      final chrome = importer.detect().firstWhere((p) => !p.firefox);
      expect(chrome.browser, 'Chrome');
      expect(chrome.profile, 'Default');

      final jar = importer.import(chrome)!;
      expect(jar.cookies['SAPISID'], 'chrome-sapisid');
      expect(jar.cookies['PREF'], 'hl=en');
      expect(jar.signedIn, isTrue);
    });

    test('the written file is one the normal loader can read back', () {
      final path = '${tmp.path}/cookies.sqlite';
      final db = sqlite3.open(path);
      db.execute('''
        CREATE TABLE moz_cookies (
          host TEXT, name TEXT, value TEXT, path TEXT,
          expiry INTEGER, isSecure INTEGER
        )''');
      db.execute(
        'INSERT INTO moz_cookies VALUES '
        "('.youtube.com','SAPISID','round-trip','/',0,1)",
      );
      db.close();
      final profileDir = Directory('${tmp.path}/.mozilla/firefox/prof')
        ..createSync(recursive: true);
      File(path).copySync('${profileDir.path}/cookies.sqlite');

      final importer = BrowserCookies(home: tmp.path);
      final jar = importer.import(importer.detect().first)!;
      final written = importer.write(jar, tmp.path);
      expect(written.existsSync(), isTrue);

      // Same path `OrinApi.loadCookies` looks at, and the same parser.
      final reread = core.CookieJar.fromFile(written.path);
      expect(reread!.cookies['SAPISID'], 'round-trip');
      expect(reread.signedIn, isTrue);
    });

    test('an empty store is null, not an empty jar', () {
      final dir = Directory('${tmp.path}/.config/brave-browser/Default')
        ..createSync(recursive: true);
      final db = sqlite3.open('${dir.path}/Cookies');
      db.execute('CREATE TABLE cookies (host_key TEXT, name TEXT, '
          'value TEXT, encrypted_value TEXT, path TEXT, '
          'expires_utc INTEGER, is_secure INTEGER)');
      db.close();

      final importer = BrowserCookies(home: tmp.path);
      final brave = importer.detect().firstWhere((p) => !p.firefox);
      expect(importer.import(brave), isNull);
    });
  });
}
