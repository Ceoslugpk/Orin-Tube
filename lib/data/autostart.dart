/// "Start when I log in", and nothing more than that.
///
/// Done by writing the same `~/.config/autostart` entry every desktop on Linux
/// reads, rather than by shelling out to a settings daemon that may not be
/// installed. It is reversible from the app (the toggle deletes the file), it is
/// inspectable by hand, and it fails quietly on a machine with no config
/// directory — which is the correct behaviour for a convenience.
///
/// Off by default. Installing a startup entry without being asked is not a
/// feature.
library;

import 'dart:io';

/// The file name, so the app can find and remove exactly what it wrote.
const autostartFileName = 'dev.orin.orintube.desktop';

/// The entry written for this binary. `Exec` points at the launch script the
/// packages install; a `flutter run` build points at the bundle instead.
String autostartEntry({required String exec}) => '''
[Desktop Entry]
Type=Application
Name=Orin Tube
Comment=Private, libre YouTube client
Exec=$exec
Icon=dev.orin.orintube
Terminal=false
Categories=AudioVideo;Video;Player;
X-GNOME-Autostart-enabled=true
''';

/// `~/.config/autostart` on Linux; null elsewhere (Windows and macOS would need
/// a registry key and a LaunchAgent, which is a later round's problem).
Directory? autostartDir({String? home, String? xdgConfigHome}) {
  if (!Platform.isLinux) return null;
  final config = xdgConfigHome ??
      Platform.environment['XDG_CONFIG_HOME'] ??
      '${home ?? Platform.environment['HOME'] ?? ''}/.config';
  if (config.isEmpty) return null;
  return Directory('$config/autostart');
}

/// Writes (or removes) the entry. Returns true when the file now exists.
///
/// [exec] is the command the session should run: the package's `/usr/bin/orin-tube`
/// when installed, the bundle's own binary when run from a build directory.
Future<bool> setStartOnLogin(
  bool enabled, {
  required String exec,
  Directory? dir,
}) async {
  final target = dir ?? autostartDir();
  if (target == null) return false;
  final file = File('${target.path}/$autostartFileName');
  try {
    if (!enabled) {
      if (await file.exists()) await file.delete();
      return false;
    }
    await target.create(recursive: true);
    await file.writeAsString(autostartEntry(exec: exec));
    return true;
  } catch (_) {
    return false;
  }
}

/// Whether the entry is there right now — read at launch so the switch shows the
/// truth even when the file was edited by hand.
Future<bool> startOnLoginEnabled({Directory? dir}) async {
  final target = dir ?? autostartDir();
  if (target == null) return false;
  try {
    return await File('${target.path}/$autostartFileName').exists();
  } catch (_) {
    return false;
  }
}

/// The command to put in `Exec`: the installed launcher when it exists, the
/// running binary otherwise.
String autostartExec() {
  final installed = File('/usr/bin/orin-tube');
  try {
    if (installed.existsSync()) return '/usr/bin/orin-tube';
  } catch (_) {}
  return Platform.resolvedExecutable;
}
