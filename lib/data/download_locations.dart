import 'dart:io';

/// Where a downloaded video goes.
///
/// Downloads used to land in the app's own data folder
/// (`~/.local/share/dev.orin.orintube/downloads` on Linux, and worse — a
/// `systemTemp` path when no override was given). A file the user asked to
/// download belongs in the folder the user's OS calls Downloads: it is easy to
/// find, it survives an app uninstall, and it is where every other downloader
/// puts things.
///
/// The lookup is done with the environment and the XDG config rather than a
/// plugin, so it behaves the same on a bare desktop, in a Flatpak, and in the
/// headless test harness. A value stored in Settings always wins.
class DownloadLocations {
  const DownloadLocations._();

  /// The OS folder for user downloads, or null when it cannot be determined.
  static String? systemDir([Map<String, String>? environment]) {
    final env = environment ?? Platform.environment;
    final home = env['HOME'] ?? env['USERPROFILE'];

    if (Platform.isWindows) {
      final profile = env['USERPROFILE'] ?? home;
      if (profile != null && profile.isNotEmpty) {
        return _join(profile, 'Downloads');
      }
      return null;
    }

    if (Platform.isMacOS || Platform.isLinux || Platform.isAndroid) {
      // XDG: the user may have moved their downloads folder, and the freedesktop
      // config records that. Reading it costs one small file and avoids creating
      // a second `.config` copy.
      final xdg = _xdgDownloadDir(env);
      if (xdg != null && xdg.isNotEmpty) return xdg;
      if (home != null && home.isNotEmpty) return _join(home, 'Downloads');
      return null;
    }

    return null;
  }

  /// The folder to actually use: the override when it is set and absolute,
  /// otherwise the system one, otherwise the app's own data folder.
  static String resolve({
    required String override,
    required String fallback,
    Map<String, String>? environment,
  }) {
    final trimmed = override.trim();
    if (trimmed.isNotEmpty) {
      // `~/Downloads` is the spelling a person types; the OS needs the expanded
      // form.
      return expandHome(trimmed, environment);
    }
    final system = systemDir(environment);
    if (system != null && system.isNotEmpty) return system;
    return fallback;
  }

  /// Expands a leading `~` against the home directory. Leaves anything else
  /// untouched, including a Windows path that starts with a drive letter.
  static String expandHome(String path, [Map<String, String>? environment]) {
    if (!path.startsWith('~')) return path;
    final env = environment ?? Platform.environment;
    final home = env['HOME'] ?? env['USERPROFILE'] ?? '';
    if (home.isEmpty) return path;
    final rest = path.substring(1);
    if (rest.isEmpty) return home;
    final cleared = rest.startsWith('/') || rest.startsWith(r'\')
        ? rest.substring(1)
        : rest;
    return _join(home, cleared);
  }

  /// A path that is safe to show a person: the home directory becomes `~`.
  static String display(String path, [Map<String, String>? environment]) {
    final env = environment ?? Platform.environment;
    final home = env['HOME'] ?? env['USERPROFILE'] ?? '';
    if (home.isEmpty) return path;
    final normalised = path.replaceAll('\\', '/');
    final normalisedHome = home.replaceAll('\\', '/');
    if (normalised == normalisedHome) return '~';
    if (normalised.startsWith('$normalisedHome/')) {
      return '~${normalised.substring(normalisedHome.length)}';
    }
    return path;
  }

  /// `file://` URI for the current folder, so the UI can hand it to the desktop
  /// without knowing which platform it is on.
  static Uri folderUri(String path) => Uri.directory(path);

  static String _join(String a, String b) => a.endsWith('/') || a.endsWith(r'\')
      ? '$a$b'
      : '$a${Platform.pathSeparator}$b';

  static String? _xdgDownloadDir(Map<String, String> env) {
    final configHome = env['XDG_CONFIG_HOME'];
    final home = env['HOME'];
    final base = (configHome != null && configHome.isNotEmpty)
        ? configHome
        : (home == null ? null : _join(home, '.config'));
    if (base == null) return null;

    for (final name in const ['user-dirs.dirs', 'user-dirs.defaults']) {
      final file = File(_join(base, name));
      try {
        if (!file.existsSync()) continue;
        for (final line in file.readAsLinesSync()) {
          final trimmed = line.trim();
          if (!trimmed.startsWith('XDG_DOWNLOAD_DIR')) continue;
          final eq = trimmed.indexOf('=');
          if (eq < 0) continue;
          var value = trimmed.substring(eq + 1).trim();
          if (value.length >= 2 &&
              value.startsWith('"') &&
              value.endsWith('"')) {
            value = value.substring(1, value.length - 1);
          }
          // The file uses `$HOME` literally.
          value = value.replaceAll(r'$HOME', home ?? '');
          return value.replaceAll('\\', '');
        }
      } catch (_) {
        // unreadable config is not an error: fall back to ~/Downloads
      }
    }
    return null;
  }
}
