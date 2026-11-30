part of 'innertube.dart';

// Browsing surfaces beyond the core three (search / channel / comments).
// Everything here was shaped against live responses dumped on 2026-11-27; the
// shapes below are what WEB actually returns, not what the old NewPipe-era
// renderer names suggested. See docs/CONTENT_PIPELINE.md §5.

/// What kind of result a search should return. The params are YouTube's own
/// `sp` filter tokens.
enum SearchFilter {
  videos('EgIQAQ%3D%3D'),
  channels('EgIQAg%3D%3D'),
  playlists('EgIQAw%3D%3D'),
  live('EgJAAQ%3D%3D'),
  movies('EgIQBA%3D%3D');

  const SearchFilter(this.params);
  final String params;
}

/// A playlist as it appears in a search result or channel tab.
class PlaylistRef {
  const PlaylistRef({
    required this.id,
    required this.title,
    required this.thumbnail,
    this.author = '',
    this.authorId = '',
    this.videoCountText = '',
    this.isMix = false,
  });
  final String id;
  final String title;
  final String thumbnail;
  final String author;
  final String authorId;
  final String videoCountText;

  /// `RD…` ids are auto-generated radio/mixes rather than saved playlists.
  final bool isMix;
}

class ChannelRef {
  const ChannelRef({
    required this.id,
    required this.title,
    required this.thumbnail,
    this.handle = '',
    this.subscriberText = '',
    this.description = '',
  });
  final String id;
  final String title;
  final String thumbnail;
  final String handle;
  final String subscriberText;
  final String description;
}

/// Full playlist page: header stats plus the first page of entries.
class PlaylistInfo {
  const PlaylistInfo({
    required this.id,
    required this.title,
    required this.description,
    required this.thumbnail,
    required this.author,
    required this.authorId,
    required this.videoCountText,
    required this.viewCountText,
    required this.updatedText,
    required this.videos,
    this.nextPage,
  });
  final String id;
  final String title;
  final String description;
  final String thumbnail;
  final String author;
  final String authorId;
  final String videoCountText;
  final String viewCountText;
  final String updatedText;
  final List<VideoItem> videos;
  final String? nextPage;
}

/// "Up next" — YouTube's related shelf, which is what a logged-out Home and the
/// watch page's recommendations are built from.
class RelatedFeed {
  const RelatedFeed({
    required this.items,
    this.nextPage,
    this.ownerName = '',
    this.ownerId = '',
    this.ownerAvatar = '',
  });
  final List<VideoItem> items;
  final String? nextPage;

  /// The channel that owns the video being watched, straight out of the
  /// `videoOwnerRenderer` block of the same /next response. It carries the
  /// channel's real logo, which is why the watch page can show it without a
  /// second request for the channel page.
  final String ownerName;
  final String ownerId;
  final String ownerAvatar;
}

/// One tab of a channel page.
/// One page of the recommended Shorts queue.
class ReelPage {
  const ReelPage({required this.items, this.continuation});
  final List<VideoItem> items;

  /// Token for [InnertubeSurfaces.reelsMore]; null at the end of the sequence.
  final String? continuation;
}

/// The result of [InnertubeSurfaces.shortsFeed].
class ShortsFeed {
  const ShortsFeed({required this.items, required this.channels});

  final List<VideoItem> items;

  /// How many channels actually answered. Zero means nobody published shorts,
  /// which the UI states instead of showing an empty page.
  final int channels;
}

class ChannelTab {
  const ChannelTab({
    required this.title,
    this.params,
    this.continuation,
    this.selected = false,
  });
  final String title;

  /// `browseEndpoint.params` — re-post with the channel's browseId.
  final String? params;

  /// `continuationCommand.token` — the Home tab uses this instead.
  final String? continuation;
  final bool selected;

  ChannelTab copyWith({bool? selected}) => ChannelTab(
        title: title,
        params: params,
        continuation: continuation,
        selected: selected ?? this.selected,
      );
}

/// A page of videos from a channel tab, with its own continuation.
class TabFeed {
  const TabFeed({required this.videos, this.nextPage});
  final List<VideoItem> videos;
  final String? nextPage;
}

/// A link, timestamp or hashtag inside a description.
class DescriptionLink {
  const DescriptionLink({
    required this.text,
    required this.kind,
    this.url,
    this.videoId,
    this.startSeconds,
    this.channelId,
    this.playlistId,
  });

  /// 'url' | 'timestamp' | 'hashtag' | 'video' | 'channel' | 'playlist'
  final String kind;
  final String text;
  final String? url;
  final String? videoId;
  final int? startSeconds;
  final String? channelId;
  final String? playlistId;
}

/// The structured description panel from `/next`.
class VideoDescription {
  const VideoDescription({
    required this.text,
    required this.links,
    required this.hashtags,
    this.likeCountText = '',
    this.viewCountText = '',
    this.publishDateText = '',
  });
  final String text;
  final List<DescriptionLink> links;
  final List<String> hashtags;
  final String likeCountText;
  final String viewCountText;
  final String publishDateText;
}

/// A video as it appears in a channel's RSS feed — the only place YouTube gives
/// us an absolute timestamp, which is what a merge-sorted subscription feed
/// needs (lockups only carry "3 days ago").
class RssVideo {
  const RssVideo({
    required this.videoId,
    required this.title,
    required this.published,
    required this.thumbnail,
    this.author = '',
    this.viewsText = '',
  });
  final String videoId;
  final String title;
  final DateTime published;
  final String thumbnail;
  final String author;
  final String viewsText;

  VideoItem toVideoItem() => VideoItem(
        id: videoId,
        title: title,
        channelName: author,
        channelId: '',
        viewsText: viewsText,
        publishedText: relativeTime(published),
        durationText: '',
        thumbnail: thumbnail,
      );
}

extension InnertubeSurfaces on InnertubeClient {
  String get _webVersion => bootstrap.clientVersion ?? '2.20261125.00.00';

  // ───────────────────────────────────────────────────────────────── search ──

  /// Search with a type filter. Videos come back as `videoRenderer` for the
  /// plain query and as `lockupViewModel` once a filter is applied, so both
  /// shapes are parsed and de-duplicated by id.
  /// The WebVTT text of one caption track.
  ///
  /// YouTube's timedtext endpoint needs the *signed* URL from the player
  /// response, so this is a plain GET on that URL with `fmt=vtt` — no API key
  /// involved. Returned as text rather than parsed cues because the app plays
  /// cues through mpv and only ever needs the file for "download subtitles".
  Future<String> captionText(Caption caption) async {
    final response = await transport.send('GET', Uri.parse(caption.vttUrl));
    if (!response.ok) {
      throw InnertubeException(
        'caption download failed',
        response.statusCode,
      );
    }
    return response.body;
  }

  /// Search with a literal `sp` token.
  ///
  /// `searchFiltered` covers everything the UI offers; this is the escape hatch
  /// for probing a token by hand — which is how the filter encoding in
  /// `search_params.dart` was established, and how the next YouTube change gets
  /// diagnosed (see `tool/probe_search_filters.dart`).
  Future<SearchBundle> searchRaw(
    String query,
    String params, {
    String? continuation,
  }) =>
      searchFiltered(
        query,
        paramsOverride: params,
        continuation: continuation,
      );

  Future<SearchBundle> searchFiltered(
    String query, {
    SearchFilter filter = SearchFilter.videos,
    SearchQueryFilters? filters,
    String? paramsOverride,
    String? continuation,
  }) async {
    final resolved = filters ?? SearchQueryFilters(type: filter);
    final json = await _post(
      'search',
      continuation != null
          ? {'continuation': continuation}
          : {'query': query, 'params': paramsOverride ?? resolved.params},
      client: YtClients.web(_webVersion),
    );

    final videos = <VideoItem>[];
    final seen = <String>{};
    for (final renderer in findAll(json, 'videoRenderer').whereType<Map>()) {
      final v = _videoFromRenderer(renderer.cast<String, dynamic>());
      if (v.id.isNotEmpty && seen.add(v.id)) videos.add(v);
    }
    final playlists = <PlaylistRef>[];
    final channels = <ChannelRef>[];
    for (final r in findAll(json, 'channelRenderer').whereType<Map>()) {
      final m = r.cast<String, dynamic>();
      final id = m['channelId'] as String? ?? '';
      if (id.isEmpty) continue;
      channels.add(
        ChannelRef(
          id: id,
          title: readText(m['title']),
          thumbnail: pickThumbnail(m['thumbnail']),
          handle: readText(m['subscriberCountText']).startsWith('@')
              ? readText(m['subscriberCountText'])
              : '',
          subscriberText: readText(m['subscriberCountText']),
          description: readText(m['descriptionSnippet']),
        ),
      );
    }
    for (final lockup in findAll(json, 'lockupViewModel').whereType<Map>()) {
      final l = lockup.cast<String, dynamic>();
      final type = l['contentType'] as String? ?? '';
      if (type.contains('PLAYLIST')) {
        final p = _playlistFromLockup(l);
        if (p.id.isNotEmpty) playlists.add(p);
      } else if (type.contains('CHANNEL')) {
        final c = _channelFromLockup(l);
        if (c.id.isNotEmpty) channels.add(c);
      } else {
        final v = _videoFromLockup(l);
        if (v.id.isNotEmpty && seen.add(v.id)) videos.add(v);
      }
    }

    return SearchBundle(
      videos: videos,
      playlists: playlists,
      channels: channels,
      nextPage: _nextContinuation(json),
    );
  }

  PlaylistRef _playlistFromLockup(Map<String, dynamic> l) {
    final meta = (l['metadata'] as Map?)?['lockupMetadataViewModel'] as Map?;
    final texts = _lockupMetadataParts(meta);
    final id = l['contentId'] as String? ?? '';
    return PlaylistRef(
      id: id,
      title: readText(meta?['title']),
      thumbnail: pickThumbnail(l['contentImage']),
      author: texts.isNotEmpty ? texts.first : '',
      authorId: _browseIdFrom(meta),
      videoCountText: texts.length > 1 ? texts[1] : '',
      isMix: id.startsWith('RD'),
    );
  }

  ChannelRef _channelFromLockup(Map<String, dynamic> l) {
    final meta = (l['metadata'] as Map?)?['lockupMetadataViewModel'] as Map?;
    final texts = _lockupMetadataParts(meta);
    return ChannelRef(
      id: l['contentId'] as String? ?? '',
      title: readText(meta?['title']),
      thumbnail: pickThumbnail(l['contentImage']),
      handle: texts.firstWhere((t) => t.startsWith('@'), orElse: () => ''),
      subscriberText: texts.firstWhere(
        (t) => t.toLowerCase().contains('subscriber'),
        orElse: () => '',
      ),
      description: readText(meta?['description']),
    );
  }

  /// All `metadataParts[].text.content` strings of a lockup, in order.
  List<String> _lockupMetadataParts(Map? meta) {
    final out = <String>[];
    for (final row in findAll(meta, 'metadataParts').whereType<List>()) {
      for (final part in row.whereType<Map>()) {
        final t = readText(part['text']);
        if (t.isNotEmpty) out.add(t);
      }
    }
    return out;
  }

  String _browseIdFrom(Object? node) {
    for (final e in findAll(node, 'browseEndpoint').whereType<Map>()) {
      final id = e['browseId'] as String?;
      if (id != null && id.isNotEmpty) return id;
    }
    return '';
  }

  // ────────────────────────────────────────────────────────────── playlists ──

  /// Playlist page. Accepts a bare id (`PL…`, `OLAK5uy…`, `UU…`) or a `VL…`
  /// browse id; mixes (`RD…`) are unviewable through this endpoint — YouTube
  /// answers `alertRenderer: "This playlist type is unviewable."` — so mixes are
  /// fetched from the watch page's queue instead.
  Future<PlaylistInfo> playlist(String playlistId,
      {String? continuation,}) async {
    final browseId = playlistId.startsWith('VL') ? playlistId : 'VL$playlistId';
    final json = await _post(
      'browse',
      continuation != null
          ? {'continuation': continuation}
          : {'browseId': browseId},
      client: YtClients.web(_webVersion),
    );

    final sidebar =
        (firstOf(json, 'playlistSidebarPrimaryInfoRenderer') as Map?)
                ?.cast<String, dynamic>() ??
            {};
    final secondary =
        (firstOf(json, 'playlistSidebarSecondaryInfoRenderer') as Map?)
                ?.cast<String, dynamic>() ??
            {};
    final metadata = (firstOf(json, 'playlistMetadataRenderer') as Map?)
            ?.cast<String, dynamic>() ??
        {};

    final stats = ((sidebar['stats'] as List?) ?? const [])
        .whereType<Map>()
        .map(readText)
        .where((t) => t.isNotEmpty)
        .toList();

    final videos = <VideoItem>[];
    final seen = <String>{};
    for (final lockup in findAll(json, 'lockupViewModel').whereType<Map>()) {
      final v = _videoFromLockup(lockup.cast<String, dynamic>());
      if (v.id.isNotEmpty && seen.add(v.id)) videos.add(v);
    }
    // Legacy/alternate shape still used by some playlist surfaces.
    for (final r in findAll(json, 'playlistVideoRenderer').whereType<Map>()) {
      final m = r.cast<String, dynamic>();
      final id = m['videoId'] as String? ?? '';
      if (id.isEmpty || !seen.add(id)) continue;
      videos.add(
        VideoItem(
          id: id,
          title: readText(m['title']),
          channelName: readText(m['shortBylineText']),
          channelId: _browseIdFrom(m['shortBylineText']),
          viewsText: readText(m['videoInfo']),
          publishedText: '',
          durationText: readText(m['lengthText']),
          thumbnail: pickThumbnail(m['thumbnail']),
          isLive: false,
        ),
      );
    }

    return PlaylistInfo(
      id: playlistId.replaceFirst('VL', ''),
      title: readText(metadata['title']).isNotEmpty
          ? readText(metadata['title'])
          : readText(sidebar['title']),
      description: readText(sidebar['description']),
      thumbnail: pickThumbnail(
        sidebar['thumbnailRenderer'] ??
            firstOf(json, 'playlistVideoThumbnailRenderer'),
      ),
      author: readText(firstOf(secondary['videoOwner'] ?? secondary, 'title')),
      authorId: _browseIdFrom(secondary),
      videoCountText: stats.isNotEmpty ? stats.first : '',
      viewCountText: stats.length > 1 ? stats[1] : '',
      updatedText: stats.length > 2 ? stats[2] : '',
      videos: videos,
      nextPage: _nextContinuation(json),
    );
  }

  // ───────────────────────────────────────────────────────────────── trending ──

  /// "Popular on YouTube", per category and region.
  ///
  /// Why not the trending feed: `browse` with `browseId: FEtrending` answers
  /// **HTTP 400 `INVALID_ARGUMENT`** for every logged-out client now — WEB,
  /// ANDROID, IOS and VISIONOS, with the params NewPipeExtractor ships and
  /// without them (measured 2026-11-27; see docs/PARITY.md). The public
  /// `/feed/trending` page comes back as an empty grid shell, because the feed
  /// is fetched client-side from that same dead endpoint.
  ///
  /// What does work is the search surface sorted by view count
  /// (`params: CAMSBAgCEAE` = type video + sort by views), which yields the same
  /// thing a user wants from Trends: what everyone is watching right now, per
  /// category, for the region in the request context. When `FEtrending` comes
  /// back, [trending] is the only function that has to change.
  Future<TrendingFeed> trending({
    TrendingCategory category = TrendingCategory.all,
    String? continuation,
    String? region,
  }) async {
    final json = await _post(
      'search',
      continuation != null
          ? {'continuation': continuation}
          : {
              'query': category.query,
              'params': kTrendingSortByViewsParams,
            },
      client: YtClients.web(_webVersion),
      region: region,
    );

    final videos = <VideoItem>[];
    final seen = <String>{};
    for (final r in findAll(json, 'videoRenderer').whereType<Map>()) {
      final v = _videoFromRenderer(r.cast<String, dynamic>());
      if (v.id.isNotEmpty && seen.add(v.id)) videos.add(v);
    }
    for (final lockup in findAll(json, 'lockupViewModel').whereType<Map>()) {
      final v = _videoFromLockup(lockup.cast<String, dynamic>());
      if (v.id.isNotEmpty && seen.add(v.id)) videos.add(v);
    }

    return TrendingFeed(
      videos: videos,
      category: category,
      nextPage: _nextContinuation(json),
    );
  }

  /// Protobuf `{sort: 3 (view count), type: 2 (video)}`, base64url — the same
  /// shape YouTube's own "Sort by → View count" filter posts.
  static const kTrendingSortByViewsParams = 'CAMSBAgCEAE';

  // ────────────────────────────────────────────────────────────────── related ──

  /// Related / "up next" shelf from the watch page.
  Future<RelatedFeed> related(String videoId, {String? continuation}) async {
    final json = await _post(
      'next',
      continuation != null
          ? {'continuation': continuation}
          : {'videoId': videoId},
      client: YtClients.web(_webVersion),
    );

    // The shelf lives under secondaryResults → results[]; the watch queue is a
    // `sheetViewModel` and must not be mixed in.
    final shelf = firstOf(json, 'secondaryResults');
    final videos = <VideoItem>[];
    final seen = <String>{};
    for (final item in findAll(shelf, 'lockupViewModel').whereType<Map>()) {
      final v = _videoFromLockup(item.cast<String, dynamic>());
      if (v.id.isNotEmpty && seen.add(v.id)) videos.add(v);
    }
    for (final item in [
      ...findAll(shelf, 'compactVideoRenderer').whereType<Map>(),
      ...findAll(shelf, 'videoRenderer').whereType<Map>(),
    ]) {
      final v = _videoFromRenderer(item.cast<String, dynamic>());
      if (v.id.isNotEmpty && seen.add(v.id)) videos.add(v);
    }

    final owner = firstOf(json, 'videoOwnerRenderer');
    final ownerRun = ((firstOf(owner, 'title') as Map?)?['runs'] as List? ??
            const [])
        .whereType<Map>()
        .firstOrNull;
    return RelatedFeed(
      items: videos,
      nextPage: _nextContinuation(shelf),
      ownerName: ownerRun == null
          ? ''
          : ((ownerRun['text'] as String?) ?? readText(ownerRun)),
      ownerId: (((ownerRun?['navigationEndpoint'] as Map?)?['browseEndpoint']
                  as Map?)?['browseId'] as String?) ??
          '',
      ownerAvatar: pickThumbnail(firstOf(owner, 'thumbnail')),
    );
  }

  // ─────────────────────────────────────────────────────────── channel tabs ──

  /// The channel's tab bar. Verified order: Home, Videos, Shorts, Live,
  /// Playlists, Posts. Re-post the chosen tab's `params`; Home uses a
  /// `continuationCommand` token instead.
  Future<List<ChannelTab>> channelTabs(String channelId) async {
    final json = await _post(
      'browse',
      {'browseId': channelId},
      client: YtClients.web(_webVersion),
    );
    _throwOnAlert(json, 'the tabs of this channel');
    final tabs = <ChannelTab>[];
    for (final tab in findAll(json, 'tabRenderer').whereType<Map>()) {
      final t = tab.cast<String, dynamic>();
      final endpoint = (t['endpoint'] as Map?)?.cast<String, dynamic>() ?? {};
      tabs.add(
        ChannelTab(
          title: readText(t['title']),
          params: ((endpoint['browseEndpoint'] as Map?)?['params']) as String?,
          continuation:
              ((endpoint['continuationCommand'] as Map?)?['token']) as String?,
          selected: t['selected'] == true,
        ),
      );
    }
    return tabs;
  }

  /// One channel tab by params (`EgZ2aWRlb3PyBgQKAjoA` = Videos) or a
  /// continuation token from a previous page.
  Future<TabFeed> channelTab(
    String channelId, {
    String? params,
    String? continuation,
    int limit = 60,
  }) async {
    final json = await _post(
      'browse',
      continuation != null
          ? {'continuation': continuation}
          : {'browseId': channelId, if (params != null) 'params': params},
      client: YtClients.web(_webVersion),
    );

    final videos = <VideoItem>[];
    final seen = <String>{};
    for (final lockup in findAll(json, 'lockupViewModel').whereType<Map>()) {
      final v = _videoFromLockup(lockup.cast<String, dynamic>());
      if (v.id.isNotEmpty && seen.add(v.id) && videos.length < limit) {
        videos.add(v);
      }
    }
    for (final r in findAll(json, 'videoRenderer').whereType<Map>()) {
      final v = _videoFromRenderer(r.cast<String, dynamic>());
      if (v.id.isNotEmpty && seen.add(v.id) && videos.length < limit) {
        videos.add(v);
      }
    }
    // Shorts tab answers in shortsLockupViewModel: id sits in a
    // reelWatchEndpoint inside onTap, title in overlayMetadata.primaryText.
    for (final r in findAll(json, 'shortsLockupViewModel').whereType<Map>()) {
      final m = r.cast<String, dynamic>();
      final endpoint = ((m['onTap'] as Map?)?['innertubeCommand']
          as Map?)?['reelWatchEndpoint'] as Map?;
      final id =
          endpoint?['videoId'] as String? ?? m['entityId'] as String? ?? '';
      if (id.isEmpty || !seen.add(id) || videos.length >= limit) continue;
      final overlay = (m['overlayMetadata'] as Map?)?.cast<String, dynamic>() ??
          <String, dynamic>{};
      videos.add(
        VideoItem(
          id: id,
          title: readText(overlay['primaryText']),
          channelName: '',
          channelId: '',
          viewsText: readText(overlay['secondaryText']),
          publishedText: '',
          durationText: '',
          // Some channels' lockups have no top-level `thumbnail` at all: the
          // poster is inside onTap → reelWatchEndpoint.thumbnail. Searching the
          // whole lockup finds either shape; searching only `m['thumbnail']`
          // left every Short from those channels without a poster.
          thumbnail: pickThumbnail(m),
        ),
      );
    }
    return TabFeed(videos: videos, nextPage: _nextContinuation(json));
  }

  // ────────────────────────────────────────────────────────────────── shorts ──

  /// `params` that selects a channel's Shorts tab.
  ///
  /// Verified constant: MrBeast and the other channels probed return
  /// `EgZzaG9ydHPyBgUKA5oBAA%3D%3D` for Shorts. [channelTabs] stays as the
  /// fallback, so a client that changes it degrades instead of breaking.
  static const shortsTabParams = 'EgZzaG9ydHPyBgUKA5oBAA%3D%3D';

  static final Map<String, String> _shortsParams = {};

  /// One channel's Shorts, newest first. `nextPage` continues it.
  Future<TabFeed> channelShorts(
    String channelId, {
    String? continuation,
    int limit = 24,
  }) async {
    if (continuation != null) {
      return channelTab(channelId, continuation: continuation);
    }
    var params = _shortsParams[channelId] ?? shortsTabParams;
    var feed = await channelTab(channelId, params: params, limit: limit);
    if (feed.videos.isEmpty) {
      final tabs = await channelTabs(channelId);
      final discovered = tabs
          .where((t) => t.title.toLowerCase().contains('short'))
          .firstOrNull
          ?.params;
      if (discovered != null && discovered != params) {
        params = discovered;
        feed = await channelTab(channelId, params: params, limit: limit);
      }
    }
    _shortsParams[channelId] = params;
    return feed;
  }

  /// A Shorts feed composed from several channels.
  ///
  /// There is no global Shorts recommendation surface for a logged-out client:
  /// `reel/reel_watch_sequence` answers HTTP 400 and `reel/reel_item_watch`
  /// returns telemetry only (both probed 2026-11-27). So the feed is what
  /// Shorts actually are here — the Shorts tabs of the channels you follow,
  /// round-robin, so one prolific channel cannot fill the first twenty.
  Future<ShortsFeed> shortsFeed(
    List<String> channelIds, {
    int perChannel = 8,
    int maxChannels = 8,
    Set<String> exclude = const {},
  }) async {
    final channels = channelIds.toSet().take(maxChannels).toList();
    final pages = await Future.wait(
      channels.map(
        (id) => channelShorts(id, limit: perChannel).then(
          (f) => (id, f.videos),
          onError: (Object _, StackTrace __) => (id, const <VideoItem>[]),
        ),
      ),
    );

    final out = <VideoItem>[];
    final seen = <String>{...exclude};
    var longest = 0;
    for (final p in pages) {
      if (p.$2.length > longest) longest = p.$2.length;
    }
    for (var i = 0; i < longest; i++) {
      for (final entry in pages) {
        if (i >= entry.$2.length) continue;
        final v = entry.$2[i];
        if (!seen.add(v.id)) continue;
        out.add(
          VideoItem(
            id: v.id,
            title: v.title,
            channelName: v.channelName.isEmpty ? entry.$1 : v.channelName,
            channelId: v.channelId.isEmpty ? entry.$1 : v.channelId,
            viewsText: v.viewsText,
            publishedText: v.publishedText,
            durationText: v.durationText,
            thumbnail: v.thumbnail,
          ),
        );
      }
    }
    return ShortsFeed(items: out, channels: channels.length);
  }

  // ──────────────────────────────────────────────────────── short sequence ──

  /// A seed for the recommended Shorts sequence.
  ///
  /// Every `reelWatchEndpoint` carries a `sequenceParams` blob; posting it to
  /// `reel/reel_watch_sequence` returns the recommended Shorts queue around
  /// that video (verified 2026-11-27: HTTP 200, 9 entries + continuation).
  /// Note the body key: `params` answers 400, `sequenceParams` answers 200.
  Future<ReelPage?> shortsSequenceFrom(String channelId) async {
    final json = await _post(
      'browse',
      {'browseId': channelId, 'params': shortsTabParams},
      client: YtClients.web(_webVersion),
    );
    for (final m in findAll(json, 'reelWatchEndpoint').whereType<Map>()) {
      final id = m['videoId'] as String? ?? '';
      final seq = m['sequenceParams'] as String?;
      if (id.isEmpty || seq == null || seq.isEmpty) continue;
      return reelsSequence(id, seq);
    }
    return null;
  }

  /// The Shorts queue around [videoId], using that video's `sequenceParams`.
  Future<ReelPage> reelsSequence(String videoId, String sequenceParams) async {
    final json = await _post(
      'reel/reel_watch_sequence',
      {'videoId': videoId, 'sequenceParams': sequenceParams},
      client: YtClients.web(_webVersion),
    );
    return _reelPage(json);
  }

  /// The next page of a Shorts sequence.
  Future<ReelPage> reelsMore(String continuation) async {
    final json = await _post(
      'reel/reel_watch_sequence',
      {'continuation': continuation},
      client: YtClients.web(_webVersion),
    );
    return _reelPage(json);
  }

  ReelPage _reelPage(Map<String, dynamic> json) {
    final items = <VideoItem>[];
    final seen = <String>{};
    final entries = json['entries'];
    if (entries is List) {
      for (final entry in entries.whereType<Map>()) {
        final reel = ((entry['command'] as Map?)?['reelWatchEndpoint'])
            as Map?;
        if (reel == null) continue;
        final id = reel['videoId'] as String? ?? '';
        if (id.isEmpty || !seen.add(id)) continue;
        // The title and channel are not on the reel endpoint at all — they come
        // from the prefetched player response that ships with it. That response
        // is why a page of ten Shorts weighs ~700 KB.
        final details =
            findAll(reel, 'videoDetails').whereType<Map>().firstOrNull ??
                const <String, dynamic>{};
        final seconds = int.tryParse('${details['lengthSeconds']}') ?? 0;
        items.add(
          VideoItem(
            id: id,
            title: details['title'] as String? ?? '',
            channelName: details['author'] as String? ?? '',
            channelId: details['channelId'] as String? ?? '',
            viewsText: '',
            publishedText: '',
            durationText: seconds > 0 ? formatClock(seconds) : '',
            thumbnail: pickThumbnail(reel),
            isLive: details['isLiveContent'] == true,
          ),
        );
      }
    }
    final tokens = findAll(json['continuationEndpoint'], 'continuationCommand')
        .whereType<Map>();
    final token = tokens.isEmpty ? null : tokens.first['token'] as String?;
    return ReelPage(items: items, continuation: token);
  }

  // ────────────────────────────────────────────────────────── descriptions ──

  /// Structured description: plain text, plus every link / timestamp / hashtag
  /// YouTube made tappable (`commandRuns`), which is what the UI needs to turn a
  /// description into something you can actually click.
  Future<VideoDescription> description(String videoId) async {
    final json = await _post(
      'next',
      {'videoId': videoId},
      client: YtClients.web(_webVersion),
    );

    final header = (firstOf(json, 'videoDescriptionHeaderRenderer') as Map?)
            ?.cast<String, dynamic>() ??
        {};

    var text = '';
    final attributed = firstOf(json, 'attributedDescription') as Map?;
    if (attributed != null) {
      text = readText(attributed);
    } else {
      final body = firstOf(json, 'attributedDescriptionBodyText') as Map?;
      text = readText(body ?? firstOf(json, 'descriptionBodyText'));
    }

    final links = <DescriptionLink>[];
    final hashtags = <String>[];
    for (final raw in [
      ...findAll(attributed, 'commandRuns').whereType<Map>(),
      ...((attributed?['commandRuns'] as List?) ?? const []).whereType<Map>(),
    ]) {
      final run = raw.cast<String, dynamic>();
      final start = int.tryParse('${run['startIndex'] ?? ''}');
      final len = int.tryParse('${run['length'] ?? ''}');
      if (start == null || len == null || start + len > text.length) continue;
      final label = text.substring(start, start + len);

      final onTap = (run['onTap'] as Map?)?['innertubeCommand'] as Map?;
      if (onTap == null) continue;
      final watch = onTap['watchEndpoint'] as Map?;
      final url = (onTap['urlEndpoint'] as Map?)?['url'] as String?;
      final browse = onTap['browseEndpoint'] as Map?;

      if (watch != null) {
        final id = watch['videoId'] as String? ?? '';
        final t = int.tryParse('${watch['startTimeSeconds'] ?? ''}');
        if (id.isNotEmpty && id == videoId && t != null) {
          links.add(
            DescriptionLink(
              text: label,
              kind: 'timestamp',
              videoId: id,
              startSeconds: t,
            ),
          );
        } else if (id.isNotEmpty) {
          links.add(
            DescriptionLink(text: label, kind: 'video', videoId: id),
          );
        }
      } else if (url != null) {
        if (url.contains('/hashtag/')) {
          hashtags.add(label.startsWith('#') ? label : '#$label');
          links.add(DescriptionLink(text: label, kind: 'hashtag', url: url));
        } else {
          // Description links are wrapped in youtube.com/redirect?q=<target>
          // so the click can be tracked; unwrap it, the user never wanted the
          // tracking hop.
          links.add(
            DescriptionLink(
                text: label, kind: 'url', url: _unwrapRedirect(url),),
          );
        }
      } else if (browse != null && (browse['browseId'] == 'FEhashtag')) {
        final tag = label.replaceAll('\n', ' ').trim();
        if (tag.isNotEmpty) {
          hashtags.add(tag.startsWith('#') ? tag : '#$tag');
          links.add(
            DescriptionLink(
                text: tag,
                kind: 'hashtag',
                url: 'https://www.youtube.com/hashtag/$tag',),
          );
        }
      } else if (browse != null) {
        final id = browse['browseId'] as String? ?? '';
        if (id.startsWith('UC')) {
          links.add(
            DescriptionLink(text: label, kind: 'channel', channelId: id),
          );
        } else if (id.isNotEmpty) {
          links.add(
            DescriptionLink(
              text: label,
              kind: 'playlist',
              playlistId: id.replaceFirst('VL', ''),
            ),
          );
        }
      }
    }

    return VideoDescription(
      text: text,
      links: links,
      hashtags: hashtags.toSet().toList(),
      likeCountText: readText(_factoidValue(header['factoid'])),
      viewCountText: readText(header['views']),
      publishDateText: readText(header['publishDate']),
    );
  }

  // ──────────────────────────────────────────────────────── lives & sprites ──

  /// Storyboard spec for scrub previews. It comes down with the player
  /// response, so this is free *if* the caller already has a StreamInfo;
  /// otherwise it costs one player call.
  Future<Storyboard?> storyboard(String videoId) async {
    final json = await _post(
      'player',
      {
        'videoId': videoId,
        'contentCheckOk': true,
        'racyCheckOk': true,
      },
      client: YtClients.androidVr,
    );
    return parseStoryboardSpec(json);
  }

  // ────────────────────────────────────────────────────────── RSS / feeds ──

  /// A channel's upload feed with **absolute timestamps** (ISO-8601). This is
  /// how Orin builds a subscription feed without an account: merge-sort the RSS
  /// of every subscribed channel.
  Future<List<RssVideo>> channelFeed(String channelId) async {
    final res = await transport.send(
      'GET',
      Uri.parse(
        'https://www.youtube.com/feeds/videos.xml?channel_id=$channelId',
      ),
      headers: const {'Accept': 'application/atom+xml'},
    );
    if (!res.ok) {
      throw InnertubeException(
        'rss $channelId → HTTP ${res.statusCode}',
        res.statusCode,
      );
    }
    return parseRssFeed(res.body);
  }

  /// Subscriptions feed: fan out over the given channels, newest first. Bounded
  /// by [limit] channels per call so a 400-channel subscription list does not
  /// melt the network stack; callers page through.
  Future<List<RssVideo>> subscriptionFeed(
    Iterable<String> channelIds, {
    int limit = 24,
    int concurrency = 6,
  }) async {
    final ids = channelIds.take(limit).toList();
    final out = <RssVideo>[];
    for (var i = 0; i < ids.length; i += concurrency) {
      final slice = ids.skip(i).take(concurrency);
      final results = await Future.wait(
        slice.map((id) async {
          try {
            return await channelFeed(id);
          } catch (_) {
            return <RssVideo>[];
          }
        }),
      );
      for (final r in results) {
        out.addAll(r);
      }
    }
    out.sort((a, b) => b.published.compareTo(a.published));
    return out;
  }
}

/// Search results across kinds — videos are the common case, playlists and
/// channels appear when the filter asks for them.
class SearchBundle {
  const SearchBundle({
    required this.videos,
    this.playlists = const [],
    this.channels = const [],
    this.nextPage,
  });
  final List<VideoItem> videos;
  final List<PlaylistRef> playlists;
  final List<ChannelRef> channels;
  final String? nextPage;
}

/// Atom feed parser, kept dependency-free on purpose. `<entry>` carries
/// videoId / title / published / views / thumbnail.
List<RssVideo> parseRssFeed(String xml) {
  final out = <RssVideo>[];
  final entries = RegExp(
    r'<entry>(.*?)</entry>',
    dotAll: true,
  ).allMatches(xml).map((m) => m.group(1) ?? '');
  for (final entry in entries) {
    String pick(String pattern) {
      final m = RegExp(pattern, dotAll: true).firstMatch(entry);
      return m == null ? '' : _unescapeXml(m.group(1) ?? '').trim();
    }

    final id = pick(r'<yt:videoId>(.*?)</yt:videoId>');
    if (id.isEmpty) continue;
    final published = DateTime.tryParse(
      pick(r'<published>(.*?)</published>'),
    );
    out.add(
      RssVideo(
        videoId: id,
        title: pick(r'<title>(.*?)</title>'),
        published: published?.toUtc() ?? DateTime.utc(1970),
        thumbnail: pick(r'<media:thumbnail url="(.*?)"'),
        author: pick(r'<name>(.*?)</name>'),
        viewsText: _viewsText(pick(r'views="(\d+)"')),
      ),
    );
  }
  return out;
}

/// `youtube.com/redirect?q=<target>` → `<target>`; anything else passes through.
String _unwrapRedirect(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null) return url;
  final q = uri.queryParameters['q'];
  if (q != null && q.isNotEmpty) return q;
  return url;
}

/// `factoid: [{factoidRenderer: {value: {simpleText}}}]` — the like count hero
/// number in the description header.
Object? _factoidValue(Object? factoid) {
  if (factoid is! List) return null;
  for (final f in factoid.whereType<Map>()) {
    final r = f['factoidRenderer'] as Map?;
    if (r != null && r['value'] != null) return r['value'];
  }
  return null;
}

String _unescapeXml(String s) => s
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&#39;', "'");

String _viewsText(String digits) =>
    digits.isEmpty ? '' : '${_groupThousands(digits)} views';

String _groupThousands(String digits) {
  final n = int.tryParse(digits);
  if (n == null) return digits;
  final s = n.toString();
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  return buf.toString();
}

/// '3 days ago' from an absolute timestamp, matching the text YouTube shows so
/// RSS rows and lockup rows read the same in the UI.
String relativeTime(DateTime when) {
  final d = DateTime.now().toUtc().difference(when);
  if (d.inMinutes < 1) return 'just now';
  if (d.inHours < 1) return '${d.inMinutes} min ago';
  if (d.inDays < 1)
    return '${d.inHours} ${d.inHours == 1 ? 'hour' : 'hours'} ago';
  if (d.inDays < 7) return '${d.inDays} ${d.inDays == 1 ? 'day' : 'days'} ago';
  if (d.inDays < 30) {
    final w = d.inDays ~/ 7;
    return '$w ${w == 1 ? 'week' : 'weeks'} ago';
  }
  if (d.inDays < 365) {
    final m = d.inDays ~/ 30;
    return '$m ${m == 1 ? 'month' : 'months'} ago';
  }
  final y = d.inDays ~/ 365;
  return '$y ${y == 1 ? 'year' : 'years'} ago';
}

/// Parses `playerStoryboardSpecRenderer.spec`:
/// `url|w|h|count|cols|rows|interval|name|sig#…` per level.
Storyboard? parseStoryboardSpec(Object? json) {
  final spec = firstOf(json, 'playerStoryboardSpecRenderer');
  final raw = (spec as Map?)?['spec'] as String?;
  if (raw == null || raw.isEmpty) return null;
  final parts = raw.split('#');
  if (parts.length < 7) return null;

  // [0] = "<url>?sqp=<sigh0>|<w0>", then each level is 7 fields:
  // <sigh>|<width> # <height> # <frames> # <cols> # <rows> # <interval> # <name>
  final first = parts[0];
  final bar = first.lastIndexOf('|');
  final template = (bar < 0 ? first : first.substring(0, bar)).split('?').first;
  final query = bar < 0 ? '' : first.substring(0, bar);
  final sqpAt = query.indexOf('sqp=');

  int num(String v) => int.tryParse(v.trim()) ?? 0;
  String part(int i) => i < parts.length ? parts[i] : '';

  final levels = <StoryboardLevel>[
    StoryboardLevel(
      width: bar < 0 ? 0 : num(first.substring(bar + 1)),
      height: num(part(1)),
      frameCount: num(part(2)),
      columns: num(part(3)),
      rows: num(part(4)),
      intervalMs: num(part(5)),
      name: part(6),
      sigh: sqpAt < 0 ? '' : query.substring(sqpAt + 4),
    ),
  ];

  for (var i = 1; i * 7 < parts.length; i++) {
    final block = i * 7;
    final raw0 = part(block);
    final bar2 = raw0.lastIndexOf('|');
    final sigh = bar2 < 0 ? raw0 : raw0.substring(0, bar2);
    final width = bar2 < 0 ? 0 : num(raw0.substring(bar2 + 1));
    final height = num(part(block + 1));
    if (height == 0) break;
    levels.add(
      StoryboardLevel(
        width: width,
        height: height,
        frameCount: num(part(block + 2)),
        columns: num(part(block + 3)),
        rows: num(part(block + 4)),
        intervalMs: num(part(block + 5)),
        name: part(block + 6),
        sigh: sigh,
      ),
    );
  }

  if (levels.isEmpty) return null;
  return Storyboard(template: template, levels: levels);
}
