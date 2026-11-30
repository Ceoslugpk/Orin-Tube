import 'package:material_ui/material_ui.dart';

import '../../data/feed_filters.dart';
import '../../data/session.dart';
import '../../design/orin_icon.dart';
import '../../design/orin_icons.dart';
import '../../design/tokens.dart';

/// The three feed switches, in a sheet.
///
/// One implementation, two entrances: the sliders button on Home and the row in
/// Settings → Feed. Changes are written straight to the library (no Apply
/// button) because each switch is a complete decision on its own, and an
/// "Apply" that can be forgotten is a switch that lies about its state.
Future<void> showFeedFilterSheet(BuildContext context) {
  final wide = MediaQuery.sizeOf(context).width > 760;
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: OrinColor.scrim,
    isScrollControlled: true,
    builder: (context) => Align(
      alignment: wide ? Alignment.center : Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: wide ? 460 : double.infinity),
        child: Container(
          decoration: BoxDecoration(
            color: OrinColor.bg1,
            borderRadius: BorderRadius.circular(OrinRadius.lg),
            border: Border.all(color: OrinColor.glassEdge),
            boxShadow: OrinShadow.glass,
          ),
          padding: const EdgeInsets.fromLTRB(
            OrinSpace.x5,
            OrinSpace.x3,
            OrinSpace.x5,
            OrinSpace.x4,
          ),
          child: SafeArea(
            top: false,
            child: AnimatedBuilder(
              animation: Session.library,
              builder: (context, _) {
                final s = Session.library.settings;
                final active = FeedFilters.from(s);
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          color: OrinColor.fillStrong,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: OrinSpace.x4),
                    Text(
                      'Feed',
                      style: OrinType.title.copyWith(fontSize: 17),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      active.isActive
                          ? 'Hiding ${active.activeCount} '
                              'kind${active.activeCount == 1 ? '' : 's'} of '
                              'item from Home and Subscriptions.'
                          : 'Everything your subscriptions publish is shown.',
                      style: OrinType.caption.copyWith(
                        fontSize: 11,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: OrinSpace.x3),
                    _toggle(
                      context,
                      icon: OrinIcons.check,
                      title: 'Hide watched',
                      body:
                          'Anything already in your history, finished or not.',
                      value: s.feedHideWatched,
                      onChanged: (v) => Session.library.updateSettings(
                        s.copyWith(feedHideWatched: v),
                      ),
                    ),
                    _toggle(
                      context,
                      icon: OrinIcons.play,
                      title: 'Hide Shorts',
                      body: 'Vertical videos of 60 seconds or less. A duration '
                          'the app cannot read is never hidden.',
                      value: s.feedHideShorts,
                      onChanged: (v) => Session.library.updateSettings(
                        s.copyWith(feedHideShorts: v),
                      ),
                    ),
                    _toggle(
                      context,
                      icon: OrinIcons.music,
                      title: 'Hide live streams',
                      body: 'Live broadcasts appear as ordinary videos '
                          'otherwise, with no duration.',
                      value: s.feedHideLive,
                      onChanged: (v) => Session.library.updateSettings(
                        s.copyWith(feedHideLive: v),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    ),
  );
}

Widget _toggle(
  BuildContext context, {
  required String icon,
  required String title,
  required String body,
  required bool value,
  required ValueChanged<bool> onChanged,
}) =>
    Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: InkWell(
        onTap: () => onChanged(!value),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              OrinIcon(
                icon,
                size: 16,
                color: value ? OrinColor.brand1 : OrinColor.ink3,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: OrinType.body.copyWith(
                        fontSize: 13.5,
                        fontWeight: value ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      body,
                      style: OrinType.caption.copyWith(
                        fontSize: 10.5,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Switch(
                value: value,
                onChanged: onChanged,
                activeThumbColor: OrinColor.brand1,
              ),
            ],
          ),
        ),
      ),
    );
