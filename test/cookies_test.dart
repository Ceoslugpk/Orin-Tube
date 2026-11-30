import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;

/// The cookie jar: the file format is the whole feature, so it is tested as a
/// parser rather than through a network call.
///
/// Netscape format is tab-separated, seven fields:
///   domain  flag  path  secure  expiry  name  value
/// A parser that trusts it will happily send `analytics.example.com` cookies to
/// YouTube, or a session cookie that expired last month, and the failure looks
/// exactly like "the wall is still there" — hence these tests.
const _tab = '\t';

String _line(
  String domain,
  String name,
  String value, {
  int expiry = 0,
  String path = '/',
}) =>
    [domain, 'TRUE', path, 'TRUE', '$expiry', name, value].join(_tab);

/// A jar that looks like Chrome's export for a signed-in session, plus noise.
String get _signedIn => [
      '# Netscape HTTP Cookie File',
      _line('.youtube.com', 'SAPISID', 'abc123'),
      _line('.youtube.com', '__Secure-3PAPISID', 'def456'),
      _line('.google.com', 'NID', 'nid-value'),
      _line(
        '.doubleclick.net',
        'IDE',
        'tracker',
      ),
      _line('.youtube.com', 'STALE', 'gone', expiry: 1000000000),
      '',
    ].join('\n');

void main() {
  group('CookieJar.parse', () {
    test('reads the cookies a request needs', () {
      final jar = core.CookieJar.parse(_signedIn)!;
      expect(jar.cookies['SAPISID'], 'abc123');
      expect(jar.cookies['__Secure-3PAPISID'], 'def456');
      expect(jar.cookies['NID'], 'nid-value');
    });

    test('drops hosts that are not YouTube or Google', () {
      final jar = core.CookieJar.parse(_signedIn)!;
      expect(jar.cookies.containsKey('IDE'), isFalse);
      expect(jar.header, isNot(contains('doubleclick')));
    });

    test('drops expired cookies but keeps session cookies', () {
      final jar = core.CookieJar.parse(
        [
          _line('.youtube.com', 'OLD', 'x', expiry: 1000000000),
          _line('.youtube.com', 'SESSION', 'y'),
        ].join('\n'),
      )!;
      expect(jar.cookies.containsKey('OLD'), isFalse);
      expect(jar.cookies['SESSION'], 'y');
    });

    test('a signed-in jar needs an auth cookie, not just any cookie', () {
      expect(core.CookieJar.parse(_signedIn)!.signedIn, isTrue);
      final anon =
          core.CookieJar.parse(_line('.youtube.com', 'PREF', 'hl=en'))!;
      expect(anon.signedIn, isFalse);
      expect(anon.describe(), contains('not signed in'));
    });

    test('an empty or junk file is null, not an empty jar', () {
      expect(core.CookieJar.parse(''), isNull);
      expect(core.CookieJar.parse('# only a comment\n'), isNull);
      expect(core.CookieJar.parse('not a cookie file at all'), isNull);
    });

    test('the header is the Cookie header YouTube expects', () {
      final header = core.CookieJar.parse(_signedIn)!.header!;
      expect(header, contains('SAPISID=abc123'));
      expect(header, contains('; '));
      expect(header, isNot(contains('Cookie:')));
    });

    test('a missing file is null rather than an exception', () {
      expect(core.CookieJar.fromFile('/nonexistent/cookies.txt'), isNull);
      expect(
        core.CookieJar.firstOf(['/nonexistent/a', '/nonexistent/b']),
        isNull,
      );
    });
  });
}
