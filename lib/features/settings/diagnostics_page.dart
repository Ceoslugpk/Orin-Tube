import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/diagnostics.dart';
import '../../design/orin_glass.dart';
import '../../design/orin_icon.dart';
import '../../design/orin_icons.dart';
import '../../design/tokens.dart';

/// Settings → Diagnostics.
///
/// One button, six checks, one report. The point is that a report from a phone
/// in someone else's hands can say "libmpv opened the audio URL but never played
/// it" instead of "the video doesn't work".
class DiagnosticsPage extends StatefulWidget {
  const DiagnosticsPage({super.key});

  @override
  State<DiagnosticsPage> createState() => _DiagnosticsPageState();
}

class _DiagnosticsPageState extends State<DiagnosticsPage> {
  List<DiagCheck> _checks = const <DiagCheck>[];
  bool _running = false;

  Future<void> _run() async {
    if (_running) return;
    setState(() {
      _running = true;
      _checks = <DiagCheck>[];
    });
    final results = await Diagnostics.selfTest(
      onUpdate: (_) {
        if (!mounted) return;
        setState(() => _checks = Diagnostics.lastRun);
      },
    );
    if (!mounted) return;
    setState(() {
      _checks = results;
      _running = false;
    });
  }

  Future<void> _copy() async {
    await Clipboard.setData(
      ClipboardData(text: Diagnostics.report(checks: _checks)),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Report copied — paste it anywhere')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: OrinColor.bg0,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            OrinSpace.x4,
            OrinSpace.x2,
            OrinSpace.x4,
            OrinSpace.x6,
          ),
          children: [
            Row(
              children: [
                GestureDetector(
                  onTap: () => Navigator.of(context).maybePop(),
                  behavior: HitTestBehavior.opaque,
                  child: const Padding(
                    padding: EdgeInsets.all(8),
                    child: OrinIcon(OrinIcons.back, size: 20),
                  ),
                ),
                const SizedBox(width: OrinSpace.x1),
                Text(
                  'Diagnostics',
                  style: OrinType.title.copyWith(
                    fontSize: 20,
                    color: OrinColor.ink,
                  ),
                ),
              ],
            ),
            const SizedBox(height: OrinSpace.x3),
            Text(
              'Runs the same path the app takes when you press play, and keeps '
              'the last errors. Nothing leaves the device unless you copy it.',
              style: OrinType.caption.copyWith(color: OrinColor.ink3),
            ),
            const SizedBox(height: OrinSpace.x4),
            Row(
              children: [
                _Pill(
                  label: _running ? 'Running…' : 'Run self-test',
                  icon: OrinIcons.sparkle,
                  onTap: _run,
                ),
                const SizedBox(width: OrinSpace.x2),
                _Pill(
                  label: 'Copy report',
                  icon: OrinIcons.share,
                  onTap: _copy,
                  quiet: true,
                ),
              ],
            ),
            const SizedBox(height: OrinSpace.x4),
            if (_checks.isNotEmpty) ...[
              for (final check in _checks) _CheckRow(check),
              const SizedBox(height: OrinSpace.x4),
            ],
            _Section(
              'Recent errors',
              trailing: Diagnostics.events.isEmpty
                  ? null
                  : _Link(
                      label: 'Clear',
                      onTap: () {
                        Diagnostics.clear();
                        setState(() {});
                      },
                    ),
            ),
            AnimatedBuilder(
              animation: Diagnostics.revision,
              builder: (context, _) {
                final events = Diagnostics.events;
                if (events.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      'Nothing recorded since launch.',
                      style: OrinType.caption.copyWith(color: OrinColor.ink3),
                    ),
                  );
                }
                return Column(
                  children: [
                    for (final event in events.take(12))
                      Padding(
                        padding: const EdgeInsets.only(bottom: OrinSpace.x2),
                        child: OrinGlass(
                          tier: OrinGlassTier.sm,
                          radius: OrinRadius.sm,
                          sweep: false,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${event.label} · ${_clock(event.at)}',
                                style: OrinType.caption.copyWith(
                                  fontSize: 10.5,
                                  color: OrinColor.ink3,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                event.message,
                                style: OrinType.caption.copyWith(
                                  fontSize: 11.5,
                                  color: OrinColor.ink,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  static String _clock(DateTime at) => '${at.hour.toString().padLeft(2, '0')}:'
      '${at.minute.toString().padLeft(2, '0')}:'
      '${at.second.toString().padLeft(2, '0')}';
}

class _CheckRow extends StatelessWidget {
  const _CheckRow(this.check);

  final DiagCheck check;

  @override
  Widget build(BuildContext context) {
    final ok = check.ok;
    final color =
        ok == null ? OrinColor.ink3 : (ok ? OrinColor.mint : OrinColor.danger);
    return Padding(
      padding: const EdgeInsets.only(bottom: OrinSpace.x2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: OrinIcon(
              ok == null
                  ? OrinIcons.info
                  : (ok ? OrinIcons.check : OrinIcons.x),
              size: 15,
              color: color,
            ),
          ),
          const SizedBox(width: OrinSpace.x2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  check.label,
                  style: OrinType.caption.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: OrinColor.ink,
                  ),
                ),
                if (check.detail.isNotEmpty)
                  Text(
                    check.detail,
                    style: OrinType.caption.copyWith(
                      fontSize: 11,
                      color: ok == false ? OrinColor.danger : OrinColor.ink3,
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

class _Pill extends StatelessWidget {
  const _Pill({
    required this.label,
    required this.icon,
    required this.onTap,
    this.quiet = false,
  });

  final String label;
  final String icon;
  final VoidCallback onTap;
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: OrinGlass(
        tier: OrinGlassTier.sm,
        radius: OrinRadius.pill,
        sweep: !quiet,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            OrinIcon(
              icon,
              size: 14,
              color: quiet ? OrinColor.ink2 : OrinColor.brand1,
            ),
            const SizedBox(width: OrinSpace.x1),
            Text(
              label,
              style: OrinType.caption.copyWith(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: quiet ? OrinColor.ink2 : OrinColor.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.label, {this.trailing});

  final String label;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: OrinSpace.x2),
      child: Row(
        children: [
          Text(
            label.toUpperCase(),
            style: OrinType.caption.copyWith(
              fontSize: 9.5,
              letterSpacing: 1.1,
              fontWeight: FontWeight.w700,
              color: OrinColor.ink3,
            ),
          ),
          const Spacer(),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class _Link extends StatelessWidget {
  const _Link({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Text(
          label,
          style:
              OrinType.caption.copyWith(fontSize: 11, color: OrinColor.brand1),
        ),
      );
}
