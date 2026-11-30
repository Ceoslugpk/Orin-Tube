/// Innertube client configurations.
///
/// VERIFIED 2026-11-27 against live YouTube (see docs/CONTENT_PIPELINE.md):
///   WEB / MWEB        → playabilityStatus UNPLAYABLE, needs poToken
///   ANDROID / IOS     → HTTP 400 (client versions rejected)
///   TVHTML5_SIMPLY…   → "no longer supported in this application or device"
///   ANDROID_VR        → OK, 27 direct URLs, SABR url, captions present
///
/// The ladder is ordered by "works today, cheapest first". When a client starts
/// failing, only this file changes — everything above it is client-agnostic.
class YtClient {
  const YtClient({
    required this.name,
    required this.version,
    this.deviceModel,
    this.androidSdk,
    this.userAgent,
    this.supportsPlayback = true,
    this.clientId,
    this.clientScreen,
    this.platform,
    this.deviceMake,
    this.osName,
    this.osVersion,
    this.useGapis = false,
  });

  final String name;
  final String version;
  final String? deviceModel;
  final int? androidSdk;
  final String? userAgent;
  final bool supportsPlayback;

  /// The numeric id YouTube uses in `X-Youtube-Client-Name` (1 WEB, 3 ANDROID,
  /// 5 IOS, 28 ANDROID_VR, 101 VISIONOS …).
  final int? clientId;

  /// `WATCH`/`EMBED` — a field every real Innertube client sends and a script
  /// usually forgets.
  final String? clientScreen;

  /// `MOBILE` for the app clients, absent for WEB.
  final String? platform;
  final String? deviceMake;
  final String? osName;
  final String? osVersion;

  /// Mobile clients are served from `youtubei.googleapis.com` (the "gapis"
  /// endpoint) rather than `www.youtube.com`. NewPipe routes every app client
  /// there, and it is where the visionOS/IOS player answers at all.
  final bool useGapis;

  Map<String, dynamic> context({
    String hl = 'en',
    String gl = 'US',
    String? visitorData,
  }) =>
      {
        'client': {
          'clientName': name,
          'clientVersion': version,
          if (clientScreen != null) 'clientScreen': clientScreen,
          if (platform != null) 'platform': platform,
          if (deviceMake != null) 'deviceMake': deviceMake,
          'hl': hl,
          'gl': gl,
          'utcOffsetMinutes': 0,
          if (deviceModel != null) 'deviceModel': deviceModel,
          if (osName != null) 'osName': osName,
          if (osVersion != null) 'osVersion': osVersion,
          if (androidSdk != null) 'androidSdkVersion': androidSdk,
          if (userAgent != null) 'userAgent': userAgent,
          // YouTube reads the visitor id from inside the client context for the
          // player endpoint. Sending it only at the top level (which used to be
          // the case here) makes a request look like a script rather than a
          // client — one of the signals behind "Sign in to confirm you're not a
          // bot".
          if (visitorData != null) 'visitorData': visitorData,
        },
      };

  /// Real clients announce themselves with these three headers; their absence
  /// is itself a bot signal.
  Map<String, String> headersFor({String? visitorData}) => {
        'User-Agent': userAgent ?? YtClients.desktopUserAgent,
        'Accept': 'application/json',
        'X-Youtube-Client-Name': '${clientId ?? 1}',
        'X-Youtube-Client-Version': version,
        if (visitorData != null) 'X-Goog-Visitor-Id': visitorData,
      };

  Map<String, String> get headers => headersFor();
}

abstract final class YtClients {
  static const desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  /// The playback clients, kept in step with NewPipeExtractor's
  /// `ClientsConstants` (libre-tube fork, January 2026). Version numbers are the
  /// client *identities* YouTube validates — a stale one is rejected outright
  /// (`HTTP 400`), which is what used to happen to IOS/ANDROID here.
  ///
  /// visionOS first: it is the client NewPipe reaches for by default
  /// (`fetchVisionOsClient`, unconditional and token-free), and it answers with
  /// plain DASH/HLS URLs. ANDROID_VR stays in the list because it still answers
  /// when visionOS is refused, but it is no longer the assumption.
  static const visionOs = YtClient(
    name: 'VISIONOS',
    version: '1.02',
    clientId: 101,
    clientScreen: 'WATCH',
    platform: 'MOBILE',
    deviceMake: 'Apple',
    deviceModel: 'RealityDevice14,1',
    osName: 'visionOS',
    osVersion: '25.6.0.23O471',
    useGapis: true,
    userAgent: 'com.google.visionos.youtube/1.02(RealityDevice14,1; U; '
        'CPU visionOS 25_6_0 like Mac OS X; US)',
  );

  static const androidVr = YtClient(
    name: 'ANDROID_VR',
    version: '1.60.19',
    clientId: 28,
    androidSdk: 32,
    deviceModel: 'Quest 3',
    userAgent:
        'com.google.android.apps.youtube.vr.oculus/1.60.19 (Linux; U; Android 12L; '
        'eureka-user Build/SQ3A.220605.009.A1) gzip',
  );

  static const ios = YtClient(
    name: 'IOS',
    version: '21.03.2',
    clientId: 5,
    clientScreen: 'WATCH',
    platform: 'MOBILE',
    deviceMake: 'Apple',
    deviceModel: 'iPhone16,2',
    osName: 'iPhone',
    osVersion: '18.7.2.22H124',
    useGapis: true,
    userAgent: 'com.google.ios.youtube/21.03.2(iPhone16,2; U; '
        'CPU iOS 18_7_2 like Mac OS X; US)',
  );

  static const android = YtClient(
    name: 'ANDROID',
    version: '21.03.36',
    clientId: 3,
    clientScreen: 'WATCH',
    platform: 'MOBILE',
    androidSdk: 35,
    deviceMake: 'Google',
    deviceModel: 'Pixel 9',
    osName: 'Android',
    osVersion: '15',
    useGapis: true,
    userAgent: 'com.google.android.youtube/21.03.36 (Linux; U; Android 15; US) gzip',
  );

  /// Browsing only in the plain ladder — playback on WEB needs a poToken, so it
  /// is reached through [playbackLadderWithToken] instead.
  static YtClient web(String clientVersion) => YtClient(
        name: 'WEB',
        version: clientVersion,
        clientId: 1,
        supportsPlayback: false,
      );

  /// Clients that accept a poToken in `serviceIntegrityDimensions`. WEB is the
  /// one NewPipe documents tokens for; ANDROID takes one too.
  static List<YtClient> tokenLadder(String webVersion) => [
        android,
        web(webVersion),
      ];

  /// Playback order. First success wins; failures are logged per client so a
  /// broken ladder is visible in the field, not just in a crash report.
  static List<YtClient> playbackLadder(String webVersion) => [
        visionOs,
        ios,
        android,
        androidVr,
        web(webVersion),
      ];
}
