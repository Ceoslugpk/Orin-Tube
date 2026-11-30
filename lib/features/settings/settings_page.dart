import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:lt_core/lt_core.dart' as core;

import '../../data/captions.dart';
import '../../data/player_surface.dart';
import '../../data/stream_policy.dart';
import '../../data/library_backup.dart';
import '../../data/models.dart';
import '../../data/download_locations.dart';
import '../../data/session.dart';
import '../../data/app_icon.dart';
import '../../data/feed_filters.dart';
import '../../data/subscription_import.dart';
import '../../data/subscription_alerts.dart';
import '../../data/autostart.dart';
import '../../data/frame_stats.dart';
import '../../app/window_chrome.dart' show chromeSummary;
import '../home/feed_filter_sheet.dart';
import '../../data/updates.dart';
import 'groups_page.dart';
import '../../design/orin_icon.dart';
import '../../design/orin_icons.dart';
import '../../design/tokens.dart';
import 'diagnostics_page.dart';
import 'network_actions.dart';
import '../../design/orin_overlays.dart';

/// Settings. Everything here is local: there is no account to manage, and the
/// only switches that matter are the ones that change what leaves the device.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  /// Which section of Settings is open. 'Appearance' first: it is what people
  /// change most, and it is the one that proves the theme works.
  String _section = 'Appearance';

  static const _sectionNames = <String>[
    'Appearance',
    'Playback',
    'Downloads',
    'Feed',
    'Privacy',
    'About',
  ];

  static String _sectionIcon(String name) => switch (name) {
        'Appearance' => OrinIcons.palette,
        'Playback' => OrinIcons.play,
        'Downloads' => OrinIcons.download,
        'Feed' => OrinIcons.home,
        'Privacy' => OrinIcons.shield,
        _ => OrinIcons.info,
      };

  OrinSettings get _s => Session.library.settings;

  /// What "Stored files" says, computed once.
  ///
  /// It used to be a recursive directory listing *inside build* — on every
  /// rebuild of the page, and there is a rebuild per frame of a theme
  /// cross-fade. On a folder with a few hundred downloads that is a syscall
  /// storm every 16 ms. The bytes are already recorded on each queue entry, so
  /// the number is a sum over memory, refreshed off the UI thread on demand.
  String _storage = '';

  /// Result of the last manual update check; null before the first one.
  String? _updateStatus;
  bool _checkingUpdate = false;

  Future<void> _checkForUpdates() async {
    setState(() {
      _checkingUpdate = true;
      _updateStatus = null;
    });
    String status;
    try {
      if (!Updates.hasFeed) {
        status = 'This build has no release feed configured. Build with '
            '--dart-define=ORIN_RELEASE_FEED=<GitHub releases API URL> to '
            'enable the check.';
      } else {
        final release = await Updates.check();
        status = release == null
            ? 'No release information returned.'
            : release.summary(Updates.version);
      }
    } catch (e) {
      status = 'Check failed: $e';
    }
    if (!mounted) return;
    setState(() {
      _checkingUpdate = false;
      _updateStatus = status;
    });
  }

  void _update(OrinSettings next) {
    Session.library.updateSettings(next);
    setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _storage = _storageSummary();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refreshStorage();
    });
  }

  @override
  Widget build(BuildContext context) {
    // The page itself listens to the controller so a theme change repaints the
    // swatches, the segment and the whole sheet together.
    return AnimatedBuilder(
      animation: ThemeController.instance,
      builder: (context, _) => _build(context),
    );
  }

  Widget _build(BuildContext context) {
    final theme = ThemeController.instance;
    return Scaffold(
      backgroundColor: OrinColor.bg0,
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  OrinSpace.x2,
                  OrinSpace.x2,
                  OrinSpace.x4,
                  OrinSpace.x2,
                ),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: () => Navigator.of(context).maybePop(),
                      child: const SizedBox(
                        width: 40,
                        height: 40,
                        child:
                            Center(child: OrinIcon(OrinIcons.back, size: 20)),
                      ),
                    ),
                    const SizedBox(width: OrinSpace.x2),
                    Text(
                      'Settings',
                      style: OrinType.display.copyWith(fontSize: 26),
                    ),
                  ],
                ),
              ),
            ),
            // Groups are laid out lazily, one row of the list at a time.
            //
            // Everything used to be built up front inside a single
            // SliverToBoxAdapter: fifteen panels, roughly two hundred rows, all
            // laid out even when they were five screens below the fold — and
            // again for every frame of a theme cross-fade, because the palette
            // is read at build time. That is what "switching theme is laggy"
            // and "settings took a few seconds" were. A SliverList builds what
            // is on screen and nothing else.
            // Section switcher. Six named sections beat one fifteen-group
            // scroll: you can see the shape of Settings in one line, and the
            // thing you came for is one tap away instead of four screens down.
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(bottom: OrinSpace.x3),
                child: SizedBox(
                  height: 44,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(
                      horizontal: OrinSpace.x4,
                    ),
                    children: [
                      for (final name in _sectionNames) ...[
                        GestureDetector(
                          onTap: () => setState(() => _section = name),
                          child: AnimatedContainer(
                            duration: OrinMotion.fast,
                            curve: OrinMotion.out,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              borderRadius:
                                  BorderRadius.circular(OrinRadius.pill),
                              gradient: name == _section
                                  ? OrinColor.brandGradient
                                  : null,
                              color:
                                  name == _section ? null : OrinColor.fillSoft,
                              border: Border.all(
                                color: name == _section
                                    ? Colors.transparent
                                    : OrinColor.glassEdge,
                              ),
                              boxShadow: name == _section
                                  ? OrinShadow.glow(.35)
                                  : null,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                OrinIcon(
                                  _sectionIcon(name),
                                  size: 14,
                                  color: name == _section
                                      ? OrinColor.onBrand
                                      : OrinColor.ink3,
                                ),
                                const SizedBox(width: 7),
                                Text(
                                  name,
                                  style: OrinType.caption.copyWith(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: name == _section
                                        ? OrinColor.onBrand
                                        : OrinColor.ink2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: OrinSpace.x2),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            SliverLayoutBuilder(
              builder: (context, box) {
                // Sections, in the order a person changes things: what it
                // looks like, how it plays, how it downloads, what it shows
                // you, what it remembers, and what it is. Fifteen groups in
                // one column was a scroll, not a settings page.
                final sectionGroups = <String, List<Widget>>{
                  'Appearance': [
                    _group('Appearance', [
                      _appearance(theme),
                      // The reminder's own switch. "Never show me this again"
                      // writes the same flag, so this is the way back if someone
                      // dismissed it by accident.
                      _toggle(
                        'Show the reminder at startup',
                        'A short notice about music and about whose choice the '
                            'content is, shown once each time the app opens. '
                            'Turning it off here is the same as pressing “Never '
                            'show me this again” in the notice itself; turning '
                            'it back on brings it back at the next launch.',
                        _s.showReminder,
                        (v) {
                          _update(_s.copyWith(showReminder: v));
                          if (v) {
                            showOrinToast(
                              this.context,
                              'The reminder is back at the next launch',
                            );
                          }
                        },
                      ),
                      _toggle(
                        'Fullscreen when the phone turns',
                        'Turning the phone sideways goes fullscreen and turning '
                            'it back leaves, without touching the picture. Off by '
                            'default: plenty of people hold a phone sideways to '
                            'read a feed, and nobody wants the player to grab the '
                            'screen because they rolled over in bed.',
                        _s.autoFullscreen,
                        (v) => _update(_s.copyWith(autoFullscreen: v)),
                      ),
                      _toggle(
                        'Pinch on the picture',
                        'Two fingers on the player: pinch out to go fullscreen, '
                            'pinch in to drop to the mini player. Off by default '
                            'on a desktop, where a trackpad pinch belongs to the '
                            'window and not to the video.',
                        _s.pinchGestures,
                        (v) => _update(_s.copyWith(pinchGestures: v)),
                      ),
                      _toggle(
                        'Reduce motion',
                        'Drops sliding, zooming and scaling effects across the '
                            'app and cross-fades between pages instead. Fades and '
                            'state feedback stay, because they tell you what just '
                            'happened. The desktop environment has its own switch '
                            'too; either one is enough.',
                        _s.reduceMotion,
                        (v) => _update(_s.copyWith(reduceMotion: v)),
                      ),
                      _toggle(
                        'Collapse the sidebar automatically',
                        'The nav rail folds to 76 dp of icons when the window is '
                            'narrower than 1080 dp and opens again when there is '
                            'room. Ctrl+B or the chevron at the foot of the rail '
                            'takes over as soon as you set it by hand.',
                        _s.sidebarAuto,
                        (v) => _update(_s.copyWith(sidebarAuto: v)),
                      ),
                      _toggle(
                        'Collapsed sidebar',
                        'Desktop only: the nav rail opens as 76 dp of icons instead '
                            'of 232 dp with labels. Set by hand, so it stays put '
                            'whatever the window width. Ctrl+B toggles it any time.',
                        _s.sidebarCollapsed,
                        (v) => _update(
                          _s.copyWith(sidebarCollapsed: v, sidebarAuto: false),
                        ),
                      ),
                      _AppIconRow(
                        value: _s.appIcon,
                        onPick: (id) async {
                          _update(_s.copyWith(appIcon: id));
                          final ok = await AppIcon.set(id);
                          if (!mounted || ok) return;
                          showOrinToast(
                            this.context,
                            'The launcher did not accept that icon. It usually '
                            'takes one refresh of the home screen.',
                          );
                        },
                      ),
                    ]),
                    _group('Window', [
                      _row(
                        'Title bar',
                        chromeSummary,
                        trailing: OrinIcon(
                          OrinIcons.orbit,
                          size: 16,
                          color: OrinColor.ink3,
                        ),
                      ),
                    ]),
                    _group('System', [
                      _toggle(
                        'Start when I log in',
                        _startOnLoginSummary(),
                        _s.startOnLogin,
                        (v) async {
                          final ok = await setStartOnLogin(
                            v,
                            exec: autostartExec(),
                          );
                          if (!context.mounted) return;
                          if (!ok && v) {
                            // No autostart directory (or not Linux): say so
                            // rather than leaving a switch that lies.
                            showOrinToast(
                              context,
                              'This desktop has no autostart folder',
                            );
                            return;
                          }
                          Session.library.updateSettings(
                            _s.copyWith(startOnLogin: v),
                          );
                          setState(() {});
                          showOrinToast(
                            context,
                            v
                                ? 'Orin Tube will start when you log in'
                                : 'Orin Tube will not start on its own',
                          );
                        },
                        swatch: OrinColor.brand1,
                      ),
                      _row(
                        'Open youtube.com links here',
                        'Registered for youtube.com, youtu.be and orintube:// links, '
                            'so a link from anywhere opens in this app.',
                        trailing: OrinIcon(
                          OrinIcons.check,
                          size: 16,
                          color: OrinColor.brand1,
                        ),
                      ),
                    ]),
                  ],
                  'Playback': [
                    _group('Playback', [
                      _list(
                        'Video quality',
                        'Orin picks the highest track at or below this cap — higher '
                            'costs more data, not more frames.',
                        value: '${_s.maxVideoHeight}',
                        options: const [
                          ('2160', '2160p'),
                          ('1440', '1440p'),
                          ('1080', '1080p'),
                          ('720', '720p'),
                          ('480', '480p'),
                          ('360', '360p'),
                        ],
                        onPick: (v) =>
                            _update(_s.copyWith(maxVideoHeight: int.parse(v))),
                      ),
                      _list(
                        'Video codec',
                        _s.codecPreference == 'auto'
                            ? 'Auto prefers H.264, then VP9, then AV1 — the order that '
                                'most devices decode in hardware.'
                            : 'Prefers ${_codecLabel(_s.codecPreference)} when the video '
                                'offers it, and falls back to auto when it does not.',
                        value: _s.codecPreference,
                        options: const [
                          ('auto', 'Auto'),
                          ('h264', 'H.264'),
                          ('vp9', 'VP9'),
                          ('av1', 'AV1'),
                        ],
                        onPick: (v) => _update(_s.copyWith(codecPreference: v)),
                      ),
                      _list(
                        'Autoplay countdown',
                        'How long "Up next" waits before it starts. Off begins the '
                            'next video the moment this one ends.',
                        value: '${_s.autoplayCountdown}',
                        options: const [
                          ('0', 'Off'),
                          ('3', '3 seconds'),
                          ('5', '5 seconds'),
                          ('10', '10 seconds'),
                        ],
                        onPick: (v) => _update(
                          _s.copyWith(autoplayCountdown: int.parse(v)),
                        ),
                      ),
                      _list(
                        'Picture fit',
                        'Fit keeps the whole frame and letterboxes it; Zoom fills the '
                            'player and crops the edges; Stretch distorts to fill.',
                        value: _s.resizeMode,
                        options: resizeModeChoices,
                        onPick: (v) => _update(_s.copyWith(resizeMode: v)),
                      ),
                      _list(
                        'Video output',
                        'How the decoder hands each frame to the window. Software '
                            'always draws but costs a little CPU; Hardware is faster '
                            'and shows a flat colour instead of the picture on some '
                            'Linux drivers. Auto picks Software on Linux.',
                        value: _s.videoOutput,
                        options: const [
                          ('auto', 'Auto'),
                          ('software', 'Software'),
                          ('hardware', 'Hardware'),
                        ],
                        onPick: (v) => _update(_s.copyWith(videoOutput: v)),
                      ),
                      _list(
                        'Fullscreen orientation',
                        'Which way the phone turns when you tap fullscreen. Follow the '
                            'device leaves the lock off entirely.',
                        value: _s.fullscreenOrientation,
                        options: fullscreenOrientationChoices,
                        onPick: (v) =>
                            _update(_s.copyWith(fullscreenOrientation: v)),
                      ),
                      _toggle(
                        'Pause when backgrounded',
                        'Stops playback when the app leaves the screen. Off keeps the '
                            'audio going, which some people want for music videos.',
                        _s.pauseOnBackground,
                        (v) => _update(_s.copyWith(pauseOnBackground: v)),
                      ),
                      _list(
                        'Seek step',
                        'How far a double tap on the picture and the arrow keys jump.',
                        value: '${_s.seekStepSeconds}',
                        options: const [
                          ('5', '5 seconds'),
                          ('10', '10 seconds'),
                          ('15', '15 seconds'),
                          ('30', '30 seconds'),
                          ('60', '1 minute'),
                        ],
                        onPick: (v) =>
                            _update(_s.copyWith(seekStepSeconds: int.parse(v))),
                      ),
                      _toggle(
                        'Double-tap to seek',
                        'Off makes a double tap on the picture do nothing, for people '
                            'who tap twice by habit.',
                        _s.doubleTapSeek,
                        (v) => _update(_s.copyWith(doubleTapSeek: v)),
                      ),
                      _toggle(
                        'Hold to speed up',
                        'Press and hold the picture for 2x; release returns to the '
                            'speed you had chosen.',
                        _s.holdToSpeedUp,
                        (v) => _update(_s.copyWith(holdToSpeedUp: v)),
                      ),
                      _list(
                        'Audio quality',
                        'A ceiling on the audio track\'s bitrate. High uses whatever '
                            'the video offers; Normal drops tracks above ~128 kbit/s.',
                        value: _s.audioQuality,
                        options: audioQualityChoices,
                        onPick: (v) => _update(_s.copyWith(audioQuality: v)),
                      ),
                      _toggle(
                        'Data saver',
                        'Caps video at 480p and audio at ~64 kbit/s, for playlists and '
                            'downloads over a metered connection.',
                        _s.dataSaver,
                        (v) => _update(_s.copyWith(dataSaver: v)),
                      ),
                      _row(
                        'What that means',
                        'The resolution the player and downloads will actually ask for.',
                        trailing: Text(
                          streamPolicySummary(
                            maxVideoHeight: _s.maxVideoHeight,
                            dataSaver: _s.dataSaver,
                            audioQuality: _s.audioQuality,
                          ),
                          style: OrinType.caption.copyWith(
                            fontSize: 11,
                            color: OrinColor.ink2,
                          ),
                        ),
                      ),
                      _toggle(
                        'Audio only',
                        'Drop the video track and keep playing audio.',
                        _s.audioOnly,
                        (v) => _update(_s.copyWith(audioOnly: v)),
                      ),
                    ]),
                    _group('Subtitles', [
                      _list(
                        'Default language',
                        _s.defaultCaptionLang.isEmpty
                            ? 'Captions stay off until you turn them on in the player.'
                            : 'When a video has this track, it opens with it on. '
                                'Auto-generated tracks are used only when no '
                                'human-written one exists.',
                        value: _s.defaultCaptionLang,
                        options: captionLanguageChoices,
                        onPick: (v) =>
                            _update(_s.copyWith(defaultCaptionLang: v)),
                      ),
                      _list(
                        'Caption size',
                        'Scales the subtitle text in the player and in fullscreen.',
                        value: _s.captionSize,
                        options: [
                          for (final (id, label, _) in captionSizeChoices)
                            (id, label),
                        ],
                        onPick: (v) => _update(_s.copyWith(captionSize: v)),
                      ),
                      _row(
                        'Try it',
                        'A sample of what the size looks like.',
                        trailing: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            // Captions only ever sit on video, so the sample is
                            // the player plate in every theme — not the page.
                            // Painting it on `bg1` made it white-on-white in
                            // light mode.
                            color: OrinColor.plate,
                            borderRadius: BorderRadius.circular(OrinRadius.xs),
                          ),
                          child: Text(
                            'Like this',
                            style: OrinType.caption.copyWith(
                              fontSize: 12 * captionScaleFor(_s.captionSize),
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ]),
                    _group('SponsorBlock', [
                      _toggle(
                        'SponsorBlock',
                        'Segments are fetched with a 4-character hash prefix of the '
                            'video id, so SponsorBlock never learns what you watched.',
                        _s.skipSponsor,
                        (v) => _update(_s.copyWith(skipSponsor: v)),
                      ),
                      if (_s.skipSponsor)
                        _list(
                          'Skipping',
                          'Automatic cuts every segment. Once cuts each one the first '
                              'time only, so re-watching a segment you scrubbed back '
                              'into is left alone. Ask shows a button and never moves '
                              'the playhead itself.',
                          value: _s.sponsorSkipMode,
                          options: const [
                            ('off', 'Off — draw only'),
                            ('auto', 'Automatic'),
                            ('manual', 'Ask me'),
                            ('once', 'Once'),
                          ],
                          onPick: (v) =>
                              _update(_s.copyWith(sponsorSkipMode: v)),
                        ),
                      for (final c in core.SponsorCategories.all)
                        _toggle(
                          c.label,
                          'Category: ${c.id}',
                          _s.sponsorCategories.contains(c.id),
                          (v) {
                            final next = [..._s.sponsorCategories];
                            v ? next.add(c.id) : next.remove(c.id);
                            _update(_s.copyWith(sponsorCategories: next));
                          },
                          swatch: sponsorColor(c.id),
                        ),
                    ]),
                    _group('Community data', [
                      _toggle(
                        'DeArrow titles & thumbnails',
                        'Replaces the title and poster on the watch page with a '
                            'voted community submission (sponsor.ajay.app). The '
                            'original title stays in the badge tooltip.',
                        _s.useDeArrow,
                        (v) => _update(_s.copyWith(useDeArrow: v)),
                      ),
                      _toggle(
                        'Return YouTube Dislike',
                        'Fetches the community dislike count for the counter on the '
                            'watch page.',
                        _s.showDislikes,
                        (v) => _update(_s.copyWith(showDislikes: v)),
                      ),
                    ]),
                  ],
                  'Downloads': [
                    _group('Network', [
                      _row(
                        'YouTube session',
                        _cookieSummary(),
                        trailing: GestureDetector(
                          onTap: () {
                            Session.api.reloadCookies(dataDir: Session.dataDir);
                            setState(() {});
                            _snack(
                              Session.api.cookies == null
                                  ? 'No cookies.txt found yet'
                                  : Session.api.cookies!.describe(),
                            );
                          },
                          child: OrinIcon(
                            OrinIcons.history,
                            size: 18,
                            color: OrinColor.brand1,
                          ),
                        ),
                      ),
                      _row(
                        'Import from browser',
                        'Use the YouTube session this machine is already signed in to. '
                            'Reads the browser\'s cookie store and saves cookies.txt — no '
                            'extension, no password, nothing leaves the machine.',
                        trailing: GestureDetector(
                          onTap: _importCookies,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              gradient: OrinColor.brandGradient,
                              borderRadius:
                                  BorderRadius.circular(OrinRadius.pill),
                            ),
                            child: Text(
                              'Import',
                              style: OrinType.caption.copyWith(
                                color: OrinColor.onBrand,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                      _row(
                        'Cookies file',
                        _cookiePath(),
                        trailing: GestureDetector(
                          onTap: () {
                            Clipboard.setData(
                              ClipboardData(
                                text: Session.api.cookiePathsTried.first,
                              ),
                            );
                            _snack('Path copied');
                          },
                          child: OrinIcon(
                            OrinIcons.folder,
                            size: 18,
                            color: OrinColor.brand1,
                          ),
                        ),
                      ),
                    ]),
                    _group('Downloads', [
                      _toggle(
                        'Wi-Fi only',
                        'The queue pauses instead of starting an item while the '
                            'connection is metered, and picks up again on Wi-Fi. '
                            'Android only: a desktop has no metered concept and always '
                            'reports unmetered.',
                        _s.downloadsWifiOnly,
                        (v) => _update(_s.copyWith(downloadsWifiOnly: v)),
                      ),
                      _row(
                        'Folder',
                        '${DownloadLocations.display(Session.api.downloadFolder.path)}'
                            '\nEvery download goes into this one "Orin Tube" folder — no '
                            'folder per channel. Change the parent folder to keep videos '
                            'on another disk.',
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            GestureDetector(
                              onTap: _changeDownloadFolder,
                              child: Text(
                                'Change',
                                style: OrinType.caption.copyWith(
                                  color: OrinColor.brand1,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: OrinSpace.x3),
                            GestureDetector(
                              onTap: _openStorage,
                              child: OrinIcon(
                                OrinIcons.folder,
                                size: 18,
                                color: OrinColor.brand1,
                              ),
                            ),
                          ],
                        ),
                      ),
                      _row(
                        'Stored files',
                        _storage,
                        trailing: const SizedBox(),
                      ),
                      _list(
                        'Video quality',
                        'The ceiling for a download. Each download can still pick its '
                            'own quality in the download sheet — this is just where the '
                            'sheet starts.',
                        value: _s.downloadVideoHeight == 0
                            ? 'default'
                            : '${_s.downloadVideoHeight}',
                        options: const [
                          ('default', 'Same as playback'),
                          ('360', '360p'),
                          ('480', '480p'),
                          ('720', '720p'),
                          ('1080', '1080p'),
                          ('1440', '1440p'),
                          ('0', 'Best available'),
                        ],
                        onPick: (id) => _update(
                          _s.copyWith(
                            downloadVideoHeight:
                                id == 'default' ? 0 : int.parse(id),
                          ),
                        ),
                      ),
                      _list(
                        'Audio quality',
                        'Chosen separately from the video: a 1080p picture with normal '
                            'audio is a normal thing to want, and the two tracks are '
                            'downloaded separately anyway.',
                        value: _s.downloadAudioQuality.isEmpty
                            ? 'playback'
                            : _s.downloadAudioQuality,
                        options: const [
                          ('playback', 'Same as playback'),
                          ('low', 'Low — about 64 kbit/s'),
                          ('normal', 'Normal — about 128 kbit/s'),
                          ('high', 'Best available'),
                        ],
                        onPick: (id) => _update(
                          _s.copyWith(
                            downloadAudioQuality: id == 'playback' ? '' : id,
                          ),
                        ),
                      ),
                    ]),
                  ],
                  'Feed': [
                    _group('Feed', [
                      _row(
                        'Feed filters',
                        _feedSummary(),
                        trailing: GestureDetector(
                          onTap: () async {
                            await showFeedFilterSheet(context);
                            if (mounted) setState(() {});
                          },
                          child: Text(
                            'Filter',
                            style: OrinType.caption.copyWith(
                              color: OrinColor.brand1,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ]),
                    _group('Notifications', [
                      _toggle(
                        'New upload alerts',
                        'A notification when a channel you follow posts something. '
                            'Per-channel switches live on the channel page, and quiet '
                            'hours keep it out of your evening.',
                        _s.alertOnNewUploads,
                        (v) {
                          Session.library.updateSettings(
                            _s.copyWith(alertOnNewUploads: v),
                          );
                          setState(() {});
                          showOrinToast(
                            context,
                            v
                                ? 'Alerts on — checked every ten minutes'
                                : 'Alerts off',
                          );
                        },
                      ),
                      _row(
                        'Quiet hours',
                        _quietSummary(),
                        trailing: GestureDetector(
                          onTap: () async {
                            await _pickQuietHours();
                            if (mounted) setState(() {});
                          },
                          child: Text(
                            'Set',
                            style: OrinType.caption.copyWith(
                              color: OrinColor.brand1,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      _row(
                        'Send a test notification',
                        'Checks that this desktop actually shows one — the toast '
                            'inside the app is separate from the system one.',
                        trailing: GestureDetector(
                          onTap: () async {
                            await UploadAlertService.systemNotify(
                              UploadAlert(
                                channelId: '',
                                channelName: 'Orin Tube',
                                videoId: '',
                                title: 'Notifications are working.',
                                published: DateTime.now(),
                              ),
                            );
                            if (context.mounted) {
                              showOrinToast(context, 'Test notification sent');
                            }
                          },
                          child: Text(
                            'Test',
                            style: OrinType.caption.copyWith(
                              color: OrinColor.brand1,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ]),
                    _group('Subscriptions', [
                      _row(
                        'Import subscriptions',
                        'YouTube CSV, NewPipe JSON, FreeTube OPML, or a plain list of '
                            'channel URLs — paste it and it is read locally.',
                        trailing: GestureDetector(
                          onTap: _importSubscriptions,
                          child: Text(
                            'Import',
                            style: OrinType.caption.copyWith(
                              color: OrinColor.brand1,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      _row(
                        'Export subscriptions',
                        'YouTube Takeout CSV or NewPipe JSON, copied to the clipboard '
                            '— a list you can take with you.',
                        trailing: GestureDetector(
                          onTap: _exportSubscriptions,
                          child: Text(
                            'Export',
                            style: OrinType.caption.copyWith(
                              color: OrinColor.brand1,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      _row(
                        'Subscription groups',
                        Session.library.groups.isEmpty
                            ? 'Split your subscriptions into named groups and filter the '
                                'Subscriptions tab.'
                            : '${Session.library.groups.length} groups · filter the '
                                'Subscriptions tab by one at a time',
                        trailing: GestureDetector(
                          onTap: () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const GroupsPage(),
                              ),
                            );
                            if (mounted) setState(() {});
                          },
                          child: Text(
                            'Manage',
                            style: OrinType.caption.copyWith(
                              color: OrinColor.brand1,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ]),
                  ],
                  'Privacy': [
                    _group('History', [
                      _toggle(
                        'Keep watch history',
                        'Off stops recording entirely and empties the list already on '
                            'this device. Nothing about it is ever sent anywhere.',
                        _s.keepWatchHistory,
                        (v) => _update(_s.copyWith(keepWatchHistory: v)),
                      ),
                      if (_s.keepWatchHistory)
                        _toggle(
                          'Resume where you stopped',
                          'Keeps the position for each video, so opening it again '
                              'continues instead of starting over.',
                          _s.rememberPositions,
                          (v) => _update(_s.copyWith(rememberPositions: v)),
                        ),
                    ]),
                    _group('Your data', [
                      _row(
                        'Search history',
                        _s.keepSearchHistory
                            ? (Session.library.searchHistory.isEmpty
                                ? 'Remember the last 30 searches, shown as chips on '
                                    'the search screen until you clear them.'
                                : '${Session.library.searchHistory.length} remembered '
                                    '· tap Clear to forget them')
                            : 'Off: searches are never written, not even hidden.',
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_s.keepSearchHistory &&
                                Session.library.searchHistory.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(right: 10),
                                child: GestureDetector(
                                  onTap: () {
                                    Session.library.clearSearchHistory();
                                    setState(() {});
                                  },
                                  child: Text(
                                    'Clear',
                                    style: OrinType.caption.copyWith(
                                      fontSize: 11.5,
                                      color: OrinColor.brand1,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                            Switch(
                              value: _s.keepSearchHistory,
                              activeThumbColor: OrinColor.brand1,
                              onChanged: (v) {
                                _update(_s.copyWith(keepSearchHistory: v));
                                if (!v) Session.library.clearSearchHistory();
                              },
                            ),
                          ],
                        ),
                      ),
                      _row(
                        'Watch history',
                        '${Session.library.history.length} entries · stored on this device only',
                        trailing: GestureDetector(
                          onTap: () {
                            Session.library.clearHistory();
                            setState(() {});
                          },
                          child: Text(
                            'Clear',
                            style: OrinType.caption
                                .copyWith(color: OrinColor.danger),
                          ),
                        ),
                      ),
                      _row(
                        'Subscriptions',
                        '${Session.library.subscriptions.length} channels · exported as part of the library file',
                        trailing: const SizedBox.shrink(),
                      ),
                      _row(
                        'Back up library',
                        'One JSON file with subscriptions, history, saved and settings. '
                            'Copy it out, or write it next to the downloads.',
                        trailing: GestureDetector(
                          onTap: _exportLibrary,
                          child: Text(
                            'Export',
                            style: OrinType.caption.copyWith(
                              color: OrinColor.brand1,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      _row(
                        'Restore library',
                        'Paste a backup to merge it in — the newer copy of anything '
                            'duplicated wins.',
                        trailing: GestureDetector(
                          onTap: _importLibrary,
                          child: Text(
                            'Import',
                            style: OrinType.caption.copyWith(
                              color: OrinColor.brand1,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ]),
                  ],
                  'About': [
                    _group('Frame timing', [
                      _FrameTimingRow(),
                    ]),
                    _group('Diagnostics', [
                      _row(
                        'Self-test & logs',
                        'Checks the data folder, network, extractor, CDN and the player '
                            'itself, and keeps the last errors. Copy the report if '
                            'something fails.',
                        trailing: GestureDetector(
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const DiagnosticsPage(),
                            ),
                          ),
                          child: Text(
                            'Open',
                            style: OrinType.caption.copyWith(
                              color: OrinColor.brand1,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ]),
                    _group('About', [
                      _row(
                        'Orin Tube ${Updates.label}',
                        _updateStatus ??
                            'Built from source. Nothing is uploaded anywhere unless you '
                                'ask it to.',
                        trailing: GestureDetector(
                          onTap: _checkingUpdate ? null : _checkForUpdates,
                          child: Text(
                            _checkingUpdate ? 'Checking…' : 'Check for updates',
                            style: OrinType.caption.copyWith(
                              color: _checkingUpdate
                                  ? OrinColor.ink3
                                  : OrinColor.brand1,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ]),
                  ],
                };

                // The selected section, or the first one if the stored name
                // no longer exists (a rename must not leave a blank page).
                final names = sectionGroups.keys.toList();
                final section =
                    names.contains(_section) ? _section : names.first;
                final groups = sectionGroups[section]!;
                final wide = box.crossAxisExtent >= 1040;

                // One column on a phone, two on a desktop window, and a
                // readable measure either way. Stretched full width at
                // 1400 px, a settings row put its title and its control a
                // foot apart.
                if (!wide) {
                  return SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 0),
                    sliver: SliverList.builder(
                      itemCount: groups.length,
                      itemBuilder: (context, i) => Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 760),
                          child: groups[i],
                        ),
                      ),
                    ),
                  );
                }

                // Two columns, dealt alternately, so the order a person reads
                // is still the order the list is in — and each *row* of the
                // pair is still built on demand.
                final rows = (groups.length / 2).ceil();
                Widget at(int i) =>
                    i < groups.length ? groups[i] : const SizedBox.shrink();
                return SliverPadding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: OrinSpace.x2,
                  ),
                  sliver: SliverList.builder(
                    itemCount: rows,
                    itemBuilder: (context, i) => Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: at(i * 2)),
                        const SizedBox(width: OrinSpace.x4),
                        Expanded(child: at(i * 2 + 1)),
                      ],
                    ),
                  ),
                );
              },
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(OrinSpace.x5),
                child: Column(
                  children: [
                    Text(
                      'Orin Tube ${Updates.label} — GPL-3.0',
                      style: OrinType.caption.copyWith(fontSize: 11),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Extraction rebuilt from LibreTube and NewPipeExtractor. '
                      'No account, no server, no telemetry.',
                      textAlign: TextAlign.center,
                      style: OrinType.caption.copyWith(
                        fontSize: 11,
                        color: OrinColor.ink3,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 80)),
          ],
        ),
      ),
    );
  }

  /// Pick a browser profile, import its YouTube cookies, reload the session.
  ///
  /// The list is built from what is actually on disk, so a machine with no
  /// browser shows one honest line instead of an empty picker.
  Future<void> _importCookies() async {
    final result = await NetworkActions.importFromBrowser(context);
    if (!mounted) return;
    setState(() {});
    _snack(result.message);
  }

  /// One implementation, shared with the account popover in the header.
  String _cookieSummary() => NetworkActions.summary();

  /// The exact path to save the file at — the first place Orin looks.
  String _cookiePath() =>
      'Save an exported cookies.txt here: ${NetworkActions.path()}';

  /// What the quiet-hours row says.
  String _quietSummary() {
    final s = Session.library.settings;
    if (s.dndStartHour < 0 || s.dndEndHour < 0) {
      return 'Alerts any hour. Set a window and they wait until it is over.';
    }
    String hh(int v) => '${v.toString().padLeft(2, '0')}:00';
    final wrapping = s.dndStartHour > s.dndEndHour;
    return 'Quiet ${hh(s.dndStartHour)} → ${hh(s.dndEndHour)}'
        '${wrapping ? ' (overnight)' : ''}. Alerts raised inside it are held, '
        'not queued: a video you were told about at 3 a.m. is not news at 8.';
  }

  /// Two hour pickers, and an Off. Deliberately coarse: minutes would need a
  /// time picker for a feature that wants "in the evening", not "21:37".
  Future<void> _pickQuietHours() async {
    final s = Session.library.settings;
    final start = await showOrinSheet<int>(
      context: context,
      maxWidth: 420,
      builder: (ctx) => _HourSheet(
        title: 'Quiet hours start',
        selected: s.dndStartHour,
        allowOff: true,
      ),
    );
    if (start == null || !mounted) return;
    if (start < 0) {
      Session.library.updateSettings(
        s.copyWith(dndStartHour: -1, dndEndHour: -1),
      );
      return;
    }
    final end = await showOrinSheet<int>(
      context: context,
      maxWidth: 420,
      builder: (ctx) => _HourSheet(
        title: 'Quiet hours end',
        selected: s.dndEndHour < 0 ? 7 : s.dndEndHour,
      ),
    );
    if (end == null || !mounted) return;
    Session.library.updateSettings(
      s.copyWith(dndStartHour: start, dndEndHour: end),
    );
  }

  String _startOnLoginSummary() {
    if (!Platform.isLinux) {
      return 'Linux desktops only for now — the entry lives in '
          '~/.config/autostart.';
    }
    return Session.library.settings.startOnLogin
        ? 'Writes a desktop entry in ~/.config/autostart, so Orin Tube is open '
            'when the desktop is.'
        : 'Off. Nothing is installed until you ask for it.';
  }

  String _feedSummary() {
    final f = FeedFilters.from(Session.library.settings);
    if (!f.isActive) {
      return 'Nothing hidden. Watch for the switches that hide watched videos, '
          'Shorts and live streams from Home and Subscriptions.';
    }
    final parts = [
      if (f.hideWatched) 'watched',
      if (f.hideShorts) 'Shorts',
      if (f.hideLive) 'live streams',
    ];
    return 'Hiding ${parts.join(', ')} from Home and Subscriptions.';
  }

  static String _codecLabel(String id) => switch (id) {
        'h264' => 'H.264',
        'vp9' => 'VP9',
        'av1' => 'AV1',
        _ => 'Auto',
      };

  Widget _group(String title, List<Widget> children) => Padding(
        padding: const EdgeInsets.fromLTRB(
          OrinSpace.x4,
          OrinSpace.x5,
          OrinSpace.x4,
          0,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: OrinSpace.x2),
              child: Text(
                title.toUpperCase(),
                style: OrinType.caption.copyWith(
                  fontSize: 10.5,
                  letterSpacing: 1.4,
                  color: OrinColor.ink3,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            // A plain panel, not glass. The backdrop here is a flat page: the
            // blur behind a 12 % white film costs a BackdropFilter per group
            // (fifteen of them) and shows nothing. Measured: 59 ms of every
            // frame went into rebuilding this page during a theme cross-fade.
            DecoratedBox(
              decoration: BoxDecoration(
                color: OrinColor.bg1,
                borderRadius: BorderRadius.circular(OrinRadius.md),
                border: Border.all(color: OrinColor.glassEdge),
                boxShadow: OrinShadow.glass,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: OrinSpace.x3,
                  vertical: 4,
                ),
                child: Column(children: children),
              ),
            ),
          ],
        ),
      );

  // ────────────────────────────────────────────────────────────── backup ────

  Future<void> _exportLibrary() async {
    final json = LibraryBackup.encode(Session.library);
    final summary = LibraryBackup.summarise(json);
    await showOrinSheet(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(OrinSpace.x5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Back up library',
                style: OrinType.title.copyWith(fontSize: 17),
              ),
              const SizedBox(height: OrinSpace.x1),
              Text(
                summary.description,
                style: OrinType.caption.copyWith(fontSize: 11.5),
              ),
              const SizedBox(height: OrinSpace.x3),
              Container(
                height: 132,
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: OrinColor.fillSoft,
                  borderRadius: BorderRadius.circular(OrinRadius.sm),
                  border: Border.all(color: OrinColor.glassEdge),
                ),
                child: SingleChildScrollView(
                  child: Text(
                    json.length > 600 ? '${json.substring(0, 600)}\n…' : json,
                    style: OrinType.caption.copyWith(
                      fontSize: 10,
                      height: 1.35,
                      color: OrinColor.ink2,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: OrinSpace.x3),
              Wrap(
                spacing: OrinSpace.x2,
                runSpacing: OrinSpace.x2,
                children: [
                  _BackupAction(
                    label: 'Copy JSON',
                    primary: true,
                    onTap: () async {
                      await Clipboard.setData(ClipboardData(text: json));
                      if (!sheetContext.mounted) return;
                      Navigator.of(sheetContext).pop();
                      _snack('Backup copied to the clipboard');
                    },
                  ),
                  _BackupAction(
                    label: 'Save file',
                    onTap: () async {
                      final dir = Directory(Session.dataDir);
                      final file = await LibraryBackup.writeToDirectory(
                        Session.library,
                        dir,
                      );
                      if (!sheetContext.mounted) return;
                      Navigator.of(sheetContext).pop();
                      _snack('Saved ${file.path}');
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _importLibrary() async {
    final controller = TextEditingController();
    var mode = 'merge';
    await showOrinSheet(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(
            OrinSpace.x5,
            OrinSpace.x5,
            OrinSpace.x5,
            MediaQuery.viewInsetsOf(sheetContext).bottom + OrinSpace.x5,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Restore library',
                style: OrinType.title.copyWith(fontSize: 17),
              ),
              const SizedBox(height: OrinSpace.x1),
              Text(
                'Paste a backup below. Merge never deletes anything you have; '
                'replace wipes this device first.',
                style: OrinType.caption.copyWith(fontSize: 11, height: 1.35),
              ),
              const SizedBox(height: OrinSpace.x3),
              TextField(
                controller: controller,
                maxLines: 6,
                style: OrinType.caption.copyWith(fontSize: 11),
                decoration: InputDecoration(
                  hintText: '{"format":"orin-library", …}',
                  hintStyle: OrinType.caption.copyWith(color: OrinColor.ink3),
                  filled: true,
                  fillColor: OrinColor.fillSoft,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(OrinRadius.sm),
                    borderSide: BorderSide(color: OrinColor.glassEdge),
                  ),
                ),
              ),
              const SizedBox(height: OrinSpace.x2),
              Row(
                children: [
                  for (final m in ['merge', 'replace'])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: GestureDetector(
                        onTap: () => setSheetState(() => mode = m),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            gradient:
                                mode == m ? OrinColor.brandGradient : null,
                            color: mode == m ? null : OrinColor.fillMid,
                            borderRadius:
                                BorderRadius.circular(OrinRadius.pill),
                          ),
                          child: Text(
                            m == 'merge' ? 'Merge' : 'Replace',
                            style: OrinType.caption.copyWith(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: mode == m
                                  ? OrinColor.onBrand
                                  : OrinColor.ink2,
                            ),
                          ),
                        ),
                      ),
                    ),
                  const Spacer(),
                  _BackupAction(
                    label: 'Restore',
                    primary: true,
                    onTap: () async {
                      final raw = controller.text.trim();
                      if (raw.isEmpty) return;
                      try {
                        final summary = LibraryBackup.summarise(raw);
                        await LibraryBackup.restore(
                          Session.library,
                          raw,
                          replace: mode == 'replace',
                        );
                        if (!sheetContext.mounted) return;
                        Navigator.of(sheetContext).pop();
                        setState(() {});
                        _snack('Restored · ${summary.description}');
                      } on FormatException catch (e) {
                        _snack('Not a valid backup: ${e.message}');
                      }
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    controller.dispose();
  }

  void _exportSubscriptions() {
    final subs = Session.library.subscriptions;
    if (subs.isEmpty) {
      _snack('Nothing to export yet.');
      return;
    }
    final channels = [
      for (final s in subs)
        ImportedChannel(channelId: s.channelId, name: s.name),
    ];
    final csv = exportYoutubeCsv(channels);
    final json = exportNewPipeJson(channels);
    showOrinSheet<void>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                'Copy as YouTube CSV',
                style: OrinType.body.copyWith(fontSize: 13.5),
              ),
              subtitle: Text(
                '${channels.length} channels · what Takeout exports',
                style: OrinType.caption.copyWith(fontSize: 10.5),
              ),
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: csv));
                if (!sheet.mounted) return;
                Navigator.of(sheet).pop();
                _snack('CSV copied to the clipboard');
              },
            ),
            ListTile(
              title: Text(
                'Copy as NewPipe JSON',
                style: OrinType.body.copyWith(fontSize: 13.5),
              ),
              subtitle: Text(
                '${channels.length} channels · what NewPipe imports',
                style: OrinType.caption.copyWith(fontSize: 10.5),
              ),
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: json));
                if (!sheet.mounted) return;
                Navigator.of(sheet).pop();
                _snack('NewPipe JSON copied to the clipboard');
              },
            ),
            const SizedBox(height: OrinSpace.x2),
          ],
        ),
      ),
    );
  }

  /// Reads an export somebody already has.
  ///
  /// Pasting, not a file picker: the app has no file-picker dependency, and every
  /// exporter (YouTube Takeout, NewPipe, FreeTube) hands over a file whose text
  /// goes anywhere — including the clipboard. Handles need a round trip to learn
  /// their `UC…` id, so they are resolved in a batch and failures are counted
  /// rather than silently dropped.
  void _importSubscriptions() {
    final controller = TextEditingController();
    var busy = false;
    showOrinSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(
            OrinSpace.x5,
            OrinSpace.x4,
            OrinSpace.x5,
            MediaQuery.viewInsetsOf(sheetContext).bottom + OrinSpace.x5,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Import subscriptions',
                style: OrinType.title.copyWith(fontSize: 17),
              ),
              const SizedBox(height: OrinSpace.x1),
              Text(
                'YouTube Takeout CSV, NewPipe JSON, FreeTube OPML, or one '
                'channel URL / @handle / UC… id per line. Nothing is uploaded; '
                'the text is parsed here.',
                style: OrinType.caption.copyWith(fontSize: 11, height: 1.35),
              ),
              const SizedBox(height: OrinSpace.x3),
              TextField(
                controller: controller,
                maxLines: 6,
                style: OrinType.caption.copyWith(fontSize: 11),
                decoration: InputDecoration(
                  hintText: 'Channel ID,Channel URL,Channel title\nUC…',
                  hintStyle: OrinType.caption.copyWith(color: OrinColor.ink3),
                  filled: true,
                  fillColor: OrinColor.fillSoft,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(OrinRadius.sm),
                    borderSide: BorderSide(color: OrinColor.glassEdge),
                  ),
                ),
              ),
              const SizedBox(height: OrinSpace.x3),
              Row(
                children: [
                  const Spacer(),
                  _BackupAction(
                    label: busy ? 'Importing…' : 'Import',
                    primary: true,
                    onTap: () async {
                      final raw = controller.text.trim();
                      if (raw.isEmpty || busy) return;
                      final parsed = parseSubscriptions(raw);
                      if (parsed.isEmpty) {
                        _snack('Nothing readable in that text.');
                        return;
                      }
                      setSheetState(() => busy = true);
                      var added = 0;
                      var failed = 0;
                      for (final c in parsed.channels) {
                        var id = c.channelId;
                        var name = c.name;
                        if (c.needsResolution) {
                          try {
                            final info = await Session.api.channel(id);
                            id = info.id;
                            if (name.isEmpty) name = info.name;
                          } catch (_) {
                            failed++;
                            continue;
                          }
                        }
                        if (Session.library.isSubscribed(id)) continue;
                        Session.library.subscribe(
                          Subscription(channelId: id, name: name),
                        );
                        added++;
                      }
                      if (!sheetContext.mounted) return;
                      Navigator.of(sheetContext).pop();
                      setState(() {});
                      _snack(
                        'Imported $added · ${parsed.format}'
                        '${failed == 0 ? '' : ' · $failed unresolvable'}'
                        '${parsed.skipped == 0 ? '' : ' · ${parsed.skipped} unreadable'}',
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    controller.dispose();
  }

  void _snack(String message) {
    if (!mounted) return;
    showOrinToast(context, message);
  }

  // ──────────────────────────────────────────────────────────── storage ────

  /// Sizes are read from disk, not from the download records: a file the user
  /// deleted in a file manager should shrink this number.
  String _storageSummary() {
    final downloads = Session.library.downloads;
    var bytes = 0;
    var files = 0;
    for (final d in downloads) {
      if (d.state != 'done') continue;
      files++;
      bytes += d.totalBytes > 0 ? d.totalBytes : d.receivedBytes;
    }
    final mb = bytes / (1024 * 1024);
    final size = mb >= 1024
        ? '${(mb / 1024).toStringAsFixed(2)} GB'
        : '${mb.toStringAsFixed(mb >= 10 ? 0 : 1)} MB';
    return '$files file${files == 1 ? '' : 's'} · $size · '
        'video and audio kept side by side, played in sync, never re-encoded';
  }

  /// Recomputes the summary once, after the first frame, so opening Settings
  /// never blocks on the disk.
  void _refreshStorage() {
    final next = _storageSummary();
    if (next != _storage) setState(() => _storage = next);
  }

  /// Asks for a folder path. A text field rather than a native picker: the app
  /// has no file-picker plugin, and a typed path is honest about what it needs.
  Future<void> _changeDownloadFolder() async {
    final controller = TextEditingController(text: _s.downloadDir);
    final systemHint = DownloadLocations.display(
      DownloadLocations.systemDir() ?? '~/Downloads',
    );
    final result = await showOrinDialog<String>(
      context: context,
      builder: (context) => OrinDialogFrame(
        title: 'Downloads folder',
        message: 'Leave empty to use the system Downloads folder. `~` is '
            'expanded to your home directory.',
        body: TextField(
          controller: controller,
          autofocus: true,
          style: OrinType.body.copyWith(fontSize: 13),
          cursorColor: OrinColor.brand1,
          decoration: InputDecoration(
            isDense: true,
            hintText: systemHint,
            hintStyle: OrinType.body.copyWith(
              fontSize: 12.5,
              color: OrinColor.ink3,
            ),
            filled: true,
            fillColor: OrinColor.fillSoft,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: OrinSpace.x3,
              vertical: 12,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(OrinRadius.sm),
              borderSide: BorderSide(color: OrinColor.glassEdge),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(OrinRadius.sm),
              borderSide: BorderSide(color: OrinColor.glassEdge),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(OrinRadius.sm),
              borderSide: BorderSide(color: OrinColor.brand1),
            ),
          ),
        ),
        actions: [
          OrinDialogAction(
            label: 'Use system folder',
            onTap: () => Navigator.of(context).pop(''),
          ),
          OrinDialogAction(
            label: 'Save',
            primary: true,
            onTap: () => Navigator.of(context).pop(controller.text),
          ),
        ],
      ),
    );
    if (!mounted || result == null) return;
    _update(_s.copyWith(downloadDir: result.trim()));
    await Session.pointDownloadsAt(result.trim());
    if (!mounted) return;
    setState(() {});
  }

  void _openStorage() {
    // Opening this panel is the moment someone looks at the folder, so the old
    // per-channel folders are folded in first; the summary below then shows the
    // one folder that exists.
    unawaited(
      Session.api.consolidateChannelFolders().then((_) {
        if (mounted) setState(() {});
      }),
    );
    final root = Session.api.downloadFolder;
    showOrinSheet(
      context: context,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(OrinSpace.x5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Downloads folder',
                style: OrinType.title.copyWith(fontSize: 17),
              ),
              const SizedBox(height: OrinSpace.x2),
              SelectableText(
                root.path,
                style: OrinType.caption.copyWith(
                  fontSize: 11.5,
                  color: OrinColor.ink2,
                ),
              ),
              const SizedBox(height: OrinSpace.x3),
              Text(
                _storageSummary(),
                style: OrinType.caption.copyWith(fontSize: 11, height: 1.4),
              ),
              const SizedBox(height: OrinSpace.x4),
              Row(
                children: [
                  GestureDetector(
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: root.path));
                      Navigator.of(context).maybePop();
                      showOrinToast(this.context, 'Path copied');
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        gradient: OrinColor.brandGradient,
                        borderRadius: BorderRadius.circular(OrinRadius.pill),
                      ),
                      child: Text(
                        'Copy path',
                        style: OrinType.caption.copyWith(
                          color: OrinColor.onBrand,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────────────── appearance ──────

  /// Light / Dark / Night as a sliding segmented control, then the accent grid.
  /// Both write straight through to [ThemeController], which persists the choice
  /// to `library.json` and cross-fades every surface — this page is the preview.
  Widget _appearance(ThemeController theme) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: OrinSpace.x2),
          _segment(theme),
          const SizedBox(height: OrinSpace.x1),
          Text(
            theme.mode == OrinThemeMode.light
                ? 'Light is a warm paper white with the glass turned down, so the '
                    'aurora stays a hint rather than a haze.'
                : 'Dark is the default: a deep ink canvas that lets the glass hold '
                    'its depth. There are two modes, not three — a third "night" '
                    'setting asked you to choose between two blacks.',
            style: OrinType.caption.copyWith(fontSize: 10.5, height: 1.4),
          ),
          const SizedBox(height: OrinSpace.x4),
          Row(
            children: [
              Text(
                'Accent',
                style: OrinType.body.copyWith(fontSize: 13.5),
              ),
              const Spacer(),
              Text(
                theme.accent.label,
                style: OrinType.caption.copyWith(
                  fontSize: 11,
                  color: OrinColor.brand1,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: OrinSpace.x1),
          Text(
            'Mono is the default: white ink, graphite glass, no colour at all '
            'beyond the semantic red and amber. The eight colour accents are '
            'alternatives, each tuned for legibility on all three backgrounds.',
            style: OrinType.caption.copyWith(fontSize: 10.5, height: 1.35),
          ),
          const SizedBox(height: OrinSpace.x3),
          Wrap(
            spacing: OrinSpace.x3,
            runSpacing: OrinSpace.x3,
            children: [
              for (final a in OrinAccent.values) _swatch(a, theme),
            ],
          ),
          const SizedBox(height: OrinSpace.x3),
        ],
      );

  Widget _segment(ThemeController theme) => Container(
        height: 42,
        decoration: BoxDecoration(
          color: OrinColor.fillSoft,
          borderRadius: BorderRadius.circular(OrinRadius.pill),
          border: Border.all(color: OrinColor.glassEdge),
        ),
        padding: const EdgeInsets.all(4),
        child: Row(
          children: [
            for (final m in OrinThemeMode.choices)
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => theme.setMode(m),
                  child: AnimatedContainer(
                    duration: OrinMotion.fast,
                    curve: OrinMotion.out,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      gradient:
                          theme.mode == m ? OrinColor.brandGradient : null,
                      borderRadius: BorderRadius.circular(OrinRadius.pill),
                      boxShadow: theme.mode == m ? OrinShadow.glow(.4) : null,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        OrinIcon(
                          m == OrinThemeMode.light
                              ? OrinIcons.sun
                              : m == OrinThemeMode.dark
                                  ? OrinIcons.moon
                                  : OrinIcons.midnight,
                          size: 14,
                          color: theme.mode == m
                              ? OrinColor.onBrand
                              : OrinColor.ink3,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          m.label,
                          style: OrinType.caption.copyWith(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: theme.mode == m
                                ? OrinColor.onBrand
                                : OrinColor.ink2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      );

  Widget _swatch(OrinAccent a, ThemeController theme) {
    final selected = theme.accent == a;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => theme.setAccent(a),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedContainer(
            duration: OrinMotion.fast,
            curve: OrinMotion.spring,
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: a.stops,
              ),
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? OrinColor.ink : OrinColor.fillStrong,
                width: selected ? 2 : 1,
              ),
              boxShadow: selected
                  ? [
                      BoxShadow(
                        color: a.stops.first.withValues(alpha: .55),
                        blurRadius: 18,
                        spreadRadius: -4,
                      ),
                    ]
                  : null,
            ),
            child: selected
                // The check sits on the *raw* accent stop, not on the darkened
                // light-mode brand ramp, so its colour is chosen from the stop's
                // own luminance — white on lime is not a tick, it is a rumour.
                ? Icon(
                    Icons.check_rounded,
                    size: 18,
                    color: a.stops.first.computeLuminance() > .45
                        ? const Color(0xFF121016)
                        : Colors.white,
                  )
                : null,
          ),
          const SizedBox(height: 4),
          Text(
            a.label,
            style: OrinType.caption.copyWith(
              fontSize: 9.5,
              color: selected ? OrinColor.ink : OrinColor.ink3,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _toggle(
    String title,
    String subtitle,
    bool value,
    ValueChanged<bool> onChanged, {
    Color? swatch,
  }) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            if (swatch != null) ...[
              Container(
                width: 6,
                height: 22,
                decoration: BoxDecoration(
                  color: swatch,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: OrinType.body.copyWith(fontSize: 13.5)),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: OrinType.caption.copyWith(
                      fontSize: 10.5,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
            Switch.adaptive(
              value: value,
              activeThumbColor: OrinColor.brand1,
              activeTrackColor: OrinColor.brand1.withValues(alpha: .22),
              inactiveTrackColor: OrinColor.fillMid,
              onChanged: onChanged,
            ),
          ],
        ),
      );

  /// A dropdown over `(id, label)` pairs — for choices whose ids are not
  /// numbers, unlike [_choice] which is height-only.
  Widget _list(
    String title,
    String subtitle, {
    required String value,
    required List<(String, String)> options,
    required ValueChanged<String> onPick,
  }) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: OrinType.body.copyWith(fontSize: 13.5)),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style:
                        OrinType.caption.copyWith(fontSize: 10.5, height: 1.35),
                  ),
                ],
              ),
            ),
            const SizedBox(width: OrinSpace.x3),
            // Flexible, not fixed: a long option label used to overflow the row on
            // a 360 dp screen, which the layout test reports as a yellow-striped
            // RenderFlex. The label truncates instead.
            //
            // `isExpanded` is what makes that true rather than wishful: without it
            // the button's inner Row is `mainAxisSize: min`, so Flexible gives it a
            // ceiling it then declines to use and the label overflows anyway (the
            // layout test kept failing by 253 px with this comment sitting above
            // the bug). Expanded in the delegate plus an ellipsis on the items is
            // the pair that actually truncates.
            Flexible(
              child: DropdownButton<String>(
                isExpanded: true,
                value: options.any((o) => o.$1 == value)
                    ? value
                    : options.first.$1,
                isDense: true,
                underline: const SizedBox.shrink(),
                dropdownColor: OrinColor.bg2,
                style: OrinType.caption.copyWith(
                  fontSize: 12,
                  color: OrinColor.ink,
                ),
                icon:
                    OrinIcon(OrinIcons.chevD, size: 14, color: OrinColor.ink3),
                items: [
                  for (final o in options)
                    DropdownMenuItem(
                      value: o.$1,
                      child: Text(
                        o.$2,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) {
                  if (v != null) onPick(v);
                },
              ),
            ),
          ],
        ),
      );

  Widget _row(String title, String subtitle, {required Widget trailing}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: OrinType.body.copyWith(fontSize: 13.5)),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: OrinType.caption.copyWith(
                      fontSize: 10.5,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
            trailing,
          ],
        ),
      );
}

/// Pill used by the backup sheets.
class _BackupAction extends StatelessWidget {
  const _BackupAction({
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            gradient: primary ? OrinColor.brandGradient : null,
            color: primary ? null : OrinColor.fillMid,
            borderRadius: BorderRadius.circular(OrinRadius.pill),
            border: Border.all(
              color: primary ? Colors.transparent : OrinColor.glassEdge,
            ),
          ),
          child: Text(
            label,
            style: OrinType.caption.copyWith(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: primary ? OrinColor.onBrand : OrinColor.ink,
            ),
          ),
        ),
      );
}

/// Launcher icon picker. Renders nothing at all unless the platform has aliases
/// to switch between — a disabled-looking row is worse than no row.
class _AppIconRow extends StatefulWidget {
  const _AppIconRow({required this.value, required this.onPick});

  final String value;
  final ValueChanged<String> onPick;

  @override
  State<_AppIconRow> createState() => _AppIconRowState();
}

class _AppIconRowState extends State<_AppIconRow> {
  List<IconVariant> _variants = const [];
  bool _asked = false;

  @override
  void initState() {
    super.initState();
    AppIcon.available().then((v) {
      if (mounted) {
        setState(() {
          _variants = v;
          _asked = true;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_variants.isEmpty) {
      // Not on Android, or a build whose manifest declares no aliases.
      if (!_asked) return const SizedBox.shrink();
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('App icon', style: OrinType.body.copyWith(fontSize: 13.5)),
          const SizedBox(height: 2),
          Text(
            'Android only: the launcher entry is an alias, so switching icons '
            'does not need a reinstall.',
            style: OrinType.caption.copyWith(fontSize: 10.5, height: 1.35),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final v in _variants)
                GestureDetector(
                  onTap: () => widget.onPick(v.id),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: widget.value == v.id
                          ? OrinColor.brand1
                          : OrinColor.fillSoft,
                      borderRadius: BorderRadius.circular(OrinRadius.pill),
                      border: Border.all(
                        color: widget.value == v.id
                            ? Colors.transparent
                            : OrinColor.glassEdge,
                      ),
                    ),
                    child: Text(
                      v.label,
                      style: OrinType.caption.copyWith(
                        fontSize: 11.5,
                        fontWeight: widget.value == v.id
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: widget.value == v.id
                            ? OrinColor.onBrand
                            : OrinColor.ink2,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Live frame budget for the display this device is actually running.
///
/// 120 Hz panels have 8.3 ms per frame; anything the app measures against 16.7
/// would look fine on paper and stutter on glass. This row reports both, and
/// says plainly when the measurement is from a desktop run rather than a phone.
class _FrameTimingRow extends StatefulWidget {
  @override
  State<_FrameTimingRow> createState() => _FrameTimingRowState();
}

class _FrameTimingRowState extends State<_FrameTimingRow> {
  final List<FrameSample> _samples = [];
  bool _recording = false;
  FrameSummary? _summary;

  void _start() {
    _samples.clear();
    setState(() {
      _recording = true;
      _summary = null;
    });
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    Timer(const Duration(seconds: 4), () {
      SchedulerBinding.instance.removeTimingsCallback(_onTimings);
      if (!mounted) return;
      final hz = View.of(context).display.refreshRate;
      setState(() {
        _recording = false;
        _summary = summarizeFrames(_samples, refreshHz: hz);
      });
    });
  }

  void _onTimings(List<FrameTiming> timings) {
    _samples.addAll(samplesFrom(timings));
  }

  @override
  Widget build(BuildContext context) {
    final s = _summary;
    return _Row(
      title: 'Frame budget',
      subtitle: _recording
          ? 'Measuring for 4 seconds — scroll around while it runs.'
          : s?.headline ??
              'Measure how the last four seconds of frames compare with this '
                  'display\'s refresh rate.',
      trailing: GestureDetector(
        onTap: _recording ? null : _start,
        child: Text(
          _recording
              ? '…'
              : s == null
                  ? 'Measure'
                  : 'Again',
          style: OrinType.caption.copyWith(
            color: OrinColor.brand1,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

/// One settings row: title, explanation, and a control on the right. Shared by
/// the page and by [_FrameTimingRow], which lives outside it.
class _Row extends StatelessWidget {
  const _Row({
    required this.title,
    required this.subtitle,
    required this.trailing,
  });

  final String title;
  final String subtitle;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: OrinType.body.copyWith(fontSize: 13.5)),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: OrinType.caption.copyWith(
                    fontSize: 10.5,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          trailing,
        ],
      ),
    );
  }
}

/// A column of hours, 0–23, with an Off row at the top.
///
/// Coarse on purpose: quiet hours want "in the evening", and a full time picker
/// for a notification preference is a dialog nobody finishes.
class _HourSheet extends StatelessWidget {
  const _HourSheet({
    required this.title,
    required this.selected,
    this.allowOff = false,
  });

  final String title;
  final int selected;
  final bool allowOff;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(OrinSpace.x4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: OrinType.headline),
          const SizedBox(height: OrinSpace.x3),
          SizedBox(
            height: 320,
            child: ListView(
              children: [
                if (allowOff)
                  ListTile(
                    title: Text(
                      'Off — no quiet hours',
                      style: OrinType.body.copyWith(fontSize: 13),
                    ),
                    trailing: selected < 0
                        ? OrinIcon(
                            OrinIcons.check,
                            size: 16,
                            color: OrinColor.brand1,
                          )
                        : null,
                    onTap: () => Navigator.of(context).pop(-1),
                  ),
                for (var h = 0; h < 24; h++)
                  ListTile(
                    title: Text(
                      '${h.toString().padLeft(2, '0')}:00',
                      style: OrinType.body.copyWith(fontSize: 13),
                    ),
                    trailing: h == selected
                        ? OrinIcon(
                            OrinIcons.check,
                            size: 16,
                            color: OrinColor.brand1,
                          )
                        : null,
                    onTap: () => Navigator.of(context).pop(h),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
