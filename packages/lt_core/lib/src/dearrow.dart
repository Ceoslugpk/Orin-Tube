import 'http.dart';
import 'json_paths.dart';

/// DeArrow — crowd-sourced, non-clickbait titles and thumbnails.
/// https://dearrow.ajay.app
///
/// Titles and thumbnails are voted on and served with vote counts; the player
/// UI shows the DeArrow badge and falls back to the original when the winner
/// has fewer than `minVotes`.
class DeArrowResult {
  const DeArrowResult(
      {this.title,
      this.thumbnailUrl,
      this.titleVotes = 0,
      this.original = false,});
  final String? title;
  final String? thumbnailUrl;
  final int titleVotes;
  final bool original;

  bool get hasTitle => title != null && title!.isNotEmpty;
  bool get hasThumbnail => thumbnailUrl != null && thumbnailUrl!.isNotEmpty;
}

class DeArrowClient {
  DeArrowClient(
      {HttpTransport? transport, this.baseUrl = 'https://sponsor.ajay.app',})
      : transport = transport ?? IoHttpTransport();

  final HttpTransport transport;
  final String baseUrl;

  Future<DeArrowResult> fetch(String videoId,
      {int minVotes = 0, bool thumbnail = true,}) async {
    try {
      final uri = Uri.parse('$baseUrl/api/branding').replace(
        queryParameters: {
          'videoID': videoId,
          if (thumbnail) 'returnThumbnail': 'true',
        },
      );
      final res = await transport.send('GET', uri);
      if (!res.ok) return const DeArrowResult(original: true);
      final json = res.json;
      final best = pickBranding(json, videoId: videoId);
      final votes = best.titleVotes;
      return DeArrowResult(
        title: best.title != null && votes >= minVotes ? best.title : null,
        thumbnailUrl: best.thumbnailUrl,
        titleVotes: votes,
        original: best.title == null,
      );
    } catch (_) {
      return const DeArrowResult(original: true);
    }
  }

  /// Which submission wins — pure, so it can be tested without a network.
  ///
  /// Two rules the naive "sort by votes and take the first" gets wrong:
  ///
  ///  * `original: true` entries are what YouTube already shows. Letting one
  ///    win throws away a real community title, so non-original entries are
  ///    preferred at equal votes.
  ///  * zero-vote entries are guesses. The branding API happily returns
  ///    "The video is unavailable" with 0 votes, and that must never replace a
  ///    real title. A moderator-locked entry is the only exception, because
  ///    locked means approved.
  static DeArrowResult pickBranding(
    Map<String, dynamic> json, {
    String videoId = '',
  }) {
    const locked = 1 << 30;

    Map? pick(List<dynamic> raw, bool needsTimestamp) {
      Map? best;
      var bestScore = -1;
      for (final m in raw.whereType<Map>()) {
        if (needsTimestamp) {
          final ts = m['timestamp'];
          if (ts is! num || ts < 0) continue;
        }
        final isOriginal = m['original'] == true;
        final votes = (m['votes'] as num?)?.toInt() ?? 0;
        final isLocked = m['locked'] == true;
        if (isOriginal && !isLocked) {
          // Original only wins when nothing else was submitted at all.
          if (best == null && votes > 0) {
            best = m;
            bestScore = 0;
          }
          continue;
        }
        if (!isLocked && votes < 1) continue;
        final score = isLocked ? locked : votes;
        if (score > bestScore) {
          best = m;
          bestScore = score;
        }
      }
      return best;
    }

    final titleMap = pick((json['titles'] as List?) ?? const [], false);
    final thumbMap = pick((json['thumbnails'] as List?) ?? const [], true);
    final title = (titleMap?['title'] as String?)?.trim();

    return DeArrowResult(
      title: title == null || title.isEmpty || titleMap?['original'] == true
          ? null
          : title,
      thumbnailUrl: thumbMap == null
          ? null
          : 'https://dearrow-thumb.ajay.app/api/v1/getThumbnail'
              '?videoID=${Uri.encodeQueryComponent(videoId)}'
              '&time=${(thumbMap['timestamp'] as num).toStringAsFixed(3)}',
      titleVotes: (titleMap?['votes'] as num?)?.toInt() ?? 0,
      original: titleMap == null,
    );
  }
}

/// Return YouTube Dislike — read-only vote counts.
/// https://returnyoutubedislike.com
class RydClient {
  RydClient(
      {HttpTransport? transport,
      this.baseUrl = 'https://returnyoutubedislikeapi.com',})
      : transport = transport ?? IoHttpTransport();

  final HttpTransport transport;
  final String baseUrl;

  Future<({int likes, int dislikes, double rating})?> fetch(
      String videoId,) async {
    try {
      final uri = Uri.parse('$baseUrl/votes')
          .replace(queryParameters: {'videoId': videoId});
      final res = await transport.send('GET', uri);
      if (!res.ok) return null;
      final json = res.json;
      return (
        likes: int.tryParse('${json['likes'] ?? 0}') ?? 0,
        dislikes: int.tryParse('${json['dislikes'] ?? 0}') ?? 0,
        rating: (json['rating'] as num?)?.toDouble() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }
}

/// Convenience: read the best DeArrow title or fall back to the real one.
String resolveTitle(String original, DeArrowResult deArrow) =>
    deArrow.hasTitle ? deArrow.title! : original;

/// Used for logging/verification only.
String describeTranscript(Object? _) => readText(_);
