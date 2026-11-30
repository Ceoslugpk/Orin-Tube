import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The one place where Orin talks to a platform implementation of the extractor.
///
/// Two things cannot be done from pure Dart today:
///
///  1. **poToken / BotGuard.** WEB and MWEB playback are gated behind a
///     proof-of-origin token minted by a BotGuard challenge that needs a real
///     browser JavaScript environment. Android already has a WebView, so instead
///     of re-implementing BotGuard we ask the WebView to make the player request
///     *from inside the page session* — the request then carries whatever
///     attestation YouTube expects. (docs/CONTENT_PIPELINE.md §3)
///
///  2. **SABR / UMP.** When YouTube answers with `serverAbrStreamingUrl` instead
///     of direct URLs, the bytes come over a protobuf-framed duplex stream.
///     LibreTube already has a working Kotlin implementation
///     (`SabrDownloadProvider.kt`); we bind to it rather than porting the schema
///     blind, because a wrong guess there is invisible until playback fails.
///
/// Everywhere else this class is inert: [isAvailable] is false and callers fall
/// back to the Dart ladder, which is what handles all five platforms today.
class ExtractorBridge {
  ExtractorBridge._();

  static const _channel = MethodChannel('tube.orin/extractor');
  static const _events = EventChannel('tube.orin/extractor/downloads');

  static bool _available = false;
  static bool _probed = false;

  /// Only Android has the native side; desktop and iOS run the Dart ladder.
  static Future<bool> get isAvailable async {
    if (_probed) return _available;
    _probed = true;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return _available = false;
    }
    try {
      _available = await _channel.invokeMethod<bool>('available') ?? false;
    } on PlatformException {
      _available = false;
    } on MissingPluginException {
      _available = false;
    }
    return _available;
  }

  /// Fetches a player response through the WebView session, so poToken-gated
  /// clients (WEB/MWEB) start answering.
  ///
  /// Returns the raw Innertube JSON, or null when the bridge is unavailable or
  /// the WebView could not produce one. The Dart parser consumes it unchanged —
  /// this is a transport swap, not a second code path.
  static Future<Map<String, dynamic>?> webviewPlayer(
    String videoId, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    if (!await isAvailable) return null;
    try {
      final raw = await _channel.invokeMethod<String>(
        'webviewPlayer',
        {'videoId': videoId},
      ).timeout(timeout);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (e) {
      debugPrint('extractor: webviewPlayer failed ($e)');
      return null;
    }
  }

  /// Mints a BotGuard poToken bound to [identifier] on the native side.
  ///
  /// Two identifiers matter and they are not interchangeable: the video id
  /// mints the **player** token (`serviceIntegrityDimensions`), the visitor id
  /// mints the **streaming** token (the `pot` query parameter on every stream
  /// URL). NewPipeExtractor's `PoTokenProvider` documents both, and a stream URL
  /// without a valid `pot` is answered with HTTP 403 by the CDN.
  ///
  /// This is the only thing that gets past `LOGIN_REQUIRED · "Sign in to confirm
  /// you're not a bot"`, which is what YouTube answers for most label/music
  /// uploads — for *every* client, with the visitor id and client headers
  /// present. Returns null when there is no native side (desktop/iOS) or the
  /// mint failed, which is a normal outcome: the caller simply has one fewer
  /// trick.
  static Future<String?> poToken(
    String identifier, {
    Duration timeout = const Duration(seconds: 50),
  }) async {
    if (!await isAvailable) return null;
    try {
      final token = await _channel.invokeMethod<String>(
        'poToken',
        {'identifier': identifier},
      ).timeout(timeout);
      return (token == null || token.isEmpty) ? null : token;
    } catch (e) {
      debugPrint('extractor: poToken failed ($e)');
      return null;
    }
  }

  /// Starts a native SABR download. Progress arrives on [downloadProgress];
  /// the native side writes straight to [path] and resumes like the Dart
  /// downloader does.
  static Future<String?> startSabrDownload({
    required String videoId,
    required String serverAbrUrl,
    required String itag,
    required String path,
  }) async {
    if (!await isAvailable) return null;
    try {
      return await _channel.invokeMethod<String>('sabrDownload', {
        'videoId': videoId,
        'url': serverAbrUrl,
        'itag': itag,
        'path': path,
      });
    } catch (e) {
      debugPrint('extractor: sabrDownload failed ($e)');
      return null;
    }
  }

  static Future<void> cancelSabrDownload(String sessionId) async {
    if (!await isAvailable) return;
    try {
      await _channel.invokeMethod<void>('sabrCancel', {'session': sessionId});
    } catch (_) {}
  }

  /// `{session, received, total, done, error}` events from the native downloader.
  static Stream<Map<String, dynamic>> get downloadProgress =>
      _events.receiveBroadcastStream().map((event) {
        final map = (event as Map).cast<String, dynamic>();
        return map;
      }).handleError((Object e) => debugPrint('extractor: $e'));
}
