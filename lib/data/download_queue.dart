import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:lt_core/lt_core.dart' as core;

import 'library.dart';
import 'models.dart';
import 'network_guard.dart';
import 'stream_policy.dart';
import 'orin_api.dart';

/// Moves the bytes for one item: pick a video at [maxHeight] and an audio track
/// at [audioQuality], write both, report progress, and stop when [isCancelled]
/// turns true.
typedef DownloadFetch = Future<(File, File)> Function(
  core.StreamInfo info,
  int maxHeight,
  void Function(int received, int total) onProgress,
  bool Function() isCancelled, {
  String audioQuality,
});

/// The download queue.
///
/// One transfer at a time, on purpose: two DASH downloads in parallel on a phone
/// radio make both slower, and a queue that finishes in order is easier to reason
/// about than a scheduler. Every state change is written straight into the
/// library, so killing the app mid-queue leaves an honest record (a `running`
/// entry with a byte count) rather than a lying one.
///
/// The queue is a plain object with injectable seams — [resolve] turns an id into
/// stream info, [fetch] moves the bytes — which is what makes it testable without
/// a network.
class DownloadQueue extends ChangeNotifier {
  DownloadQueue({
    required this.library,
    required Future<core.StreamInfo> Function(String videoId) resolve,
    required DownloadFetch fetch,
    NetworkGuard? guard,
    Future<File?> Function(String videoId, String url)? fetchThumb,
    Future<List<core.SponsorSegment>> Function(String videoId)? fetchSponsors,
  })  : _resolve = resolve,
        _fetch = fetch,
        _fetchThumb = fetchThumb,
        _fetchSponsors = fetchSponsors,
        guard = guard ?? NetworkGuard();

  final Library library;

  /// Answers "is this connection metered?". Injectable so the metered branch can
  /// be tested without an Android radio.
  final NetworkGuard guard;

  /// Set when the queue stopped because the connection became metered, so the
  /// library screen can say why instead of looking stalled.
  bool heldByMeter = false;

  /// How long to wait before asking the network again while held. A held queue
  /// that only restarts when the user touches it is a queue that silently
  /// forgets; this makes "it picks up again on Wi-Fi" true without the user
  /// doing anything.
  Duration meterRetryDelay = const Duration(seconds: 30);
  Timer? _meterTimer;

  final Future<core.StreamInfo> Function(String videoId) _resolve;
  final DownloadFetch _fetch;

  /// Saves the thumbnail beside the media so the library can render it with no
  /// network. Optional: a queue built without it simply stores the remote URL.
  final Future<File?> Function(String videoId, String url)? _fetchThumb;

  /// SponsorBlock ranges, fetched once per download and stored with it — the
  /// whole point of a download is that the network stops being available.
  final Future<List<core.SponsorSegment>> Function(String videoId)?
      _fetchSponsors;

  bool _running = false;
  bool _paused = false;
  String? _active;
  Timer? _tick;
  final Set<String> _cancelled = {};

  /// When the current transfer last reported bytes, and how many, so a speed and
  /// an ETA can be measured instead of guessed.
  DateTime _sampleAt = DateTime.fromMillisecondsSinceEpoch(0);
  int? _sampleBytes;
  double? _speed;

  /// The video id currently being transferred, `null` when idle.
  String? get activeId => _active;
  bool get isPaused => _paused;

  /// Is a transfer in flight right now? This is the question a cancel button
  /// answers "yes" to, and the only state where cancelling loses real work.
  bool get isTransferring => _active != null;

  /// The row for [videoId], in whatever state it is in.
  DownloadEntry? entryOf(String videoId) =>
      library.downloads.where((d) => d.videoId == videoId).firstOrNull;

  /// Every item that has not finished: the running one plus the ones waiting.
  /// Failed rows are not "in progress" — they need a retry, not a wait.
  int get inFlightCount => library.downloads
      .where((d) => d.state == 'running' || d.state == 'queued')
      .length;

  /// Bytes per second of the running transfer, from two progress samples.
  ///
  /// `null` until there are two: a speed derived from a single sample is a
  /// guess, and a queue that shows `0 B/s` on a healthy download looks hung.
  double? get activeSpeed => _speed;

  /// Time left on the running transfer, from the same samples.
  Duration? get activeEta {
    final speed = _speed;
    final entry = activeId == null ? null : entryOf(activeId!);
    if (speed == null || speed <= 0 || entry == null) return null;
    if (entry.totalBytes <= 0) return null;
    final left = entry.totalBytes - entry.receivedBytes;
    if (left <= 0) return Duration.zero;
    return Duration(seconds: (left / speed).ceil());
  }

  /// Records a progress sample and keeps the speed window fresh.
  void _sample(int received) {
    final now = DateTime.now();
    final last = _sampleBytes;
    if (last != null) {
      final ms = now.difference(_sampleAt).inMilliseconds;
      // A window shorter than a quarter second divides by a number small
      // enough to make the reading jump; a longer one is already smoothed by
      // the byte count itself.
      if (ms >= 250) {
        final delta = received - last;
        if (delta >= 0) _speed = delta * 1000 / ms;
        _sampleBytes = received;
        _sampleAt = now;
      }
    } else {
      _sampleBytes = received;
      _sampleAt = now;
    }
  }

  List<DownloadEntry> get pending =>
      library.downloads.where((d) => !d.isDone && d.state != 'failed').toList();

  bool get isBusy => _running && !_paused;

  /// Queued items + the live one, in order. Used by the UI to decide whether to
  /// show a queue header at all.
  List<DownloadEntry> get queued =>
      library.downloads.where((d) => d.state == 'queued').toList();

  // ────────────────────────────────────────────────────────────────── adding ──

  /// Queues a video. Re-queuing something already done re-downloads it (the old
  /// files are replaced, not duplicated).
  ///
  /// [maxHeight] and [audioQuality] are the choices made in the download sheet;
  /// leaving them empty follows the playback preferences. They are stored on the
  /// item, so a queue can hold a 360p podcast and a 1080p film side by side.
  void add(Video video, {int maxHeight = 0, String audioQuality = ''}) {
    final existing =
        library.downloads.where((d) => d.videoId == video.id).firstOrNull;
    library.upsertDownload(
      DownloadEntry(
        videoId: video.id,
        title: video.title,
        channel: video.channel,
        videoPath: existing?.videoPath ?? '',
        audioPath: existing?.audioPath ?? '',
        container:
            video.duration.isEmpty ? 'webm' : existing?.container ?? 'webm',
        state: 'queued',
        thumbnail: video.thumbnail.isEmpty
            ? existing?.thumbnail ?? ''
            : video.thumbnail,
        maxHeight: maxHeight,
        audioQuality: audioQuality,
      ),
    );
    _cancelled.remove(video.id);
    unawaited(_pump());
  }

  /// Queues a whole playlist in order. The caller has already paged the list, so
  /// this stays synchronous — no network in a loop.
  int addAll(
    Iterable<Video> videos, {
    int maxHeight = 0,
    String audioQuality = '',
  }) {
    var added = 0;
    for (final v in videos) {
      if (v.id.isEmpty) continue;
      if (library.downloads.any(
        (d) => d.videoId == v.id && (d.isDone || d.state == 'queued'),
      )) {
        continue;
      }
      add(v, maxHeight: maxHeight, audioQuality: audioQuality);
      added++;
    }
    return added;
  }

  /// Picks up where the last process died.
  ///
  /// Anything still marked `running` when the app starts was killed, not
  /// finished: its bytes are in `.part` files and its entry has no final path.
  /// Those rows go back to `queued` so the pump takes them again. Without this
  /// a killed app left a queue that looked busy forever and never moved, which
  /// is indistinguishable from a hung download.
  ///
  /// Returns how many were re-armed, for the log and for tests.
  int resumeOnLaunch() {
    var rearmed = 0;
    for (final d
        in library.downloads.where((d) => d.state == 'running').toList()) {
      library.upsertDownload(
        DownloadEntry(
          videoId: d.videoId,
          title: d.title,
          channel: d.channel,
          videoPath: d.videoPath,
          audioPath: d.audioPath,
          container: d.container,
          state: 'queued',
          totalBytes: d.totalBytes,
          maxHeight: d.maxHeight,
          audioQuality: d.audioQuality,
          thumbnail: d.thumbnail,
          thumbnailPath: d.thumbnailPath,
          durationSeconds: d.durationSeconds,
          chapters: d.chapters,
          sponsors: d.sponsors,
        ),
      );
      rearmed++;
    }
    if (rearmed > 0) {
      debugPrint('download queue: re-armed $rearmed interrupted item(s)');
    }
    if (library.downloads.any((d) => d.state == 'queued')) unawaited(_pump());
    return rearmed;
  }

  void pause() {
    if (_paused) return;
    _paused = true;
    notifyListeners();
  }

  void resume() {
    if (!_paused) return;
    _paused = false;
    notifyListeners();
    unawaited(_pump());
  }

  /// Stops one item, for good.
  ///
  /// If it is the transfer in flight, the downloader is told to abort at its
  /// next chunk (it checks between chunks, so this is prompt, not instant), its
  /// `.part` file is deleted and the row is removed. If it is only waiting, the
  /// row goes immediately.
  ///
  /// This is the method behind every cancel button in the app — the one on the
  /// player's download pill, the one in the download status sheet, and the one
  /// in the library. Before round 21 it existed but nothing reachable from the
  /// player called it while a download was running, which is why "there is no
  /// way to cancel" was a fair description of the app.
  ///
  /// Returns `true` when the item was mid-transfer (real work was interrupted),
  /// `false` when it was only queued or already gone.
  bool cancel(String videoId) {
    final entry = entryOf(videoId);
    final inFlight = _active == videoId;
    // Only the active item needs the flag: the pump checks it between chunks.
    // Setting it for a queued row used to leave a permanent entry in the set.
    if (inFlight) _cancelled.add(videoId);
    if (entry == null) return inFlight;

    library.removeDownload(videoId);
    for (final path in [entry.videoPath, entry.audioPath]) {
      if (path.isEmpty) continue;
      try {
        final f = File(path);
        if (f.existsSync()) f.deleteSync();
        final part = File('$path.part');
        if (part.existsSync()) part.deleteSync();
      } catch (_) {}
    }
    notifyListeners();
    return inFlight;
  }

  /// Puts a cancelled item back at the end of the queue, at the quality it was
  /// asked for. This is what makes the undo on the cancel toast honest: the
  /// row is gone, but nothing about *what* was asked for was lost.
  void restore(DownloadEntry entry) {
    _cancelled.remove(entry.videoId);
    library.upsertDownload(entry.copyWith(state: 'queued'));
    unawaited(_pump());
  }

  /// Re-queues a failed entry without changing its recorded size.
  void retry(String videoId) {
    final entry =
        library.downloads.where((d) => d.videoId == videoId).firstOrNull;
    if (entry == null) return;
    _cancelled.remove(videoId);
    library.upsertDownload(
      DownloadEntry(
        videoId: entry.videoId,
        title: entry.title,
        channel: entry.channel,
        videoPath: '',
        audioPath: '',
        container: entry.container,
        state: 'queued',
        thumbnail: entry.thumbnail,
        maxHeight: entry.maxHeight,
        audioQuality: entry.audioQuality,
      ),
    );
    unawaited(_pump());
  }

  /// Everything that is not finished yet, oldest first.
  void retryFailed() {
    for (final d
        in library.downloads.where((d) => d.state == 'failed').toList()) {
      retry(d.videoId);
    }
  }

  // ───────────────────────────────────────────────────────────────── pumping ──

  Future<void> _pump() async {
    if (_running) return;
    _running = true;
    _tick?.cancel();
    // A 1 s ticker keeps elapsed-time based UI (speed, ETA) honest even when a
    // provider reports progress in bursts.
    _tick =
        Timer.periodic(const Duration(seconds: 1), (_) => notifyListeners());

    try {
      while (!_paused) {
        final next =
            library.downloads.where((d) => d.state == 'queued').firstOrNull;
        if (next == null) break;

        // The metered check is per item, not once per session: a queue that
        // started on Wi-Fi and carried on over cellular was the exact bug this
        // setting existed to prevent.
        final allowed = await guard.mayDownload(
          wifiOnly: library.settings.downloadsWifiOnly,
        );
        if (!allowed) {
          heldByMeter = true;
          notifyListeners();
          _meterTimer?.cancel();
          _meterTimer = Timer(meterRetryDelay, () {
            if (_paused || _running) return;
            if (library.downloads.any((d) => d.state == 'queued')) {
              unawaited(_pump());
            }
          });
          break;
        }
        await _run(next);
      }
    } finally {
      _running = false;
      _active = null;
      _tick?.cancel();
      _tick = null;
      notifyListeners();
    }
  }

  Future<void> _run(DownloadEntry entry) async {
    if (heldByMeter) {
      heldByMeter = false;
      notifyListeners();
    }
    _active = entry.videoId;
    _speed = null;
    _sampleBytes = null;
    notifyListeners();

    // Every state change is a copy of the row, not a fresh row: a fresh one
    // forgets the quality this item was asked for.
    void mark(String state, {int? received, int? total}) {
      if (received != null) _sample(received);
      library.upsertDownload(
        entry.copyWith(
          state: state,
          receivedBytes: received,
          totalBytes: total,
        ),
      );
    }

    if (_cancelled.contains(entry.videoId)) {
      _cancelled.remove(entry.videoId);
      library.removeDownload(entry.videoId);
      return;
    }
    mark('running');

    try {
      final info = await _resolve(entry.videoId);
      // The same cap the player uses, so a download does not arrive at a size
      // the player would never have streamed (and vice versa).
      // The item's own choice wins; otherwise the playback ceiling, which is
      // also what the player streamed, so a download never arrives at a size the
      // player would never have fetched.
      final height = entry.maxHeight > 0
          ? entry.maxHeight
          : effectiveMaxHeight(
              setting: library.settings.maxVideoHeight,
              dataSaver: library.settings.dataSaver,
            );

      // `running` again with the real title: a queued row may only have known the
      // id when it was added from a playlist grid.
      entry = entry.copyWith(title: info.title, channel: info.author);
      library.upsertDownload(entry.copyWith(state: 'running'));

      final (video, audio) = await _fetch(
        info,
        height,
        audioQuality: entry.audioQuality.isEmpty
            ? library.settings.audioQuality
            : entry.audioQuality,
        (received, total) => mark('running', received: received, total: total),
        () => _paused || _cancelled.contains(entry.videoId),
      );

      if (_cancelled.contains(entry.videoId)) {
        for (final f in [video, audio]) {
          try {
            if (await f.exists()) await f.delete();
          } catch (_) {}
        }
        library.removeDownload(entry.videoId);
        return;
      }

      final total = await video.length() + await audio.length();
      final thumbUrl = entry.thumbnail.isEmpty
          ? (info.thumbnails.isEmpty ? '' : info.thumbnails.last)
          : entry.thumbnail;

      // Everything the player would have fetched, fetched now while the network
      // is up: the picture, the chapter list, and the sponsor ranges. Each is
      // best-effort — a download that succeeded must not be marked failed
      // because SponsorBlock was down.
      File? thumb;
      if (_fetchThumb != null && thumbUrl.isNotEmpty) {
        try {
          thumb = await _fetchThumb(entry.videoId, thumbUrl);
        } catch (e) {
          debugPrint('download queue: thumbnail for ${entry.videoId} ($e)');
        }
      }
      var sponsors = <core.SponsorSegment>[];
      if (_fetchSponsors != null) {
        try {
          sponsors = await _fetchSponsors(entry.videoId);
        } catch (e) {
          debugPrint('download queue: sponsorblock for ${entry.videoId} ($e)');
        }
      }

      library.upsertDownload(
        entry.copyWith(
          state: 'done',
          videoPath: video.path,
          audioPath: audio.path,
          container: video.path.split('.').last,
          receivedBytes: total,
          totalBytes: total,
          title: info.title,
          channel: info.author,
          thumbnail: thumbUrl,
          thumbnailPath: thumb?.path ?? '',
          durationSeconds: info.durationSeconds,
          chapters: [
            for (final c in info.chapters)
              StoredChapter(title: c.title, startSeconds: c.startSeconds),
          ],
          sponsors: [
            for (final s in sponsors)
              StoredSponsor(
                uuid: s.uuid,
                category: s.category,
                startSeconds: s.startSeconds,
                endSeconds: s.endSeconds,
              ),
          ],
        ),
      );
    } on core.DownloadCancelled {
      // The downloader answers "stop" for two different reasons, and they must
      // not be filed the same way. Cancelled means the row is gone; paused means
      // it goes back in the queue where it left off (the `.part` file survives,
      // so resuming continues the bytes rather than starting over). Before this
      // branch both landed in the catch below and a paused download appeared on
      // the downloads page as *failed* — the one message that is not true.
      if (_cancelled.contains(entry.videoId)) {
        library.removeDownload(entry.videoId);
      } else {
        debugPrint('download queue: ${entry.videoId} paused mid-transfer');
        // The latest row, not the copy this run started with: the progress
        // written by the last tick is the number the user should see when the
        // queue resumes.
        final live = entryOf(entry.videoId) ?? entry;
        library.upsertDownload(live.copyWith(state: 'queued'));
      }
    } catch (e) {
      debugPrint('download queue: ${entry.videoId} failed ($e)');
      library.upsertDownload(
        entry.copyWith(state: 'failed', videoPath: '', audioPath: ''),
      );
    } finally {
      _cancelled.remove(entry.videoId);
      _active = null;
      _speed = null;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _meterTimer?.cancel();
    _tick?.cancel();
    super.dispose();
  }
}

/// Builds the production queue: resolves through the shared API and downloads
/// through the same throttled path the watch page uses.
DownloadQueue productionDownloadQueue(OrinApi api, Library library) =>
    DownloadQueue(
      library: library,
      resolve: (id) => api.streams(id),
      fetchThumb: (id, url) => api.saveThumbnail(id, url),
      fetchSponsors: (id) => library.settings.skipSponsor
          ? api.sponsors(id, categories: library.settings.sponsorCategories)
          : Future.value(const <core.SponsorSegment>[]),
      fetch: (
        info,
        height,
        onProgress,
        isCancelled, {
        String audioQuality = '',
      }) =>
          api.download(
        info,
        height,
        // Read at fetch time, not at boot: a codec preference changed in
        // Settings should apply to the next item in the queue.
        codec: library.settings.codecPreference,
        audioQuality:
            audioQuality.isEmpty ? library.settings.audioQuality : audioQuality,
        onProgress: (received, total, _) => onProgress(received, total),
        isCancelled: isCancelled,
      ),
    );
