import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:media_kit/media_kit.dart';

import 'extractor_bridge.dart';
import 'platform_pip.dart';
import 'session.dart';
import 'stream_policy.dart';

/// What the app knows about its own failures.
///
/// Written after the first on-device run came back as "videos don't play and
/// nothing else works": from the outside that is indistinguishable from a dead
/// network, a broken extractor, an unsupported codec or a black rectangle, and
/// none of those leaves a trace a user can send. So the app now records what
/// went wrong and can test itself, on the device, in place.
class DiagEvent {
  DiagEvent({required this.label, required this.message, required this.at});

  final String label;
  final String message;
  final DateTime at;

  @override
  String toString() => '[${at.toIso8601String()}] $label: $message';
}

/// One line of the self-test.
class DiagCheck {
  DiagCheck(this.label, {this.ok, this.detail = ''});

  final String label;

  /// `null` while the check is still running.
  bool? ok;
  String detail;

  bool get running => ok == null;
}

class Diagnostics {
  Diagnostics._();

  static final List<DiagEvent> _events = <DiagEvent>[];

  /// The list from the most recent [selfTest], mutated as the checks run so a
  /// page can show progress instead of a frozen button.
  static List<DiagCheck> lastRun = <DiagCheck>[];

  /// Bumped on every record, so a page can rebuild without polling.
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static List<DiagEvent> get events => List<DiagEvent>.unmodifiable(_events);

  static void record(String label, Object? error) {
    final text = '${error ?? 'unknown error'}';
    _events.insert(
      0,
      DiagEvent(
        label: label,
        message: text.length > 500 ? '${text.substring(0, 500)}…' : text,
        at: DateTime.now(),
      ),
    );
    if (_events.length > 40) _events.removeLast();
    revision.value++;
    debugPrint('diagnostics: $label — $text');
  }

  static void clear() {
    _events.clear();
    revision.value++;
  }

  /// Installs the three hooks that turn a silent failure into a visible one.
  ///
  /// In release Flutter paints a grey box and prints to a console nobody is
  /// reading; here the box says what happened, and the message also lands in the
  /// report. `PlatformDispatcher.onError` returns `true` on purpose: a dead
  /// thumbnail or a failed decode should not take the app down with it.
  static void install() {
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      previous?.call(details);
      record('flutter', details.exception);
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      record('async', error);
      return true;
    };
    ErrorWidget.builder = (details) => _ErrorCard(details);
  }

  // ─────────────────────────────────────────────────────────────── self test ──

  /// The on-device test. Each check fails on its own, so the report names the
  /// layer that died: disk, library, network, extractor, CDN or libmpv.
  static Future<List<DiagCheck>> selfTest({
    void Function(DiagCheck check)? onUpdate,
    String probeId = 'dQw4w9WgXcQ',
  }) async {
    final checks = <DiagCheck>[];
    lastRun = checks;

    Future<void> step(String label, Future<String?> Function() body) async {
      final check = DiagCheck(label);
      checks.add(check);
      onUpdate?.call(check);
      final watch = Stopwatch()..start();
      try {
        final detail = await body().timeout(
          const Duration(seconds: 25),
          onTimeout: () => throw TimeoutException('no answer in 25 s'),
        );
        check
          ..ok = true
          ..detail = '${detail ?? ''} · ${watch.elapsedMilliseconds} ms';
      } catch (e) {
        check
          ..ok = false
          ..detail = '$e';
        record('self-test · $label', e);
      }
      onUpdate?.call(check);
    }

    await step('data directory', () async {
      final dir = Session.dataDir;
      if (dir.isEmpty) throw StateError('Session.dataDir is empty');
      final probe = File('$dir/diag-probe.txt');
      await probe.writeAsString('orin');
      final back = await probe.readAsString();
      await probe.delete();
      return '$dir · write+read ok (${back.length} bytes)';
    });

    await step('library', () async {
      final lib = Session.library;
      final file = File('${Session.dataDir}/library.json');
      final size = file.existsSync() ? file.lengthSync() : 0;
      return '${lib.subscriptions.length} subs · ${lib.history.length} history · '
          '${lib.saved.length} saved · ${size ~/ 1024} KB on disk';
    });

    await step('network · search', () async {
      final bundle = await Session.api.searchBundle('music');
      if (bundle.videos.isEmpty) throw StateError('search returned 0 items');
      return '${bundle.videos.length} results';
    });

    core.StreamInfo? info;
    var ladderWorked = false;

    await step('extractor · clients', () async {
      final rows = await Session.api.probePlayback(probeId);
      final playable = rows.where(
        (r) => (r['with_url'] as int? ?? 0) > 0,
      );
      final lines = rows
          .map(
            (r) => '${r['client']}=${r['status']}'
                '${r['with_url'] == null ? '' : ' url:${r['with_url']}'}'
                '${(r['ciphered'] as int? ?? 0) > 0 ? ' cipher:${r['ciphered']}' : ''}'
                '${r['hls'] == true ? ' hls' : ''}'
                '${r['sabr'] == true ? ' sabr' : ''}',
          )
          .join(' · ');
      if (playable.isEmpty) {
        throw StateError(lines);
      }
      return lines;
    });

    await step('poToken · BotGuard', () async {
      if (!await ExtractorBridge.isAvailable) {
        return 'not on this platform — no BotGuard runtime';
      }
      // The self-test used to stop at the ladder, which answers fine for an
      // ordinary video and says nothing about the ones YouTube bot-checks. This
      // step proves the token path end to end: mint, then replay the request
      // with the token attached.
      final visitor = await Session.api.client.visitorForPlayback();
      final token = await ExtractorBridge.poToken(probeId);
      if (token == null) {
        throw StateError('BotGuard minted nothing — the WebView path failed');
      }
      final streamToken =
          visitor == null ? null : await ExtractorBridge.poToken(visitor);
      final tokened = await Session.api.client.getStreamsWithPoToken(
        probeId,
        playerToken: token,
        streamToken: streamToken,
        visitorData: visitor,
      );
      final videos = tokened.videoStreams.length;
      final audios = tokened.audioStreams.length;
      final sabr = tokened.serverAbrUrl != null ? ' · sabr only' : '';
      if (videos == 0 && audios == 0) {
        throw StateError('token ${token.length} chars, but the answer had no '
            'direct formats$sabr');
      }
      return 'player token ${token.length} chars · '
          'stream token ${streamToken?.length ?? 0} chars · '
          '$videos video · $audios audio$sabr';
    });

    await step('extractor · webview (Android)', () async {
      if (!await ExtractorBridge.isAvailable) {
        return 'not on this platform — Dart ladder only';
      }
      // Only interesting when the Dart ladder fails; the Android embed page
      // answers "This video is unavailable" for plenty of videos and that is
      // not a defect in Orin.
      if (ladderWorked) {
        return 'not needed — the Dart ladder answered';
      }
      final json = await ExtractorBridge.webviewPlayer(probeId);
      if (json == null) throw StateError('the bridge returned nothing');
      final status =
          (json['playabilityStatus'] as Map<String, dynamic>?)?['status'];
      final streaming =
          (json['streamingData'] as Map?)?.cast<String, dynamic>() ?? const {};
      final formats = <Map<dynamic, dynamic>>[
        ...((streaming['formats'] as List?) ?? const [])
            .whereType<Map<dynamic, dynamic>>(),
        ...((streaming['adaptiveFormats'] as List?) ?? const [])
            .whereType<Map<dynamic, dynamic>>(),
      ];
      final withs = formats.where((f) => f['url'] is String).length;
      final ciphered = formats
          .where((f) => f['signatureCipher'] != null || f['cipher'] != null)
          .length;
      final reason = readTextOf(
        (json['playabilityStatus'] as Map<String, dynamic>?)?['reason'],
      );
      final detail = 'status $status · ${formats.length} formats · '
          '$withs with url · $ciphered ciphered · '
          'hls ${streaming['hlsManifestUrl'] != null} · '
          'sabr ${streaming['serverAbrStreamingUrl'] != null}';
      if (withs == 0 && streaming['hlsManifestUrl'] == null) {
        throw StateError('$detail${reason.isEmpty ? '' : ' — $reason'}');
      }
      return detail;
    });

    await step('extractor · player response', () async {
      info = await Session.api.streams(probeId, refresh: true);
      final videos = info!.videoStreams.length;
      final audios = info!.audioStreams.length;
      if (videos == 0) throw StateError('no video streams in the response');
      if (audios == 0) throw StateError('no audio streams in the response');
      ladderWorked = true;
      return '$videos video · $audios audio · '
          'itag ${info!.bestVideo?.itag ?? '?'}';
    });

    await step('playback plan', () async {
      if (info == null) throw StateError('no stream info to plan from');
      final plan = Session.api.describePlan(
        info!,
        Session.library.settings.maxVideoHeight,
      );
      if (plan == 'nothing playable') {
        throw StateError('nothing usable in the response');
      }
      return plan;
    });

    await step('cdn · range request', () async {
      final format = info?.bestVideo;
      if (format == null) throw StateError('no stream to probe');
      final client = HttpClient();
      try {
        final request = await client.getUrl(Uri.parse(format.url));
        request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-1023');
        final response = await request.close();
        final bytes = await response.fold<int>(
          0,
          (sum, chunk) => sum + chunk.length,
        );
        if (response.statusCode != 200 && response.statusCode != 206) {
          throw StateError('HTTP ${response.statusCode}');
        }
        return 'HTTP ${response.statusCode} · $bytes bytes · '
            '${response.headers.contentType?.mimeType ?? 'unknown type'}';
      } finally {
        client.close(force: true);
      }
    });

    await step('libmpv · audio', () async {
      // Probe the track the app would actually open, not the best one in the
      // response: those differ whenever the cap or the codec ranking applies.
      final format = info == null
          ? null
          : Session.api.pickAudio(
              info!,
              quality: Session.library.settings.audioQuality,
            );
      if (format == null) throw StateError('no audio stream to open');
      return _probeMpv(format.url);
    });

    await step('libmpv · video', () async {
      final format = info == null
          ? null
          : Session.api.pickVideo(
              info!,
              effectiveMaxHeight(
                setting: Session.library.settings.maxVideoHeight,
                dataSaver: Session.library.settings.dataSaver,
              ),
              codec: Session.library.settings.codecPreference,
            );
      if (format == null) throw StateError('no video stream to open');
      return _probeMpv(format.url, video: true);
    });

    await step('picture-in-picture', () async {
      final supported = await PlatformPip.isSupported();
      if (!supported) {
        throw StateError('no PiP on this platform (mini player instead)');
      }
      return 'supported';
    });

    return checks;
  }

  /// Opens a URL in a throwaway libmpv and waits for it to actually play.
  ///
  /// This is the check that separates "the app never got a URL" from "libmpv
  /// could not decode it" — the two look identical on screen.
  static Future<String> _probeMpv(String url, {bool video = false}) async {
    final probe = Player(
      configuration: video
          ? const PlayerConfiguration(vo: 'gpu')
          : const PlayerConfiguration(),
    );
    final done = Completer<String>();
    final subs = <StreamSubscription<dynamic>>[
      // A video track can report `playing` before a single frame is decoded, so
      // for video we wait for a real width instead: that is the difference
      // between "mpv started" and "you can see something".
      if (video)
        probe.stream.width.listen((w) {
          if ((w ?? 0) > 0 && !done.isCompleted) {
            done.complete('decoded a frame');
          }
        })
      else
        probe.stream.playing.listen((playing) {
          if (playing && !done.isCompleted) done.complete('playing');
        }),
      probe.stream.error.listen((error) {
        if (!done.isCompleted) done.complete('error: $error');
      }),
    ];
    try {
      await probe.open(Media(url), play: true);
      final result = await done.future.timeout(
        const Duration(seconds: 15),
        onTimeout: () => 'opened but never reported playing in 15 s',
      );
      final duration = probe.state.duration;
      final width = probe.state.width;
      return video
          ? '$result · ${width}px · ${duration.inSeconds}s'
          : '$result · ${duration.inSeconds}s';
    } finally {
      for (final s in subs) {
        await s.cancel();
      }
      await probe.dispose();
    }
  }

  // ────────────────────────────────────────────────────────────────── report ──

  static String report({
    List<DiagCheck> checks = const <DiagCheck>[],
    String? version,
  }) {
    final buffer = StringBuffer()
      ..writeln('Orin Tube self-test')
      ..writeln('when: ${DateTime.now().toIso8601String()}')
      ..writeln(
        'platform: ${defaultTargetPlatform.name} · debug=$kDebugMode · '
        'build=${version ?? 'dev'}',
      )
      ..writeln('data: ${Session.dataDir}')
      ..writeln();
    if (checks.isNotEmpty) {
      buffer.writeln('checks');
      for (final check in checks) {
        final mark = check.ok == null ? '·' : (check.ok! ? 'ok  ' : 'FAIL');
        buffer.writeln('  [$mark] ${check.label} — ${check.detail}');
      }
      buffer.writeln();
    }
    buffer.writeln('recent errors (${_events.length})');
    if (_events.isEmpty) {
      buffer.writeln('  none recorded');
    } else {
      for (final event in _events) {
        buffer.writeln('  ${event.at.toIso8601String()} · ${event.label}');
        buffer.writeln('    ${event.message.replaceAll('\n', '\n    ')}');
      }
    }
    return buffer.toString();
  }

  /// JSON, for pasting into an issue without losing structure.
  static String reportJson(List<DiagCheck> checks) =>
      const JsonEncoder.withIndent('  ').convert(<String, Object?>{
        'platform': defaultTargetPlatform.name,
        'debug': kDebugMode,
        'dataDir': Session.dataDir,
        'checks': <Object?>[
          for (final check in checks)
            <String, Object?>{
              'label': check.label,
              'ok': check.ok,
              'detail': check.detail,
            },
        ],
        'events': <Object?>[
          for (final event in _events)
            <String, Object?>{
              'at': event.at.toIso8601String(),
              'label': event.label,
              'message': event.message,
            },
        ],
      });
}

/// YouTube wraps strings in `{simpleText}` or `{runs:[{text}]}`; the reason on a
/// failed playability status is one of those.
String readTextOf(Object? node) {
  if (node == null) return '';
  if (node is String) return node;
  if (node is Map<dynamic, dynamic>) {
    final simple = node['simpleText'];
    if (simple is String) return simple;
    final runs = node['runs'];
    if (runs is List) {
      return runs
          .whereType<Map<dynamic, dynamic>>()
          .map((r) => r['text'] as String? ?? '')
          .join();
    }
  }
  return '';
}

/// The replacement for Flutter's grey box: the failure, on the screen, in words.
class _ErrorCard extends StatelessWidget {
  const _ErrorCard(this.details);

  final FlutterErrorDetails details;

  @override
  Widget build(BuildContext context) {
    final text = '${details.exception}';
    return Container(
      color: const Color(0xFF17070A),
      padding: const EdgeInsets.all(12),
      alignment: Alignment.centerLeft,
      child: Text(
        text.length > 400 ? '${text.substring(0, 400)}…' : text,
        style: const TextStyle(
          color: Color(0xFFFFB2B2),
          fontSize: 11,
          height: 1.35,
        ),
      ),
    );
  }
}
