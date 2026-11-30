import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:orintube/data/channel_logos.dart';
import 'package:orintube/data/library.dart';
import 'package:orintube/data/models.dart';

import 'fake_transport.dart';

/// Channel logos.
///
/// The complaint was "not everything is getting fetched, channel logos are not
/// getting fetched". It was accurate and the data was never missing: every
/// `videoRenderer` ships a `channelThumbnailSupportedRenderers` block, every
/// `lockupViewModel` a `decoratedAvatarViewModel`, and /next a
/// `videoOwnerRenderer`. None of it was parsed, so every card in the app drew a
/// coloured circle with a letter in it.
void main() {
  setUp(ChannelLogos.clear);
  tearDown(ChannelLogos.clear);

  core.InnertubeClient client() =>
      core.InnertubeClient(transport: FakeTransport());

  group('parsing', () {
    test('a search row carries the channel logo', () async {
      final page = await client().search('test');
      expect(page.items, isNotEmpty);
      expect(
          page.items.first.channelAvatar, 'https://example.com/avatar-88.jpg');
      expect(page.items.first.channelId, 'UCtestchannel0000000000');
    });

    test('an up-next lockup carries the logo and the channel id', () async {
      final feed = await client().related('TESTVIDEO01');
      final row = feed.items.firstWhere((v) => v.id == 'TESTVIDEO03');
      expect(row.channelAvatar, 'https://example.com/related-avatar.jpg');
      expect(
        row.channelId,
        'UCotherchannel000000000',
        reason: 'lockups used to hard-code an empty channel id',
      );
    });

    test('the watched video tells us its own channel', () async {
      final feed = await client().related('TESTVIDEO01');
      expect(feed.ownerName, 'Owner Channel');
      expect(feed.ownerId, 'UCownerchannel000000000');
      // pickThumbnail takes the largest, because a 48 px logo on a 3x screen is
      // a smudge.
      expect(feed.ownerAvatar, 'https://example.com/owner-176.jpg');
    });

    test('a row with no logo is not an error', () async {
      final page = await client().channel('UCtestchannel0000000000');
      // The fixture channel header has no avatar; the page must still parse.
      expect(page.avatar, isEmpty);
      expect(page.videos, isNotEmpty);
    });
  });

  group('remembering', () {
    test('every list the app converts teaches the cache', () async {
      final items = (await client().search('test')).items;
      expect(ChannelLogos.of('UCtestchannel0000000000'), isEmpty);

      Video.fromItems(items);

      expect(
        ChannelLogos.of('UCtestchannel0000000000'),
        'https://example.com/avatar-88.jpg',
      );
      // …and by name, for the surfaces that only ever knew the name.
      expect(ChannelLogos.of('', 'Test Channel'),
          'https://example.com/avatar-88.jpg');
    });

    test('a row from RSS or history resolves through the cache', () {
      ChannelLogos.rememberChannel(
        'UCrsschannel000000000000',
        'RSS Channel',
        'https://example.com/rss-avatar.jpg',
      );

      // No avatar of its own — this is exactly what the subscription feed
      // produces, because RSS has no avatars at all.
      const bare = Video(
        id: 'x',
        title: 't',
        channel: 'RSS Channel',
        views: '',
        when: '',
        duration: '',
        h1: 0,
        h2: 0,
        channelId: 'UCrsschannel000000000000',
      );
      expect(bare.resolvedAvatar, 'https://example.com/rss-avatar.jpg');

      const unknown = Video(
        id: 'y',
        title: 't',
        channel: 'Nobody',
        views: '',
        when: '',
        duration: '',
        h1: 0,
        h2: 0,
      );
      expect(unknown.resolvedAvatar, isEmpty, reason: 'no logo is not a crash');
    });

    test('subscribing keeps the logo with the subscription', () {
      ChannelLogos.rememberChannel('UCa', 'A', 'https://example.com/a.jpg');
      expect(ChannelLogos.of('UCa'), 'https://example.com/a.jpg');
    });

    test('the cache survives a restart', () async {
      final dir = await Directory.systemTemp.createTemp('orin-logos');
      final file = File('${dir.path}/library.json');
      final lib = Library(file);
      ChannelLogos.rememberChannel('UCkeepme', 'Keep Me', 'https://e/k.jpg');
      await lib.save();

      expect(file.readAsStringSync(), contains('UCkeepme'));

      ChannelLogos.clear();
      expect(ChannelLogos.of('UCkeepme'), isEmpty);

      final reopened = Library(file);
      await reopened.load();
      expect(
        ChannelLogos.of('UCkeepme'),
        'https://e/k.jpg',
        reason: 'a logo learned yesterday is still the right logo today',
      );
      await dir.delete(recursive: true);
    });
  });

  group('placeholder and error answers', () {
    test('a default-user avatar is not a logo', () async {
      // Live: /browse for a channel that does not exist answers 200 with
      // `/a/default-user` and no name. That placeholder used to be painted as
      // the channel's logo.
      final transport = _StubTransport({
        'browse': {
          'header': {
            'c4TabbedHeaderRenderer': {
              'channelId': 'UCgone',
              'avatar': {
                'thumbnails': [
                  {
                    'url':
                        'https://yt3.googleusercontent.com/a/default-user=s100',
                  },
                ],
              },
            },
          },
          'alerts': [
            {
              'alertRenderer': {
                'type': 'ERROR',
                'text': {'simpleText': 'This channel does not exist.'},
              },
            },
          ],
        },
      });

      final client = core.InnertubeClient(transport: transport);
      await expectLater(
        client.channel('UCgone'),
        throwsA(
          isA<core.InnertubeException>().having(
            (e) => e.message,
            'message',
            contains('does not exist'),
          ),
        ),
        reason: 'a dead channel must be an error, not an empty page',
      );
    });

    test('a channel with only a placeholder still parses', () async {
      final transport = _StubTransport({
        'browse': {
          'header': {
            'c4TabbedHeaderRenderer': {
              'channelId': 'UClive',
              'avatar': {
                'thumbnails': [
                  {
                    'url':
                        'https://yt3.googleusercontent.com/a/default-user=s100',
                  },
                ],
              },
            },
          },
        },
      });
      final info =
          await core.InnertubeClient(transport: transport).channel('UClive');
      expect(info.avatar, isEmpty);
      expect(
        core.pickThumbnail({
          'thumbnails': [
            {'url': 'https://x/a/default-user=s100'},
            {'url': 'https://x/real=s88'},
          ],
        }),
        'https://x/real=s88',
      );
    });
  });
}

/// Answers every request with one canned body, so a payload shape can be
/// exercised without a socket.
class _StubTransport implements core.HttpTransport {
  _StubTransport(this.bodies);
  final Map<String, Object> bodies;

  @override
  Future<core.HttpResponse> send(
    String method,
    Uri uri, {
    Map<String, String> headers = const {},
    String? body,
    Duration timeout = const Duration(seconds: 5),
    bool followRedirects = true,
  }) async {
    final key = bodies.keys.firstWhere(
      uri.path.contains,
      orElse: () => bodies.keys.first,
    );
    return core.HttpResponse(200, _json.encode(bodies[key]), const {});
  }

  @override
  Future<core.RangeResponse> openRange(
    Uri uri, {
    int start = 0,
    int? end,
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 5),
  }) async =>
      throw UnimplementedError();
}

const _json = JsonCodec();
