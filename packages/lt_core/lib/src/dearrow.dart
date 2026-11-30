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
      final titles =
          (json['titles'] as List? ?? const []).whereType<Map>().toList();
      final thumbs =
          (json['thumbnails'] as List? ?? const []).whereType<Map>().toList();
      titles.sort((a, b) =>
          ((b['votes'] ?? 0) as num).compareTo((a['votes'] ?? 0) as num),);
      thumbs.sort((a, b) =>
          ((b['votes'] ?? 0) as num).compareTo((a['votes'] ?? 0) as num),);

      final bestTitle = titles.isEmpty ? null : titles.first;
      final bestThumb = thumbs.isEmpty ? null : thumbs.first;
      final votes = bestTitle == null
          ? 0
          : int.tryParse('${bestTitle['votes'] ?? 0}') ?? 0;

      return DeArrowResult(
        title: bestTitle != null && votes >= minVotes
            ? bestTitle['title'] as String?
            : null,
        thumbnailUrl: bestThumb != null
            ? 'https://dearrow-thumb.ajay.app/api/v1/getThumbnail'
                '?videoID=$videoId&time=${bestThumb['timestamp'] ?? 0}'
            : null,
        titleVotes: votes,
        original: bestTitle == null,
      );
    } catch (_) {
      return const DeArrowResult(original: true);
    }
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
