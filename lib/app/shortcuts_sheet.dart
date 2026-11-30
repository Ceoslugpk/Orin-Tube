import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../design/orin_glass.dart';
import '../design/tokens.dart';
import '../design/orin_overlays.dart';

/// Every shortcut the app answers, in one sheet.
///
/// `Shift` + `?` is the convention: YouTube, Gmail, Slack and Figma all open a
/// cheat sheet on it, and YouTube's own help page lists it as a shortcut in its
/// right ([support.google.com](https://support.google.com/youtube/answer/7631406)).
/// A keyboard-driven player whose keys are only documented in a help page nobody
/// opens is a player with hidden features.
Future<void> showShortcutsSheet(BuildContext context) {
  // Through the shared dialog helper, so the scrim colour, the enter/exit
  // curves and the reduced-motion behaviour are the same as every other dialog
  // in the app. It used to carry its own barrier colour and its own two curves.
  return showOrinDialog<void>(
    context: context,
    builder: (context) =>
        _ShortcutsSheet(onClose: () => Navigator.of(context).pop()),
  );
}

/// True when [event] is the cheat-sheet chord: `Shift` + `?`.
///
/// Two spellings, because the platforms disagree about what key this is. A
/// widget test and an X11 desktop answer differently: GTK hands Flutter the
/// shifted *symbol* (`question`) rather than `slash` with shift held, so a check
/// for `slash && isShiftPressed` alone passes in tests and does nothing when a
/// person presses it. Both are the same intent, so both open the sheet.
bool isShortcutSheetChord(KeyEvent event) {
  if (event.logicalKey == LogicalKeyboardKey.question) return true;
  return event.logicalKey == LogicalKeyboardKey.slash &&
      HardwareKeyboard.instance.isShiftPressed;
}

class _ShortcutsSheet extends StatefulWidget {
  const _ShortcutsSheet({required this.onClose});

  final VoidCallback onClose;

  @override
  State<_ShortcutsSheet> createState() => _ShortcutsSheetState();
}

class _ShortcutsSheetState extends State<_ShortcutsSheet> {
  /// Grouped the way people learn them: playback first, then moving around, then
  /// the things you look up once.
  static const _groups = <(String, List<(String, String)>)>[
    (
      'Playback',
      [
        ('Space', 'Play / pause'),
        ('K', 'Play / pause'),
        ('J', 'Back 10 seconds'),
        ('L', 'Forward 10 seconds'),
        ('M', 'Mute'),
        ('↑ ↓', 'Volume ±5%'),
        ('F', 'Fullscreen'),
        ('Esc', 'Leave fullscreen, then the video'),
      ],
    ),
    (
      'Moving around',
      [
        ('← →', 'Seek ±10 seconds'),
        ('0 – 9', 'Jump to 0% – 90%'),
        ('Home / End', 'Start / last seconds'),
        ('C', 'Captions'),
        ('S', 'Sleep timer'),
        ('T', 'Chapters'),
      ],
    ),
    (
      'The app',
      [
        ('/', 'Search'),
        ('1 – 4', 'Home, Trends, Subscriptions, Library'),
        ('Ctrl + B', 'Collapse the sidebar'),
        ('Shift + ?', 'This list'),
      ],
    ),
  ];

  /// Escape closes it.
  ///
  /// Installed on `HardwareKeyboard` rather than as a `Focus` above the panel,
  /// and that is not fussiness: a `Focus` with `autofocus` only wins if nothing
  /// else already holds the focus, and in the running app something always does.
  /// The widget test passed while the real window ignored the key — the same
  /// lesson as the `question` keymap above, found the same way, from a
  /// screenshot.
  bool _onKey(KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      widget.onClose();
      return true;
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 720;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(OrinSpace.x4),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 620),
        child: OrinGlass(
          tier: OrinGlassTier.lg,
          radius: OrinRadius.lg,
          padding: const EdgeInsets.fromLTRB(
            OrinSpace.x5,
            OrinSpace.x4,
            OrinSpace.x4,
            OrinSpace.x4,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Keyboard shortcuts',
                      style: OrinType.title.copyWith(fontSize: 18),
                    ),
                  ),
                  _CloseButton(onTap: () => Navigator.of(context).pop()),
                ],
              ),
              const SizedBox(height: OrinSpace.x3),
              Flexible(
                child: SingleChildScrollView(
                  child: wide
                      // Three columns on a desktop, one on a phone: the same
                      // groups, no horizontal scrolling at 360 dp.
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final group in _groups)
                              Expanded(child: _Group(group: group)),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final group in _groups) _Group(group: group),
                          ],
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.group});

  final (String, List<(String, String)>) group;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: OrinSpace.x3, right: OrinSpace.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            group.$1.toUpperCase(),
            style: OrinType.caption.copyWith(
              fontSize: 10,
              letterSpacing: 1.1,
              fontWeight: FontWeight.w700,
              color: OrinColor.ink3,
            ),
          ),
          const SizedBox(height: OrinSpace.x2),
          for (final (keys, what) in group.$2)
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _KeyChip(keys: keys),
                  const SizedBox(width: OrinSpace.x2),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        what,
                        style: OrinType.caption.copyWith(
                          fontSize: 12,
                          color: OrinColor.ink2,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _KeyChip extends StatelessWidget {
  const _KeyChip({required this.keys});

  final String keys;

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minWidth: 46),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(
          color: OrinColor.fillSoft,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: OrinColor.glassEdge),
        ),
        child: Text(
          keys,
          textAlign: TextAlign.center,
          style: OrinType.caption.copyWith(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: OrinColor.ink,
          ),
        ),
      );
}

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'Close',
        child: GestureDetector(
          key: const Key('shortcuts-close'),
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: Text(
                'Esc',
                style: OrinType.caption.copyWith(
                  fontSize: 11,
                  color: OrinColor.ink3,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      );
}
