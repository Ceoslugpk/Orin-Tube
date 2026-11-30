import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Source-level checks for the Android half of the app.
///
/// `flutter analyze` only looks at Dart, so nothing in the normal test loop can
/// see `android/app/src/main/kotlin`. That gap is not theoretical: a second
/// `companion object` in `OrinExtractor.kt` compiled fine locally, passed every
/// Dart gate, and only surfaced as `:app:compileDebugKotlin` failing after a
/// full Gradle build.
///
/// `tool/check_kotlin.sh` is the real check — it runs kotlinc. These are the
/// invariants worth guarding even when no Android SDK is installed, read as
/// plain text straight out of the repository.
void main() {
  const kotlinDir = 'android/app/src/main/kotlin/dev/orin/orintube';
  final files = <String>[
    '$kotlinDir/MainActivity.kt',
    '$kotlinDir/OrinExtractor.kt',
    '$kotlinDir/OrinPoToken.kt',
    '$kotlinDir/OrinIconAlias.kt',
    '$kotlinDir/OrinMediaSession.kt',
  ];

  late Map<String, String> sources;
  setUpAll(() {
    sources = {
      for (final f in files)
        if (File(f).existsSync()) f: File(f).readAsStringSync(),
    };
  });

  test('the Kotlin sources are where Gradle expects them', () {
    for (final f in files) {
      expect(File(f).existsSync(), isTrue, reason: '$f is missing');
      expect(sources[f], contains('package dev.orin.orintube'));
    }
  });

  test('no class declares more than one companion object', () {
    // The exact bug that broke the build: Kotlin allows one per class, and the
    // second is rejected with "Only one companion object is allowed per class".
    for (final MapEntry(key: path, value: src) in sources.entries) {
      // Anchored to an indented declaration, so the prose above (which says
      // "companion object" in a comment) is not counted.
      final companions = RegExp(
        r'^[ \t]+(private[ \t]+)?companion[ \t]+object\b',
        multiLine: true,
      ).allMatches(src).length;
      expect(
        companions,
        lessThanOrEqualTo(1),
        reason: '$path declares $companions companion objects',
      );
    }
  });

  test('the JS holder is a nested object, not a second companion', () {
    final src = sources['$kotlinDir/OrinExtractor.kt']!;
    expect(
      src,
      contains('private object Js {'),
      reason: 'PLAYER_FETCH_JS should live in a nested object',
    );
    // A file-level `object Js` would compile but lose access to the class.
    expect(RegExp(r'^object ', multiLine: true).hasMatch(src), isFalse);
  });

  test('the WebView JS payload is qualified and complete', () {
    final src = sources['$kotlinDir/OrinExtractor.kt'];
    expect(src, isNotNull);

    // Referenced through the nested object, never as a bare companion member.
    final bare = RegExp(r'(?<![\w.])PLAYER_FETCH_JS').allMatches(src!).length;
    expect(
      bare,
      1,
      reason: 'PLAYER_FETCH_JS should be declared once, unqualified',
    );
    expect(src, contains('evaluateJavascript(Js.PLAYER_FETCH_JS, null)'));

    // Kotlin would interpolate a stray `$` inside the raw string and hand the
    // page a mangled script, which fails silently at runtime.
    final payload = RegExp(r'val PLAYER_FETCH_JS = """(.*?)"""', dotAll: true)
        .firstMatch(src)
        ?.group(1);
    expect(payload, isNotNull, reason: 'no JS payload found');
    expect(payload, isNot(contains(r'$')));
    expect(payload, contains('OrinBridge.postPlayerJson'));
    expect(payload, contains("'/youtubei/v1/player?key='"));
    expect(payload, contains('INNERTUBE_CONTEXT'));
  });

  test('channel names agree with the Dart side', () {
    // A renamed channel does not throw — the call just never arrives, which is
    // the kind of failure that costs an afternoon.
    final kotlinEx = sources['$kotlinDir/OrinExtractor.kt']!;
    final kotlinActivity = sources['$kotlinDir/MainActivity.kt']!;
    final pipDart = File('lib/data/platform_pip.dart').readAsStringSync();

    expect(kotlinEx, contains('"tube.orin/extractor"'));
    expect(kotlinActivity, contains('"tube.orin/window"'));
    expect(pipDart, contains("'tube.orin/window'"));

    final dartBridge = File('lib/data/extractor_bridge.dart');
    if (dartBridge.existsSync()) {
      expect(dartBridge.readAsStringSync(), contains("'tube.orin/extractor'"));
    }
  });

  test('the manifest keeps what picture-in-picture needs', () {
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('android:supportsPictureInPicture="true"'));
    // Without these, PiP resizes the window by recreating the activity and the
    // player restarts mid-video.
    expect(manifest, contains('screenSize'));
    expect(manifest, contains('smallestScreenSize'));
    expect(manifest, contains('screenLayout'));
    expect(manifest, contains('android.permission.INTERNET'));
  });

  test('the poToken generator is reachable from the channel', () {
    final extractor = sources['$kotlinDir/OrinExtractor.kt'] ?? '';
    // A method that exists in Kotlin but not in the handler is invisible to
    // Dart, and the failure shows up as a silent MissingPluginException at
    // playback time rather than at build time.
    expect(extractor, contains('"poToken" ->'));
    expect(extractor, contains('OrinPoToken('));
  });

  test('the BotGuard page is bundled as an Android asset', () {
    final html = File('android/app/src/main/assets/po_token.html');
    expect(html.existsSync(), isTrue, reason: 'po_token.html is missing');
    final text = html.readAsStringSync();
    // The three functions OrinPoToken.kt calls by name. If LibreTube's glue is
    // ever swapped for a different BotGuard port these names change first.
    for (final fn in ['runBotGuard', 'obtainPoToken', 'loadBotGuard']) {
      expect(text, contains('function $fn'), reason: 'po_token.html lacks $fn');
    }
    final token = sources['$kotlinDir/OrinPoToken.kt'] ?? '';
    expect(token, contains('api/jnn/v1/Create'));
    expect(token, contains('api/jnn/v1/GenerateIT'));
  });

  test('every launcher icon variant has an alias in the manifest', () {
    // The Dart side asks the platform for the list, so a variant added to the
    // Kotlin map without a manifest alias would simply never appear — but the
    // reverse (an alias with no Kotlin entry) would leave an icon that cannot be
    // switched away from, which is worse.
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    final icons = ['IconDefault', 'IconMono', 'IconLight'];
    for (final icon in icons) {
      expect(
        manifest,
        contains('android:name=".$icon"'),
        reason: '$icon is missing from the manifest',
      );
      expect(
        manifest,
        contains('android:targetActivity=".MainActivity"'),
        reason: '$icon does not target MainActivity',
      );
    }
    final aliasSource = File('$kotlinDir/OrinIconAlias.kt').readAsStringSync();
    for (final label in ['default', 'mono', 'light']) {
      expect(aliasSource, contains('"$label" to'));
    }
    // The activity itself must not still carry the launcher filter, or the app
    // would have two launcher entries and the switcher would look broken.
    final launcherFilters = RegExp(
      r'category\.LAUNCHER',
    ).allMatches(manifest).length;
    expect(launcherFilters, icons.length);
  });

  test('the media notification does not invent semantic actions', () {
    // `0.1.0+27` did not build: `OrinMediaSession.action()` called
    // setSemanticAction(Notification.Action.SEMANTIC_ACTION_PLAY), and that
    // constant has never existed. `Notification.Action` carries the *messaging*
    // semantics — NONE, REPLY, MARK_AS_READ, MARK_AS_UNREAD, DELETE, ARCHIVE,
    // MUTE, THUMBS_UP, THUMBS_DOWN, CALL — and media transport is expressed as
    // PlaybackState action bits instead, which `publish()` already sets.
    //
    // `tool/check_kotlin.sh` catches this properly, with kotlinc and a real
    // android.jar. This test catches it in the ordinary Dart loop, where no
    // Android SDK is installed and the compile check cannot even start.
    final session = sources['$kotlinDir/OrinMediaSession.kt'] ?? '';
    expect(session, isNotEmpty);

    const real = {
      'SEMANTIC_ACTION_NONE',
      'SEMANTIC_ACTION_REPLY',
      'SEMANTIC_ACTION_MARK_AS_READ',
      'SEMANTIC_ACTION_MARK_AS_UNREAD',
      'SEMANTIC_ACTION_DELETE',
      'SEMANTIC_ACTION_ARCHIVE',
      'SEMANTIC_ACTION_MUTE',
      'SEMANTIC_ACTION_THUMBS_UP',
      'SEMANTIC_ACTION_THUMBS_DOWN',
      'SEMANTIC_ACTION_CALL',
    };
    // Mentions in a comment are how the next person learns why the call is
    // absent, so only code counts: strip comments first.
    final code = session
        .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
        .replaceAll(RegExp(r'//[^\n]*'), '');
    final usedInCode = RegExp(
      r'SEMANTIC_ACTION_[A-Z_]+',
    ).allMatches(code).map((m) => m.group(0)!).toSet();

    expect(
      usedInCode.difference(real),
      isEmpty,
      reason: 'these semantic actions do not exist in android.app.Notification'
          ' — check android.jar before adding one',
    );
    // And the reason it is absent has to be on the page, or someone adds it
    // back the moment the old build error is forgotten.
    expect(session, contains('setSemanticAction'));
    expect(session, contains('PlaybackState'));
  });

  test('the notification icon is a dedicated drawable, not the launcher one',
      () {
    // A small icon is drawn as a white silhouette. `R.mipmap.ic_launcher` is a
    // coloured disc, so it reached the status bar as a featureless blob.
    final session = sources['$kotlinDir/OrinMediaSession.kt'] ?? '';
    expect(session, contains('setSmallIcon(R.drawable.ic_stat_orin)'));
    expect(session, isNot(contains('setSmallIcon(R.mipmap')));
    final icons = Directory('android/app/src/main/res')
        .listSync()
        .whereType<Directory>()
        .where((d) => d.path.contains('drawable'))
        .expand((d) => d.listSync())
        .where((f) => f.path.endsWith('ic_stat_orin.png'))
        .toList();
    expect(icons, isNotEmpty, reason: 'tool/make_icons.py builds ic_stat_orin');
  });
}
