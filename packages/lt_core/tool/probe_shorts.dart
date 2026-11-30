import 'package:lt_core/lt_core.dart' as core;

/// Scratch: does the composed Shorts feed answer, and are the items playable?
Future<void> main() async {
  final client = core.InnertubeClient();
  final channels = ['UCX6OQ3DkcsbYNE6H8uQQuVA', 'UC-lHJZR3Gqxm24_Vd_AJ5Yw'];
  final feed = await client.shortsFeed(channels, perChannel: 4);
  print('channels answered: ${feed.channels} · items: ${feed.items.length}');
  for (final v in feed.items.take(6)) {
    print('  ${v.id}  ${v.channelId}  ${v.thumbnail.isEmpty ? 'NO THUMB' : 'thumb ok'}  ${v.title}');
  }
  final first = feed.items.firstOrNull;
  if (first == null) return;
  final info = await client.getStreams(first.id);
  print(
    'streams for ${first.id}: ${info.clientUsed} · '
    '${info.videoStreams.length}v/${info.audioStreams.length}a · '
    '${info.durationSeconds}s',
  );
  final cont = await client.channelShorts(channels.first);
  print('continuation present: ${cont.nextPage != null}');

  print('\nrecommended sequence:');
  final page = await client.shortsSequenceFrom(channels.first);
  if (page == null) {
    print('  no seed');
    return;
  }
  for (final v in page.items.take(4)) {
    print('  ${v.id}  ${v.durationText.isEmpty ? '--:--' : v.durationText}  '
        '${v.channelName}  ${v.title}');
  }
  print('  continuation: ${page.continuation != null}');
  if (page.continuation != null) {
    final next = await client.reelsMore(page.continuation!);
    final ids = next.items.map((v) => v.id).toSet();
    print('  more: ${next.items.length} items, '
        '${ids.intersection(page.items.map((v) => v.id).toSet()).length} repeats');
  }
}
