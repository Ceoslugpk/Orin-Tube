/// "Is this connection metered?" — the question the download queue asks before
/// it starts moving megabytes.
///
/// Dart cannot answer it. Android can (`ConnectivityManager` +
/// `NetworkCapabilities.NET_CAPABILITY_NOT_METERED`), and this app already has a
/// Kotlin bridge, so the answer comes from there; a desktop build has no metered
/// concept at all and reports "no".
///
/// The default is *not metered*. That direction is deliberate: blocking a
/// download because the platform could not classify the network would look
/// exactly like a broken download button.
library;

import 'package:flutter/services.dart';

typedef MeteredProbe = Future<bool> Function();

class NetworkGuard {
  NetworkGuard({MeteredProbe? probe}) : _probe = probe ?? _channelProbe;

  /// The one instance the app shares.
  ///
  /// The cache in here is the point: the stream policy asks this every time a
  /// video opens, and a fresh instance per call would mean a platform round trip
  /// per video for an answer that changes when the user switches network, not
  /// when the video does.
  static final NetworkGuard shared = NetworkGuard();

  final MeteredProbe _probe;

  static const _channel = MethodChannel('dev.orin.orintube/network');

  static Future<bool> _channelProbe() async {
    try {
      return await _channel.invokeMethod<bool>('isMetered') ?? false;
    } catch (_) {
      // Three cases, all of them "unmetered" on purpose: a desktop build with
      // no bridge (MissingPluginException), a bridge that returned an error
      // (PlatformException), and a plain unit test with no binding at all
      // (StateError from `_findBinaryMessenger`). Catching the last one too is
      // why the catch is not narrowed — a queue that stalls because a test has
      // no platform would be a bug reported as a network policy.
      return false;
    }
  }

  /// Cached for [ttl] so a hundred queued items do not make a hundred channel
  /// calls; long enough to be cheap, short enough that plugging in Ethernet or
  /// joining Wi-Fi does not need an app restart.
  Duration ttl = const Duration(seconds: 20);
  bool? _last;
  DateTime? _at;

  Future<bool> isMetered({bool refresh = false}) async {
    final at = _at;
    if (!refresh && at != null && _last != null) {
      if (DateTime.now().difference(at) < ttl) return _last!;
    }
    final value = await _probe();
    _last = value;
    _at = DateTime.now();
    return value;
  }

  /// Whether a download may start right now.
  ///
  /// [wifiOnly] is the user's setting; when it is off this always returns true
  /// without asking the platform anything.
  Future<bool> mayDownload({required bool wifiOnly}) async {
    if (!wifiOnly) return true;
    return !await isMetered();
  }
}
