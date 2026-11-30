import 'package:material_ui/material_ui.dart';

import '../data/orin_links.dart';
import '../features/channel/channel_page.dart';
import '../features/playlist/playlist_page.dart';
import '../features/search/search_page.dart';
import '../features/shorts/shorts_page.dart';
import '../features/watch/watch_page.dart';

export '../data/orin_links.dart';

/// Opens [link], or does nothing when the link points at something the app has
/// no page for. Kept separate from [parseOrinLink] so the parser stays a pure
/// function that can be unit-tested without a widget tree.
Future<void> openOrinLink(BuildContext context, String raw) async {
  final link = parseOrinLink(raw);
  if (link == null) return;
  final navigator = Navigator.of(context);
  switch (link) {
    case WatchLink(:final videoId, :final startAt):
      await navigator.push(
        MaterialPageRoute(
          builder: (_) => WatchPage(videoId: videoId, startAt: startAt),
        ),
      );
    case ShortsLink(:final videoId):
      await navigator.push(
        MaterialPageRoute(builder: (_) => ShortsPage(videoId: videoId)),
      );
    case ChannelLink(:final channelId):
      await navigator.push(
        MaterialPageRoute(builder: (_) => ChannelPage(channelId: channelId)),
      );
    case PlaylistLink(:final playlistId):
      await navigator.push(
        MaterialPageRoute(builder: (_) => PlaylistPage(playlistId: playlistId)),
      );
    case SearchLink(:final query):
      await navigator.push(
        MaterialPageRoute(builder: (_) => SearchPage(initialQuery: query)),
      );
  }
}
