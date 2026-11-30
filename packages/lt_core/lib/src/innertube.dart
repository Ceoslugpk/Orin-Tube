import 'dart:convert';
import 'dart:math';

import 'clients.dart';
import 'cookies.dart';
import 'http.dart';
import 'trends.dart';
import 'json_paths.dart';
import 'models.dart';

part 'search_params.dart';
part 'surfaces.dart';

/// Innertube bootstrap: the API key and client version change over time and the
/// WEB client version is what poToken challenges are bound to, so both are
/// discovered from a watch page instead of hard-coded. LibreTube relies on
/// NewPipeExtractor for the same thing; this is the from-scratch equivalent.
class InnertubeBootstrap {
  InnertubeBootstrap({
    required this.transport,
    this.locale = 'en',
    this.region = 'US',
  });

  final HttpTransport transport;
  final String locale;
  final String region;

  String? apiKey;
  String? clientVersion;
  String? visitorData;
  DateTime? _fetchedAt;

  static const _fallbackKey = 'AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8';
  static const _fallbackVersion = '2.20261125.00.00';

  bool get isStale =>
      _fetchedAt == null ||
      DateTime.now().difference(_fetchedAt!) > const Duration(hours: 6);

  Future<void> discover({bool force = false}) async {
    if (!force && !isStale && apiKey != null) return;
    try {
      final res = await transport.send(
        'GET',
        Uri.parse('https://www.youtube.com/watch?v=dQw4w9WgXcQ&hl=$locale'),
        headers: {
          'User-Agent': YtClients.desktopUserAgent,
          // A consent interstitial is served instead of a watch page when the
          // egress IP is in the EU or UK. That page carries no
          // `INNERTUBE_API_KEY` and no `VISITOR_DATA`, so both scrapes come back
          // empty — and an empty visitor is a guaranteed bot wall (measured at
          // 1/12 videos playable without one, 12/12 with one). Accepting the
          // cookie keeps the scrape usable from anywhere.
          'Cookie': 'SOCS=CAI',
        },
      );
      apiKey = _match(res.body, r'"INNERTUBE_API_KEY":"([^"]+)"') ?? apiKey;
      clientVersion =
          _match(res.body, r'"INNERTUBE_CLIENT_VERSION":"([^"]+)"') ??
              clientVersion;
      visitorData =
          _match(res.body, r'"VISITOR_DATA":"([^"]+)"') ?? visitorData;
      _fetchedAt = DateTime.now();
    } catch (_) {
      // offline start-up: fall back to the last known-good values
    }
    apiKey ??= _fallbackKey;
    clientVersion ??= _fallbackVersion;
  }

  String? _match(String body, String pattern) {
    final m = RegExp(pattern).firstMatch(body);
    return m?.group(1);
  }
}

class InnertubeClient {
  InnertubeClient({
    HttpTransport? transport,
    this.locale = 'en',
    this.region = 'US',
    CookieJar? cookies,
  })  : transport = transport ?? IoHttpTransport(),
        _cookies = cookies {
    bootstrap = InnertubeBootstrap(
      transport: this.transport,
      locale: locale,
      region: region,
    );
  }

  final HttpTransport transport;
  final String locale;
  final String region;
  late final InnertubeBootstrap bootstrap;

  /// Signed-in cookies, when the user supplied a `cookies.txt`. Null is the
  /// normal case and changes nothing except that bot-walled videos stay walled.
  ///
  /// Not final: the Settings screen can load a jar mid-session, and the next
  /// resolve should use it without an app restart.
  CookieJar? _cookies;

  CookieJar? get cookies => _cookies;

  set cookies(CookieJar? jar) {
    _cookies = jar;
    // A jar is a different identity, so the visitor ids minted for the anonymous
    // one no longer describe this client.
    _visitors.clear();
  }

  /// Why the last resolve gave up, in the words of the ladder. Empty on success.
  String get playbackSummary => lastPlaybackTrace.join(' · ');

  /// Why the last player call failed, per client — surfaced in diagnostics.
  final List<String> lastPlaybackTrace = [];

  /// Whether the last resolve hit a genuine bot wall.
  ///
  /// Callers gate the sign-in prompt and the WebView fallback on this. They used
  /// to substring-match [lastPlaybackTrace] for `LOGIN_REQUIRED`, which fires on
  /// any refusal — a stale client version, a ciphered-format response, an
  /// unrelated 400 — and then told the user to sign in for a video that would
  /// have played on the next client in the ladder.
  bool _botWall = false;

  bool get lastWasBotWall => _botWall;

  /// Where the visitor id for the last attempt came from, for diagnostics:
  /// `client` (minted for that client), `web` (minted for WEB and lent to this
  /// client), `scrape` (off the watch page) or `none`.
  final Map<String, String> _visitorSource = {};

  Future<Map<String, dynamic>> _post(
    String endpoint,
    Map<String, dynamic> body, {
    required YtClient client,
    String? visitorData,
    String? region,
    Map<String, String> extraQuery = const {},
  }) async {
    await bootstrap.discover();
    final visitor = visitorData ?? bootstrap.visitorData;
    final base = client.useGapis
        ? 'https://youtubei.googleapis.com/youtubei/v1/$endpoint'
        : 'https://www.youtube.com/youtubei/v1/$endpoint';
    final query = <String, String>{
      'prettyPrint': 'false',
      if (!client.useGapis) 'key': bootstrap.apiKey ?? '',
      ...extraQuery,
    };
    final uri = Uri.parse(base).replace(queryParameters: query);
    final payload = <String, dynamic>{
      'context': client.context(
        hl: locale,
        gl: region ?? this.region,
        visitorData: visitor,
      ),
      'request': {'internalExperimentFlags': <String>[], 'useSsl': true},
      'user': {'lockedSafetyMode': false},
      if (!client.useGapis) 'visitorData': visitor,
      ...body,
    };
    final res = await transport.send(
      'POST',
      uri,
      headers: {
        ...client.headersFor(visitorData: visitor),
        if (client.useGapis) 'X-Goog-Api-Format-Version': '2',
        'Content-Type': 'application/json',
        // Present only when the user supplied cookies. With them YouTube sees a
        // signed-in session and the bot wall stops applying; without them nothing
        // about the request changes.
        if (_cookies?.header case final jar?) 'Cookie': jar,
        if (_cookies != null) 'X-Origin': 'https://www.youtube.com',
      },
      body: jsonEncode(payload),
    );
    if (!res.ok) {
      throw InnertubeException(
        '$endpoint → HTTP ${res.statusCode}',
        res.statusCode,
      );
    }
    return res.json;
  }

  /// Raw Innertube call, exposed for tools and for porting endpoints we have
  /// not wrapped yet. Not part of the app-facing API.
  Future<Map<String, dynamic>> postRaw(
    String endpoint,
    Map<String, dynamic> body, {
    YtClient? client,
  }) =>
      _post(
        endpoint,
        body,
        client: client ??
            YtClients.web(bootstrap.clientVersion ?? '2.20261125.00.00'),
      );

  /// Visitor ids, one per client. NewPipe is emphatic about this: *"we must
  /// always pass a valid visitorData to get valid player responses"* — and it
  /// has to be one YouTube handed out **to that client**, not the desktop one
  /// scraped off a watch page. A mismatched visitor id is one of the signals
  /// behind the bot check.
  final Map<String, String> _visitors = {};

  static const _nonceAlphabet =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';

  /// 16-character content playback nonce, the same shape NewPipe generates.
  /// Every real client sends one and appends it to its stream URLs.
  String newCpn([int length = 16]) {
    final random = Random.secure();
    return String.fromCharCodes(
      List.generate(
        length,
        (_) => _nonceAlphabet.codeUnitAt(random.nextInt(_nonceAlphabet.length)),
      ),
    );
  }

  /// The visitor id to use with [client], fetching one from `/visitor_id` the
  /// first time. Falls back to the bootstrapped desktop value if YouTube will
  /// not hand one out, which is better than sending none.
  Future<String?> visitorFor(YtClient client) async {
    final cached = _visitors[client.name];
    if (cached != null) return cached;

    final minted = await _mintVisitor(client);
    if (minted != null) {
      _visitors[client.name] = minted;
      _visitorSource[client.name] = 'client';
      return minted;
    }

    // The playback clients are stingy about `/visitor_id` — VISIONOS and IOS
    // answer it with 400 often enough that the old code fell straight through
    // to the scraped value. A visitor minted for WEB is accepted by the player
    // request of every client in the ladder (measured: 5 of 5 previously walled
    // videos resolved), so borrow one before giving up.
    final webClient =
        YtClients.web(bootstrap.clientVersion ?? '2.20261125.00.00');
    final borrowed = await _mintVisitor(webClient);
    if (borrowed != null) {
      _visitors[client.name] = borrowed;
      _visitorSource[client.name] = 'web';
      return borrowed;
    }

    // Last resort: the value scraped off the watch page. It works, but it is a
    // desktop identity being presented by a mobile client, so it is recorded as
    // such in the trace.
    final scraped = bootstrap.visitorData;
    _visitorSource[client.name] = scraped == null ? 'none' : 'scrape';
    return scraped;
  }

  /// One `/visitor_id` call. Returns null when YouTube declines to hand one out,
  /// which is normal for the mobile clients and is not an error.
  Future<String?> _mintVisitor(YtClient client) async {
    try {
      final json = await _post('visitor_id', const {}, client: client);
      final visitor =
          ((json['responseContext'] as Map?)?['visitorData']) as String?;
      if (visitor != null && visitor.isNotEmpty) return visitor;
    } catch (_) {
      // fall through — the caller has two more options
    }
    return null;
  }

  /// The visitor the WEB client would use. A streaming poToken is minted
  /// against a visitor id, so the caller needs this value *before* asking for
  /// the token.
  Future<String?> visitorForPlayback() =>
      visitorFor(YtClients.web(bootstrap.clientVersion ?? '2.20260120.01.00'));

  // ─────────────────────────────────────────────────────────────── player ──

  /// Tries the playback ladder in order and returns the first playable answer.
  /// This is the single most fragile call in the app: see
  /// docs/CONTENT_PIPELINE.md §3 for the current status of each client.
  Future<StreamInfo> getStreams(String videoId) async {
    await bootstrap.discover();
    lastPlaybackTrace.clear();
    _botWall = false;

    // Two rounds. A bot wall is scored per request as well as per network, so
    // the same client that was refused once often answers on a second try — and
    // a client whose cached visitor id got flagged answers with a fresh one.
    // Measured here: VISIONOS was refused on four consecutive requests for one
    // video while IOS answered four times out of four for the same video, which
    // is why the ladder is walked again rather than the first refusal believed.
    for (var round = 1; round <= 2; round++) {
      for (final client in YtClients.playbackLadder(bootstrap.clientVersion!)) {
        if (!client.supportsPlayback) {
          if (round == 1) {
            lastPlaybackTrace.add('${client.name}: skipped (needs a poToken)');
          }
          continue;
        }
        final info = await _attemptPlayer(videoId, client, round: round);
        if (info != null) return info;
      }
    }
    throw InnertubeException(
      'No playable stream for $videoId. Trace: ${lastPlaybackTrace.join(' | ')}',
      0,
    );
  }

  /// One player request for one client. Returns null when this client gave
  /// nothing usable, having recorded why in [lastPlaybackTrace].
  ///
  /// On a bot wall the cached visitor id for that client is discarded, so the
  /// next round asks YouTube for a new one instead of presenting the identity
  /// that just got refused.
  Future<StreamInfo?> _attemptPlayer(
    String videoId,
    YtClient client, {
    required int round,
  }) async {
    final label = round == 1 ? client.name : '${client.name} (retry)';
    try {
      final visitor = await visitorFor(client);
      final vnote = 'visitor=${_visitorSource[client.name] ?? 'scrape'}';
      final cpn = newCpn();
      final json = await _post(
        'player',
        {
          'videoId': videoId,
          'cpn': cpn,
          'contentCheckOk': true,
          'racyCheckOk': true,
        },
        client: client,
        visitorData: visitor,
        extraQuery:
            client.useGapis ? {'t': newCpn(12), 'id': videoId} : const {},
      );
      // `reason` is where YouTube puts "Sign in to confirm you're not a bot".
      // Reading the status object as text (which this did) loses it, and the
      // trace then says LOGIN_REQUIRED with no explanation — the diagnostics
      // screen and the bot-wall detection both need the sentence.
      final playability = firstOf(json, 'playabilityStatus') as Map?;
      final statusValue = playability?['status'] as String?;
      final status =
          (playability?['reason'] as String?)?.trim().isNotEmpty == true
              ? (playability!['reason'] as String).trim()
              : readText(playability);
      if (statusValue != 'OK') {
        final walled = statusValue == 'LOGIN_REQUIRED' &&
            RegExp('not a bot|sign in', caseSensitive: false).hasMatch(status);
        if (walled) _botWall = true;
        lastPlaybackTrace.add('$label: $statusValue'
            '${status.isEmpty ? '' : ' — $status'} · $vnote'
            '${walled ? ' · bot wall' : ''}');
        if (walled) {
          _visitors.remove(client.name);
          _visitorSource.remove(client.name);
        }
        return null;
      }
      final info = _parsePlayerResponse(
        json,
        videoId,
        client.name,
        cpn: cpn,
      );
      if (info.videoStreams.isEmpty && info.audioStreams.isEmpty) {
        lastPlaybackTrace.add('$label: playable but no formats · $vnote');
        return null;
      }
      lastPlaybackTrace.add('$label: OK '
          '(${info.videoStreams.length} video / ${info.audioStreams.length} '
          'audio) · $vnote');
      return info;
    } catch (e) {
      lastPlaybackTrace.add('$label: $e');
      return null;
    }
  }

  /// The player request YouTube demands when it bot-checks a video: a client
  /// that accepts a poToken, with the token in `serviceIntegrityDimensions` and
  /// the visitor id the token was minted against.
  ///
  /// Three details here come straight from NewPipeExtractor
  /// (`YoutubeStreamHelper`, `PoTokenProvider`) and each of them is the reason a
  /// naive token attempt fails:
  ///
  ///  * the token in the request is the **player** token — minted with the
  ///    **video id** as its identifier;
  ///  * the token appended to the stream URLs as `pot` is the **streaming**
  ///    token — minted with the **visitor id** as its identifier. They are not
  ///    interchangeable, and a URL without a valid `pot` gets HTTP 403 from the
  ///    CDN even though the player response looked fine;
  ///  * [visitorData] has to be the one the tokens were minted under, so the
  ///    caller fetches it from [visitorForPlayback] first and passes it in.
  Future<StreamInfo> getStreamsWithPoToken(
    String videoId, {
    required String playerToken,
    String? streamToken,
    String? visitorData,
  }) async {
    await bootstrap.discover();
    final failures = <String>[];
    for (final client in YtClients.tokenLadder(bootstrap.clientVersion!)) {
      final label = '${client.name}+poToken';
      try {
        final visitor = visitorData ?? await visitorFor(client);
        final cpn = newCpn();
        final json = await _post(
          'player',
          {
            'videoId': videoId,
            'cpn': cpn,
            'contentCheckOk': true,
            'racyCheckOk': true,
            'serviceIntegrityDimensions': {'poToken': playerToken},
          },
          client: client,
          visitorData: visitor,
          extraQuery:
              client.useGapis ? {'t': newCpn(12), 'id': videoId} : const {},
        );
        final statusMap = firstOf(json, 'playabilityStatus') as Map?;
        final statusValue = statusMap?['status'] as String?;
        final status = readText(statusMap);
        if (statusValue != 'OK') {
          failures.add('$label: $statusValue'
              '${status.isEmpty ? '' : ' — $status'}');
          continue;
        }
        final info = _parsePlayerResponse(
          json,
          videoId,
          label,
          cpn: cpn,
          pot: streamToken,
        );
        if (info.hlsUrl != null) {
          failures.add('$label: HLS');
        }
        if (info.videoStreams.isEmpty && info.audioStreams.isEmpty) {
          failures.add('$label: no direct formats'
              '${info.serverAbrUrl != null ? ' (SABR only)' : ''}');
          if (info.hlsUrl != null) {
            lastPlaybackTrace
              ..clear()
              ..addAll(failures);
            return info;
          }
          continue;
        }
        failures.add('$label: OK '
            '(${info.videoStreams.length} video / ${info.audioStreams.length} audio)');
        lastPlaybackTrace
          ..clear()
          ..addAll(failures);
        return info;
      } catch (e) {
        failures.add('$label: $e');
      }
    }
    lastPlaybackTrace
      ..clear()
      ..addAll(failures);
    throw InnertubeException(
      'poToken response was not playable for $videoId. '
      'Trace: ${failures.join(' | ')}',
      0,
    );
  }

  /// One row per client in the playback ladder, for the on-device diagnostics
  /// screen. Tries every client (instead of stopping at the first success) and
  /// reports *why* each one failed — status, reason, and whether the formats
  /// arrived ciphered, which is the difference between "YouTube refused" and
  /// "YouTube answered but we cannot sign the URL".
  Future<List<Map<String, Object?>>> probePlayback(
    String videoId, {
    List<YtClient>? clients,
  }) async {
    await bootstrap.discover();
    final rows = <Map<String, Object?>>[];
    for (final client
        in clients ?? YtClients.playbackLadder(bootstrap.clientVersion!)) {
      final row = <String, Object?>{
        'client': client.name,
        'version': client.version,
      };
      if (!client.supportsPlayback) {
        row['status'] = 'skipped (needs a poToken)';
        rows.add(row);
        continue;
      }
      try {
        final json = await _post(
          'player',
          {
            'videoId': videoId,
            'contentCheckOk': true,
            'racyCheckOk': true,
          },
          client: client,
        );
        final status = firstOf(json, 'playabilityStatus') as Map?;
        row['status'] = status?['status'] as String? ?? 'unknown';
        final reason = readText(status?['reason']);
        if (reason.isNotEmpty) row['reason'] = reason;

        final streaming =
            (json['streamingData'] as Map?)?.cast<String, dynamic>() ??
                const {};
        final formats = <Map>[
          ...((streaming['formats'] as List?) ?? const []).whereType<Map>(),
          ...((streaming['adaptiveFormats'] as List?) ?? const [])
              .whereType<Map>(),
        ];
        row['formats'] = formats.length;
        row['with_url'] = formats.where((f) => f['url'] is String).length;
        row['ciphered'] = formats
            .where((f) => f['signatureCipher'] != null || f['cipher'] != null)
            .length;
        row['hls'] = streaming['hlsManifestUrl'] != null;
        row['sabr'] = streaming['serverAbrStreamingUrl'] != null;
      } catch (e) {
        row['status'] = 'error';
        row['reason'] = '$e';
      }
      rows.add(row);
    }
    return rows;
  }

  /// Parses a player response that arrived some other way — currently the
  /// Android WebView bridge, which is how poToken-gated clients are reached.
  /// Same parser, same models: only the transport differs.
  StreamInfo parsePlayerJson(
    Map<String, dynamic> json, {
    String? videoId,
    String clientName = 'webview',
    String? cpn,
    String? pot,
  }) {
    final id = videoId ??
        ((json['videoDetails'] as Map?)?['videoId'] as String?) ??
        '';
    return _parsePlayerResponse(json, id, clientName, cpn: cpn, pot: pot);
  }

  /// `video/mp4; codecs="avc1.640028, mp4a.40.2"` → `avc1.640028, mp4a.40.2`.
  static String? _codecsFromMime(String mime) {
    final match = RegExp('codecs="([^"]+)"').firstMatch(mime);
    if (match != null) return match.group(1);
    final bare = RegExp(r'codecs=([^;]+)').firstMatch(mime);
    final value = bare?.group(1)?.trim();
    return (value == null || value.isEmpty) ? null : value;
  }

  StreamInfo _parsePlayerResponse(
    Map<String, dynamic> json,
    String videoId,
    String clientName, {
    String? cpn,
    String? pot,
  }) {
    final details =
        (json['videoDetails'] as Map?)?.cast<String, dynamic>() ?? {};
    final streaming =
        (json['streamingData'] as Map?)?.cast<String, dynamic>() ?? {};
    final micro = (firstOf(json, 'playerMicroformatRenderer') as Map?)
            ?.cast<String, dynamic>() ??
        {};

    final rawFormats = <Map<String, dynamic>>[
      ...((streaming['formats'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>()),
      ...((streaming['adaptiveFormats'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>()),
    ];

    final video = <StreamFormat>[];
    final audio = <StreamFormat>[];
    for (final f in rawFormats) {
      final raw = f['url'] as String?;
      if (raw == null)
        continue; // ciphered formats are skipped (see pipeline doc §4)
      // Every real client stamps its URLs with the content playback nonce, and
      // appends its streaming poToken as `pot` when it has one. Both are query
      // parameters on the googlevideo URL; without a valid `pot` the CDN
      // answers 403 even though the player response looked perfect.
      final url = StringBuffer(raw);
      if (cpn != null) url.write('&cpn=$cpn');
      if (pot != null && pot.isNotEmpty) url.write('&pot=$pot');
      final mime = f['mimeType'] as String? ?? '';
      final format = StreamFormat(
        itag: int.tryParse('${f['itag']}') ?? 0,
        url: url.toString(),
        mimeType: mime,
        qualityLabel: f['qualityLabel'] as String?,
        audioQuality: f['audioQuality'] as String?,
        bitrate: int.tryParse('${f['bitrate'] ?? ''}'),
        contentLength: int.tryParse('${f['contentLength'] ?? ''}'),
        fps: int.tryParse('${f['fps'] ?? ''}'),
        // Some clients (visionOS, IOS) omit the `codecs` field and put them in
        // the mime type instead: video/mp4; codecs="avc1.640028". The codec
        // ranking needs them either way, so read both places.
        codecs: (f['codecs'] as String?) ?? _codecsFromMime(mime),
        isVideo: mime.startsWith('video'),
        isAudio: mime.startsWith('audio'),
      );
      if (mime.startsWith('video')) {
        video.add(format);
      } else if (mime.startsWith('audio')) {
        audio.add(format);
      }
    }
    // video: quality descending, prefer mp4/h264 for maximum decode compatibility
    video.sort((a, b) {
      final qa = int.tryParse(a.qualityLabel?.replaceAll('p', '') ?? '0') ?? 0;
      final qb = int.tryParse(b.qualityLabel?.replaceAll('p', '') ?? '0') ?? 0;
      if (qa != qb) return qb.compareTo(qa);
      return (b.bitrate ?? 0).compareTo(a.bitrate ?? 0);
    });
    audio.sort((a, b) => (b.bitrate ?? 0).compareTo(a.bitrate ?? 0));

    final description = details['shortDescription'] as String? ?? '';
    final captionTracks = findAll(json, 'captionTracks')
        .whereType<List>()
        .expand((e) => e)
        .whereType<Map>()
        .map(
          (t) => Caption(
            languageCode: t['languageCode'] as String? ?? '',
            name: readText(t['name']),
            baseUrl: t['baseUrl'] as String? ?? '',
            isAutoGenerated: t['kind'] == 'asr',
          ),
        )
        .where((c) => c.baseUrl.isNotEmpty)
        .toList();

    return StreamInfo(
      videoId: videoId,
      title: details['title'] as String? ?? '',
      author: details['author'] as String? ?? '',
      channelId: details['channelId'] as String? ?? '',
      durationSeconds: int.tryParse('${details['lengthSeconds'] ?? ''}') ?? 0,
      viewCount: int.tryParse('${details['viewCount'] ?? ''}') ?? 0,
      uploadDate: micro['publishDate'] as String? ??
          micro['uploadDate'] as String? ??
          '',
      description: description,
      thumbnails:
          ((details['thumbnail'] as Map?)?['thumbnails'] as List? ?? const [])
              .whereType<Map>()
              .map((t) => t['url'] as String? ?? '')
              .where((u) => u.isNotEmpty)
              .toList(),
      videoStreams: video,
      audioStreams: audio,
      captions: captionTracks,
      chapters: parseChaptersFromDescription(description),
      relatedVideoIds: const [],
      isLive: details['isLiveContent'] == true,
      clientUsed: clientName,
      serverAbrUrl: streaming['serverAbrStreamingUrl'] as String?,
      hlsUrl: streaming['hlsManifestUrl'] as String?,
      storyboard: parseStoryboardSpec(json),
    );
  }

  // ─────────────────────────────────────────────────────────────── browse ──

  Future<SearchPage> search(String query, {String? continuation}) async {
    final client = YtClients.web(bootstrap.clientVersion ?? '2.20261125.00.00');
    final json = await _post(
      'search',
      continuation != null ? {'continuation': continuation} : {'query': query},
      client: client,
    );
    final items = findAll(json, 'videoRenderer')
        .whereType<Map>()
        .map((v) => _videoFromRenderer(v.cast<String, dynamic>()))
        .where((v) => v.id.isNotEmpty)
        .toList();
    return SearchPage(items: items, nextPage: _nextContinuation(json));
  }

  Future<List<String>> suggestions(String query) async {
    final res = await transport.send(
      'GET',
      Uri.parse(
        'https://suggestqueries.google.com/complete/search'
        '?client=firefox&ds=yt&hl=$locale&q=${Uri.encodeQueryComponent(query)}',
      ),
      headers: {'User-Agent': YtClients.desktopUserAgent},
    );
    if (!res.ok) return const [];
    final data = res.jsonList;
    if (data.length < 2 || data[1] is! List) return const [];
    return (data[1] as List).whereType<String>().toList();
  }

  /// Popular search terms for [geo] — the landing state of a search page.
  ///
  /// Not an InnerTube call: YouTube's `complete/search` answers `["",[]]` for an
  /// empty query, so a "trending searches" list cannot come from it. The terms
  /// come from Google Trends' daily RSS, which is a public feed and needs no
  /// session. See [TrendingKeywords].
  Future<List<String>> trendingKeywords({String? geo, int limit = 12}) =>
      TrendingKeywords.fetch(
        transport,
        geo: geo ?? region,
        locale: locale,
        limit: limit,
      );

  /// Channel landing page (Videos tab). Modern YouTube answers with
  /// `richItemRenderer → lockupViewModel`, not `videoRenderer` — verified
  /// 2026-11-27, see docs/CONTENT_PIPELINE.md §5.
  Future<ChannelInfo> channel(String channelId, {String? continuation}) async {
    final client = YtClients.web(bootstrap.clientVersion ?? '2.20261125.00.00');
    final json = await _post(
      'browse',
      continuation != null
          ? {'continuation': continuation}
          : {'browseId': channelId, 'params': 'EgZ2aWRlb3PyBgQKAjoA'},
      client: client,
    );

    _throwOnAlert(json, 'channel ${_shortId(channelId)}');

    final meta = (firstOf(json, 'channelMetadataRenderer') as Map?)
            ?.cast<String, dynamic>() ??
        {};
    // Three header shapes, newest first: pageHeaderViewModel (2025+),
    // channelHeaderRenderer, and c4TabbedHeaderRenderer, which is what a live
    // /browse with the Videos tab still answers with. Only the first two were
    // read, so `avatar` came back empty on every channel page and the header
    // fell back to a letter.
    final header = firstOf(json, 'pageHeaderViewModel') ??
        firstOf(json, 'channelHeaderRenderer') ??
        firstOf(json, 'c4TabbedHeaderRenderer');

    // Channel headers are pageHeaderViewModel now: handle, subscriber count and
    // video count arrive as `metadataParts[].text.content`, not
    // `subscriberCountText` (the old field is only in the legacy renderer).
    var subscriberText = readText(firstOf(header, 'subscriberCountText'));
    var handle = '';
    final videoCountTexts = <String>[];
    for (final row in findAll(header, 'metadataParts').whereType<List>()) {
      for (final part in row.whereType<Map>()) {
        final text = readText(part['text']);
        final lower = text.toLowerCase();
        if (lower.contains('subscriber')) {
          subscriberText = text;
        } else if (lower.contains('video')) {
          videoCountTexts.add(text);
        } else if (text.startsWith('@')) {
          handle = text;
        }
      }
    }

    final videos = <VideoItem>[];
    for (final lockup in findAll(json, 'lockupViewModel').whereType<Map>()) {
      final item = _videoFromLockup(lockup.cast<String, dynamic>());
      if (item.id.isNotEmpty) videos.add(item);
    }
    // older surfaces still answer with videoRenderer
    for (final renderer in findAll(json, 'videoRenderer').whereType<Map>()) {
      final item = _videoFromRenderer(renderer.cast<String, dynamic>());
      if (item.id.isNotEmpty) videos.add(item);
    }

    return ChannelInfo(
      id: channelId,
      name: meta['title'] as String? ?? readText(firstOf(header, 'title')),
      avatar: pickThumbnail(firstOf(header, 'avatar')),
      banner: pickThumbnail(firstOf(header, 'banner')),
      subscriberText: subscriberText,
      description: meta['description'] as String? ?? '',
      handle: handle,
      videoCountText: videoCountTexts.isEmpty ? '' : videoCountTexts.first,
      videos: videos,
      nextPage: _nextContinuation(json),
    );
  }

  // ───────────────────────────────────────────────────────────── comments ──

  /// Comments need two passes: the thread list references `commentKey`s whose
  /// payloads live in `frameworkUpdates.entityBatchUpdate`. NewPipe does the
  /// same merge; see docs/CONTENT_PIPELINE.md §6.
  Future<CommentsPage> comments(String videoId, {String? continuation}) async {
    final client = YtClients.web(bootstrap.clientVersion ?? '2.20261125.00.00');

    var token = continuation;
    if (token == null) {
      final next = await _post('next', {'videoId': videoId}, client: client);
      token = _firstCommentToken(next);
      if (token == null) return const CommentsPage(items: []);
    }

    final json = await _post('next', {'continuation': token}, client: client);
    final entities = _commentEntities(json);

    final items = <CommentItem>[];
    for (final thread
        in findAll(json, 'commentThreadRenderer').whereType<Map>()) {
      // YouTube wraps the view model in a second `commentViewModel` object
      // (`commentThreadRenderer.commentViewModel.commentViewModel`) — reading
      // only the outer one yields zero comments with no error.
      var vm = thread['commentViewModel'] as Map?;
      while (vm != null && vm['commentViewModel'] is Map) {
        vm = vm['commentViewModel'] as Map;
      }
      if (vm == null) continue;
      final key =
          vm['commentKey'] as String? ?? (vm['commentId'] as String? ?? '');
      final payload =
          entities[key] ?? entities[vm['commentId'] as String? ?? ''];
      if (payload == null) continue;
      final replies = thread['replies']?['commentRepliesRenderer'] as Map?;
      final replyCount = parseCount(readText(replies?['moreText']));
      items.add(
        _commentFromPayload(
          payload,
          isPinned: vm['pinnedText'] != null,
          replyCount: replyCount,
        ),
      );
    }

    return CommentsPage(items: items, nextPage: _nextContinuation(json));
  }

  Map<String, Map<String, dynamic>> _commentEntities(
    Map<String, dynamic> json,
  ) {
    final out = <String, Map<String, dynamic>>{};
    for (final payload
        in findAll(json, 'commentEntityPayload').whereType<Map>()) {
      final p = payload.cast<String, dynamic>();
      final key = p['key'] as String? ??
          ((p['properties'] as Map?)?['commentId'] as String?);
      if (key != null) out[key] = p;
    }
    return out;
  }

  CommentItem _commentFromPayload(
    Map<String, dynamic> p, {
    bool isPinned = false,
    int replyCount = 0,
  }) {
    final props = (p['properties'] as Map?)?.cast<String, dynamic>() ?? {};
    final author = (p['author'] as Map?)?.cast<String, dynamic>() ?? {};
    final toolbar = (p['toolbar'] as Map?)?.cast<String, dynamic>() ?? {};
    return CommentItem(
      id: props['commentId'] as String? ?? '',
      author: author['displayName'] as String? ?? '',
      text: readText(props['content']),
      likeCount: parseCount(
        '${toolbar['likeCountNotliked'] ?? toolbar['likeCountLiked'] ?? 0}',
      ),
      replyCount: replyCount > 0
          ? replyCount
          : (int.tryParse('${toolbar['replyCount'] ?? 0}') ?? 0),
      publishedText: props['publishedTime'] as String? ?? '',
      isPinned: isPinned,
      isHearted: toolbar['hearted'] == true,
      authorThumbnail: pickThumbnail(author['thumbnail']),
    );
  }

  String? _firstCommentToken(Map<String, dynamic> json) {
    // Preferred: the engagement panel that hosts the comment section. Verified
    // on live responses — it is present even when the /next payload carries no
    // continuation item, and it points straight at the comment thread.
    for (final panel in findAll(json, 'engagementPanelSectionListRenderer')
        .whereType<Map>()) {
      final content = panel['content'] as Map?;
      final token = firstOf(content, 'token') as String?;
      if (token != null) return token;
    }
    // Fallback: a continuation item whose command carries a token.
    for (final item
        in findAll(json, 'continuationItemRenderer').whereType<Map>()) {
      final endpoint = item['continuationEndpoint'] as Map?;
      final command = endpoint?['continuationCommand'] as Map?;
      final token = command?['token'] as String?;
      if (token != null && token.isNotEmpty) return token;
    }
    // Last resort: a bare continuation token anywhere in the tree.
    return firstOf(json, 'continuationCommand') is Map
        ? (firstOf(firstOf(json, 'continuationCommand') as Map, 'token')
            as String?)
        : null;
  }

  // ──────────────────────────────────────────────────────────── helpers ──

  /// YouTube answers a dead or blocked channel with HTTP 200 and an
  /// `alertRenderer` of type ERROR — "This channel does not exist." Treating
  /// that as success produced a page with no name, no videos and a default
  /// avatar, which looked like the app failing to fetch anything.
  void _throwOnAlert(Object? json, String what) {
    for (final alert in findAll(json, 'alertRenderer').whereType<Map>()) {
      if (alert['type'] != 'ERROR') continue;
      final text = readText(alert['text']);
      throw InnertubeException(
        text.isEmpty ? 'YouTube refused $what' : text,
        404,
      );
    }
  }

  String _shortId(String id) => id.length > 10 ? '${id.substring(0, 10)}…' : id;

  String? _nextContinuation(Object? json) {
    for (final cmd in findAll(json, 'continuationCommand').whereType<Map>()) {
      final token = cmd['token'] as String?;
      if (token != null && token.isNotEmpty) return token;
    }
    return null;
  }

  VideoItem _videoFromRenderer(Map<String, dynamic> v) {
    final owner = (v['ownerText'] as Map?) ??
        ((v['longBylineText'] as Map?) ?? (v['shortBylineText'] as Map?));
    final ownerRun =
        ((owner?['runs'] as List?) ?? const []).whereType<Map>().firstOrNull;
    final thumbs = (v['thumbnail'] as Map?)?['thumbnails'] as List? ?? const [];
    return VideoItem(
      id: v['videoId'] as String? ?? '',
      title: readText(v['title']),
      channelName: ownerRun != null
          ? ((ownerRun['text'] as String?) ?? readText(ownerRun))
          : '',
      channelId: (((ownerRun?['navigationEndpoint'] as Map?)?['browseEndpoint']
              as Map?)?['browseId'] as String?) ??
          '',
      viewsText: readText(v['viewCountText']),
      publishedText: readText(v['publishedTimeText']),
      durationText: readText(v['lengthText']),
      thumbnail: thumbs.isEmpty ? '' : pickThumbnail({'thumbnails': thumbs}),
      isLive: (v['badges'] as List? ?? const []).any(
        (b) => jsonEncode(b).contains('LIVE'),
      ),
      channelAvatar: _channelAvatarOf(v),
    );
  }

  /// lockupViewModel (modern channel/search surfaces)
  VideoItem _videoFromLockup(Map<String, dynamic> l) {
    final id = l['contentId'] as String? ?? '';
    final meta = (l['metadata'] as Map?)?['lockupMetadataViewModel'] as Map?;
    final title = readText(meta?['title']);
    final rows = findAll(meta, 'metadataParts')
        .whereType<List>()
        .expand((e) => e)
        .whereType<Map>();
    // A lockup's metadata rows are positional *by meaning*, not by index: on a
    // channel's own Videos tab there is no channel name (you are on it), so
    // `texts.first` is "14K views" — and the card then drew a circle with "1"
    // in it, as if the channel were called "14K views". Sort them by what they
    // say instead of by where they sit.
    final texts = rows
        .map((p) => readText(p['text']))
        .where((t) => t.isNotEmpty)
        .toList();
    String? firstWhere(bool Function(String) test) {
      for (final t in texts) {
        if (test(t)) return t;
      }
      return null;
    }

    final viewsText = firstWhere((t) => t.toLowerCase().contains('view')) ??
        (texts.length > 1 ? texts[1] : '');
    final publishedText = firstWhere((t) {
          final l = t.toLowerCase();
          return l.contains('ago') ||
              l.contains('streamed') ||
              l.contains('premiere');
        }) ??
        (texts.length > 2 ? texts[2] : '');
    final channelName = firstWhere((t) {
          final l = t.toLowerCase();
          return !l.contains('view') &&
              !l.contains('ago') &&
              !l.contains('streamed') &&
              !l.contains('premiere') &&
              !RegExp(r'^[\d\s.,KMB]+$').hasMatch(t);
        }) ??
        '';
    final badges = findAll(l, 'thumbnailBadgeViewModel')
        .whereType<Map>()
        .map((b) => b['text'] as String? ?? '')
        .where((t) => t.isNotEmpty)
        .toList();
    return VideoItem(
      id: id,
      title: title,
      channelName: channelName,
      channelId: _lockupChannelId(l),
      viewsText: viewsText,
      publishedText: publishedText,
      durationText: badges.isNotEmpty ? badges.first : '',
      thumbnail: pickThumbnail(l['contentImage']),
      channelAvatar: _lockupAvatar(l),
    );
  }

  /// The channel logo on a `videoRenderer`.
  ///
  /// Three shapes exist in the wild and all three are cheap to read:
  ///   · `channelThumbnailSupportedRenderers → …WithLinkRenderer → thumbnail`
  ///     — search, subscription grids, the old home feed;
  ///   · a bare `channelThumbnail` — mobile/compact surfaces;
  ///   · `avatar` — appear alongside the byline on some search results.
  String _channelAvatarOf(Map<String, dynamic> v) {
    for (final node in [
      firstOf(v['channelThumbnailSupportedRenderers'], 'thumbnail'),
      v['channelThumbnail'],
      v['avatar'],
    ]) {
      final url = pickThumbnail(node);
      if (url.isNotEmpty) return url;
    }
    return '';
  }

  /// The channel logo on a `lockupViewModel` — the modern list row.
  ///
  /// It is buried under `metadata → lockupMetadataViewModel → image →
  /// decoratedAvatarViewModel → avatar → avatarViewModel → image → sources`,
  /// and `pickThumbnail` already understands `sources`.
  String _lockupAvatar(Map<String, dynamic> l) {
    final meta = (l['metadata'] as Map?)?['lockupMetadataViewModel'];
    for (final node in [
      firstOf(meta, 'decoratedAvatarViewModel'),
      firstOf(meta, 'avatarViewModel'),
      firstOf(l, 'decoratedAvatarViewModel'),
    ]) {
      final url = pickThumbnail(node);
      if (url.isNotEmpty) return url;
    }
    return '';
  }

  /// A lockup's channel id — the first `browseEndpoint` that looks like a
  /// channel. Without this, `channelId` was empty on every modern surface and
  /// nothing could be resolved from the row.
  String _lockupChannelId(Map<String, dynamic> l) {
    for (final endpoint in findAll(l, 'browseEndpoint').whereType<Map>()) {
      final id = endpoint['browseId'] as String? ?? '';
      if (id.startsWith('UC')) return id;
    }
    return '';
  }
}

class InnertubeException implements Exception {
  InnertubeException(this.message, this.statusCode);
  final String message;
  final int statusCode;
  @override
  String toString() => 'InnertubeException($statusCode): $message';
}

/// Chapters come from the description in the same format LibreTube/NewPipe
/// accept: a line starting with a timestamp, optionally "0:00 Intro".
List<Chapter> parseChaptersFromDescription(String description) {
  final out = <Chapter>[];
  final re = RegExp(
    r'^\s*[(\[]?((?:\d{1,2}:)?\d{1,2}:\d{2})[)\]]?\s*[–\-—:]?\s*(.{0,90})$',
  );
  var previous = -1;
  for (final rawLine in description.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;
    final m = re.matchAsPrefix(line) ?? re.firstMatch(line);
    if (m == null) continue;
    final seconds = parseClock(m.group(1)!);
    if (seconds <= previous) continue;
    final label =
        line.substring(m.end).replaceAll(RegExp(r'^[\s–\-—:]+'), '').trim();
    out.add(
      Chapter(
        title: label.isEmpty ? 'Chapter ${out.length + 1}' : label,
        startSeconds: seconds,
      ),
    );
    previous = seconds;
  }
  return out.length >= 2 ? out : const [];
}
