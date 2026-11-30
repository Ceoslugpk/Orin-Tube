import 'dart:async';

import 'package:flutter/foundation.dart';

import 'library.dart';
import 'models.dart';

/// The playback queue: what plays after this video.
///
/// LibreTube keeps a real queue — you add things to it, drag them around, and
/// the player rolls into it when a video ends. Orin used to do the LibreTube
/// thing only halfway: `_onCompleted` jumped to the first *related* video, which
/// means the app was deciding what you watch next from a recommendation list.
/// This is the queue that replaces that guess.
///
/// Kept separate from [Library] because it changes dozens of times a minute
/// while dragging; the library is persisted, the queue is *also* persisted but
/// through a debounced write.
class PlaybackQueue extends ChangeNotifier {
  PlaybackQueue._();

  static final PlaybackQueue instance = PlaybackQueue._();

  final List<QueuedVideo> _items = [];
  String? _currentId;

  Library? _library;
  Timer? _saveTimer;

  List<QueuedVideo> get items => List.unmodifiable(_items);
  bool get isEmpty => _items.isEmpty;
  int get length => _items.length;
  String? get currentId => _currentId;

  /// Index of the playing item, or -1 when the playing video is not from the
  /// queue (you tapped a recommendation, the queue is still waiting).
  int get currentIndex {
    final id = _currentId;
    if (id == null) return -1;
    return _items.indexWhere((v) => v.videoId == id);
  }

  QueuedVideo? get current {
    final i = currentIndex;
    return i < 0 ? null : _items[i];
  }

  /// The head of the queue — what [RepeatMode.all] restarts from.
  QueuedVideo? get first => _items.isEmpty ? null : _items.first;

  /// The item after the playing one, or the head of the queue when nothing from
  /// the queue is playing.
  QueuedVideo? get next {
    if (_items.isEmpty) return null;
    final i = currentIndex;
    if (i < 0) return _items.first;
    return i + 1 < _items.length ? _items[i + 1] : null;
  }

  QueuedVideo? get previous {
    final i = currentIndex;
    if (i <= 0) return null;
    return _items[i - 1];
  }

  bool contains(String videoId) => _items.any((v) => v.videoId == videoId);

  /// Attach to the library so the queue survives a restart. Called once during
  /// boot, after the library has loaded.
  void attach(Library library) {
    _library = library;
    _items
      ..clear()
      ..addAll(library.queue);
    // The pointer is stored explicitly; the per-item flag is the fallback for a
    // file written before the pointer existed.
    _currentId = library.queueCurrentId ??
        _items.where((v) => v.isPlaying).firstOrNull?.videoId;
    notifyListeners();
  }

  // ────────────────────────────────────────────────────────────── mutations ──

  /// Append. Adding something already in the queue moves it to the end rather
  /// than duplicating it: a queue with the same video twice is always a mistake.
  void add(QueuedVideo video) {
    if (video.videoId.isEmpty) return;
    _items.removeWhere((v) => v.videoId == video.videoId);
    _items.add(video);
    _touch();
  }

  void addAll(Iterable<QueuedVideo> videos) {
    var changed = false;
    for (final v in videos) {
      if (v.videoId.isEmpty) continue;
      _items.removeWhere((x) => x.videoId == v.videoId);
      _items.add(v);
      changed = true;
    }
    if (changed) _touch();
  }

  /// Insert directly after the playing item — "play next".
  void playNext(QueuedVideo video) {
    if (video.videoId.isEmpty) return;
    _items.removeWhere((v) => v.videoId == video.videoId);
    final i = currentIndex;
    _items.insert(i < 0 ? 0 : i + 1, video);
    _touch();
  }

  void remove(String videoId) {
    final before = _items.length;
    _items.removeWhere((v) => v.videoId == videoId);
    if (_items.length == before) return;
    if (_currentId == videoId) _currentId = null;
    _touch();
  }

  /// ReorderableListView's contract: [newIndex] is the target slot *before* the
  /// item is removed, so anything moving down shifts by one.
  void move(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _items.length) return;
    var target = newIndex;
    if (target > oldIndex) target -= 1;
    if (target < 0) target = 0;
    if (target >= _items.length) target = _items.length - 1;
    if (target == oldIndex) return;
    final item = _items.removeAt(oldIndex);
    _items.insert(target, item);
    _touch();
  }

  void clear() {
    if (_items.isEmpty) return;
    _items.clear();
    _currentId = null;
    _touch();
  }

  /// Called by the player when a video starts. A video that is in the queue
  /// becomes the current item; one that is not leaves `currentIndex` at -1.
  void setCurrent(String videoId) {
    if (_currentId == videoId) return;
    _currentId = videoId;
    for (var i = 0; i < _items.length; i++) {
      final shouldPlay = _items[i].videoId == videoId;
      if (_items[i].isPlaying != shouldPlay) {
        _items[i] = _items[i].copyWith(isPlaying: shouldPlay);
      }
    }
    notifyListeners();
    _scheduleSave();
  }

  /// Marks the current item as played so a restart does not resume mid-queue in
  /// the wrong place.
  void markPlayed(String videoId) {
    final i = _items.indexWhere((v) => v.videoId == videoId);
    if (i < 0) return;
    _items[i] = _items[i].copyWith(isPlaying: false);
    _touch();
  }

  // ────────────────────────────────────────────────────────────── internals ──

  void _touch() {
    notifyListeners();
    _scheduleSave();
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 400), () {
      _library?.replaceQueue(
        List<QueuedVideo>.unmodifiable(_items),
        currentId: _currentId,
      );
    });
  }

  @visibleForTesting
  Future<void> flush() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    await _library?.replaceQueue(
      List<QueuedVideo>.unmodifiable(_items),
      currentId: _currentId,
    );
  }

  @visibleForTesting
  void reset() {
    _saveTimer?.cancel();
    _saveTimer = null;
    _items.clear();
    _currentId = null;
    _library = null;
  }
}

/// The "add to queue" action every list row shares: append when the queue is
/// empty or idle, otherwise insert right after what is playing ("play next"),
/// which is what the same button does upstream. Returns true when the item is
/// queued as play-next rather than appended, so the caller can word its toast.
bool queueVideo(Video video) {
  final queue = PlaybackQueue.instance;
  final item = QueuedVideo.fromVideo(video);
  final playNext = queue.currentId != null && !queue.isEmpty;
  if (playNext) {
    queue.playNext(item);
  } else {
    queue.add(item);
  }
  return playNext;
}
