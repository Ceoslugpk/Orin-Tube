import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:orintube/data/models.dart';
import 'package:orintube/data/subscription_alerts.dart';

core.RssVideo _upload(String id, {String title = 'A video'}) => core.RssVideo(
      videoId: id,
      title: title,
      published: DateTime(2026, 11, 26, 12),
      thumbnail: '',
    );

Subscription _channel(String id, {bool alerts = true}) => Subscription(
      channelId: id,
      name: 'Channel $id',
      avatar: '',
      subscribedAt: DateTime(2026, 1, 1),
      alerts: alerts,
    );

void main() {
  group('quiet hours', () {
    test('a window inside one day', () {
      bool q(int hour) => inQuietHours(
            DateTime(2026, 11, 26, hour),
            startHour: 9,
            endHour: 17,
          );
      expect(q(8), isFalse);
      expect(q(9), isTrue, reason: 'the start hour is inside');
      expect(q(16), isTrue);
      expect(q(17), isFalse, reason: 'the end hour is outside');
      expect(q(23), isFalse);
    });

    test('a window across midnight is the common one, and wraps', () {
      bool q(int hour) => inQuietHours(
            DateTime(2026, 11, 26, hour),
            startHour: 22,
            endHour: 7,
          );
      expect(q(22), isTrue);
      expect(q(23), isTrue);
      expect(q(0), isTrue);
      expect(q(6), isTrue);
      expect(q(7), isFalse);
      expect(q(12), isFalse);
    });

    test('-1 on either end means no quiet hours at all', () {
      expect(
        inQuietHours(DateTime(2026, 11, 26, 3), startHour: -1, endHour: -1),
        isFalse,
      );
    });

    test('an empty window is not a 24-hour silence', () {
      expect(
        inQuietHours(DateTime(2026, 11, 26, 15), startHour: 8, endHour: 8),
        isFalse,
      );
    });
  });

  group('who is allowed to be told', () {
    final noon = DateTime(2026, 11, 26, 12);

    test('requires the global switch', () {
      expect(
        alertsAllowed(
          globalSwitch: false,
          now: noon,
          startHour: -1,
          endHour: -1,
          channelSwitch: true,
        ),
        isFalse,
      );
    });

    test('requires the channel switch', () {
      expect(
        alertsAllowed(
          globalSwitch: true,
          now: noon,
          startHour: -1,
          endHour: -1,
          channelSwitch: false,
        ),
        isFalse,
      );
    });

    test('is suppressed inside quiet hours', () {
      expect(
        alertsAllowed(
          globalSwitch: true,
          now: noon,
          startHour: 9,
          endHour: 17,
          channelSwitch: true,
        ),
        isFalse,
      );
    });

    test('passes on a normal afternoon', () {
      expect(
        alertsAllowed(
          globalSwitch: true,
          now: noon,
          startHour: 22,
          endHour: 7,
          channelSwitch: true,
        ),
        isTrue,
      );
    });
  });

  group('the ledger', () {
    test('a first sighting is new, a second is not', () {
      final l = AlertLedger();
      expect(l.isNewChannel('c1'), isTrue);
      expect(l.remember('c1', 'v1'), isTrue);
      expect(l.isNewChannel('c1'), isFalse);
      expect(l.remember('c1', 'v1'), isFalse);
    });

    test('per-channel memory is capped, newest kept', () {
      final l = AlertLedger();
      for (var i = 0; i < AlertLedger.perChannelCap + 10; i++) {
        l.remember('c1', 'v$i');
      }
      expect(l.toJson()['c1']!.length, AlertLedger.perChannelCap);
      expect(l.toJson()['c1']!.last, 'v${AlertLedger.perChannelCap + 9}');
      expect(l.toJson()['c1']!.first, isNot('v0'));
    });

    test('survives a round trip through JSON', () {
      final l = AlertLedger();
      l.remember('c1', 'v1');
      l.remember('c2', 'v2');
      final back = AlertLedger.fromJson(l.toJson());
      expect(back.channelCount, 2);
      expect(back.remember('c1', 'v1'), isFalse, reason: 'still known');
    });
  });

  group('checking for uploads', () {
    late List<UploadAlert> delivered;
    late Map<String, List<core.RssVideo>> feeds;

    // The clock is injected so "in ten minutes" does not depend on when the
    // suite happens to run.
    var clock = DateTime(2026, 11, 26, 12);
    UploadAlertService service({AlertLedger? ledger}) => UploadAlertService(
          fetchFeed: (id) async => feeds[id] ?? const [],
          deliver: (alerts) async => delivered.addAll(alerts),
          ledger: ledger,
          now: () => clock,
        );

    setUp(() {
      delivered = [];
      feeds = {};
    });

    Future<List<UploadAlert>> run(
      UploadAlertService s, {
      DateTime? at,
      bool globalSwitch = true,
      List<Subscription>? channels,
      int startHour = -1,
      int endHour = -1,
    }) =>
        s.check(
          channels ?? [_channel('c1')],
          at: at ?? DateTime(2026, 11, 26, 12),
          globalSwitch: globalSwitch,
          startHour: startHour,
          endHour: endHour,
        );

    test('the first pass seeds silently instead of announcing a back catalogue',
        () async {
      feeds['c1'] = [_upload('v1'), _upload('v2'), _upload('v3')];
      final s = service();
      expect(await run(s), isEmpty);
      expect(delivered, isEmpty);
      expect(s.ledger.toJson()['c1'], containsAll(['v1', 'v2', 'v3']));
    });

    test('an upload that appears later is announced, with its channel',
        () async {
      feeds['c1'] = [_upload('v1')];
      final s = service();
      await run(s);

      feeds['c1'] = [_upload('v2', title: 'Brand new'), _upload('v1')];
      final out = await run(s, at: DateTime(2026, 11, 26, 13));
      expect(out, hasLength(1));
      expect(out.single.videoId, 'v2');
      expect(out.single.title, 'Brand new');
      expect(out.single.channelName, 'Channel c1');
      expect(delivered, hasLength(1));
    });

    test('a failed fetch does not mark anything as seen', () async {
      feeds['c1'] = [_upload('v1')];
      final s = UploadAlertService(
        fetchFeed: (_) async => throw Exception('offline'),
        deliver: (a) async => delivered.addAll(a),
      );
      expect(await run(s), isEmpty);
      expect(s.ledger.isNewChannel('c1'), isTrue);

      feeds['c1'] = [_upload('v1'), _upload('v2')];
      final s2 = service(ledger: s.ledger);
      expect(await run(s2), isEmpty, reason: 'still a first pass');
      expect(s2.ledger.toJson()['c1'], containsAll(['v1', 'v2']));
    });

    test('the global switch off means no fetching at all', () async {
      var fetched = 0;
      final s = UploadAlertService(
        fetchFeed: (_) async {
          fetched++;
          return [_upload('v1')];
        },
        deliver: (a) async => delivered.addAll(a),
      );
      expect(await run(s, globalSwitch: false), isEmpty);
      expect(fetched, 0);
    });

    test('a channel with alerts off is skipped', () async {
      feeds['c1'] = [_upload('v1')];
      feeds['c2'] = [_upload('v9')];
      final s = service();
      await run(s, channels: [_channel('c1'), _channel('c2', alerts: false)]);
      expect(s.ledger.toJson().containsKey('c2'), isFalse);
    });

    test('quiet hours stop the pass', () async {
      feeds['c1'] = [_upload('v1')];
      final s = service();
      final out = await run(
        s,
        at: DateTime(2026, 11, 26, 23),
        startHour: 22,
        endHour: 7,
      );
      expect(out, isEmpty);
      expect(s.ledger.isNewChannel('c1'), isTrue, reason: 'not even seeded');
    });

    test('due is spaced by minInterval', () async {
      feeds['c1'] = [_upload('v1')];
      final s = service();
      expect(s.due, isTrue);
      await run(s, at: clock);
      expect(s.due, isFalse, reason: 'a second pass right now is waste');
      clock = clock.add(const Duration(minutes: 11));
      expect(s.due, isTrue);
      expect(s.checks, 1);
    });
  });

  group('what a notification says', () {
    test('the channel is the title and the video is the body', () {
      final a = UploadAlert(
        channelId: 'c1',
        channelName: 'Channel c1',
        videoId: 'v1',
        title: 'Brand new',
        published: DateTime(2026, 11, 26),
      );
      expect(a.notificationTitle, 'Channel c1');
      expect(a.notificationBody, 'Brand new');
    });

    test('no channel name still reads as an alert', () {
      final a = UploadAlert(
        channelId: '',
        channelName: '',
        videoId: 'v1',
        title: 'Brand new',
        published: DateTime(2026, 11, 26),
      );
      expect(a.notificationTitle, 'New upload');
    });
  });
}
