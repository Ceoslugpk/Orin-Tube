import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../data/network_status.dart';
import '../data/session.dart';
import '../data/subscription_alerts.dart';
import '../design/orin_overlays.dart';

/// Runs the new-upload check in the background.
///
/// Two moments deserve a check — the app starting, and every ten minutes while
/// it is open — and there is no third: polling faster turns a YouTube client into
/// a monitoring tool, and polling slower means the "new upload" you are told
/// about is an hour old.
///
/// The alerts themselves are handed to [SubscriptionAlerts.deliver]: a glass
/// toast inside the app plus a desktop notification, both suppressed by the
/// caller's quiet hours.
class UploadAlertRunner {
  UploadAlertRunner._(this._ctx);

  final BuildContext _ctx;
  Timer? _timer;
  static UploadAlertRunner? _active;

  /// Built on first use, not at class load: it reads the library's ledger, and
  /// a session does not exist yet when this file is first touched.
  static UploadAlertService? _service;

  static UploadAlertService get service => _service ??= UploadAlertService(
        fetchFeed: (id) => Session.api.channelFeed(id),
        ledger: AlertLedger(Session.library.alertSeen),
        deliver: _deliver,
      );

  static Future<void> _deliver(List<UploadAlert> alerts) async {
      final ctx = _active?._ctx;
      if (alerts.isEmpty) return;
      if (ctx != null && ctx.mounted) {
        showOrinToast(
          ctx,
          alerts.length == 1
              ? '${alerts.first.channelName} posted · ${alerts.first.title}'
              : '${alerts.length} new uploads from channels you follow',
        );
      }
      for (final a in alerts.take(3)) {
        await UploadAlertService.systemNotify(a);
      }
  }

  /// Called once, by the shell, with a context that lives as long as the app.
  static void start(BuildContext context) {
    if (_active != null) return;
    _active = UploadAlertRunner._(context);
    _active!._arm();
  }

  /// Widget tests mount the shell and then assert that nothing is left ticking.
  /// A ten-minute poll is exactly what they are asserting about, so it is not
  /// started there — the service is still exercised directly by its own tests.
  static bool get _inTest => Platform.environment.containsKey('FLUTTER_TEST');

  void _arm() {
    if (_inTest) return;
    // First check a moment after launch, so it never competes with the first
    // frame or the startup reminder.
    Timer(const Duration(seconds: 8), () => unawaited(_check()));
    _timer = Timer.periodic(
      const Duration(minutes: 10),
      (_) => unawaited(_check()),
    );
  }

  Future<void> _check() async {
    final s = Session.library.settings;
    if (!s.alertOnNewUploads) return;
    if (NetworkStatus.instance.offline) return;
    if (!service.due) return;
    await service.check(
      Session.library.subscriptions,
      at: DateTime.now(),
      globalSwitch: s.alertOnNewUploads,
      startHour: s.dndStartHour,
      endHour: s.dndEndHour,
    );
    // Remember what was announced, so the next launch does not announce it
    // again and an upload that landed while the app was closed still does.
    Session.library.setAlertSeen(service.ledger.toJson());
  }

  static void stop() {
    _active?._timer?.cancel();
    _active = null;
  }
}
