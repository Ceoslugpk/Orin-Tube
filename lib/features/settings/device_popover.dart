import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../design/orin_icon.dart';
import '../../design/orin_icons.dart';
import '../../design/tokens.dart';
import '../settings/settings_page.dart';
import 'network_actions.dart';
import '../../design/orin_glass.dart';

/// What the account button in the header opens.
///
/// There is no account — the button used to do nothing at all, which is worse
/// than a wrong menu: a control that looks like a profile and is inert reads as
/// a broken app. It now opens the one thing this app actually needs from you:
/// the YouTube session, imported from the browser you are already signed into,
/// with the network state spelled out. It is the Network section of Settings,
/// where the question is asked (in the header, at the moment a video fails),
/// instead of six screens into Settings where it was.
Future<void> showDevicePopover(
  BuildContext context, {
  Offset? anchor,
}) {
  // An overlay entry, not a route.
  //
  // A non-opaque route makes Flutter snapshot the page underneath and composite
  // the card over that snapshot; a popover that only ever sits in one corner
  // does not need a second copy of a 1400 x 900 page, and on a software
  // rasteriser that copy is where ghosted text comes from. An overlay entry
  // lives in the same render tree as the page, costs one card, and dismisses the
  // same way. It is also why the card below is an opaque plate rather than a
  // `BackdropFilter`: blurring a page that does not change buys nothing.
  final overlay = Overlay.of(context, rootOverlay: true);
  final size = MediaQuery.sizeOf(context);
  final done = Completer<void>();
  late OverlayEntry entry;

  void remove() {
    if (entry.mounted) entry.remove();
    if (!done.isCompleted) done.complete();
  }

  entry = OverlayEntry(
    builder: (context) => _PopoverHost(
      anchor: anchor,
      width: size.width - 32 > 380 ? 380 : size.width - 32,
      onClosed: remove,
    ),
  );

  overlay.insert(entry);
  return done.future;
}

/// Owns the card's lifetime and the ways out of it: tap outside, the close
/// button, and Escape.
///
/// Escape is handled at the keyboard. An overlay entry does not own focus, so a
/// `CallbackShortcuts` inside it never fires — that was the first version of
/// this file, and the key did nothing.
class _PopoverHost extends StatefulWidget {
  const _PopoverHost({
    required this.anchor,
    required this.width,
    required this.onClosed,
  });

  final Offset? anchor;
  final double width;
  final VoidCallback onClosed;

  @override
  State<_PopoverHost> createState() => _PopoverHostState();
}

class _PopoverHostState extends State<_PopoverHost> {
  bool _closed = false;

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

  bool _onKey(KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      _close();
      return true;
    }
    return false;
  }

  void _close() {
    if (_closed) return;
    _closed = true;
    widget.onClosed();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        // No dimming scrim. A popover hangs off its button and casts its own
        // shadow; dimming the page for a 380 px card is what makes a menu look
        // like a modal, and a translucent full-window layer over a card is also
        // the one thing the software compositor gets wrong.
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _close,
            child: const SizedBox.expand(),
          ),
        ),
        Positioned(
          top: (widget.anchor?.dy ?? 96) + OrinSpace.x2,
          right: OrinSpace.x4,
          width: widget.width,
          // A `Material` here is not decoration: `MaterialApp` hands its
          // *fallback* text style (red monospace with a double yellow underline,
          // `_errorTextStyle`) to every widget outside a `Material`. An overlay
          // entry is outside one, and `TextStyle.merge` keeps an inherited
          // `decoration` when ours does not set one — which is how every line in
          // this card ended up double-underlined in yellow.
          child: Material(
            type: MaterialType.transparency,
            child: _PopoverCard(onClose: _close),
          ),
        ),
      ],
    );
  }
}

class _PopoverCard extends StatelessWidget {
  const _PopoverCard({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => _DeviceCard(onClose: onClose);
}

class _DeviceCard extends StatefulWidget {
  const _DeviceCard({required this.onClose});

  /// Dismisses the overlay entry that hosts this card.
  final VoidCallback onClose;

  @override
  State<_DeviceCard> createState() => _DeviceCardState();
}

class _DeviceCardState extends State<_DeviceCard> {
  String _status = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _status = NetworkActions.summary();
  }

  Future<void> _import() async {
    setState(() => _busy = true);
    final result = await NetworkActions.importFromBrowser(context);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _status = result.message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = NetworkActions.signedIn;
    return GestureDetector(
      // Taps inside must not fall through to the barrier.
      onTap: () {},
      child: OrinGlass(
        tier: OrinGlassTier.lg,
        radius: OrinRadius.lg,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: OrinColor.brandGradient,
                  ),
                  child: Text(
                    'OT',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: OrinColor.onBrand,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('This device', style: OrinType.headline),
                      const SizedBox(height: 2),
                      Text(
                        'No account, no server, no telemetry',
                        style: OrinType.caption,
                      ),
                    ],
                  ),
                ),
                GestureDetector(
                  onTap: widget.onClose,
                  behavior: HitTestBehavior.opaque,
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: OrinIcon(
                      OrinIcons.x,
                      size: 15,
                      color: OrinColor.ink3,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            // Asked here, in one line, the way it was asked for: what this does
            // for you, and that it costs nothing but a click.
            if (!signedIn) ...[
              Text(
                'Import your cookies for a better experience.',
                style: OrinType.body.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 3),
              Text(
                'Signed out, YouTube treats every video as a bot check and some '
                'refuse to play. Your browser is already signed in — Orin can '
                'read that session and stop the check.',
                style: OrinType.caption,
              ),
              const SizedBox(height: 10),
            ],
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: OrinColor.fillSoft,
                borderRadius: BorderRadius.circular(OrinRadius.sm),
                border: Border.all(color: OrinColor.glassEdge),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  OrinIcon(
                    signedIn ? OrinIcons.check : OrinIcons.shield,
                    size: 15,
                    color: signedIn ? OrinColor.mint : OrinColor.warn,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      _status,
                      style: OrinType.caption,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _Action(
              icon: OrinIcons.download,
              label: _busy ? 'Reading browser…' : 'Import cookies from browser',
              detail: 'The session this machine is already signed in to — no '
                  'password, nothing leaves the device.',
              primary: !signedIn,
              onTap: _busy ? null : _import,
            ),
            _Action(
              icon: OrinIcons.folder,
              label: 'Copy cookies.txt path',
              detail: NetworkActions.path(),
              onTap: () async {
                await NetworkActions.copyPath();
                if (!mounted) return;
                setState(() => _status = 'Path copied to the clipboard.');
              },
            ),
            const SizedBox(height: 4),
            const Divider(height: 1),
            _Action(
              icon: OrinIcons.settings,
              label: 'All settings',
              detail: 'Playback, downloads, subtitles, data — everything else.',
              onTap: () {
                widget.onClose();
                Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const SettingsPage()),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({
    required this.icon,
    required this.label,
    required this.detail,
    required this.onTap,
    this.primary = false,
  });

  final String icon;
  final String label;
  final String detail;
  final VoidCallback? onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: OrinIcon(
                icon,
                size: 16,
                color: primary ? OrinColor.brand1 : OrinColor.ink2,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: OrinType.body.copyWith(
                      fontWeight: primary ? FontWeight.w700 : FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: OrinType.caption,
                  ),
                ],
              ),
            ),
            OrinIcon(OrinIcons.chevR, size: 14, color: OrinColor.ink3),
          ],
        ),
      ),
    );
  }
}
