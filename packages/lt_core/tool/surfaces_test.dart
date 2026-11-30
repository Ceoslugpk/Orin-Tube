// Live check of every surface ported beyond the core three.
import 'dart:io';

import 'package:lt_core/lt_core.dart';

var fails = 0;
void ok(String l, [String d = '']) =>
    stdout.writeln('  \u2713 $l${d.isEmpty ? '' : '  —  $d'}');
void bad(String l, Object e) {
  fails++;
  stdout.writeln('  \u2717 $l  —  $e');
}

void head(String s) =>
    stdout.writeln('\n\u2500\u2500 $s ${'\u2500' * (50 - s.length)}');

Future<void> main() async {
  final c = InnertubeClient();
  const video = 'dQw4w9WgXcQ';
  const channel = 'UCbRP3c757lWg9M-U7TyEkXA';

  head('search filters');
  try {
    final videos =
        await c.searchFiltered('liquid glass', filter: SearchFilter.videos);
    if (videos.videos.isEmpty) bad('videos filter', 'empty');
    ok('videos', '${videos.videos.length}');
    final playlists =
        await c.searchFiltered('lofi hip hop', filter: SearchFilter.playlists);
    if (playlists.playlists.isEmpty) bad('playlists filter', 'empty');
    ok(
        'playlists',
        '${playlists.playlists.length} · '
            '${playlists.playlists.first.title.substring(0, playlists.playlists.first.title.length.clamp(0, 28))}…');
    final chans =
        await c.searchFiltered('theo t3gg', filter: SearchFilter.channels);
    if (chans.channels.isEmpty) bad('channels filter', 'empty');
    ok('channels', chans.channels.map((x) => x.title).take(3).join(' · '));
  } catch (e) {
    bad('search filters', e);
  }

  head('playlist page');
  try {
    final pl = await c.playlist('PLfzxR9TEHkQfFPjC1wfveaO1r81gx-6eL');
    if (pl.videos.isEmpty) bad('playlist videos', 'empty');
    ok('title', pl.title.substring(0, pl.title.length.clamp(0, 44)));
    ok('stats',
        '${pl.videoCountText} · ${pl.viewCountText} · ${pl.updatedText}',);
    ok('videos', '${pl.videos.length}');
    ok('next', pl.nextPage != null ? 'present' : 'absent');
  } catch (e) {
    bad('playlist', e);
  }

  head('related / up next');
  try {
    final r = await c.related(video);
    if (r.items.isEmpty) bad('related', 'empty');
    ok('items', '${r.items.length}');
    ok(
        'first',
        r.items.first.title
            .substring(0, r.items.first.title.length.clamp(0, 40)),);
    ok('channel on first', r.items.first.channelName);
  } catch (e) {
    bad('related', e);
  }

  head('channel tabs + paging');
  try {
    final tabs = await c.channelTabs(channel);
    ok('tabs', tabs.map((t) => t.title).join(' · '));
    final videosTab = tabs.firstWhere((t) => t.title == 'Videos');
    final feed = await c.channelTab(channel, params: videosTab.params);
    if (feed.videos.isEmpty) bad('videos tab', 'empty');
    ok('videos tab', '${feed.videos.length} videos');
    if (feed.nextPage != null) {
      final page2 = await c.channelTab(channel, continuation: feed.nextPage);
      ok('page 2', '${page2.videos.length} more');
    } else {
      bad('page 2', 'no continuation token');
    }
    final live = tabs.where((t) => t.title == 'Live').firstOrNull;
    if (live?.params != null) {
      final l = await c.channelTab(channel, params: live!.params);
      ok('live tab', '${l.videos.length}');
    }
    final shorts = tabs.where((t) => t.title == 'Shorts').firstOrNull;
    if (shorts?.params != null) {
      final s = await c.channelTab(channel, params: shorts!.params);
      ok('shorts tab', '${s.videos.length}');
    }
  } catch (e) {
    bad('channel tabs', e);
  }

  head('description links');
  try {
    final d = await c.description(video);
    ok('text', '${d.text.length} chars');
    ok('links',
        '${d.links.length}: ${d.links.take(3).map((l) => '${l.kind}:${l.text}').join(' | ')}',);
    ok('hashtags', d.hashtags.join(' '));
    ok('views/date', '${d.viewCountText} · ${d.publishDateText}');
    ok('likes', d.likeCountText);
  } catch (e) {
    bad('description', e);
  }

  head('storyboard + live');
  try {
    final info = await c.getStreams(video);
    final sb = info.storyboard;
    if (sb == null) {
      bad('storyboard', 'not present');
    } else {
      ok(
          'storyboard',
          '${sb.levelCount} levels · '
              '${sb.levels.map((l) => '${l.width}x${l.height}/${l.columns}x${l.rows}@${l.intervalMs}ms').join(' ')}');
      final url = sb.sheetUrl(0, 0);
      ok('sheet url', url.substring(0, url.length.clamp(0, 64)));
    }
    ok('isLive', '${info.isLive}');
  } catch (e) {
    bad('storyboard', e);
  }

  head('RSS feed + subscription merge');
  try {
    final feed = await c.channelFeed(channel);
    if (feed.isEmpty) bad('rss', 'empty');
    ok('channel feed',
        '${feed.length} entries, newest ${feed.first.published.toIso8601String()}',);
    ok('newest title',
        feed.first.title.substring(0, feed.first.title.length.clamp(0, 40)),);
    final merged =
        await c.subscriptionFeed([channel, 'UCuAXFkgsw1L7xaCfnd5JJOw']);
    ok('merged feed',
        '${merged.length} entries, top ${merged.first.title.substring(0, 28)}…',);
    ok('relative time', relativeTime(merged.first.published));
  } catch (e) {
    bad('rss', e);
  }

  stdout.writeln(
      '\n${'\u2500' * 56}\n${fails == 0 ? 'all surfaces OK' : '$fails surface(s) failed'}',);
  exit(fails == 0 ? 0 : 1);
}
