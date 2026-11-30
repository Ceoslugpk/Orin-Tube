import 'dart:io';

/// Where the app keeps its own files, without needing a plugin to find out.
///
/// `path_provider` is used by `main.dart` when it is available (Android/iOS);
/// this fallback covers desktop and any platform where the plugin is missing, so
/// `Library` never has to guess and the headless tools can point at a temp dir.
class AppDirs {
  static String resolve({String? override}) {
    if (override != null && override.isNotEmpty) return override;

    final env = Platform.environment;
    if (Platform.isWindows) {
      final appData = env['APPDATA'] ?? env['LOCALAPPDATA'];
      if (appData != null) return '$appData${Platform.pathSeparator}OrinTube';
    }
    if (Platform.isMacOS) {
      final home = env['HOME'];
      if (home != null) {
        return '$home/Library/Application Support/OrinTube';
      }
    }
    final home = env['HOME'];
    if (home != null) {
      final xdg = env['XDG_DATA_HOME'];
      return '${xdg ?? '$home/.local/share'}/orintube';
    }
    return '${Directory.systemTemp.path}/orintube';
  }
}
