import 'dart:ui' show PlatformDispatcher;

import 'package:material_ui/material_ui.dart';

import '../../data/session.dart';
import '../../design/orin_glass.dart';
import '../../design/orin_icon.dart';
import '../../design/orin_icons.dart';
import '../../design/orin_overlays.dart';
import '../../design/tokens.dart';
import 'reminder_text.dart';

/// The notice the app opens with: a reminder about music, and whose choice the
/// content is.
///
/// It is deliberately plain. No illustration, no accent colour, no "I
/// understand" checkbox — a wall of text in twenty languages is already a lot to
/// put in front of somebody who only wanted to watch a video, and the two buttons
/// are the whole interaction: read it, or read it and never see it again.
///
/// Language is a **tab strip**, not a paragraph per language: twenty full notices
/// stacked in one scroller is unreadable in exactly the situation this has to be
/// readable in. The strip scrolls horizontally on a phone and wraps to a grid on
/// a wide window, and Arabic and Urdu get a right-to-left body.
Future<void> showReminder(BuildContext context) async {
  final settings = Session.library.settings;
  final tag = reminderLanguageFor(
    settings.reminderLanguage,
    PlatformDispatcher.instance.locale.toLanguageTag(),
  );
  await showOrinSheet<void>(
    context: context,
    maxWidth: MediaQuery.sizeOf(context).width > 760 ? 560 : null,
    surface: false,
    builder: (sheetContext) => ReminderPanel(
      initialTag: tag,
      onContinue: (chosen) {
        Session.library.updateSettings(
          Session.library.settings.copyWith(reminderLanguage: chosen),
        );
        Navigator.of(sheetContext).pop();
      },
      onNever: (chosen) {
        // One setting, not two: "never show me this again" *is* the switch
        // being off, which is why Settings can turn it back on.
        Session.library.updateSettings(
          Session.library.settings.copyWith(
            reminderLanguage: chosen,
            showReminder: false,
          ),
        );
        Navigator.of(sheetContext).pop();
      },
    ),
  );
}

/// The panel itself — no route, no session, so it can be tested and previewed.
class ReminderPanel extends StatefulWidget {
  const ReminderPanel({
    super.key,
    required this.initialTag,
    required this.onContinue,
    required this.onNever,
  });

  final String initialTag;

  /// Called with the language that was on screen when the button was pressed.
  final ValueChanged<String> onContinue;
  final ValueChanged<String> onNever;

  @override
  State<ReminderPanel> createState() => _ReminderPanelState();
}

class _ReminderPanelState extends State<ReminderPanel> {
  late String _tag = widget.initialTag;
  final ScrollController _tabs = ScrollController();

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _pick(String tag) {
    setState(() => _tag = tag);
  }

  @override
  Widget build(BuildContext context) {
    final text = reminderFor(_tag);
    final line = MediaQuery.sizeOf(context).width > 760;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(OrinSpace.x3),
        child: OrinGlass(
          radius: OrinRadius.xl,
          sweep: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: line ? 560 : 620),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                OrinSpace.x5,
                OrinSpace.x4,
                OrinSpace.x5,
                OrinSpace.x5,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: OrinColor.fillSoft,
                          borderRadius: BorderRadius.circular(OrinRadius.sm),
                        ),
                        child: Center(
                          child: OrinIcon(
                            OrinIcons.info,
                            size: 17,
                            color: OrinColor.ink2,
                          ),
                        ),
                      ),
                      const SizedBox(width: OrinSpace.x3),
                      Expanded(
                        child: Text(
                          text.title,
                          style: OrinType.display.copyWith(
                            fontSize: 20,
                            // The panel is the one screen that is guaranteed to
                            // be read in a script other than Latin.
                            fontFamilyFallback: orinFontFallback,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: OrinSpace.x3),
                  _LanguageTabs(
                    controller: _tabs,
                    selected: _tag,
                    onPick: _pick,
                  ),
                  const SizedBox(height: OrinSpace.x4),
                  // The body switches language without a page transition: the
                  // tabs are the same panel, and sliding the paragraph would
                  // suggest a new screen.
                  Directionality(
                    textDirection:
                        text.rtl ? TextDirection.rtl : TextDirection.ltr,
                    child: Text(
                      text.body,
                      style: OrinType.body.copyWith(
                        fontSize: 13.5,
                        height: 1.6,
                        fontFamilyFallback: orinFontFallback,
                      ),
                    ),
                  ),
                  const SizedBox(height: OrinSpace.x5),
                  Row(
                    children: [
                      Expanded(
                        child: _GhostButton(
                          label: text.neverLabel,
                          onTap: () => widget.onNever(_tag),
                        ),
                      ),
                      const SizedBox(width: OrinSpace.x3),
                      _PrimaryButton(
                        label: text.continueLabel,
                        onTap: () => widget.onContinue(_tag),
                      ),
                    ],
                  ),
                  const SizedBox(height: OrinSpace.x2),
                  Text(
                    text.settingsHint,
                    style: OrinType.caption.copyWith(
                      fontSize: 10.5,
                      color: OrinColor.ink3,
                      fontFamilyFallback: orinFontFallback,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The language strip: chips in each language's own script.
class _LanguageTabs extends StatelessWidget {
  const _LanguageTabs({
    required this.controller,
    required this.selected,
    required this.onPick,
  });

  final ScrollController controller;
  final String selected;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 34,
      child: ListView.separated(
        controller: controller,
        scrollDirection: Axis.horizontal,
        itemCount: reminderTexts.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (context, i) {
          final t = reminderTexts[i];
          final on = t.tag == selected;
          return Tooltip(
            message: t.englishName,
            waitDuration: const Duration(milliseconds: 500),
            child: GestureDetector(
              onTap: () => onPick(t.tag),
              behavior: HitTestBehavior.opaque,
              child: AnimatedContainer(
                duration: OrinMotion.fast,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: on ? OrinColor.fillStrong : OrinColor.fillSoft,
                  borderRadius: BorderRadius.circular(OrinRadius.pill),
                  border: Border.all(
                    color: on ? OrinColor.brand1 : OrinColor.glassEdge,
                  ),
                ),
                child: Text(
                  t.name,
                  style: OrinType.caption.copyWith(
                    fontSize: 11.5,
                    fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                    color: on ? OrinColor.ink : OrinColor.ink2,
                    // The chip is in the language itself, so the chip is where
                    // a missing glyph shows up first.
                    fontFamilyFallback: orinFontFallback,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        decoration: BoxDecoration(
          gradient: OrinColor.brandGradient,
          borderRadius: BorderRadius.circular(OrinRadius.pill),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: OrinType.body.copyWith(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: OrinColor.onBrand,
            fontFamilyFallback: orinFontFallback,
          ),
        ),
      ),
    );
  }
}

class _GhostButton extends StatelessWidget {
  const _GhostButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: OrinColor.fillSoft,
          borderRadius: BorderRadius.circular(OrinRadius.pill),
          border: Border.all(color: OrinColor.glassEdge),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: OrinType.caption.copyWith(
            fontSize: 11.5,
            color: OrinColor.ink2,
            fontWeight: FontWeight.w600,
            fontFamilyFallback: orinFontFallback,
          ),
        ),
      ),
    );
  }
}
