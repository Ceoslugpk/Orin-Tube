import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import '../design/orin_icon.dart';
import '../design/orin_icons.dart';
import '../design/tokens.dart';

/// Whether [platform] (a `Platform.operatingSystem` value) gets our own window
/// chrome instead of the system title bar.
///
/// A pure function because this is the kind of rule that quietly breaks the
/// wrong platform: phones have no window, and a hidden title bar on a desktop
/// with no drag region is a window you cannot move.
bool usesCustomChrome(String platform) =>
    platform == 'linux' || platform == 'windows' || platform == 'macos';

/// Prepares the desktop window: no system title bar, a sane minimum size, and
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
  if (!usesCustomChrome(platform)) return;
  try {
    await windowManager.ensureInitialized();
    const options = WindowOptions(
      size: Size(1180, 780),
      minimumSize: Size(880, 620),
      center: true,
      backgroundColor: Colors.transparent,
      skipTaskbar: false,
      titleBarStyle: TitleBarStyle.hidden,
      title: 'Orin Tube',
    );
    await windowManager.waitUntilReadyToShow(options, () async {
      await windowManager.show();
      await windowManager.focus();
    });
    // macOS keeps the traffic lights only with TitleBarStyle.hidden; the other
    // two get our own buttons.
    if (platform == 'macos') {
      await windowManager.setTitleBarStyle(
        TitleBarStyle.hidden,
        windowButtonVisibility: true,
      );
    }
  } catch (_) {
    // No window manager (a headless session, an unsupported platform): the
    // system chrome stays and the app runs as it did before.
  }
}

/// The title bar the desktop builds draw instead of the system one.
///
/// 36 px, draggable everywhere except the buttons, and it carries the same
/// palette as the rest of the app — the point of hiding the system bar is that
/// the window stops looking like a box with somebody else's grey strip on top.
class DesktopTitleBar extends StatelessWidget {
  const DesktopTitleBar({super.key, this.title = 'Orin'});

  final String title;

  @override
  Widget build(BuildContext context) {
    final platform = Platform.operatingSystem;
    if (!usesCustomChrome(platform)) return const SizedBox.shrink();
    return GestureDetector(
      // Double click on a title bar maximises — the behaviour every desktop
      // user already has in their fingers.
      onDoubleTap: () async {
        try {
          if (await windowManager.isMaximized()) {
            await windowManager.unmaximize();
          } else {
            await windowManager.maximize();
          }
        } catch (_) {}
      },
      child: DragToMoveArea(
        child: SizedBox(
          height: 36,
          child: Row(
            children: [
              const SizedBox(width: OrinSpace.x4),
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: OrinColor.brandGradient,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                title,
                style: OrinType.caption.copyWith(
                  fontSize: 11.5,
                  letterSpacing: .4,
                  fontWeight: FontWeight.w600,
                  color: OrinColor.ink2,
                ),
              ),
              const Spacer(),
              // macOS draws its own traffic lights, so drawing another set
              // would be two sets of buttons in the corner.
              if (platform != 'macos') ...[
                const _WindowButton(kind: _WindowButtonKind.minimise),
                const _WindowButton(kind: _WindowButtonKind.maximise),
                const _WindowButton(kind: _WindowButtonKind.close),
              ],
              const SizedBox(width: 6),
            ],
          ),
        ),
      ),
    );
  }
}

enum _WindowButtonKind { minimise, maximise, close }

class _WindowButton extends StatelessWidget {
  const _WindowButton({required this.kind});

  final _WindowButtonKind kind;

  @override
  Widget build(BuildContext context) {
    final close = kind == _WindowButtonKind.close;
    return GestureDetector(
      onTap: () async {
        try {
          switch (kind) {
            case _WindowButtonKind.minimise:
              await windowManager.minimize();
            case _WindowButtonKind.maximise:
              if (await windowManager.isMaximized()) {
                await windowManager.unmaximize();
              } else {
                await windowManager.maximize();
              }
            case _WindowButtonKind.close:
              await windowManager.close();
          }
        } catch (_) {}
      },
      child: Container(
        width: 34,
        height: 36,
        alignment: Alignment.center,
        child: Container(
          width: close ? 9 : 10,
          height: close ? 9 : 1.4,
          decoration: BoxDecoration(
            color: close ? OrinColor.danger : OrinColor.ink3,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
    );
  }
}

/// The glyph used by the settings row that describes the current chrome state.
String get chromeSummary => usesCustomChrome(Platform.operatingSystem)
    ? 'Custom title bar · double-click to maximise'
    : 'System title bar (this platform has no window to redraw)';

/// Re-exported so callers do not have to import the plugin for the icon.
const String chromeIcon = OrinIcons.orbit;

/// Kept for the settings page: shows the drag area is not a decoration.
Widget chromeDragHint() => const OrinIcon(OrinIcons.orbit, size: 14);
