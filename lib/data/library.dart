import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'channel_logos.dart';
import 'models.dart';

/// The local library: subscriptions, watch history, download queue, settings.
///
/// There is no account and no server, so this file *is* the user's data. It is
/// one JSON document, written atomically (tmp + rename) so a crash mid-write
/// cannot leave a truncated library behind.
class Library extends ChangeNotifier {
  Library(this._file);

  final File _file;

  List<Subscription> _subscriptions = [];
  List<HistoryEntry> _history = [];
  List<DownloadEntry> _downloads = [];
  List<SavedVideo> _saved = [];
  List<SubscriptionGroup> _groups = [];
  List<String> _searchHistory = [];
  List<QueuedVideo> _queue = [];
  String? _queueCurrentId;
  Map<String, String> _logos = {};

  /// Which uploads have already been announced, per channel.
  ///
  /// Persisted, because a ledger that resets at every launch can never tell you
  /// about an upload that happened while the app was closed — it would only ever
  /// see "new" videos appear during a session.
  Map<String, List<String>> _alertSeen = {};

  /// Thumbs, kept locally: `1` up, `-1` down, absent means no opinion.
  ///
  /// There is no account to send a like to, so the honest version of that button
  /// is a *local* verdict: it is remembered, it shows on the pill, and it makes
  /// "liked" a fact about this device rather than a lie about YouTube.
  final Map<String, int> _ratings = {};
  OrinSettings _settings = const OrinSettings();

  bool _loaded = false;
  Timer? _saveTimer;

  List<Subscription> get subscriptions => List.unmodifiable(_subscriptions);

  /// Subscription groups, newest first.
  List<SubscriptionGroup> get groups => List.unmodifiable(_groups);

  /// Recent search queries, newest first, at most [searchHistoryLimit].
  List<String> get searchHistory => List.unmodifiable(_searchHistory);

  static const searchHistoryLimit = 30;

  /// Records [query] unless the user turned search history off.
  ///
  /// Repeating a query moves it to the front instead of duplicating it: the list
  /// is "what I keep looking for", not a log.
  void recordSearch(String query) {
    final q = query.trim();
    if (q.isEmpty || !_settings.keepSearchHistory) return;
    _searchHistory = [
      q,
      ..._searchHistory.where((e) => e.toLowerCase() != q.toLowerCase()),
    ].take(searchHistoryLimit).toList();
    _scheduleSave();
    notifyListeners();
  }

  void removeSearch(String query) {
    _searchHistory = _searchHistory.where((e) => e != query).toList();
    _scheduleSave();
    notifyListeners();
  }

  void clearSearchHistory() {
    _searchHistory = [];
    _scheduleSave();
    notifyListeners();
  }

  List<Subscription> get ungroupedSubscriptions {
    final grouped = {for (final g in _groups) ...g.channelIds};
    return _subscriptions.where((s) => !grouped.contains(s.channelId)).toList();
  }

  List<HistoryEntry> get history => List.unmodifiable(_history);
  List<DownloadEntry> get downloads => List.unmodifiable(_downloads);
  List<SavedVideo> get saved => List.unmodifiable(_saved);

  /// The playback queue, persisted so a restart does not lose it. Written by
  /// [PlaybackQueue], not edited here.
  List<QueuedVideo> get queue => List.unmodifiable(_queue);
  String? get queueCurrentId => _queueCurrentId;
  OrinSettings get settings => _settings;
  bool get isLoaded => _loaded;

  List<HistoryEntry> get resumable =>
      _history.where((h) => h.fraction > 0.02 && !h.isFinished).toList();

  bool isSubscribed(String channelId) =>
      _subscriptions.any((s) => s.channelId == channelId);

  // ─────────────────────────────────────────────────────────────── load/save ──

  Future<void> load() async {
    try {
      if (await _file.exists()) {
        final raw = jsonDecode(await _file.readAsString());
        if (raw is Map<String, dynamic>) {
          _subscriptions = ((raw['subscriptions'] as List?) ?? const [])
              .whereType<Map<String, dynamic>>()
              .map((m) => Subscription.fromJson(m.cast<String, dynamic>()))
              .where((s) => s.channelId.isNotEmpty)
              .toList();
          _history = ((raw['history'] as List?) ?? const [])
              .whereType<Map<String, dynamic>>()
              .map((m) => HistoryEntry.fromJson(m.cast<String, dynamic>()))
              .where((h) => h.videoId.isNotEmpty)
              .toList();
          _downloads = ((raw['downloads'] as List?) ?? const [])
              .whereType<Map<String, dynamic>>()
              .map((m) => DownloadEntry.fromJson(m.cast<String, dynamic>()))
              .toList();
          _saved = ((raw['saved'] as List?) ?? const [])
              .whereType<Map<String, dynamic>>()
              .map((m) => SavedVideo.fromJson(m.cast<String, dynamic>()))
              .where((v) => v.videoId.isNotEmpty)
              .toList();
          _groups = ((raw['groups'] as List?) ?? const [])
              .whereType<Map<String, dynamic>>()
              .map((m) => SubscriptionGroup.fromJson(m.cast<String, dynamic>()))
              .where((g) => g.id.isNotEmpty && g.name.isNotEmpty)
              .toList();
          _queue = ((raw['queue'] as List?) ?? const [])
              .whereType<Map<String, dynamic>>()
              .map((m) => QueuedVideo.fromJson(m.cast<String, dynamic>()))
              .where((v) => v.videoId.isNotEmpty)
              .toList();
          _searchHistory = ((raw['searches'] as List?) ?? const [])
              .whereType<String>()
              .where((q) => q.trim().isNotEmpty)
              .take(searchHistoryLimit)
              .toList();
          _queueCurrentId = raw['queueCurrent'] as String?;
          final ratings = raw['ratings'];
          if (ratings is Map) {
            ratings.forEach((k, v) {
              final score = v is num ? v.toInt() : int.tryParse('$v');
              if (score == 1 || score == -1) _ratings['$k'] = score!;
            });
          }
          final seen = raw['alertSeen'];
          if (seen is Map) {
            _alertSeen = {
              for (final e in seen.entries)
                '${e.key}': (e.value as List?)?.whereType<String>().toList() ??
                    <String>[],
            };
          }
          final logos = raw['logos'];
          if (logos is Map) {
            _logos = logos.map((k, v) => MapEntry('$k', '$v'));
            ChannelLogos.load(_logos.cast<String, dynamic>());
          }
          final s = raw['settings'];
          if (s is Map) {
            _settings = OrinSettings.fromJson(s.cast<String, dynamic>());
          }
        }
      }
    } catch (e) {
      // A corrupt library must never stop the app from booting; start clean and
      // keep the bad file around for the user to inspect.
      debugPrint('library: failed to load (${e.runtimeType})');
      try {
        await _file.copy('${_file.path}.corrupt');
      } catch (_) {}
    }
    _loaded = true;
    notifyListeners();
  }

  /// The local verdict on [videoId]: `1`, `-1`, or `null`.
  int? ratingOf(String videoId) => _ratings[videoId];

  /// Sets (or, when [score] equals the current verdict, clears) the local
  /// verdict. Returns the new state so the caller can describe it.
  int? setRating(String videoId, int score) {
    final current = _ratings[videoId];
    if (current == score) {
      _ratings.remove(videoId);
    } else {
      _ratings[videoId] = score;
    }
    _scheduleSave();
    notifyListeners();
    return _ratings[videoId];
  }

  /// What the new-upload checker has already announced.
  Map<String, List<String>> get alertSeen => _alertSeen;

  void setAlertSeen(Map<String, List<String>> seen) {
    _alertSeen = seen;
    _scheduleSave();
  }

  /// Persist the remembered channel logos. Debounced like every other write,
  /// because a page of 20 results would otherwise mean 20 file writes.
  Future<void> saveLogos() async {
    _scheduleSave();
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 400), save);
  }

  Future<void> save() async {
    try {
      await _file.parent.create(recursive: true);
      final tmp = File('${_file.path}.tmp');
      await tmp.writeAsString(
        jsonEncode({
          'version': 1,
          'subscriptions': _subscriptions.map((e) => e.toJson()).toList(),
          'history': _history.map((e) => e.toJson()).toList(),
          'downloads': _downloads.map((e) => e.toJson()).toList(),
          'saved': _saved.map((e) => e.toJson()).toList(),
          'groups': _groups.map((e) => e.toJson()).toList(),
          'searches': _searchHistory,
          'queue': _queue.map((e) => e.toJson()).toList(),
          'queueCurrent': _queueCurrentId,
          'ratings': _ratings,
          // Remembered channel logos. Cheap, bounded, and the reason a
          // subscription-feed row can show a real logo it was never sent.
          'logos': ChannelLogos.toJson,
          'alertSeen': _alertSeen,
          'settings': _settings.toJson(),
        }),
        flush: true,
      );
      await tmp.rename(_file.path);
    } catch (e) {
      debugPrint('library: save failed ($e)');
    }
  }

  /// Replaces the stored queue. Called by [PlaybackQueue] on a debounce, so it
  /// stays cheap: no notifyListeners here, because the queue is its own
  /// ChangeNotifier and a queue write must not repaint the library page.
  Future<void> replaceQueue(
    List<QueuedVideo> items, {
    String? currentId,
  }) async {
    _queue = List.of(items);
    _queueCurrentId = currentId;
    _saveTimer?.cancel();
    await save();
  }

  // ─────────────────────────────────────────────────────────── subscriptions ──

  void subscribe(Subscription s) {
    if (s.channelId.isEmpty || isSubscribed(s.channelId)) return;
    _subscriptions = [
      Subscription(
        channelId: s.channelId,
        name: s.name,
        avatar: s.avatar,
        subscribedAt: DateTime.now(),
      ),
      ..._subscriptions,
    ];
    _scheduleSave();
    notifyListeners();
  }

  /// Turns new-upload alerts on or off for one channel.
  ///
  /// Per channel because a single feed that posts four times a day is the reason
  /// people turn notifications off altogether, and losing the other ninety is
  /// the wrong answer to that.
  void setChannelAlerts(String channelId, bool on) {
    if (!isSubscribed(channelId)) return;
    _subscriptions = [
      for (final s in _subscriptions)
        s.channelId == channelId ? s.copyWith(alerts: on) : s,
    ];
    _scheduleSave();
    notifyListeners();
  }

  /// The channel's subscription, if there is one.
  Subscription? subscriptionFor(String channelId) =>
      _subscriptions.where((s) => s.channelId == channelId).firstOrNull;

  void unsubscribe(String channelId) {
    _subscriptions =
        _subscriptions.where((s) => s.channelId != channelId).toList();
    // A group that still lists a channel you unsubscribed from would show an
    // empty feed forever, so membership follows the subscription.
    _groups = [
      for (final g in _groups)
        g.contains(channelId)
            ? g.copyWith(
                channelIds:
                    g.channelIds.where((id) => id != channelId).toList(),
              )
            : g,
    ];
    _scheduleSave();
    notifyListeners();
  }

  // ───────────────────────────────────────────────────────── subscription groups ──

  /// Creates a group and returns it. Names are trimmed and blank names are
  /// rejected — a group you cannot identify later is not a group.
  SubscriptionGroup? createGroup(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;
    if (_groups.any((g) => g.name.toLowerCase() == trimmed.toLowerCase())) {
      return null;
    }
    final group = SubscriptionGroup(
      id: 'g${DateTime.now().microsecondsSinceEpoch}',
      name: trimmed,
    );
    _groups = [..._groups, group];
    _scheduleSave();
    notifyListeners();
    return group;
  }

  void renameGroup(String id, String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    _groups = [
      for (final g in _groups) g.id == id ? g.copyWith(name: trimmed) : g,
    ];
    _scheduleSave();
    notifyListeners();
  }

  void deleteGroup(String id) {
    _groups = _groups.where((g) => g.id != id).toList();
    _scheduleSave();
    notifyListeners();
  }

  /// Adds or removes one channel from one group. The channel stays subscribed
  /// either way; membership is only a view.
  void toggleChannelInGroup(String groupId, String channelId) {
    _groups = [
      for (final g in _groups)
        if (g.id == groupId)
          g.copyWith(
            channelIds: g.contains(channelId)
                ? g.channelIds.where((id) => id != channelId).toList()
                : [...g.channelIds, channelId],
          )
        else
          g,
    ];
    _scheduleSave();
    notifyListeners();
  }

  /// The groups a channel belongs to, for showing membership at a glance.
  List<SubscriptionGroup> groupsFor(String channelId) =>
      _groups.where((g) => g.contains(channelId)).toList();

  void toggleSubscription(Subscription s) =>
      isSubscribed(s.channelId) ? unsubscribe(s.channelId) : subscribe(s);

  // ─────────────────────────────────────────────────────────────── history ──

  void recordWatch(HistoryEntry entry, {int? positionSeconds}) {
    // History is opt-out and the opt-out means "don't write this down": when it
    // is on, the position is kept only if the user also wants to resume.
    if (!_settings.keepWatchHistory) return;
    final entryPosition = _settings.rememberPositions
        ? (positionSeconds ?? entry.positionSeconds)
        : 0;
    final updated = entry.copyWith(positionSeconds: entryPosition);
    _history = [
      updated,
      ..._history.where((h) => h.videoId != entry.videoId),
    ];
    if (_history.length > 500) _history = _history.sublist(0, 500);
    _scheduleSave();
    notifyListeners();
  }

  void removeFromHistory(String videoId) {
    _history = _history.where((h) => h.videoId != videoId).toList();
    _scheduleSave();
    notifyListeners();
  }

  void clearHistory() {
    _history = [];
    _scheduleSave();
    notifyListeners();
  }

  // ────────────────────────────────────────────────────────────── downloads ──

  void upsertDownload(DownloadEntry entry) {
    final i = _downloads.indexWhere((d) => d.videoId == entry.videoId);
    if (i < 0) {
      _downloads = [entry, ..._downloads];
    } else {
      final next = [..._downloads];
      next[i] = entry;
      _downloads = next;
    }
    _scheduleSave();
    notifyListeners();
  }

  void removeDownload(String videoId) {
    _downloads = _downloads.where((d) => d.videoId != videoId).toList();
    _scheduleSave();
    notifyListeners();
  }

  // ────────────────────────────────────────────────────────────── backup ──

  /// Applies a decoded backup document. Merge keeps the existing entry when a
  /// video/channel appears twice (the backup cannot silently downgrade a watch
  /// position), replace takes the document as the whole truth.
  Future<void> restoreFromJson(String raw, {bool replace = false}) async {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('backup is not an object');
    }

    List<T> parse<T>(String key, T Function(Map<String, dynamic>) from) =>
        ((decoded[key] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map((m) => from(m.cast<String, dynamic>()))
            .toList();

    final subs = parse('subscriptions', Subscription.fromJson)
        .where((s) => s.channelId.isNotEmpty)
        .toList();
    final history = parse('history', HistoryEntry.fromJson)
        .where((h) => h.videoId.isNotEmpty)
        .toList();
    final saved = parse('saved', SavedVideo.fromJson)
        .where((v) => v.videoId.isNotEmpty)
        .toList();
    final downloads = parse('downloads', DownloadEntry.fromJson)
        .where((d) => d.videoId.isNotEmpty)
        .toList();

    if (replace) {
      _subscriptions = subs;
      _history = history;
      _saved = saved;
      _downloads = downloads;
      final settings = decoded['settings'];
      if (settings is Map) {
        _settings = OrinSettings.fromJson(settings.cast<String, dynamic>());
      }
    } else {
      final knownSubs = {for (final s in _subscriptions) s.channelId};
      _subscriptions = [
        ..._subscriptions,
        ...subs.where((s) => !knownSubs.contains(s.channelId)),
      ];

      // Newest wins for a shared video id.
      final byVideo = {for (final h in history) h.videoId: h};
      final merged = [..._history];
      for (final h in history) {
        final i = merged.indexWhere((e) => e.videoId == h.videoId);
        if (i < 0) {
          merged.add(byVideo[h.videoId]!);
        } else {
          final incoming = h.watchedAt;
          final existing = merged[i].watchedAt;
          if (incoming != null &&
              (existing == null || incoming.isAfter(existing))) {
            merged[i] = h;
          }
        }
      }
      merged.sort(
        (a, b) => (b.watchedAt ?? DateTime(0)).compareTo(
          a.watchedAt ?? DateTime(0),
        ),
      );
      _history = merged;

      final knownSaved = {for (final v in _saved) v.videoId};
      _saved = [
        ..._saved,
        ...saved.where((v) => !knownSaved.contains(v.videoId)),
      ];
      // Downloads point at absolute paths, so they are only merged as records;
      // a file that does not exist here simply shows as "missing".
      final knownDownloads = {for (final d in _downloads) d.videoId};
      _downloads = [
        ..._downloads,
        ...downloads.where((d) => !knownDownloads.contains(d.videoId)),
      ];
    }

    await save();
    notifyListeners();
  }

  // ─────────────────────────────────────────────────────────────────── saved ──

  bool isSaved(String videoId) => _saved.any((v) => v.videoId == videoId);

  /// Bookmark toggle. Newest first, so the list reads like a queue.
  void toggleSaved(SavedVideo video) {
    if (video.videoId.isEmpty) return;
    if (isSaved(video.videoId)) {
      _saved.removeWhere((v) => v.videoId == video.videoId);
    } else {
      _saved = [video, ..._saved];
    }
    _scheduleSave();
    notifyListeners();
  }

  void removeSaved(String videoId) {
    _saved.removeWhere((v) => v.videoId == videoId);
    _scheduleSave();
    notifyListeners();
  }

  // ─────────────────────────────────────────────────────────────── settings ──

  void updateSettings(OrinSettings s) {
    final wasKeeping = _settings.keepWatchHistory;
    _settings = s;
    // Turning history off empties it in the same write. Keeping the rows would
    // make the switch a lie: the file on disk is what another app would read.
    if (wasKeeping && !s.keepWatchHistory) _history = [];
    _scheduleSave();
    notifyListeners();
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    super.dispose();
  }
}
