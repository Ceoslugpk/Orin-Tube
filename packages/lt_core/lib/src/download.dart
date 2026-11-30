import 'dart:io';

import 'http.dart';
import 'models.dart';

/// Downloads, rebuilt from LibreTube's two providers:
///
///  * `RawByteStreamDownloadProvider` — plain HTTP with Range support, which is
///    exactly what ANDROID_VR's direct DASH URLs allow (verified: 27 direct
///    URLs per video, 0 ciphered).
///  * `SabrDownloadProvider` — the UMP/SABR path, used only when YouTube hands
///    us `serverAbrStreamingUrl` instead of direct URLs.
///
/// Policy (PLAN.md §5): store **video-only + audio-only side by side** and play
/// both with media_kit, so there is no FFmpeg dependency and no re-encode.
/// Muxing is opt-in for people who want one file on disk.
class DownloadProgress {
  const DownloadProgress({
    required this.receivedBytes,
    required this.totalBytes,
    required this.speedBytesPerSecond,
    required this.done,
  });
  final int receivedBytes;
  final int totalBytes;
  final double speedBytesPerSecond;
  final bool done;

  double get fraction => totalBytes <= 0 ? 0 : receivedBytes / totalBytes;
  Duration get eta => speedBytesPerSecond <= 0
      ? Duration.zero
      : Duration(
          seconds: ((totalBytes - receivedBytes) / speedBytesPerSecond).round(),
        );
}

class StreamDownloader {
  StreamDownloader({HttpTransport? transport, this.chunkSize = 1 << 20})
      : transport = transport ?? IoHttpTransport();

  final HttpTransport transport;

  /// 1 MiB chunks: big enough for throughput, small enough to resume cheaply.
  final int chunkSize;

  /// Resumable download to `<path>.part`, renamed on completion.
  ///
  /// Resume is only trusted when the server answers 206. A 200 means it
  /// ignored our Range header, so the partial file is discarded instead of
  /// being appended to (which would silently corrupt the output).
  Future<File> download(
    StreamFormat format,
    String path, {
    void Function(DownloadProgress)? onProgress,
    bool Function()? isCancelled,
    int maxRetries = 3,
  }) async {
    final target = File(path);
    final part = File('$path.part');
    await target.parent.create(recursive: true);

    var received = await part.exists() ? await part.length() : 0;
    final total = format.contentLength ?? 0;

    if (total > 0 && received >= total) {
      if (await target.exists()) await target.delete();
      return part.rename(path);
    }

    var attempt = 0;
    final startedAt = DateTime.now();
    var bytesAtStart = received;

    while (total == 0 || received < total) {
      if (isCancelled?.call() ?? false) throw const DownloadCancelled();
      try {
        final res = await transport.openRange(
          Uri.parse(format.url),
          start: received,
          end: total > 0 ? total - 1 : null,
        );
        if (res.statusCode == 416) break; // already have every byte
        if (!res.ok) {
          throw HttpException('HTTP ${res.statusCode}',
              uri: Uri.parse(format.url),);
        }
        if (!res.partial && received > 0) {
          // Server restarted from zero — drop the stale prefix.
          received = 0;
          bytesAtStart = 0;
        }

        final sink = part.openWrite(
          mode: received > 0 ? FileMode.append : FileMode.write,
        );
        try {
          await for (final chunk in res.bytes) {
            if (isCancelled?.call() ?? false) break;
            sink.add(chunk);
            received += chunk.length;
            final elapsed =
                DateTime.now().difference(startedAt).inMilliseconds / 1000.0;
            onProgress?.call(
              DownloadProgress(
                receivedBytes: received,
                totalBytes: total,
                speedBytesPerSecond:
                    elapsed <= 0 ? 0 : (received - bytesAtStart) / elapsed,
                done: total > 0 && received >= total,
              ),
            );
          }
        } finally {
          await sink.flush();
          await sink.close();
        }

        if (!res.partial) break; // no range support: one pass is all we get
        attempt = 0;
        if (total == 0) break;
        if (received >= total) break;
      } catch (e) {
        attempt++;
        if (attempt > maxRetries) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 400 * attempt));
        received = await part.exists() ? await part.length() : 0;
        bytesAtStart = received;
      }
      if (isCancelled?.call() ?? false) throw const DownloadCancelled();
    }

    onProgress?.call(
      DownloadProgress(
        receivedBytes: received,
        totalBytes: total == 0 ? received : total,
        speedBytesPerSecond: 0,
        done: true,
      ),
    );

    if (!await part.exists()) {
      throw const FileSystemException('download produced no .part file');
    }
    if (await target.exists()) await target.delete();
    return part.rename(path);
  }
}

class DownloadCancelled implements Exception {
  const DownloadCancelled();
  @override
  String toString() => 'Download cancelled';
}

/// The one folder downloads go into, created inside the OS Downloads
/// directory.
///
/// Downloads used to be filed as `<Downloads>/<uploader>/<title> [id].mp4`, one
/// folder per channel. After a week of use the Downloads folder was a wall of
/// channel names and a video was impossible to find unless you remembered who
/// made it. There is now exactly one app folder, and the channel is part of
/// nothing: the file name carries the title and the id, which is what a person
/// actually searches for.
const downloadFolderName = 'Orin Tube';

/// The file name for one track: `<title> [<videoId>].<container>`.
///
/// No directory part. The folder is decided by the app
/// ([downloadFolderName]), so a caller cannot reintroduce a per-channel
/// subfolder by passing a different uploader.
String downloadFileName({
  required String title,
  required String videoId,
  required String container,
}) {
  String safe(String s) => s
      .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final clean = safe(title);
  // A title can be empty after sanitising (a title of "////"). Fall back to the
  // id so the name is never `" [abc].mp4"`.
  final stem = clean.isEmpty ? videoId : clean;
  return '$stem [$videoId].$container';
}
