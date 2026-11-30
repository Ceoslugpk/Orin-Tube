import 'dart:convert';

import 'http.dart';
import 'sha256.dart';

/// SponsorBlock — https://sponsor.ajay.app
///
/// Privacy: the `videoID` endpoint was retired; the supported flow hashes the
/// video id locally and asks for a 4-character prefix, receiving segments for
/// all videos that share it. Nothing but the prefix leaves the device.
/// Categories and colours mirror LibreTube's sponsorblock_settings.xml.
class SponsorCategory {
  const SponsorCategory(this.id, this.color, this.label);
  final String id;
  final String color;
  final String label;
}

abstract final class SponsorCategories {
  static const sponsor = SponsorCategory('sponsor', '#37E0C8', 'Sponsor');
  static const selfPromo =
      SponsorCategory('selfpromo', '#4F9CFF', 'Unpaid/Self promotion');
  static const interaction =
      SponsorCategory('interaction', '#A97BFF', 'Interaction reminder');
  static const intro = SponsorCategory('intro', '#7DF3D9', 'Intro');
  static const outro = SponsorCategory('outro', '#B08CFF', 'Outro/Endcards');
  static const preview = SponsorCategory('preview', '#FFCF6B', 'Preview/Recap');
  static const musicOfftopic =
      SponsorCategory('music_offtopic', '#FF6B6B', 'Non-music section');
  static const filler = SponsorCategory('filler', '#9AA4B2', 'Filler/Tangent');
  static const poiHighlight =
      SponsorCategory('poi_highlight', '#F7F4F8', 'Highlight');
  static const chapter = SponsorCategory('chapter', '#8FA3B8', 'Chapter');
  static const all = <SponsorCategory>[
    sponsor,
    selfPromo,
    interaction,
    intro,
    outro,
    preview,
    musicOfftopic,
    filler,
  ];
}

class SponsorSegment {
  const SponsorSegment({
    required this.uuid,
    required this.videoId,
    required this.category,
    required this.startSeconds,
    required this.endSeconds,
    required this.votes,
    required this.locked,
    required this.actionType,
  });
  final String uuid;
  final String videoId;
  final String category;
  final double startSeconds;
  final double endSeconds;
  final int votes;
  final bool locked;
  final String actionType;

  double get duration => endSeconds - startSeconds;
}

class SponsorBlockClient {
  SponsorBlockClient(
      {HttpTransport? transport, this.baseUrl = 'https://sponsor.ajay.app',})
      : transport = transport ?? IoHttpTransport();

  final HttpTransport transport;
  final String baseUrl;

  /// `hash` must be sha256Hex(videoId).substring(0, 4).
  Future<List<SponsorSegment>> segmentsForHash(
    String hashPrefix, {
    List<String> categories = const [],
    String actionType = 'skip',
  }) async {
    final cat = (categories.isEmpty
            ? SponsorCategories.all.map((c) => c.id)
            : categories)
        .toList();
    final uri = Uri.parse('$baseUrl/api/skipSegments/$hashPrefix').replace(
      queryParameters: {
        'categories': jsonEncode(cat),
        'actionTypes': jsonEncode([actionType]),
      },
    );
    final res = await transport.send('GET', uri);
    if (res.statusCode == 404) return const [];
    if (!res.ok) throw SponsorBlockException('HTTP ${res.statusCode}');
    final list = res.jsonList;
    final out = <SponsorSegment>[];
    for (final video in list.whereType<Map>()) {
      final videoId = video['videoID'] as String? ?? '';
      for (final seg
          in (video['segments'] as List? ?? const []).whereType<Map>()) {
        final range = (seg['segment'] as List? ?? const []);
        if (range.length < 2) continue;
        out.add(SponsorSegment(
          uuid: seg['UUID'] as String? ?? '',
          videoId: videoId,
          category: seg['category'] as String? ?? '',
          startSeconds: (range[0] as num).toDouble(),
          endSeconds: (range[1] as num).toDouble(),
          votes: int.tryParse('${seg['votes'] ?? 0}') ?? 0,
          locked: seg['locked'] == true,
          actionType: seg['actionType'] as String? ?? 'skip',
        ),);
      }
    }
    out.sort((a, b) => a.startSeconds.compareTo(b.startSeconds));
    return out;
  }

  /// Only keep segments for the video we asked about.
  Future<List<SponsorSegment>> segmentsForVideo(
    String videoId, {
    List<String> categories = const [],
    String? hashPrefix,
  }) async {
    final all = await segmentsForHash(
      // The whole point of the privacy design: SponsorBlock never sees the
      // video id, only a 4-hex prefix of its SHA-256.
      hashPrefix ?? sha256Hex(videoId).substring(0, 4),
      categories: categories,
    );
    return all.where((s) => s.videoId == videoId).toList();
  }

  Future<bool> vote(String uuid, String userID, {required int score}) async {
    final uri =
        Uri.parse('$baseUrl/api/voteOnSponsorTime').replace(queryParameters: {
      'UUID': uuid,
      'userID': userID,
      'type': '$score',
    },);
    final res = await transport.send('POST', uri);
    return res.ok;
  }
}

class SponsorBlockException implements Exception {
  SponsorBlockException(this.message);
  final String message;
  @override
  String toString() => 'SponsorBlockException: $message';
}
