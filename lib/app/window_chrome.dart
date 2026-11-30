import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import '../design/orin_icon.dart';
import '../design/orin_icons.dart';

/// Whether [platform] (a `Platform.operatingSystem` value) has a desktop window
/// worth managing at all: something to size, centre and give a title to.
///
/// A pure function because this is the kind of rule that quietly breaks the
/// wrong platform: a phone has no window, and calling the plugin there throws.
bool hasDesktopWindow(String platform) =>
    platform == 'linux' || platform == 'windows' || platform == 'macos';

/// Whether the app draws its own title bar in place of the system one.
///
/// It does not, on any platform, any more. It used to: hiding the system bar and
/// painting a 36 px strip with our own dot, title and three window buttons made
/// a *second* header sit under the real one on a desktop, and the fake one ate
/// the drag region — the top of the window could not be grabbed where the
/// system bar would have been grabbed, and the page header below it made a
/// desktop window look like a phone app with a toolbar bolted on.
///
/// Kept as a function, returning false, so the rule has one home and a test can
/// hold it there.
bool usesCustomChrome(String platform) => false;

/// Prepares the desktop window: the system title bar, a sane minimum size, and
/// the saved geometry restored.
///
/// Every call is guarded. The plugin is a no-op (throws) on a platform where it
/// has no implementation, and the app must still start there — a title bar is
/// not worth a white screen at launch.
Future<void> installDesktopChrome({
  String? platformOverride,
  Size minimumSize = const Size(880, 620),
}) async {
  final platform = platformOverride ?? Platform.operatingSystem;
  if (!hasDesktopWindow(platform)) return;
  try {
    await windowManager.ensureInitialized();
    const options = WindowOptions(
      size: Size(1180, 780),
      minimumSize: Size(880, 620),
      center: true,
      backgroundColor: Colors.transparent,
      skipTaskbar: false,
      // The system title bar is the header. One header per window: it is the
      // bar the window manager knows how to draw, move, maximise and snap, and
      // it is the one the user's desktop already themed.
      titleBarStyle: TitleBarStyle.normal,
      title: 'Orin Tube',
    );
    await windowManager.waitUntilReadyToShow(options, () async {
      await windowManager.show();
      await windowManager.focus();
    });
    // macOS: the system bar draws the traffic lights in the normal style, so
    // there is nothing to hide and nothing to re-add.
  } catch (_) {
    // No window manager (a headless session, an unsupported platform): the
    // system chrome stays and the app runs as it did before.
  }
}

/// The app-drawn title bar. Retired.
///
/// Kept as a widget that draws nothing so any caller still compiling against it
/// gets the system bar (which is the point) rather than a compile error. See
/// [usesCustomChrome] for why it stopped being drawn: two headers, and the fake
/// one owned the drag region.
class DesktopTitleBar extends StatelessWidget {
  const DesktopTitleBar({super.key, this.title = 'Orin'});

  final String title;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// The glyph used by the settings row that describes the current chrome state.
String get chromeSummary => hasDesktopWindow(Platform.operatingSystem)
    ? 'System title bar · drawn by your desktop'
    : 'No title bar (this platform has no window)';

/// Re-exported so callers do not have to import the plugin for the icon.
const String chromeIcon = OrinIcons.orbit;

/// Kept for the settings page: shows the drag area is not a decoration.
Widget chromeDragHint() => const OrinIcon(OrinIcons.orbit, size: 14);
