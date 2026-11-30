import 'package:material_ui/material_ui.dart';
import 'package:lt_core/lt_core.dart' as core;

import '../design/tokens.dart';

/// The UI's video row. Keeps the Orin gradient-art fallback (so a surface with
/// no network still looks deliberate) while carrying the real thumbnail, id and
/// channel id needed to navigate.
class Video {
  const Video({
    required this.id,
    required this.title,
    required this.channel,
    required this.views,
    required this.when,
    required this.duration,
    required this.h1,
    required this.h2,
    this.channelId = '',
    this.thumbnail = '',
    this.progress,
    this.isLive = false,
  });

  final String id;
  final String title;
  final String channel;
  final String views;
  final String when;
  final String duration;
  final double h1;
  final double h2;
  final String channelId;
  final String thumbnail;

  /// 0..1 watch progress, null when not started.
  final double? progress;
  final bool isLive;

  LinearGradient get art => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          HSLColor.fromAHSL(1, h1, .92, .58).toColor(),
          HSLColor.fromAHSL(1, h2, .86, .42).toColor(),
        ],
      );

  /// Deterministic hue pair from the video id, so a given video always gets the
  /// same artwork — the same trick NewPipe/LibreTube use for missing thumbnails.
  static (double, double) huePair(String id) {
    var h = 0;
    for (final unit in id.codeUnits) {
      h = (h * 31 + unit) & 0x7fffffff;
    }
    final base = 175 + (h % 130); // aqua → azure → violet band
    return (base.toDouble() % 360, (base + 34).toDouble() % 360);
  }

  factory Video.fromItem(core.VideoItem item, {double? progress}) {
    final (h1, h2) = huePair(item.id);
    return Video(
      id: item.id,
      title: item.title,
      channel: item.channelName,
      views: item.viewsText,
      when: item.publishedText,
      duration: item.durationText,
      h1: h1,
      h2: h2,
      channelId: item.channelId,
      thumbnail: item.thumbnail,
      progress: progress,
      isLive: item.isLive,
    );
  }

  factory Video.fromHistory(HistoryEntry e) {
    final (h1, h2) = huePair(e.videoId);
    return Video(
      id: e.videoId,
      title: e.title,
      channel: e.channel,
      views: '',
      when: e.whenText,
      duration: e.durationText,
      h1: h1,
      h2: h2,
      channelId: e.channelId,
      thumbnail: e.thumbnail,
      progress: e.durationSeconds > 0
          ? (e.positionSeconds / e.durationSeconds).clamp(0.0, 1.0)
          : null,
    );
  }

  static List<Video> fromItems(Iterable<core.VideoItem> items) =>
      items.map((i) => Video.fromItem(i)).toList();
}

/// A saved subscription. Stored locally — there is no account.
class Subscription {
  const Subscription({
    required this.channelId,
    required this.name,
    this.avatar = '',
    this.subscribedAt,
  });
  final String channelId;
  final String name;
  final String avatar;
  final DateTime? subscribedAt;

  Map<String, dynamic> toJson() => {
        'channelId': channelId,
        'name': name,
        'avatar': avatar,
        'subscribedAt': subscribedAt?.toIso8601String(),
      };

  static Subscription fromJson(Map<String, dynamic> j) => Subscription(
        channelId: j['channelId'] as String? ?? '',
        name: j['name'] as String? ?? '',
        avatar: j['avatar'] as String? ?? '',
        subscribedAt: DateTime.tryParse(j['subscribedAt'] as String? ?? ''),
      );
}

/// A watch-history row. Doubles as the "Continue watching" source and as the
/// seed for recommendations (there is no home feed without history).
class HistoryEntry {
  const HistoryEntry({
    required this.videoId,
    required this.title,
    required this.channel,
    this.channelId = '',
    this.thumbnail = '',
    this.positionSeconds = 0,
    this.durationSeconds = 0,
    this.watchedAt,
    this.durationText = '',
    this.whenText = '',
  });

  final String videoId;
  final String title;
  final String channel;
  final String channelId;
  final String thumbnail;
  final int positionSeconds;
  final int durationSeconds;
  final DateTime? watchedAt;
  final String durationText;
  final String whenText;

  double get fraction =>
      durationSeconds <= 0 ? 0 : positionSeconds / durationSeconds;

  bool get isFinished => fraction > 0.95;

  HistoryEntry copyWith({int? positionSeconds, int? durationSeconds}) =>
      HistoryEntry(
        videoId: videoId,
        title: title,
        channel: channel,
        channelId: channelId,
        thumbnail: thumbnail,
        positionSeconds: positionSeconds ?? this.positionSeconds,
        durationSeconds: durationSeconds ?? this.durationSeconds,
        watchedAt: DateTime.now(),
        durationText: durationText,
        whenText: whenText,
      );

  Map<String, dynamic> toJson() => {
        'videoId': videoId,
        'title': title,
        'channel': channel,
        'channelId': channelId,
        'thumbnail': thumbnail,
        'positionSeconds': positionSeconds,
        'durationSeconds': durationSeconds,
        'watchedAt': watchedAt?.toIso8601String(),
        'durationText': durationText,
      };

  static HistoryEntry fromJson(Map<String, dynamic> j) {
    final watchedAt = DateTime.tryParse(j['watchedAt'] as String? ?? '');
    return HistoryEntry(
      videoId: j['videoId'] as String? ?? '',
      title: j['title'] as String? ?? '',
      channel: j['channel'] as String? ?? '',
      channelId: j['channelId'] as String? ?? '',
      thumbnail: j['thumbnail'] as String? ?? '',
      positionSeconds: (j['positionSeconds'] as num?)?.toInt() ?? 0,
      durationSeconds: (j['durationSeconds'] as num?)?.toInt() ?? 0,
      watchedAt: watchedAt,
      durationText: j['durationText'] as String? ?? '',
      whenText: watchedAt == null ? '' : _ago(watchedAt),
    );
  }

  static String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 60) return '${d.inMinutes.clamp(1, 59)} min ago';
    if (d.inHours < 24) return '${d.inHours} h ago';
    if (d.inDays < 7) return '${d.inDays} d ago';
    return '${(d.inDays / 7).floor()} w ago';
  }
}

/// One file pair on disk. Video-only + audio-only are stored side by side —
/// see docs/CONTENT_PIPELINE.md §6 for why nothing is muxed.
/// A video the user bookmarked from the watch page. Local-only, like
/// everything else here — "save" means "keep the reference", not "store the
/// bytes"; that is what a download is.
/// A named subset of subscriptions.
///
/// LibreTube lets you group channels and then read only that group's feed —
/// the feature people actually use it for is "a few channels I care about
/// today" versus "everything". Membership is many-to-many on purpose: a channel
/// can sit in "Tech" and in "Watch on the train".
class SubscriptionGroup {
  const SubscriptionGroup({
    required this.id,
    required this.name,
    this.channelIds = const [],
  });

  final String id;
  final String name;
  final List<String> channelIds;

  SubscriptionGroup copyWith({String? name, List<String>? channelIds}) =>
      SubscriptionGroup(
        id: id,
        name: name ?? this.name,
        channelIds: channelIds ?? this.channelIds,
      );

  bool contains(String channelId) => channelIds.contains(channelId);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'channelIds': channelIds,
      };

  static SubscriptionGroup fromJson(Map<String, dynamic> j) =>
      SubscriptionGroup(
        id: j['id'] as String? ?? '',
        name: j['name'] as String? ?? '',
        channelIds: ((j['channelIds'] as List?) ?? const [])
            .whereType<String>()
            .toList(),
      );
}

/// An entry in the playback queue.
///
/// Deliberately its own class rather than a reused [Video]: the queue is
/// persisted, so every field has to round-trip through JSON, and [Video] carries
/// presentation-only fields (hue pair, progress) that would either be recomputed
/// or would bloat the file.
class QueuedVideo {
  const QueuedVideo({
    required this.videoId,
    required this.title,
    required this.channel,
    this.channelId = '',
    this.thumbnail = '',
    this.durationText = '',
    this.isPlaying = false,
  });

  final String videoId;
  final String title;
  final String channel;
  final String channelId;
  final String thumbnail;
  final String durationText;

  /// True for the item the player is on, so a restart resumes the same place.
  final bool isPlaying;

  QueuedVideo copyWith({bool? isPlaying}) => QueuedVideo(
        videoId: videoId,
        title: title,
        channel: channel,
        channelId: channelId,
        thumbnail: thumbnail,
        durationText: durationText,
        isPlaying: isPlaying ?? this.isPlaying,
      );

  factory QueuedVideo.fromVideo(Video v) => QueuedVideo(
        videoId: v.id,
        title: v.title,
        channel: v.channel,
        channelId: v.channelId,
        thumbnail: v.thumbnail,
        durationText: v.duration,
      );

  /// Back to a card model, for the queue sheet and for pushing a watch page.
  Video toVideo() {
    final (h1, h2) = Video.huePair(videoId);
    return Video(
      id: videoId,
      title: title,
      channel: channel,
      views: '',
      when: '',
      duration: durationText,
      h1: h1,
      h2: h2,
      channelId: channelId,
      thumbnail: thumbnail,
    );
  }

  Map<String, dynamic> toJson() => {
        'videoId': videoId,
        'title': title,
        'channel': channel,
        'channelId': channelId,
        'thumbnail': thumbnail,
        'durationText': durationText,
      };

  static QueuedVideo fromJson(Map<String, dynamic> j) => QueuedVideo(
        videoId: j['videoId'] as String? ?? '',
        title: j['title'] as String? ?? '',
        channel: j['channel'] as String? ?? '',
        channelId: j['channelId'] as String? ?? '',
        thumbnail: j['thumbnail'] as String? ?? '',
        durationText: j['durationText'] as String? ?? '',
      );
}

class SavedVideo {
  const SavedVideo({
    required this.videoId,
    required this.title,
    required this.channel,
    required this.savedAt,
    this.thumbnail = '',
    this.durationText = '',
  });

  final String videoId;
  final String title;
  final String channel;
  final DateTime savedAt;
  final String thumbnail;
  final String durationText;

  Map<String, dynamic> toJson() => {
        'videoId': videoId,
        'title': title,
        'channel': channel,
        'savedAt': savedAt.toIso8601String(),
        'thumbnail': thumbnail,
        'durationText': durationText,
      };

  static SavedVideo fromJson(Map<String, dynamic> j) => SavedVideo(
        videoId: j['videoId'] as String? ?? '',
        title: j['title'] as String? ?? '',
        channel: j['channel'] as String? ?? '',
        savedAt: DateTime.tryParse(j['savedAt'] as String? ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
        thumbnail: j['thumbnail'] as String? ?? '',
        durationText: j['durationText'] as String? ?? '',
      );
}

/// One chapter marker, as it is stored beside a download.
///
/// A downloaded video is played with no network at all, so everything the watch
/// page would have fetched — chapter titles, sponsor ranges — has to be in the
/// library file. These are the persisted shapes; the player converts them back
/// to the `lt_core` types when it opens the file.
class StoredChapter {
  const StoredChapter({required this.title, required this.startSeconds});

  final String title;
  final int startSeconds;

  Map<String, dynamic> toJson() => {'t': title, 's': startSeconds};

  static StoredChapter fromJson(Map<String, dynamic> j) => StoredChapter(
        title: j['t'] as String? ?? '',
        startSeconds: (j['s'] as num?)?.toInt() ?? 0,
      );
}

/// One SponsorBlock range, stored with the download so skipping works offline.
class StoredSponsor {
  const StoredSponsor({
    required this.uuid,
    required this.category,
    required this.startSeconds,
    required this.endSeconds,
  });

  final String uuid;
  final String category;
  final double startSeconds;
  final double endSeconds;

  Map<String, dynamic> toJson() => {
        'u': uuid,
        'c': category,
        'a': startSeconds,
        'b': endSeconds,
      };

  static StoredSponsor fromJson(Map<String, dynamic> j) => StoredSponsor(
        uuid: j['u'] as String? ?? '',
        category: j['c'] as String? ?? 'sponsor',
        startSeconds: (j['a'] as num?)?.toDouble() ?? 0,
        endSeconds: (j['b'] as num?)?.toDouble() ?? 0,
      );
}

class DownloadEntry {
  const DownloadEntry({
    required this.videoId,
    required this.title,
    required this.channel,
    required this.videoPath,
    required this.audioPath,
    required this.container,
    this.state = 'queued',
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.thumbnail = '',
    this.thumbnailPath = '',
    this.durationSeconds = 0,
    this.chapters = const [],
    this.sponsors = const [],
    this.maxHeight = 0,
    this.audioQuality = '',
  });

  final String videoId;
  final String title;
  final String channel;
  final String videoPath;
  final String audioPath;
  final String container;

  /// queued | running | done | failed | cancelled
  final String state;
  final int receivedBytes;
  final int totalBytes;

  /// The remote thumbnail URL, kept so a re-download or a repaired entry can be
  /// re-shown before the local copy exists.
  final String thumbnail;

  /// The thumbnail on disk, next to the media. Empty until the image is saved.
  /// This is what the library renders, because a downloaded video is expected to
  /// be usable with the radio off.
  final String thumbnailPath;

  final int durationSeconds;

  /// Chapter markers and SponsorBlock ranges, captured when the download ran.
  final List<StoredChapter> chapters;
  final List<StoredSponsor> sponsors;

  /// The quality this item was actually asked for, in pixels. `0` follows the
  /// playback ceiling. Stored per item because a queue can hold a 360p podcast
  /// and a 1080p film at the same time, and a single global setting cannot say
  /// that.
  final int maxHeight;

  /// `low` | `normal` | `high` | `best`, or empty for the playback preference.
  final String audioQuality;

  double get progress => totalBytes <= 0 ? 0 : receivedBytes / totalBytes;
  bool get isDone => state == 'done';

  DownloadEntry copyWith({
    String? state,
    int? receivedBytes,
    int? totalBytes,
    String? audioPath,
    String? videoPath,
    String? thumbnailPath,
    List<StoredChapter>? chapters,
    List<StoredSponsor>? sponsors,
    int? durationSeconds,
  }) =>
      DownloadEntry(
        videoId: videoId,
        title: title,
        channel: channel,
        videoPath: videoPath ?? this.videoPath,
        audioPath: audioPath ?? this.audioPath,
        container: container,
        state: state ?? this.state,
        receivedBytes: receivedBytes ?? this.receivedBytes,
        totalBytes: totalBytes ?? this.totalBytes,
        thumbnail: thumbnail,
        thumbnailPath: thumbnailPath ?? this.thumbnailPath,
        durationSeconds: durationSeconds ?? this.durationSeconds,
        chapters: chapters ?? this.chapters,
        sponsors: sponsors ?? this.sponsors,
      );

  Map<String, dynamic> toJson() => {
        'videoId': videoId,
        'title': title,
        'channel': channel,
        'videoPath': videoPath,
        'audioPath': audioPath,
        'container': container,
        'state': state,
        'receivedBytes': receivedBytes,
        'totalBytes': totalBytes,
        'thumbnail': thumbnail,
        if (thumbnailPath.isNotEmpty) 'thumbnailPath': thumbnailPath,
        if (durationSeconds > 0) 'durationSeconds': durationSeconds,
        if (chapters.isNotEmpty)
          'chapters': chapters.map((c) => c.toJson()).toList(),
        if (sponsors.isNotEmpty)
          'sponsors': sponsors.map((s) => s.toJson()).toList(),
        if (maxHeight > 0) 'maxHeight': maxHeight,
        if (audioQuality.isNotEmpty) 'audioQuality': audioQuality,
      };

  static DownloadEntry fromJson(Map<String, dynamic> j) => DownloadEntry(
        videoId: j['videoId'] as String? ?? '',
        title: j['title'] as String? ?? '',
        channel: j['channel'] as String? ?? '',
        videoPath: j['videoPath'] as String? ?? '',
        audioPath: j['audioPath'] as String? ?? '',
        container: j['container'] as String? ?? 'mp4',
        state: j['state'] as String? ?? 'queued',
        receivedBytes: (j['receivedBytes'] as num?)?.toInt() ?? 0,
        totalBytes: (j['totalBytes'] as num?)?.toInt() ?? 0,
        thumbnail: j['thumbnail'] as String? ?? '',
        thumbnailPath: j['thumbnailPath'] as String? ?? '',
        durationSeconds: (j['durationSeconds'] as num?)?.toInt() ?? 0,
        chapters: ((j['chapters'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(StoredChapter.fromJson)
            .toList(),
        sponsors: ((j['sponsors'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(StoredSponsor.fromJson)
            .toList(),
        maxHeight: (j['maxHeight'] as num?)?.toInt() ?? 0,
        audioQuality: j['audioQuality'] as String? ?? '',
      );
}

/// Playback/quality preferences, persisted with the library.
class OrinSettings {
  const OrinSettings({
    this.maxVideoHeight = 1080,
    this.skipSponsor = true,
    this.sponsorSkipMode = 'auto',
    this.defaultCaptionLang = '',
    this.seekStepSeconds = 10,
    this.doubleTapSeek = true,
    this.holdToSpeedUp = true,
    this.dataSaver = false,
    this.resizeMode = 'fit',
    this.fullscreenOrientation = 'landscape',
    this.pauseOnBackground = true,
    this.autoplayCountdown = 5,
    this.keepWatchHistory = true,
    this.rememberPositions = true,
    this.audioQuality = 'normal',
    this.captionSize = 'normal',
    this.sponsorCategories = const [
      'sponsor',
      'selfpromo',
      'interaction',
      'intro',
      'outro',
    ],
    this.useDeArrow = false,
    this.showDislikes = true,
    this.downloadsWifiOnly = true,
    this.downloadDir = '',
    this.downloadVideoHeight = 0,
    this.downloadAudioQuality = '',
    this.audioOnly = false,
    this.codecPreference = 'auto',
    this.appIcon = 'default',
    this.feedHideWatched = false,
    this.feedHideShorts = false,
    this.feedHideLive = false,
    this.keepSearchHistory = true,
    this.repeatMode = 'off',
    this.themeMode = 'dark',
    this.accent = 'mono',
    this.stableVolume = true,
    this.ambientMode = false,
    this.playbackInFeeds = false,
    this.mobileDataLimit = true,
    this.miniLeft = -1,
    this.miniTop = -1,
    this.miniWidth = 0,
  });

  final int maxVideoHeight;
  final bool skipSponsor;

  /// `off` | `auto` | `manual` | `once` — see `data/sponsor_skip.dart`. The old
  /// [skipSponsor] bool stays as the master switch so a library written by an
  /// older build keeps working.
  final String sponsorSkipMode;
  final List<String> sponsorCategories;

  /// Caption defaults — see `data/captions.dart`. `''` means "don't pick one",
  /// which is what every build before this one did.
  final String defaultCaptionLang;
  final String captionSize;

  /// How far a double tap (or an arrow key) jumps. Clamped on read through
  /// [seekStepChoices]; anything outside the list falls back to 10 s.
  final int seekStepSeconds;

  /// Double tap on either side of the picture seeks. Off means a double tap is
  /// just two taps, which is what some people want on a trackpad.
  final bool doubleTapSeek;

  /// Hold still on the picture for 2x, release to go back — the gesture every
  /// short-video app taught people, also available on long videos here.
  final bool holdToSpeedUp;

  /// Caps video at 480p and audio at ~64 kbit/s — see `data/stream_policy.dart`.
  final bool dataSaver;

  /// `low` | `normal` | `high`, a bitrate ceiling for the audio track.
  final String audioQuality;

  /// `fit` | `zoom` | `stretch` — see `data/player_surface.dart`.
  final String resizeMode;

  /// `auto` | `landscape` | `portrait` — which way the phone turns in
  /// fullscreen.
  final String fullscreenOrientation;

  /// Pause when the app goes to the background. On by default: a video that
  /// keeps playing to nobody is a battery drain with sound.
  final bool pauseOnBackground;

  /// Seconds of "Up next in N" before autoplay starts. 0 turns the countdown
  /// off so the next video begins the moment this one ends.
  final int autoplayCountdown;

  /// Whether watching is written down at all. Off means nothing is recorded and
  /// the existing list is emptied — the same promise as [keepSearchHistory],
  /// because "we stopped recording" is not privacy if the old rows remain.
  final bool keepWatchHistory;

  /// Whether the position you stopped at is kept, so the next open resumes
  /// there. Only meaningful while [keepWatchHistory] is on.
  final bool rememberPositions;

  final bool useDeArrow;
  final bool showDislikes;
  final bool downloadsWifiOnly;

  /// Where downloads go. Empty means the OS Downloads folder — resolved by
  /// [DownloadLocations] at boot, not stored, so a user who never touched this
  /// follows their system when they move the folder.
  final String downloadDir;

  /// Video ceiling for a download, in pixels. `0` means "the playback ceiling"
  /// ([maxVideoHeight] with data-saver applied); any other value is the choice
  /// the user made in the download sheet — the video and the audio are separate
  /// decisions and this is the video one.
  final int downloadVideoHeight;

  /// Audio track preference for downloads: `low` | `normal` | `high` | `best`.
  /// Empty means "same as playback" ([audioQuality]).
  final String downloadAudioQuality;

  final bool audioOnly;

  /// `auto` | `h264` | `vp9` | `av1` — which video codec to prefer when a video
  /// offers several. `auto` is H.264 → VP9 → AV1 by height, the safest default;
  /// the others exist because a device that decodes AV1 in hardware should not
  /// be handed H.264, and one that stutters on VP9 should be able to say so.
  final String codecPreference;

  /// Launcher icon variant id (`default`, `mono`, `light`). Android only; kept
  /// in the library file so the choice survives even if the alias state is reset
  /// by a package update.
  final String appIcon;

  // Feed filters — see [FeedFilters]. Off by default: a feed that hides things
  // before the user asks is a feed that looks broken.
  final bool feedHideWatched;
  final bool feedHideShorts;
  final bool feedHideLive;

  /// Whether searches are remembered. Off means the list is neither written nor
  /// kept — the same promise LibreTube makes with "Search history".
  final bool keepSearchHistory;

  /// `off` | `one` | `all` — see `data/repeat.dart`.
  final String repeatMode;

  /// `light` | `dark` | `night` — see [OrinThemeMode].
  final String themeMode;

  /// One of the eight accent ids — see [OrinAccent].
  final String accent;

  /// Even out loud and quiet passages, the way every phone player does: a
  /// whisper should not need the volume at full and an explosion should not
  /// need it at two. On by default — it is what people expect — and off for
  /// anyone listening for the mix itself.
  final bool stableVolume;

  /// Tint the space around the picture with the video's colours while it plays
  /// in a window with room to spare. Off by default: it is decoration, and
  /// decoration that costs frames on a slow phone should be opt-in.
  final bool ambientMode;

  /// Play a muted preview of the hovered or focused card in the feeds. Off by
  /// default, because it downloads video nobody asked for.
  final bool playbackInFeeds;

  /// Cap quality when the connection is metered — see `data/quality_menu.dart`.
  /// On by default: the alternative is a surprise bill, and the person who
  /// wants full quality on mobile data can say so.
  final bool mobileDataLimit;

  /// Where the desktop mini player was left, and how wide it was.
  ///
  /// `-1, -1, 0` is the sentinel for "never placed", which is what a build
  /// before this one wrote by not writing anything — see
  /// `features/watch/mini_player_geometry.dart`, which is the only reader and
  /// the only thing that knows how to fall back to the default corner.
  final double miniLeft;
  final double miniTop;
  final double miniWidth;

  OrinSettings copyWith({
    int? maxVideoHeight,
    String? downloadDir,
    int? downloadVideoHeight,
    String? downloadAudioQuality,
    bool? skipSponsor,
    String? sponsorSkipMode,
    String? defaultCaptionLang,
    String? captionSize,
    int? seekStepSeconds,
    bool? doubleTapSeek,
    bool? holdToSpeedUp,
    bool? dataSaver,
    String? audioQuality,
    String? resizeMode,
    String? fullscreenOrientation,
    bool? pauseOnBackground,
    int? autoplayCountdown,
    bool? keepWatchHistory,
    bool? rememberPositions,
    List<String>? sponsorCategories,
    bool? useDeArrow,
    bool? showDislikes,
    bool? downloadsWifiOnly,
    bool? audioOnly,
    String? codecPreference,
    String? appIcon,
    bool? feedHideWatched,
    bool? feedHideShorts,
    bool? feedHideLive,
    bool? keepSearchHistory,
    String? repeatMode,
    String? themeMode,
    String? accent,
    bool? stableVolume,
    bool? ambientMode,
    bool? playbackInFeeds,
    bool? mobileDataLimit,
    double? miniLeft,
    double? miniTop,
    double? miniWidth,
  }) =>
      OrinSettings(
        maxVideoHeight: maxVideoHeight ?? this.maxVideoHeight,
        skipSponsor: skipSponsor ?? this.skipSponsor,
        sponsorSkipMode: sponsorSkipMode ?? this.sponsorSkipMode,
        defaultCaptionLang: defaultCaptionLang ?? this.defaultCaptionLang,
        captionSize: captionSize ?? this.captionSize,
        seekStepSeconds: seekStepSeconds ?? this.seekStepSeconds,
        doubleTapSeek: doubleTapSeek ?? this.doubleTapSeek,
        holdToSpeedUp: holdToSpeedUp ?? this.holdToSpeedUp,
        dataSaver: dataSaver ?? this.dataSaver,
        audioQuality: audioQuality ?? this.audioQuality,
        resizeMode: resizeMode ?? this.resizeMode,
        fullscreenOrientation:
            fullscreenOrientation ?? this.fullscreenOrientation,
        pauseOnBackground: pauseOnBackground ?? this.pauseOnBackground,
        autoplayCountdown: autoplayCountdown ?? this.autoplayCountdown,
        keepWatchHistory: keepWatchHistory ?? this.keepWatchHistory,
        rememberPositions: rememberPositions ?? this.rememberPositions,
        sponsorCategories: sponsorCategories ?? this.sponsorCategories,
        useDeArrow: useDeArrow ?? this.useDeArrow,
        showDislikes: showDislikes ?? this.showDislikes,
        downloadsWifiOnly: downloadsWifiOnly ?? this.downloadsWifiOnly,
        downloadDir: downloadDir ?? this.downloadDir,
        downloadVideoHeight: downloadVideoHeight ?? this.downloadVideoHeight,
        downloadAudioQuality: downloadAudioQuality ?? this.downloadAudioQuality,
        audioOnly: audioOnly ?? this.audioOnly,
        codecPreference: codecPreference ?? this.codecPreference,
        appIcon: appIcon ?? this.appIcon,
        feedHideWatched: feedHideWatched ?? this.feedHideWatched,
        feedHideShorts: feedHideShorts ?? this.feedHideShorts,
        feedHideLive: feedHideLive ?? this.feedHideLive,
        keepSearchHistory: keepSearchHistory ?? this.keepSearchHistory,
        repeatMode: repeatMode ?? this.repeatMode,
        themeMode: themeMode ?? this.themeMode,
        accent: accent ?? this.accent,
        stableVolume: stableVolume ?? this.stableVolume,
        ambientMode: ambientMode ?? this.ambientMode,
        playbackInFeeds: playbackInFeeds ?? this.playbackInFeeds,
        mobileDataLimit: mobileDataLimit ?? this.mobileDataLimit,
        miniLeft: miniLeft ?? this.miniLeft,
        miniTop: miniTop ?? this.miniTop,
        miniWidth: miniWidth ?? this.miniWidth,
      );

  Map<String, dynamic> toJson() => {
        'maxVideoHeight': maxVideoHeight,
        'skipSponsor': skipSponsor,
        'sponsorSkipMode': sponsorSkipMode,
        'defaultCaptionLang': defaultCaptionLang,
        'captionSize': captionSize,
        'seekStepSeconds': seekStepSeconds,
        'doubleTapSeek': doubleTapSeek,
        'holdToSpeedUp': holdToSpeedUp,
        'dataSaver': dataSaver,
        'audioQuality': audioQuality,
        'resizeMode': resizeMode,
        'fullscreenOrientation': fullscreenOrientation,
        'pauseOnBackground': pauseOnBackground,
        'autoplayCountdown': autoplayCountdown,
        'keepWatchHistory': keepWatchHistory,
        'rememberPositions': rememberPositions,
        'sponsorCategories': sponsorCategories,
        'useDeArrow': useDeArrow,
        'showDislikes': showDislikes,
        'downloadsWifiOnly': downloadsWifiOnly,
        'downloadDir': downloadDir,
        'downloadVideoHeight': downloadVideoHeight,
        'downloadAudioQuality': downloadAudioQuality,
        'audioOnly': audioOnly,
        'codecPreference': codecPreference,
        'appIcon': appIcon,
        'feedHideWatched': feedHideWatched,
        'feedHideShorts': feedHideShorts,
        'feedHideLive': feedHideLive,
        'keepSearchHistory': keepSearchHistory,
        'repeatMode': repeatMode,
        'themeMode': themeMode,
        'accent': accent,
        'stableVolume': stableVolume,
        'ambientMode': ambientMode,
        'playbackInFeeds': playbackInFeeds,
        'mobileDataLimit': mobileDataLimit,
        'miniLeft': miniLeft,
        'miniTop': miniTop,
        'miniWidth': miniWidth,
      };

  static OrinSettings fromJson(Map<String, dynamic> j) => OrinSettings(
        maxVideoHeight: (j['maxVideoHeight'] as num?)?.toInt() ?? 1080,
        skipSponsor: j['skipSponsor'] as bool? ?? true,
        sponsorSkipMode: j['sponsorSkipMode'] as String? ?? 'auto',
        defaultCaptionLang: j['defaultCaptionLang'] as String? ?? '',
        captionSize: j['captionSize'] as String? ?? 'normal',
        seekStepSeconds: j['seekStepSeconds'] as int? ?? 10,
        doubleTapSeek: j['doubleTapSeek'] as bool? ?? true,
        holdToSpeedUp: j['holdToSpeedUp'] as bool? ?? true,
        dataSaver: j['dataSaver'] as bool? ?? false,
        audioQuality: j['audioQuality'] as String? ?? 'normal',
        resizeMode: j['resizeMode'] as String? ?? 'fit',
        fullscreenOrientation:
            j['fullscreenOrientation'] as String? ?? 'landscape',
        pauseOnBackground: j['pauseOnBackground'] as bool? ?? true,
        autoplayCountdown: j['autoplayCountdown'] as int? ?? 5,
        keepWatchHistory: j['keepWatchHistory'] as bool? ?? true,
        rememberPositions: j['rememberPositions'] as bool? ?? true,
        sponsorCategories:
            (j['sponsorCategories'] as List?)?.whereType<String>().toList() ??
                const ['sponsor', 'selfpromo', 'interaction', 'intro', 'outro'],
        useDeArrow: j['useDeArrow'] as bool? ?? false,
        showDislikes: j['showDislikes'] as bool? ?? true,
        downloadsWifiOnly: j['downloadsWifiOnly'] as bool? ?? true,
        downloadDir: j['downloadDir'] as String? ?? '',
        downloadVideoHeight: (j['downloadVideoHeight'] as num?)?.toInt() ?? 0,
        downloadAudioQuality: j['downloadAudioQuality'] as String? ?? '',
        audioOnly: j['audioOnly'] as bool? ?? false,
        codecPreference: j['codecPreference'] as String? ?? 'auto',
        appIcon: j['appIcon'] as String? ?? 'default',
        feedHideWatched: j['feedHideWatched'] as bool? ?? false,
        feedHideShorts: j['feedHideShorts'] as bool? ?? false,
        feedHideLive: j['feedHideLive'] as bool? ?? false,
        keepSearchHistory: j['keepSearchHistory'] as bool? ?? true,
        repeatMode: j['repeatMode'] as String? ?? 'off',
        themeMode: j['themeMode'] as String? ?? 'dark',
        accent: j['accent'] as String? ?? 'aurora',
        stableVolume: j['stableVolume'] as bool? ?? true,
        ambientMode: j['ambientMode'] as bool? ?? false,
        playbackInFeeds: j['playbackInFeeds'] as bool? ?? false,
        mobileDataLimit: j['mobileDataLimit'] as bool? ?? true,
        miniLeft: (j['miniLeft'] as num?)?.toDouble() ?? -1,
        miniTop: (j['miniTop'] as num?)?.toDouble() ?? -1,
        miniWidth: (j['miniWidth'] as num?)?.toDouble() ?? 0,
      );
}

/// Colour for a SponsorBlock category, in the Orin palette.
Color sponsorColor(String category) => switch (category) {
      'sponsor' => const Color(0xFF37E0C8),
      'selfpromo' => const Color(0xFF4F9CFF),
      'interaction' => const Color(0xFFA97BFF),
      'intro' => const Color(0xFF7DF3D9),
      'outro' => const Color(0xFFB08CFF),
      'preview' => const Color(0xFFFFCF6B),
      'music_offtopic' => const Color(0xFF9BE36B),
      'filler' => OrinColor.ink3,
      _ => OrinColor.ink3,
    };
