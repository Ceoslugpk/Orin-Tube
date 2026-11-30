/// "Are we online, and is the connection good enough?"
///
/// Orin has no connectivity plugin and does not want one: a dependency that
/// reports the state of the interface tells you the cable is plugged in, not
/// whether YouTube answers, and the two disagree often enough that the app
/// looked offline while it was merely being refused.
///
/// So this class is told, not asked: the surfaces that talk to the network report
/// what happened ([reportSuccess], [reportFailure]), and a small probe settles
/// the question while the app believes it is offline — which is what makes
/// "auto-recover when the connection returns" possible without a polling loop
/// running all the time.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// A latency above this is "slow": playable, but not worth 1080p.
const slowLatency = Duration(milliseconds: 900);

/// Two consecutive slow probes, not one: a single 1 s response is a hiccup, and
/// dropping the picture to 480p on a hiccup is worse than waiting.
const slowProbesToConfirm = 2;

/// Probes faster than this clear the "slow" flag again.
const fastProbesToClear = 3;

/// How long a probe may take before it counts as a failure.
const probeTimeout = Duration(seconds: 6);

/// The state a banner needs.
enum NetworkState { online, slow, offline }

class NetworkStatus extends ChangeNotifier {
  NetworkStatus({Future<Duration?> Function()? probe})
      : _probe = probe ?? _httpProbe;

  /// The app's only instance. Tests build their own with a fake probe.
  static final NetworkStatus instance = NetworkStatus();

  final Future<Duration?> Function() _probe;

  NetworkState _state = NetworkState.online;
  NetworkState get state => _state;

  bool get online => _state != NetworkState.offline;
  bool get offline => _state == NetworkState.offline;
  bool get slow => _state == NetworkState.slow;

  String? _lastError;
  String? get lastError => _lastError;

  Duration _lastLatency = Duration.zero;
  Duration get lastLatency => _lastLatency;

  int _slowStreak = 0;
  int _fastStreak = 0;

  Timer? _retry;
  bool _checking = false;
  bool get checking => _checking;

  /// Every 15 s while offline, and never while online: an app that pings
  /// YouTube on a schedule is an app that shows up in somebody's firewall log
  /// for no reason.
  Duration retryInterval = const Duration(seconds: 15);

  /// Reported by every request that worked.
  void reportSuccess({Duration? latency}) {
    if (latency != null) _noteLatency(latency);
    if (_state == NetworkState.offline) {
      _state = NetworkState.online;
      _lastError = null;
      _retry?.cancel();
      _retry = null;
      notifyListeners();
    }
  }

  /// Reported by a request that failed.
  ///
  /// Only failures that *are* connectivity count: an HTTP 500 or a parse error
  /// means the network is fine and YouTube is having a moment, and turning that
  /// into "you are offline" is a lie the user cannot act on.
  void reportFailure(Object error) {
    if (!looksLikeNetworkError(error)) return;
    _lastError = '$error';
    if (_state == NetworkState.offline) return;
    _state = NetworkState.offline;
    _armRetry();
    notifyListeners();
  }

  void _noteLatency(Duration latency) {
    _lastLatency = latency;
    if (latency > slowLatency) {
      _fastStreak = 0;
      _slowStreak++;
      if (_slowStreak >= slowProbesToConfirm && _state == NetworkState.online) {
        _state = NetworkState.slow;
        notifyListeners();
      }
    } else {
      _slowStreak = 0;
      _fastStreak++;
      if (_fastStreak >= fastProbesToClear && _state == NetworkState.slow) {
        _state = NetworkState.online;
        notifyListeners();
      }
    }
  }

  /// Asks the network directly. Used by the probe timer and by "Retry".
  Future<bool> check({bool manual = false}) async {
    if (_checking) return online;
    _checking = true;
    if (manual) notifyListeners();
    try {
      final latency = await _probe();
      _checking = false;
      if (latency == null) {
        if (_state != NetworkState.offline) {
          _state = NetworkState.offline;
          _armRetry();
        }
        notifyListeners();
        return false;
      }
      _noteLatency(latency);
      final wasOffline = _state == NetworkState.offline;
      if (wasOffline) {
        _lastError = null;
        // Straight back to online: the probe is the authority on offline.
        _state = NetworkState.online;
        _retry?.cancel();
        _retry = null;
      }
      notifyListeners();
      return true;
    } catch (e) {
      _checking = false;
      reportFailure(e);
      return false;
    }
  }

  void _armRetry() {
    _retry?.cancel();
    _retry = Timer.periodic(retryInterval, (_) {
      unawaited(check());
    });
  }

  @override
  void dispose() {
    _retry?.cancel();
    super.dispose();
  }

  /// A HEAD request for the one URL Google keeps answerless on purpose.
  static Future<Duration?> _httpProbe() async {
    final client = HttpClient()
      ..connectionTimeout = probeTimeout
      ..idleTimeout = const Duration(seconds: 2);
    final started = DateTime.now();
    try {
      final req = await client
          .headUrl(Uri.parse('https://www.youtube.com/generate_204'))
          .timeout(probeTimeout);
      final res = await req.close().timeout(probeTimeout);
      await res.drain<void>();
      if (res.statusCode >= 400) return null;
      return DateTime.now().difference(started);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }
}

/// Whether [error] is a connectivity failure rather than a server or parse error.
///
/// Deliberately generous about the exceptions and strict about HTTP statuses: a
/// socket error, a timeout or a DNS failure is the network; an `InnertubeException`
/// that carries a status code is YouTube answering.
bool looksLikeNetworkError(Object error) {
  if (error is SocketException) return true;
  if (error is TimeoutException) return true;
  if (error is HandshakeException) return true;
  if (error is HttpException) return true;
  if (error is TlsException) return true;
  final text = '$error'.toLowerCase();
  if (text.contains('socketexception')) return true;
  if (text.contains('failed host lookup')) return true;
  if (text.contains('connection refused')) return true;
  if (text.contains('connection closed') ||
      text.contains('connection reset') ||
      text.contains('connection terminated')) {
    return true;
  }
  if (text.contains('network is unreachable')) return true;
  if (text.contains('timed out') || text.contains('timeout')) return true;
  if (text.contains('no address associated with hostname')) return true;
  // An innertube error with a status is YouTube's answer, not the network's.
  if (text.contains('http ') && RegExp(r'http \d{3}').hasMatch(text)) {
    return false;
  }
  return false;
}

/// How much buffer ahead of the playhead counts as healthy, in seconds.
const bufferHealthySeconds = 12;

/// The same line on a slow link, where it warns earlier.
///
/// Higher than [bufferHealthySeconds], not lower: on a connection that is
/// already struggling, 15 s of buffer is not comfort, it is the whole margin.
const bufferSlowHealthySeconds = 20;

/// The label for the buffer chip, or null when the buffer is healthy.
///
/// Shown only when it is worth saying: "8 s ahead" on a fast connection is
/// noise, "2 s ahead" on a train is the reason the picture will stop in a
/// moment, and the two must not look the same.
String? bufferHealthLabel(Duration ahead, {bool slow = false}) {
  final seconds = ahead.inMilliseconds / 1000;
  // On a slow link the buffer drains faster than it fills, so the same number
  // of seconds is less reassuring: say something at 7 s, not at 12.
  final threshold = slow ? bufferSlowHealthySeconds : bufferHealthySeconds;
  if (seconds >= threshold) return null;
  if (seconds <= 0.5) return slow ? 'Waiting for data' : 'Buffering';
  return '${seconds.floor()} s ahead';
}
