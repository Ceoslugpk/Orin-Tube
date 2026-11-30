import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/network_status.dart';
import '../design/orin_glass.dart';
import '../design/orin_icon.dart';
import '../design/orin_icons.dart';
import '../design/orin_overlays.dart';
import '../design/tokens.dart';

/// The one line the app says about the network.
///
/// It sits above the tab bar rather than under the header: a page header is
/// already busy, and a strip that pushes content down every time the Wi-Fi drops
/// makes a temporary condition look like a layout bug.
///
/// Offline it stays until the connection is back, names the state, and offers
/// Retry. Back online it says so once and then leaves — a banner that lingers
/// after the problem is solved is a banner people learn to ignore.
class NetworkBanner extends StatefulWidget {
  const NetworkBanner({super.key, this.bottomInset = 0});

  final double bottomInset;

  @override
  State<NetworkBanner> createState() => _NetworkBannerState();
}

class _NetworkBannerState extends State<NetworkBanner> {
  /// Set for a few seconds after the connection comes back.
  bool _recovered = false;
  Timer? _hideRecovered;
  NetworkState _last = NetworkState.online;

  @override
  void initState() {
    super.initState();
    NetworkStatus.instance.addListener(_onStatus);
  }

  @override
  void dispose() {
    NetworkStatus.instance.removeListener(_onStatus);
    _hideRecovered?.cancel();
    super.dispose();
  }

  void _onStatus() {
    final now = NetworkStatus.instance.state;
    final before = _last;
    _last = now;
    if (!mounted) return;
    if (before == NetworkState.offline && now != NetworkState.offline) {
      setState(() => _recovered = true);
      _hideRecovered?.cancel();
      _hideRecovered = Timer(const Duration(seconds: 4), () {
        if (mounted) setState(() => _recovered = false);
      });
      if (now == NetworkState.online) {
        showOrinToast(context, 'Back online');
      }
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final status = NetworkStatus.instance;
    final offline = status.offline;
    final visible = offline || _recovered;
    return AnimatedSlide(
      duration: OrinMotion.base,
      curve: OrinMotion.out,
      offset: visible ? Offset.zero : const Offset(0, .4),
      child: AnimatedOpacity(
        duration: OrinMotion.base,
        opacity: visible ? 1 : 0,
        child: IgnorePointer(
          ignoring: !visible || _recovered,
          child: Padding(
            padding: EdgeInsets.only(
              bottom: widget.bottomInset + OrinSpace.x4,
            ),
            child: Center(
              child: OrinGlass(
                tier: OrinGlassTier.sm,
                radius: OrinRadius.pill,
                sweep: false,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: SizedBox(
                  height: 34,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      OrinIcon(
                        offline ? OrinIcons.shield : OrinIcons.check,
                        size: 13,
                        color: offline ? OrinColor.danger : OrinColor.brand1,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        offline
                            ? (status.checking
                                ? 'Checking the connection…'
                                : 'Offline · downloads and saved videos still work')
                            : 'Back online',
                        style: OrinType.caption.copyWith(
                          fontSize: 11.5,
                          color: OrinColor.ink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (offline && !status.checking) ...[
                        const SizedBox(width: 10),
                        GestureDetector(
                          onTap: () => unawaited(status.check(manual: true)),
                          behavior: HitTestBehavior.opaque,
                          child: Text(
                            'Retry',
                            style: OrinType.caption.copyWith(
                              fontSize: 11.5,
                              color: OrinColor.brand1,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
