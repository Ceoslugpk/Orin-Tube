// Renders the round-27 player chrome to PNGs, headlessly.
//
// The full release build could not be photographed in this sandbox: the frame
// pipeline stalls on 2 vCPU (see docs/round27-plan.md), so a screenshot of the
// running app is still owed. This is the honest substitute — the *real* widgets
// (`PlayerChromeButton`, `PlaybackCluster`, `PlayerScrubBar`, `MiniPlayerBar`)
// laid out at phone size and rasterised by the same engine the app uses, with
// Roboto loaded so the type is not a row of boxes.
//
// Run:  flutter test tool/shot_chrome_test.dart
// Out:  docs/shots/round27-chrome.png, docs/shots/round27-mini-bar.png
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:lt_core/lt_core.dart' as core;
import 'package:material_ui/material_ui.dart';
import 'package:orintube/design/orin_icons.dart';
import 'package:orintube/design/tokens.dart';
import 'package:orintube/features/watch/playback_cluster.dart';
import 'package:orintube/features/watch/player_chrome_button.dart';
import 'package:orintube/features/watch/mini_player.dart';
import 'package:orintube/features/watch/player_menu.dart';
import 'package:orintube/data/quality_menu.dart';
import 'package:orintube/features/watch/scrub_bar.dart';

const _fonts = '/home/user/.cache/flutter/bin/cache/artifacts/material_fonts';

Future<void> _loadRoboto() async {
  final loader = FontLoader('Roboto');
  for (final name in const [
    'Roboto-Regular.ttf',
    'Roboto-Medium.ttf',
    'Roboto-Bold.ttf',
  ]) {
    final file = File('$_fonts/$name');
    if (!file.existsSync()) continue;
    loader.addFont(file.readAsBytes().then((b) => b.buffer.asByteData()));
  }
  await loader.load();
}

String clock(Duration d) {
  final m = d.inMinutes;
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return d.inHours > 0 ? '${d.inHours}:$m:$s' : '$m:$s';
}

Future<void> _shoot(
  WidgetTester tester,
  GlobalKey key,
  String path,
) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2.0);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final out = File(path);
    out.parent.createSync(recursive: true);
    out.writeAsBytesSync(bytes!.buffer.asUint8List());
    // ignore: avoid_print
    print('wrote ${out.path} (${bytes.lengthInBytes} bytes)');
  });
}

Widget app(GlobalKey key, Widget child) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(fontFamily: 'Roboto', brightness: Brightness.dark),
      // The family has to be on the *style*: `ThemeData(fontFamily:)` does not reach
      // text in a widget test (the test font wins), while a DefaultTextStyle the
      // plain `Text`s inherit from does — see the note in docs/round27-plan.md.
      home: DefaultTextStyle(
        style: const TextStyle(fontFamily: 'Roboto', color: Color(0xFFFFFFFF)),
        child: RepaintBoundary(key: key, child: child),
      ),
    );

void main() {
  setUpAll(_loadRoboto);

  testWidgets('the chrome over a video frame', (tester) async {
    tester.view.physicalSize = const Size(780, 600); // 390 × 300 logical
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    final key = GlobalKey();
    await tester.pumpWidget(
      app(
        key,
        ColoredBox(
          // Stands in for the video frame: this shot is about the controls.
          color: const Color(0xFF1B2030),
          child: Stack(
            children: [
              Positioned(
                left: 12,
                right: 12,
                top: 8,
                child: Row(
                  children: [
                    Text(
                      'The problem with buffering',
                      style: OrinType.caption.copyWith(
                        fontSize: 11.5,
                        color: OrinColor.ink2,
                      ),
                    ),
                    const Spacer(),
                    const PlayerChromeButton(
                      icon: OrinIcons.captions,
                      size: 19,
                      tooltip: 'Captions',
                      onTap: _noop,
                    ),
                    const PlayerChromeButton(
                      icon: OrinIcons.settings,
                      size: 19,
                      tooltip: 'Settings',
                      onTap: _noop,
                    ),
                    PlayerChromeButton(
                      icon: OrinIcons.cast,
                      size: 19,
                      tooltip: 'Cast',
                      color: OrinColor.ink3,
                      onTap: _noop,
                    ),
                  ],
                ),
              ),
              const Center(
                child: PlaybackCluster(
                  playing: true,
                  onPlayPause: _noop,
                  onPrevious: _noop,
                  onNext: _noop,
                ),
              ),
              const Positioned(
                left: 0,
                right: 0,
                bottom: 12,
                child: PlayerScrubBar(
                  position: Duration(minutes: 4, seconds: 12),
                  duration: Duration(minutes: 17, seconds: 8),
                  segments: [],
                  chapters: [
                    core.Chapter(startSeconds: 0, title: 'The setup'),
                    core.Chapter(startSeconds: 200, title: 'The problem'),
                    core.Chapter(startSeconds: 600, title: 'The fix'),
                  ],
                  clock: clock,
                  onSeek: _noopDuration,
                  // The lighter band behind the played gradient: ~55 %.
                  bufferedTo: Duration(minutes: 9, seconds: 30),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    // Not pumpAndSettle: the glass sweep animates forever.
    await tester.pump(const Duration(milliseconds: 400));
    await _shoot(tester, key, 'docs/shots/round27-chrome.png');
  });

  testWidgets('the phone mini player bar', (tester) async {
    tester.view.physicalSize = const Size(780, 200);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    final key = GlobalKey();
    await tester.pumpWidget(
      app(
        key,
        ColoredBox(
          color: const Color(0xFF0E1118),
          child: Center(
            child: SizedBox(
              width: 374,
              // The real bar, with no controller: a widget test has no libmpv
              // texture, so the picture slot stays black exactly as it does in
              // the app before the first frame arrives.
              child: MiniPlayerBar(
                info: core.StreamInfo(
                  videoId: 'x',
                  title: 'The problem with buffering',
                  author: 'Veritasium',
                  channelId: 'UCchannel000000000000000',
                  durationSeconds: 1028,
                  viewCount: 1,
                  uploadDate: 'today',
                  description: '',
                  thumbnails: const [],
                  videoStreams: const [],
                  audioStreams: const [],
                  captions: const [],
                  chapters: const [],
                  relatedVideoIds: const [],
                  isLive: false,
                  clientUsed: 'SHOT',
                  serverAbrUrl: null,
                  hlsUrl: null,
                ),
                position: const Duration(minutes: 4, seconds: 12),
                total: const Duration(minutes: 17, seconds: 8),
                playing: true,
                thumbnail: '',
                onOpen: _noop,
                onPlayPause: _noop,
                onNext: _noop,
                onPrevious: _noop,
                onClose: _noop,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await _shoot(tester, key, 'docs/shots/round27-mini-bar.png');
  });

  testWidgets('the quality card', (tester) async {
    tester.view.physicalSize = const Size(780, 1160);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    final key = GlobalKey();
    const current = autoQualityHeight;
    await tester.pumpWidget(
      app(
        key,
        ColoredBox(
          color: const Color(0xFF0E1118),
          child: Center(
            child: SizedBox(
              width: 360,
              child: PlayerMenuCard<String>(
                title: 'Quality',
                note: 'A ceiling, not a promise: a video that tops out lower '
                    'plays lower.',
                items: [
                  for (final id in [qualityAuto, qualityHigher, qualitySaver])
                    PlayerMenuItem<String>(
                      label: qualityLabel(id),
                      value: id,
                      detail: qualityDetail(id),
                      selected: id ==
                          qualityIdFor(
                            maxVideoHeight: current,
                            dataSaver: false,
                          ),
                    ),
                  for (final height in qualityHeights)
                    PlayerMenuItem<String>(
                      label: '${height}p',
                      value: 'h$height',
                      selected: false,
                    ),
                ],
                onPick: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await _shoot(tester, key, 'docs/shots/round27-quality.png');
  });
}

void _noop() {}
void _noopDuration(Duration _) {}
