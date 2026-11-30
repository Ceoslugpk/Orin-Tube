import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:lt_core/lt_core.dart' as core;

import 'extractor_bridge.dart';
import 'models.dart';
import 'stream_policy.dart';

/// Thrown when a video cannot be turned into something playable.
///
/// Carries the per-client trace so the watch page and the diagnostics screen can
/// say *which* client said what, instead of "it didn't work".
class PlaybackException implements Exception {
  PlaybackException({
    required this.videoId,
    required this.ladder,
    this.cause,
    this.gotHls = false,
    this.gotSabr = false,
  });

  final String videoId;
  final List<String> ladder;
  final Object? cause;
  final bool gotHls;
  final bool gotSabr;

  /// True when YouTube refused because it does not believe this is a person,
  /// not because the video is gone.
  ///
  /// Keyed on the marker the client writes when it saw a real wall. It used to
  /// match `LOGIN_REQUIRED` anywhere in the trace, which also fires for a stale
  /// client version or a removed video — and then told the user to sign in.
  bool get botChecked => ladder.any(_looksLikeWall);

  /// A wall is a `LOGIN_REQUIRED` that comes with the sentence, or the marker the
  /// client writes when it recognises one. `LOGIN_REQUIRED` on its own is *not*
  /// enough: a stale client version and a removed video both return it, and the
  /// app used to answer those with "sign in to continue".
  static bool _looksLikeWall(String line) {
    if (line.contains('bot wall')) return true;
    if (!line.contains('LOGIN_REQUIRED')) return false;
    final lower = line.toLowerCase();
    return lower.contains('not a bot') || lower.contains('sign in');
  }

  String get summary {
    if (botChecked) {
      return 'YouTube refused this as if it came from a bot. That check is about '
          'identity, not the video: a request that carries a visitor id YouTube '
          'issued plays, and one without it is refused — no account involved.\n\n'
          'Orin asks for a fresh identity and retries on its own; press Try again '
          'for one more round. If it keeps happening on this network, the choices '
          'are a signed-in session (Settings · Network → Import from browser) or a '
          'different exit IP (a VPN), which is the only one that needs no account.';
    }
    if (gotSabr) {
      return 'YouTube offered only its SABR stream for this video. Orin does '
          'not implement SABR playback yet, so there is no URL to hand to the '
          'player.';
    }
    return 'YouTube returned no playable stream for this video from this '
        'network. Every client in the ladder came back without usable URLs — '
        'usually ciphered formats or a poToken refusal.';
  }

  @override
  String toString() {
    final buffer = StringBuffer(summary)
      ..writeln()
      ..write('Clients: ${ladder.isEmpty ? 'none tried' : ladder.join(' · ')}');
    if (cause != null) {
      buffer
        ..writeln()
        ..write('First error: $cause');
    }
    buffer
      ..writeln()
      ..write('Details: Settings → Diagnostics → Run self-test.');
    return buffer.toString();
  }
}

/// One place where the UI asks the outside world for content.
///
/// Everything here is thin on purpose: parsing lives in `lt_core`, layout lives
/// in the features. This layer maps extractor models to UI models, applies the
/// quality preference, and keeps a small in-memory cache so tapping back and
/// forth does not re-hit YouTube.
class OrinApi {
  OrinApi({
    core.InnertubeClient? client,
    Directory? downloadRoot,
    core.HttpTransport? transport,
    core.StreamDownloader? downloader,
  })  : client = client ?? core.InnertubeClient(transport: transport),
        downloadRoot = downloadRoot ??
            Directory('${Directory.systemTemp.path}/orin-downloads'),
        downloader = downloader ?? core.StreamDownloader(transport: transport),
        sponsorBlock = core.SponsorBlockClient(
          transport: transport ?? client?.transport,
        ),
        dearrowClient = core.DeArrowClient(
          transport: transport ?? client?.transport,
        ),
        rydClient = core.RydClient(transport: transport ?? client?.transport);

  final core.InnertubeClient client;

  /// Where files are written. Not final: the folder is a setting, and changing
  /// it must not need a restart or a second API object.
  Directory downloadRoot;

  /// The single folder every download is written into: `<root>/Orin Tube`.
  Directory get downloadFolder =>
      Directory('${downloadRoot.path}/${core.downloadFolderName}');

  /// Points downloads at another folder, creating it if needed.
  Future<Directory> setDownloadRoot(String path) async {
    final dir = Directory(path);
    await dir.create(recursive: true);
    downloadRoot = dir;
    return dir;
  }

  /// Folds old per-channel download folders into [downloadFolder].
  ///
  /// Until round 19 a download was written to `<root>/<uploader>/…`, so a used
  /// install has one folder per channel sitting next to the new single folder.
  /// Leaving them there would keep the thing the user asked to remove visible on
  /// disk, so the files are moved into `Orin Tube` and the emptied folders are
  /// removed. Bounded on purpose: only direct children of the download root,
  /// never `subtitles`/`thumbs`/the app folder, and a folder is only removed when
  /// nothing is left in it. A file that already exists under the same name is
  /// kept as `<name> (2).<ext>` rather than overwritten.
  ///
  /// Returns the number of files moved. Safe to call repeatedly.
  Future<int> consolidateChannelFolders() async {
    if (!await downloadRoot.exists()) return 0;
    final target = downloadFolder;
    var moved = 0;
    try {
      await for (final entry in downloadRoot.list(followLinks: false)) {
        if (entry is! Directory) continue;
        final name = entry.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
        if (name == core.downloadFolderName ||
            name == 'subtitles' ||
            name == 'thumbs' ||
            name.startsWith('.')) {
          continue;
        }
        if (!await target.exists()) await target.create(recursive: true);
        await for (final file in entry.list(followLinks: false)) {
          if (file is! File) continue;
          final fileName = file.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
          // Only files this app wrote: a `[…id]` bracket pair before the dot.
          if (!RegExp(r'\[[A-Za-z0-9_-]{11}\]\.').hasMatch(fileName)) continue;
          var dest = File('${target.path}/$fileName');
          var attempt = 2;
          while (await dest.exists()) {
            final dot = fileName.lastIndexOf('.');
            final stem = dot > 0 ? fileName.substring(0, dot) : fileName;
            final ext = dot > 0 ? fileName.substring(dot) : '';
            dest = File('${target.path}/$stem ($attempt)$ext');
            attempt++;
          }
          await file.rename(dest.path);
          moved++;
        }
        if (await entry.list(followLinks: false).isEmpty) {
          await entry.delete();
        }
      }
    } on FileSystemException {
      // A read-only or half-removed folder must not break a download.
    }
    return moved;
  }

  /// Ranged transfer engine. Injectable so a test can hand in a transport that
  /// yields bytes instead of hitting a CDN.
  final core.StreamDownloader downloader;

  /// Where the cookie jar was looked for, in order. Kept so the Settings screen
  /// can name the exact path to drop a `cookies.txt` into instead of describing
  /// the idea of one.
  List<String> cookiePathsTried = const [];

  /// The jar currently in use, if any.
  core.CookieJar? get cookies => client.cookies;

  /// Looks for a `cookies.txt` and hands it to the client.
  ///
  /// This is the fix for YouTube's bot wall, which is scored per network and per
  /// session: no ladder of client identities gets around it, but a signed-in
  /// session does, and YouTube's own error message says so. The file is the
  /// user's own export — nothing is sent anywhere except to YouTube, as part of a
  /// normal request.
  ///
  /// `ORIN_COOKIES` wins so the headless tools and the smoke harness can point at
  /// a fixture without touching the user's folders.
  core.CookieJar? loadCookies({String dataDir = ''}) {
    final env = Platform.environment['ORIN_COOKIES'];
    final home = Platform.environment['HOME'] ?? '';
    final candidates = <String>[
      if (env != null && env.trim().isNotEmpty) env.trim(),
      if (dataDir.isNotEmpty) '$dataDir/cookies.txt',
      if (home.isNotEmpty) '$home/.config/orin-tube/cookies.txt',
      if (home.isNotEmpty) '$home/.config/dev.orin.orintube/cookies.txt',
      if (home.isNotEmpty) '$home/.var/app/dev.orin.orintube/data/cookies.txt',
    ];
    cookiePathsTried = candidates;
    final jar = core.CookieJar.firstOf(candidates);
    client.cookies = jar;
    return jar;
  }

  /// Re-read the jar — the Settings screen's "check again" needs it when the user
  /// has just saved the file, and so does the Retry button after a wall.
  core.CookieJar? reloadCookies({String dataDir = ''}) =>
      loadCookies(dataDir: dataDir);

  /// One transport for every outbound call, so tests (and a future proxy /
  // certificate-pinning setup) configure it once.
  final core.SponsorBlockClient sponsorBlock;
  final core.DeArrowClient dearrowClient;
  final core.RydClient rydClient;

  final Map<String, core.StreamInfo> _streams = {};
  final Map<String, DateTime> _streamsAt = {};

  /// How long a resolved answer may be replayed before it is fetched again.
  ///
  /// The direct URLs in a player response are signed and short-lived; the CDN
  /// starts refusing them with 403 while the metadata around them still looks
  /// fine. Replaying one of those shows up as a video that errors on the second
  /// open in a session, which reads as a bot wall but is not one.
  static const streamCacheTtl = Duration(minutes: 20);
  final Map<String, List<Video>> _related = {};
  final Map<String, RelatedBundle> _relatedFeeds = {};
  final Map<String, List<core.SponsorSegment>> _sponsors = {};

  core.InnertubeClient get raw => client;

  // ─────────────────────────────────────────────────────────────── looking up ──

  Future<List<Video>> search(
    String query, {
    core.SearchFilter filter = core.SearchFilter.videos,
    String? page,
  }) async {
    final bundle =
        await client.searchFiltered(query, filter: filter, continuation: page);
    return Video.fromItems(bundle.videos);
  }

  /// "Popular on YouTube" — see [core.InnertubeSurfaces.trending] for why this
  /// is built on the search surface rather than the (now dead) trending feed.
  Future<core.TrendingFeed> trendingFeed({
    core.TrendingCategory category = core.TrendingCategory.all,
    String? page,
    String? region,
  }) =>
      client.trending(category: category, continuation: page, region: region);

  Future<List<Video>> trending({
    core.TrendingCategory category = core.TrendingCategory.all,
    String? page,
    String? region,
  }) async {
    final feed = await client.trending(
      category: category,
      continuation: page,
      region: region,
    );
    return Video.fromItems(feed.videos);
  }

  Future<core.SearchBundle> searchBundle(
    String query, {
    core.SearchQueryFilters filters = const core.SearchQueryFilters(),
    String? page,
  }) =>
      client.searchFiltered(query, filters: filters, continuation: page);

  Future<List<String>> suggestions(String query) async {
    try {
      return await client.suggestions(query);
    } catch (_) {
      return const [];
    }
  }

  /// Popular search terms, cached for [trendingKeywordTtl].
  ///
  /// A search page asks for these every time it is opened empty, and the feed
  /// changes once a day at best — so a per-process cache means opening search
  /// ten times costs one request. The cache is keyed by region because the
  /// Trends page lets the user switch it.
  List<String>? _trendKeywords;
  String _trendKeywordsRegion = '';
  DateTime _trendKeywordsAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// How long a trending-keyword answer is trusted. Trends are daily; an hour
  /// is generous and still means a stale list never survives a long session.
  static const Duration trendingKeywordTtl = Duration(hours: 1);

  /// Trending search terms for [geo] (`client.region` when null).
  ///
  /// Best-effort by design: an offline start, a blocked feed or a parse change
  /// all produce an empty list, and the search page simply shows its field
  /// without a trending section.
  Future<List<String>> trendingKeywords({String? geo}) async {
    final region = (geo ?? client.region).toUpperCase();
    final fresh = _trendKeywords != null &&
        region == _trendKeywordsRegion &&
        DateTime.now().difference(_trendKeywordsAt) < trendingKeywordTtl;
    if (fresh) return _trendKeywords!;
    try {
      final terms = await client.trendingKeywords(geo: region);
      if (terms.isEmpty) return _trendKeywords ?? const [];
      _trendKeywords = terms;
      _trendKeywordsRegion = region;
      _trendKeywordsAt = DateTime.now();
      return terms;
    } catch (e) {
      debugPrint('trending keywords: $e');
      return const [];
    }
  }

  Future<core.ChannelInfo> channel(String channelId, {String? page}) =>
      client.channel(channelId, continuation: page);

  Future<List<core.ChannelTab>> channelTabs(String channelId) =>
      client.channelTabs(channelId);

  Future<List<Video>> channelTabVideos(
    String channelId, {
    String? params,
    String? page,
  }) async {
    final feed =
        await client.channelTab(channelId, params: params, continuation: page);
    return Video.fromItems(feed.videos);
  }

  Future<List<Video>> related(String videoId, {bool refresh = false}) async =>
      (await relatedFeed(videoId, refresh: refresh)).videos;

  /// The up-next shelf *and* the owner block from the same response.
  ///
  /// The watch page needs both: the shelf for the list, and `videoOwnerRenderer`
  /// for the channel row, which is where the channel's real logo lives. Asking
  /// for them separately would be a second request for something already here.
  Future<RelatedBundle> relatedFeed(
    String videoId, {
    bool refresh = false,
  }) async {
    final cached = _relatedFeeds[videoId];
    if (!refresh && cached != null) return cached;
    final feed = await client.related(videoId);
    final bundle = RelatedBundle(
      videos: Video.fromItems(feed.items),
      ownerName: feed.ownerName,
      ownerId: feed.ownerId,
      ownerAvatar: feed.ownerAvatar,
      nextPage: feed.nextPage,
    );
    _relatedFeeds[videoId] = bundle;
    _related[videoId] = bundle.videos;
    return bundle;
  }

  /// The next page of the up-next shelf.
  ///
  /// YouTube hands the shelf back a continuation at a time; the first response
  /// carries about twenty videos, which on a tall window is the whole visible
  /// list. The watch page asks for this when the sidebar nears its end, so the
  /// recommendations keep coming instead of stopping dead.
  ///
  /// Paging does not touch the cache: the cached bundle is the *first* page, and
  /// merging later pages into it would make a revisit open with a list the first
  /// request never produced.
  Future<RelatedBundle> relatedMore(String videoId, String continuation) async {
    final feed = await client.related(videoId, continuation: continuation);
    return RelatedBundle(
      videos: Video.fromItems(feed.items),
      nextPage: feed.nextPage,
    );
  }

  Future<core.VideoDescription> description(String videoId) =>
      client.description(videoId);

  // ───────────────────────────────────────────────────────────────── playback ──

  /// Resolves a video to something the player can actually open.
  ///
  /// Two things are "usable": a video+audio pair of direct DASH URLs, or an HLS
  /// manifest (one URL carrying both). Anything else — all formats ciphered, or
  /// only `serverAbrStreamingUrl` — is a *failure*, not a stream with zero
  /// entries. It used to be returned as the latter, and the next line to touch
  /// it threw `Bad state: No element`, which is what the first device build
  /// showed instead of an explanation.
  Future<core.StreamInfo> streams(
    String videoId, {
    bool refresh = false,
  }) async {
    final cached = _streams[videoId];
    final cachedAt = _streamsAt[videoId];
    if (!refresh &&
        cached != null &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < streamCacheTtl) {
      return cached;
    }

    core.StreamInfo? info;
    Object? ladderError;
    try {
      info = await client.getStreams(videoId);
    } catch (e) {
      ladderError = e;
    }

    // A bot check is the common failure now, and no client identity beats it:
    // the request has to carry a poToken minted by BotGuard. Android can mint
    // one, so ask before falling back to the WebView.
    if (info == null || !_usable(info)) {
      // Two tokens, minted for two different identifiers — the player token for
      // the video, the streaming token for the visitor. Using one for both
      // (which is what this did first) gets a valid-looking player response and
      // then HTTP 403 from the CDN on every byte.
      final visitor = await client.visitorForPlayback();
      final playerToken = await ExtractorBridge.poToken(videoId);
      if (playerToken != null) {
        final streamToken =
            visitor == null ? null : await ExtractorBridge.poToken(visitor);
        try {
          final tokened = await client.getStreamsWithPoToken(
            videoId,
            playerToken: playerToken,
            streamToken: streamToken,
            visitorData: visitor,
          );
          if (_usable(tokened) ||
              tokened.hlsUrl != null ||
              tokened.serverAbrUrl != null) {
            info = tokened;
            ladderError = null;
          }
        } catch (e) {
          ladderError ??= e;
        }
      }
    }

    // The Dart ladder can come back "playable but empty" — ciphered formats or
    // SABR only. Ask the Android WebView for a page-session response before
    // giving up, because that path carries whatever attestation the page has.
    // A bot check is not something the embed page can fix either — it is the
    // same gate — so do not spend 20 s proving that.
    // Only a genuine wall skips the WebView. This used to substring-match the
    // trace for `LOGIN_REQUIRED`, so a stale client version or an unrelated 400
    // was reported to the user as a bot check and the embed fallback was never
    // tried. The client now decides what a wall is, once, where the status and
    // reason are both in hand.
    final botWalled = client.lastWasBotWall;
    if (!botWalled && (info == null || !_usable(info))) {
      final json = await ExtractorBridge.webviewPlayer(videoId);
      if (json != null) {
        final bridged = client.parsePlayerJson(json, videoId: videoId);
        if (_usable(bridged)) info = bridged;
      }
    }

    if (info == null || !_usable(info)) {
      // One line in the log for a field report: which clients refused, with what
      // status, and whether the request carried a visitor identity at all —
      // `visitor=none` means the wall was ours, not YouTube's.
      debugPrint('[resolve] $videoId failed · ${client.playbackSummary}');
      throw PlaybackException(
        videoId: videoId,
        ladder: client.lastPlaybackTrace,
        cause: ladderError,
        gotHls: info?.hlsUrl != null,
        gotSabr: info?.serverAbrUrl != null,
      );
    }

    _streams[videoId] = info;
    _streamsAt[videoId] = DateTime.now();
    return info;
  }

  /// Usable for playback: a DASH pair, or an HLS manifest we can hand to mpv.
  bool _usable(core.StreamInfo info) =>
      (info.videoStreams.isNotEmpty && info.audioStreams.isNotEmpty) ||
      (info.hlsUrl?.isNotEmpty ?? false);

  /// Per-client report for Settings → Diagnostics.
  Future<List<Map<String, Object?>>> probePlayback(String videoId) =>
      client.probePlayback(videoId);

  /// The track the player opens: the best *decodable* video at or below the
  /// quality cap.
  ///
  /// Two things matter here and only one of them is resolution. A 1080p AV1
  /// stream that the GPU cannot decode looks exactly like a broken app — a black
  /// rectangle with sound — so the ranking is:
  ///
  ///   1. honour the user's height cap;
  ///   2. among those, prefer H.264 (`avc1`, mp4) and VP9 (`vp9`/`vp09`) over
  ///      AV1 (`av01`) — hardware decoders are near-universal for the first two;
  ///   3. never give up resolution for codec: a 1080p VP9 beats a 360p H.264,
  ///      so codec preference only breaks ties *within* the best height that has
  ///      a well-supported codec at or near the cap.
  /// Picks the video track to play.
  ///
  /// [codec] is the user's preference (`auto`, `h264`, `vp9`, `av1`). A
  /// preference is a *preference*, not a filter: when the video does not carry
  /// that codec at all, falling back to auto is better than declaring the video
  /// unplayable — and the silence that follows a null here is the worst outcome
  /// available.
  core.StreamFormat? pickVideo(
    core.StreamInfo info,
    int maxHeight, {
    String codec = 'auto',
  }) {
    if (info.videoStreams.isEmpty) return null;
    final cap = maxHeight <= 0 ? 100000 : maxHeight;
    final upToCap = info.videoStreams.where((s) => _height(s) <= cap).toList();
    final pool = upToCap.isEmpty ? info.videoStreams : upToCap;

    final wanted = _wantedCodecRank(codec);
    final preferred = wanted == 0
        ? pool
        : pool.where((s) => _codecRank(s) == wanted).toList();
    if (preferred.isEmpty ||
        (wanted != 0 && preferred.every((s) => _height(s) < 240))) {
      // No track of that codec (or only a thumbnail-sized one): fall back.
      return pickVideo(info, maxHeight);
    }

    // Best height that is not AV1-only, if there is one.
    final wellSupported = preferred.where((s) => _codecRank(s) >= 2).toList();
    final candidates = wellSupported.isNotEmpty ? wellSupported : preferred;

    candidates.sort((a, b) {
      final byHeight = _height(b).compareTo(_height(a));
      if (byHeight != 0) return byHeight;
      final byCodec = _codecRank(b).compareTo(_codecRank(a));
      if (byCodec != 0) return byCodec;
      return (b.bitrate ?? 0).compareTo(a.bitrate ?? 0);
    });
    return candidates.first;
  }

  /// The rank a preference maps to: 3 H.264, 2 VP9, 1 AV1, 0 "no preference".
  int _wantedCodecRank(String codec) => switch (codec.toLowerCase()) {
        'h264' || 'avc' => 3,
        'vp9' || 'vp09' => 2,
        'av1' || 'av01' => 1,
        _ => 0,
      };

  /// H.264 first (every Android and iOS device decodes it in hardware), then
  /// VP9, then AV1. Anything at rank 2 or above counts as "well supported" when
  /// choosing a height.
  int _codecRank(core.StreamFormat s) {
    final codecs = (s.codecs ?? '').toLowerCase();
    final mime = s.mimeType.toLowerCase();
    if (codecs.startsWith('avc1') || codecs.startsWith('h264')) return 3;
    if (codecs.startsWith('vp9') || codecs.startsWith('vp09')) return 2;
    if (codecs.startsWith('av01') || codecs.startsWith('av1')) return 1;
    return mime.contains('mp4') ? 2 : 0;
  }

  /// Audio: AAC in mp4 first (universal), then Opus in webm.
  int _audioRank(core.StreamFormat s) {
    final codecs = (s.codecs ?? '').toLowerCase();
    if (codecs.startsWith('mp4a') || codecs.startsWith('aac')) return 2;
    if (codecs.startsWith('opus')) return 1;
    return 0;
  }

  /// The audio track the player opens.
  ///
  /// [quality] (`low`/`normal`/`high`) is a bitrate ceiling. Tracks above it are
  /// dropped; if that leaves nothing — a video whose only audio is 160 kbit/s
  /// Opus — the ceiling is ignored rather than the video being unplayable, and
  /// `describePlan` still reports the track that was actually chosen.
  core.StreamFormat? pickAudio(
    core.StreamInfo info, {
    String quality = 'high',
  }) {
    if (info.audioStreams.isEmpty) return null;
    int rank(core.StreamFormat a, core.StreamFormat b) {
      final byCodec = _audioRank(b).compareTo(_audioRank(a));
      if (byCodec != 0) return byCodec;
      return (b.bitrate ?? 0).compareTo(a.bitrate ?? 0);
    }

    final allowed = info.audioStreams
        .where((s) => audioAllowed(s.bitrate, quality))
        .toList();
    final sorted = (allowed.isEmpty ? [...info.audioStreams] : allowed)
      ..sort(rank);
    return sorted.first;
  }

  /// A human-readable description of what the player would open — used by the
  /// diagnostics screen, because "it chose 4K AV1" explains a black screen.
  String describePlan(
    core.StreamInfo info,
    int maxHeight, {
    String codec = 'auto',
    String audioQuality = 'high',
  }) {
    final video = pickVideo(info, maxHeight, codec: codec);
    final audio = pickAudio(info, quality: audioQuality);
    if (video == null || audio == null) {
      return info.hlsUrl != null ? 'HLS manifest' : 'nothing playable';
    }
    return 'itag ${video.itag} · ${video.qualityLabel ?? '?'} · '
        '${video.codecs ?? video.container} + '
        'itag ${audio.itag} · ${audio.codecs ?? audio.container}';
  }

  int _height(core.StreamFormat s) {
    final label = s.qualityLabel ?? '';
    final m = RegExp(r'(\d+)p').firstMatch(label);
    return m == null ? 0 : (int.tryParse(m.group(1) ?? '') ?? 0);
  }

  Future<List<core.SponsorSegment>> sponsors(
    String videoId, {
    List<String> categories = const [],
  }) async {
    final key = '$videoId/${categories.join(",")}';
    if (_sponsors.containsKey(key)) return _sponsors[key]!;
    try {
      final segments = await sponsorBlock.segmentsForVideo(
        videoId,
        categories: categories,
      );
      _sponsors[key] = segments;
      return segments;
    } catch (_) {
      return const [];
    }
  }

  Future<core.DeArrowResult> dearrow(String videoId) =>
      dearrowClient.fetch(videoId);

  /// `null` means "no data", not "zero": Return YouTube Dislike answers 404 for
  /// videos nobody has submitted to, and the UI should hide the counter then.
  Future<({int likes, int dislikes, double rating})?> dislikes(
    String videoId,
  ) async {
    try {
      return await rydClient.fetch(videoId);
    } catch (_) {
      return null;
    }
  }

  /// One channel's uploads with absolute timestamps, for the new-upload check.
  ///
  /// Separate from [subscriptionVideos] because an alert needs to know *which*
  /// channel posted, and the merged feed throws that away.
  Future<List<core.RssVideo>> channelFeed(String channelId) =>
      client.channelFeed(channelId);

  // ──────────────────────────────────────────────────────── subscription feed ──

  /// Newest uploads across the local subscription list.
  ///
  /// Uses each channel's RSS feed because that is the only surface carrying
  /// absolute timestamps — lockup rows only say "3 days ago", which cannot be
  /// merge-sorted. Falls back to `browse` when a feed is missing.
  Future<List<Video>> subscriptionVideos(
    List<Subscription> subs, {
    int limit = 40,
  }) async {
    if (subs.isEmpty) return const [];
    final ids = subs.map((s) => s.channelId).toList();
    try {
      final feed = await client.subscriptionFeed(ids, limit: limit);
      return feed
          .map(
            (v) => Video.fromItem(
              v.toVideoItem(),
              progress: null,
            ),
          )
          .toList();
    } catch (_) {
      // RSS can be blocked on some networks; degrade to per-channel browse.
      final out = <Video>[];
      for (final s in subs.take(8)) {
        try {
          final info = await client.channel(s.channelId);
          out.addAll(Video.fromItems(info.videos));
        } catch (_) {}
      }
      return out;
    }
  }

  /// The recommended Shorts sequence, seeded from the first channel that has a
  /// Short. Returns null when no channel seeds it (then callers fall back to
  /// [shortsFeed]).
  Future<core.ReelPage?> shortsSequence(List<String> channelIds) async {
    for (final id in channelIds.take(4)) {
      try {
        final page = await client.shortsSequenceFrom(id);
        if (page != null && page.items.isNotEmpty) return page;
      } catch (_) {
        // A channel that refuses the Shorts tab is not a reason to give up on
        // the next one.
      }
    }
    return null;
  }

  /// The next page of a Shorts sequence.
  Future<core.ReelPage> shortsMore(String continuation) =>
      client.reelsMore(continuation);

  /// A Shorts feed composed from the Shorts tabs of [channelIds].
  ///
  /// `reel/reel_watch_sequence` is dead for logged-out clients (HTTP 400), so
  /// there is no global Shorts surface to read — this is the composed version,
  /// round-robin across channels. See `docs/PARITY.md`.
  Future<core.ShortsFeed> shortsFeed(
    List<String> channelIds, {
    int perChannel = 8,
    int maxChannels = 8,
    Set<String> exclude = const {},
  }) =>
      client.shortsFeed(
        channelIds,
        perChannel: perChannel,
        maxChannels: maxChannels,
        exclude: exclude,
      );

  /// Saves one caption track as WebVTT next to the downloads, named after the
  /// video so it sorts with it: `<downloads>/subtitles/<videoId>.<lang>.vtt`.
  ///
  /// A subtitle download is not a video download: it is one small text GET, so it
  /// does not go through the download queue, and it does not pretend to be
  /// resumable.
  Future<File> saveCaption(String videoId, core.Caption caption) async {
    final text = await client.captionText(caption);
    final dir = Directory('${downloadRoot.path}/subtitles');
    await dir.create(recursive: true);
    final lang = caption.languageCode.isEmpty ? 'und' : caption.languageCode;
    final suffix = caption.isAutoGenerated ? '.auto' : '';
    final file = File('${dir.path}/$videoId.$lang$suffix.vtt');
    await file.writeAsString(text, flush: true);
    return file;
  }

  /// Saves the video's thumbnail beside the downloads as
  /// `<root>/thumbs/<videoId>.jpg` and returns it.
  ///
  /// A downloaded video is meant to be watchable with the radio off, and the
  /// library list is mostly pictures — a row that has to hit the network for its
  /// own thumbnail is not offline. Failures are the caller's to ignore: a missing
  /// thumbnail is cosmetic, a failed download is not.
  Future<File?> saveThumbnail(String videoId, String url) async {
    if (url.isEmpty) return null;
    final dir = Directory('${downloadRoot.path}/thumbs');
    await dir.create(recursive: true);
    final file = File('${dir.path}/$videoId.jpg');
    if (await file.exists() && await file.length() > 0) return file;

    final res = await client.transport.openRange(Uri.parse(url));
    if (!res.ok) {
      throw core.InnertubeException(
        'thumb HTTP ${res.statusCode}',
        res.statusCode,
      );
    }
    final sink = file.openWrite();
    try {
      await res.bytes.pipe(sink);
    } finally {
      await sink.close();
    }
    if (await file.length() == 0) {
      await file.delete();
      return null;
    }
    return file;
  }

  // ──────────────────────────────────────────────────────────────── downloads ──

  /// Downloads both tracks next to each other in the app's one folder,
  /// `<root>/Orin Tube/`. Returns the two files. Progress is the sum of both
  /// transfers.
  Future<(File video, File audio)> download(
    core.StreamInfo info,
    int maxHeight, {
    String codec = 'auto',
    String audioQuality = 'high',
    void Function(int received, int total, double speed)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final video = pickVideo(info, maxHeight, codec: codec);
    final audio = pickAudio(info, quality: audioQuality);
    if (video == null || audio == null) {
      throw StateError(
        'no downloadable pair for ${info.videoId} '
        '(this video only offers HLS or SABR)',
      );
    }

    // Bring any per-channel leftovers from older builds over first, so the
    // Downloads folder has one app folder after the first download of this
    // build, not only for new files.
    await consolidateChannelFolders();

    // One folder for the whole app, created on demand. `create` is recursive and
    // idempotent, so a first download on a machine that has never downloaded
    // anything works without a separate setup step.
    final folder = downloadFolder;
    if (!await folder.exists()) await folder.create(recursive: true);

    final name = core.downloadFileName(
      title: info.title,
      videoId: info.videoId,
      container: video.container,
    );
    final videoFile = File('${folder.path}/$name');
    final audioName = core.downloadFileName(
      title: info.title,
      videoId: info.videoId,
      container: audio.container,
    );
    final audioFile = File('${folder.path}/$audioName');

    var vBytes = 0;
    var aBytes = 0;
    final total = (video.contentLength ?? 0) + (audio.contentLength ?? 0);

    final started = DateTime.now();
    void report() {
      final elapsed = DateTime.now().difference(started).inMilliseconds / 1000;
      final speed = elapsed <= 0 ? 0.0 : (vBytes + aBytes) / elapsed;
      onProgress?.call(vBytes + aBytes, total, speed);
    }

    final vf = await downloader.download(
      video,
      videoFile.path,
      isCancelled: isCancelled,
      onProgress: (p) {
        vBytes = p.receivedBytes;
        report();
      },
    );
    final af = await downloader.download(
      audio,
      audioFile.path,
      isCancelled: isCancelled,
      onProgress: (p) {
        aBytes = p.receivedBytes;
        report();
      },
    );
    return (vf, af);
  }
}

/// Up-next plus the watched video's owner — one /next request, two answers.
class RelatedBundle {
  const RelatedBundle({
    required this.videos,
    this.ownerName = '',
    this.ownerId = '',
    this.ownerAvatar = '',
    this.nextPage,
  });

  final List<Video> videos;

  /// The token for the next page of the shelf, or null at the end of it.
  final String? nextPage;
  final String ownerName;
  final String ownerId;
  final String ownerAvatar;
}
