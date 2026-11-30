import 'package:flutter_test/flutter_test.dart';
import 'package:orintube/data/subscription_import.dart';

/// Import is the first thing anyone does with a new client, and it is the one
/// thing that cannot be redone: a list of 400 channels that imports "successfully"
/// minus the 60 whose titles contained a comma is a disaster nobody notices for
/// a month. So every format is asserted with the shapes real exports have.
void main() {
  group('YouTube CSV', () {
    test('reads id, title, and survives commas in the title', () {
      const csv = 'Channel ID,Channel URL,Channel title\n'
          'UCX6OQ3DkcsbYNE6H8uQQuVA,http://www.youtube.com/channel/UCX6OQ3DkcsbYNE6H8uQQuVA,MrBeast\n'
          'UC-lHJZR3Gqxm24_Vd_AJ5Yw,http://www.youtube.com/channel/UC-lHJZR3Gqxm24_Vd_AJ5Yw,"Foo, Bar & Baz"\n';
      final r = parseSubscriptions(csv);
      expect(r.format, 'youtube-csv');
      expect(r.channels.length, 2);
      expect(r.channels.first.channelId, 'UCX6OQ3DkcsbYNE6H8uQQuVA');
      expect(r.channels.first.name, 'MrBeast');
      expect(
        r.channels.last.name,
        'Foo, Bar & Baz',
        reason: 'a split(",") would truncate this to "Foo"',
      );
      expect(r.skipped, 0);
    });

    test('a row with no channel id is counted, not silently swallowed', () {
      const csv = 'Channel ID,Channel URL,Channel title\n'
          ',http://www.youtube.com/channel/,Ghost\n'
          'UCX6OQ3DkcsbYNE6H8uQQuVA,,MrBeast\n';
      final r = parseSubscriptions(csv);
      expect(r.channels.length, 1);
      expect(r.skipped, 1);
    });
  });

  group('NewPipe JSON', () {
    test('reads url + name', () {
      const json = '{"subscriptions":['
          '{"url":"https://UCHB9VepY6kYvZjj0Bgxnpbw","name":"Foo"},'
          '{"url":"https://www.youtube.com/channel/UC-lHJZR3Gqxm24_Vd_AJ5Yw","name":"Bar"}]}';
      final r = parseSubscriptions(json);
      expect(r.format, 'newpipe-json');
      expect(r.channels.map((c) => c.channelId), [
        'UCHB9VepY6kYvZjj0Bgxnpbw',
        'UC-lHJZR3Gqxm24_Vd_AJ5Yw',
      ]);
      expect(r.channels.last.name, 'Bar');
    });

    test('a bare list of channel urls also parses', () {
      final r = parseSubscriptions(
        '["https://www.youtube.com/channel/UCX6OQ3DkcsbYNE6H8uQQuVA"]',
      );
      expect(r.channels.single.channelId, 'UCX6OQ3DkcsbYNE6H8uQQuVA');
    });
  });

  group('FreeTube OPML', () {
    test('reads xmlUrl and title', () {
      const opml = '<?xml version="1.0"?><opml version="2.0"><body>'
          '<outline text="Subs">'
          '<outline type="rss" text="Foo" title="Foo" '
          'xmlUrl="https://www.youtube.com/feeds/videos.xml?channel_id=UCHB9VepY6kYvZjj0Bgxnpbw"/>'
          '<outline type="rss" title="Bar" xmlUrl="https://www.youtube.com/feeds/videos.xml?channel_id=UC-lHJZR3Gqxm24_Vd_AJ5Yw"/>'
          '</outline></body></opml>';
      final r = parseSubscriptions(opml);
      expect(r.format, 'freetube-opml');
      expect(r.channels.map((c) => c.name), ['Foo', 'Bar']);
      expect(r.channels.length, 2);
    });
  });

  group('plain list', () {
    test('handles, ids and urls on one line each', () {
      const txt = '''
@MrBeast
UC-lHJZR3Gqxm24_Vd_AJ5Yw
https://www.youtube.com/channel/UCHB9VepY6kYvZjj0Bgxnpbw
https://www.youtube.com/@PewDiePie
''';
      final r = parseSubscriptions(txt);
      expect(r.format, 'urls');
      expect(r.channels.map((c) => c.channelId), [
        '@MrBeast',
        'UC-lHJZR3Gqxm24_Vd_AJ5Yw',
        'UCHB9VepY6kYvZjj0Bgxnpbw',
        '@PewDiePie',
      ]);
      expect(r.channels.first.needsResolution, isTrue);
      expect(r.channels[1].needsResolution, isFalse);
      expect(r.skipped, 0);
    });

    test('duplicates are collapsed', () {
      final r = parseSubscriptions(
        'UC-lHJZR3Gqxm24_Vd_AJ5Yw\nUC-lHJZR3Gqxm24_Vd_AJ5Yw\n',
      );
      expect(r.channels.length, 1);
    });

    test('junk is counted rather than dropped', () {
      final r = parseSubscriptions('hello world\n\n');
      expect(r.channels, isEmpty);
      expect(r.skipped, 1);
    });
  });

  test('an empty file is unknown, not an error', () {
    expect(parseSubscriptions('   ').format, 'unknown');
    expect(parseSubscriptions('   ').isEmpty, isTrue);
  });

  group('export', () {
    const channels = [
      ImportedChannel(channelId: 'UCX6OQ3DkcsbYNE6H8uQQuVA', name: 'MrBeast'),
      ImportedChannel(channelId: 'UC-lHJZR3Gqxm24_Vd_AJ5Yw', name: 'A, B "C"'),
    ];

    test('YouTube CSV round-trips through our own parser', () {
      final csv = exportYoutubeCsv(channels);
      expect(csv.split('\n').first, contains('Channel ID'));
      final back = parseSubscriptions(csv);
      expect(back.channels.map((c) => c.channelId), [
        'UCX6OQ3DkcsbYNE6H8uQQuVA',
        'UC-lHJZR3Gqxm24_Vd_AJ5Yw',
      ]);
      expect(
        back.channels.last.name,
        'A, B "C"',
        reason: 'commas and quotes in a title must survive the round trip',
      );
    });

    test('NewPipe JSON round-trips through our own parser', () {
      final json = exportNewPipeJson(channels);
      final back = parseSubscriptions(json);
      expect(back.format, 'newpipe-json');
      expect(back.channels.map((c) => c.name), [
        'MrBeast',
        'A, B "C"',
      ]);
    });
  });

  test('the summary reads like a sentence', () {
    final r = parseSubscriptions('UC-lHJZR3Gqxm24_Vd_AJ5Yw\n');
    expect(r.summary, '1 channel from urls');
  });
}
