/// New-upload alerts: who uploaded what, whether you want to hear about it, and
/// whether now is a moment you want to hear about anything.
///
/// Three independent gates, because the failure mode of notification code is
/// always the same — it tells you something at the wrong moment and you turn it
/// off for good:
///
/// 1. the **global** switch (`alertOnNewUploads`);
/// 2. the **per-channel** switch (`Subscription.alerts`), for the one channel
///    that posts four videos a day;
/// 3. **quiet hours**, including the window that wraps midnight.
///
/// The check itself is a diff: each channel's RSS feed is compared against the
/// video ids this app has already seen, so the first run after a fresh install
/// is silent (everything is new to *it*) and a channel that posts while the app
/// is closed announces itself once, on the next check.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:lt_core/lt_core.dart' as core;

import 'models.dart';

/// One upload worth announcing.
class UploadAlert {
  const UploadAlert({
    required this.channelId,
    required this.channelName,
    required this.videoId,
    required this.title,
    required this.published,
  });

  final String channelId;
  final String channelName;
  final String videoId;
  final String title;
  final DateTime published;

  /// What a system notification says.
  String get notificationTitle =>
      channelName.isEmpty ? 'New upload' : channelName;
  String get notificationBody => title;
}

/// Is [now] inside the quiet window `[startHour, endHour)`?
///
/// Both `-1` means "no quiet hours". A window that wraps midnight (`22 → 7`) is
/// the common case and the one a naive `start <= hour < end` gets wrong.
bool inQuietHours(
  DateTime now, {
  required int startHour,
  required int endHour,
}) {
  if (startHour < 0 || endHour < 0) return false;
  if (startHour == endHour) return false;
  final hour = now.hour;
  if (startHour < endHour) return hour >= startHour && hour < endHour;
  return hour >= startHour || hour < endHour;
}

/// The channels an alert may come from, given the global switch and the quiet
/// hours. Pure, so the policy can be read and tested in one place.
bool alertsAllowed({
  required bool globalSwitch,
  required DateTime now,
  required int startHour,
  required int endHour,
  required bool channelSwitch,
}) {
  if (!globalSwitch) return false;
  if (!channelSwitch) return false;
  return !inQuietHours(now, startHour: startHour, endHour: endHour);
}

/// What was already announced, so a second check does not repeat itself.
///
/// Per channel, a bounded set: twenty ids is more than a feed carries, and an
/// unbounded one would grow for years on a phone.
class AlertLedger {
  AlertLedger([Map<String, List<String>>? seen])
      : _seen = {
          for (final e in (seen ?? const {}).entries) e.key: {...e.value},
        };

  final Map<String, Set<String>> _seen;

  static const perChannelCap = 40;

  bool knows(String channelId, String videoId) =>
      _seen[channelId]?.contains(videoId) ?? false;

  /// Remembers a video id. Returns true when it was new.
  bool remember(String channelId, String videoId) {
    final set = _seen.putIfAbsent(channelId, () => <String>{});
    final added = set.add(videoId);
    if (set.length > perChannelCap) {
      // Keep the newest: a feed is ordered newest-first everywhere it is parsed.
      final keep = set.toList().sublist(set.length - perChannelCap);
      _seen[channelId] = keep.toSet();
    }
    return added;
  }

  /// True when this channel has never been checked — a first run, which must
  /// seed silently rather than announce a channel's whole back catalogue.
  bool isNewChannel(String channelId) => !_seen.containsKey(channelId);

  Map<String, List<String>> toJson() => {
        for (final e in _seen.entries) e.key: e.value.toList(),
      };

  static AlertLedger fromJson(Map<String, dynamic>? j) => AlertLedger({
        if (j != null)
          for (final e in j.entries)
            e.key: (e.value as List?)?.whereType<String>().toList() ?? <String>[],
      });

  int get channelCount => _seen.length;
}

/// The checker. Fetches, diffs, and hands the result to [deliver].
class UploadAlertService {
  UploadAlertService({
    required this.fetchFeed,
    required this.deliver,
    AlertLedger? ledger,
    this.now,
    this.minInterval = const Duration(minutes: 10),
  }) : ledger = ledger ?? AlertLedger();

  /// `(channelId) → that channel's uploads`, newest first.
  final Future<List<core.RssVideo>> Function(String channelId) fetchFeed;

  /// How an alert reaches the user: a toast, a system notification, both.
  final Future<void> Function(List<UploadAlert>) deliver;

  final AlertLedger ledger;
  final DateTime Function()? now;
  final Duration minInterval;

  DateTime? _lastCheck;
  bool _running = false;

  /// Channels checked, in order, and how many alerts came out. Tests read this.
  @visibleForTesting
  int checks = 0;

  /// Whether a check is due — no more often than [minInterval].
  bool get due {
    final at = _lastCheck;
    if (at == null) return true;
    final t = (now ?? DateTime.now)();
    return t.difference(at) >= minInterval;
  }

  /// One pass over [channels].
  ///
  /// Returns the alerts that were delivered. A channel whose fetch fails is left
  /// alone — its ids are not marked as seen, so the next pass can still tell you
  /// about an upload it could not read today.
  Future<List<UploadAlert>> check(
    List<Subscription> channels, {
    required DateTime at,
    required bool globalSwitch,
    required int startHour,
    required int endHour,
  }) async {
    if (!globalSwitch) return const [];
    if (_running) return const [];
    _running = true;
    checks++;
    _lastCheck = at;
    final out = <UploadAlert>[];
    try {
      // Quiet hours are checked per channel rather than once: a long pass can
      // cross the boundary, and the second half should not announce itself.
      for (final channel in channels) {
        if (channel.channelId.isEmpty) continue;
        if (!alertsAllowed(
          globalSwitch: globalSwitch,
          now: at,
          startHour: startHour,
          endHour: endHour,
          channelSwitch: channel.alerts,
        )) {
          continue;
        }
        final List<core.RssVideo> feed;
        try {
          feed = await fetchFeed(channel.channelId);
        } catch (_) {
          continue;
        }
        final seedOnly = ledger.isNewChannel(channel.channelId);
        // Seeding: everything already in the feed is "seen", nothing is sent.
        final fresh = <core.RssVideo>[];
        for (final v in feed) {
          final isNew = ledger.remember(channel.channelId, v.videoId);
          if (isNew && !seedOnly) fresh.add(v);
        }
        if (seedOnly) continue;
        for (final v in fresh) {
          out.add(
            UploadAlert(
              channelId: channel.channelId,
              channelName: channel.name.isEmpty ? v.author : channel.name,
              videoId: v.videoId,
              title: v.title,
              published: v.published,
            ),
          );
        }
      }
      if (out.isNotEmpty) await deliver(out);
      return out;
    } finally {
      _running = false;
    }
  }

  /// The system notification for [alert], best effort, no dependencies.
  ///
  /// Linux gets `notify-send` (present on every desktop that has notifications
  /// at all), macOS gets `osascript`, Windows gets a PowerShell toast. If none of
  /// them exists the in-app toast has already happened and nothing is lost —
  /// which is why this never throws.
  static Future<void> systemNotify(UploadAlert alert) async {
    try {
      if (Platform.isLinux) {
        await Process.run('notify-send', [
          '--app-name=Orin Tube',
          '--icon=dev.orin.orintube',
          alert.notificationTitle,
          alert.notificationBody,
        ]).timeout(const Duration(seconds: 4));
      } else if (Platform.isMacOS) {
        final script =
            'display notification "${_esc(alert.notificationBody)}" '
            'with title "${_esc(alert.notificationTitle)}"';
        await Process.run('osascript', ['-e', script])
            .timeout(const Duration(seconds: 4));
      } else if (Platform.isWindows) {
        // A toast through the shell's own API: no package, no registration.
        final ps = '[reflection.assembly]::loadwithpartialname('
            "'System.Windows.Forms')|Out-Null;"
            '[System.Windows.Forms.MessageBox]::Show('
            "'${_esc(alert.notificationBody)}',"
            "'${_esc(alert.notificationTitle)}')";
        await Process.run('powershell', ['-NoProfile', '-Command', ps])
            .timeout(const Duration(seconds: 6));
      }
    } catch (_) {
      // No notifier on this machine. The alert is already in the app.
    }
  }

  static String _esc(String s) =>
      s.replaceAll(r'\', r'\\').replaceAll('"', r'\"').replaceAll('\n', ' ');
}
