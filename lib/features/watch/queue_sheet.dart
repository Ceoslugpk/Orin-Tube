import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';
import '../../data/playback_queue.dart';
import '../../design/orin_glass.dart';
import '../../design/orin_icon.dart';
import '../../design/orin_icons.dart';
import '../../design/tokens.dart';
import '../../design/orin_overlays.dart';

/// The playback queue, as a sheet you can drag around.
///
/// One screen, one job: show what plays next, let the order change by dragging,
/// let an item be removed, and let a tap jump to it. The sheet rebuilds from
/// [PlaybackQueue] itself rather than taking a snapshot, because the queue
/// changes while it is open (the current video finishing is the common case).
/// [onPlay] is supplied by the caller rather than imported here: the watch page
/// imports this file, so this file cannot import the watch page back.
Future<void> showQueueSheet(
  BuildContext context, {
  required void Function(QueuedVideo) onPlay,
}) {
  final wide = MediaQuery.sizeOf(context).width > 760;
  return showOrinSheet<void>(
    context: context,
    maxWidth: wide ? 520 : null,
    surface: false,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(OrinSpace.x3),
        child: OrinGlass(
          radius: OrinRadius.xl,
          sweep: false,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                OrinSpace.x5,
                OrinSpace.x4,
                OrinSpace.x5,
                OrinSpace.x5,
              ),
              child: _QueueBody(
                onPlay: (item) {
                  Navigator.of(sheetContext).pop();
                  onPlay(item);
                },
                onClose: () => Navigator.of(sheetContext).pop(),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _QueueBody extends StatelessWidget {
  const _QueueBody({required this.onPlay, required this.onClose});

  final void Function(QueuedVideo) onPlay;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: PlaybackQueue.instance,
      builder: (context, _) {
        final queue = PlaybackQueue.instance;
        final items = queue.items;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The same header as the Download sheet — title, then the close
            // button — so the two pop-ups in the player are one design and not
            // two. The drag handle went with it: this sheet is opened from a
            // button and closed from a button, and a handle that only sometimes
            // moves is a promise the widget cannot keep.
            Row(
              children: [
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        'Queue',
                        style: OrinType.display.copyWith(fontSize: 20),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${items.length}',
                        style: OrinType.caption.copyWith(
                          fontSize: 11.5,
                          color: OrinColor.ink3,
                        ),
                      ),
                    ],
                  ),
                ),
                if (items.isNotEmpty) ...[
                  _FlatButton(
                    icon: OrinIcons.trash,
                    label: 'Clear',
                    onTap: queue.clear,
                  ),
                  const SizedBox(width: 6),
                ],
                GestureDetector(
                  onTap: onClose,
                  child: const SizedBox(
                    width: 32,
                    height: 32,
                    child: Center(child: OrinIcon(OrinIcons.x, size: 18)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              'Plays in order, top to bottom. Drag the handle to reorder.',
              style: OrinType.caption.copyWith(color: OrinColor.ink2),
            ),
            const SizedBox(height: OrinSpace.x3),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: OrinSpace.x6),
                child: Center(
                  child: Column(
                    children: [
                      OrinIcon(
                        OrinIcons.queue,
                        size: 26,
                        color: OrinColor.ink3,
                      ),
                      const SizedBox(height: OrinSpace.x3),
                      Text(
                        'Nothing queued',
                        style: OrinType.caption.copyWith(fontSize: 12),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Use “Add to queue” on any video.',
                        style: OrinType.caption.copyWith(
                          fontSize: 11,
                          color: OrinColor.ink3,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              // Not a `Flexible`: this body now lives in a scroll view, where the
              // main axis is unbounded and a flex child cannot resolve. The cap
              // does the job — the list scrolls inside it.
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * .58,
                ),
                child: ReorderableListView.builder(
                  shrinkWrap: true,
                  buildDefaultDragHandles: false,
                  itemCount: items.length,
                  // `onReorderItem` hands over an index that is already
                  // corrected for the removed item; `onReorder` does not, so
                  // the queue's own move() compensates. Keep using the
                  // deprecated-but-stable callback until the new one is in
                  // the SDK this project pins.
                  // ignore: deprecated_member_use
                  onReorder: queue.move,
                  proxyDecorator: (child, index, animation) => Material(
                    color: Colors.transparent,
                    child: Opacity(opacity: .9, child: child),
                  ),
                  itemBuilder: (context, i) {
                    final item = items[i];
                    final playing = item.videoId == queue.currentId;
                    return _QueueRow(
                      key: ValueKey(item.videoId),
                      index: i,
                      item: item,
                      playing: playing,
                      onTap: () => onPlay(item),
                      onRemove: () => queue.remove(item.videoId),
                    );
                  },
                ),
              ),
          ],
        );
      },
    );
  }
}

class _QueueRow extends StatelessWidget {
  const _QueueRow({
    super.key,
    required this.index,
    required this.item,
    required this.playing,
    required this.onTap,
    required this.onRemove,
  });

  final int index;
  final QueuedVideo item;
  final bool playing;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: OrinSpace.x3,
            vertical: 8,
          ),
          decoration: BoxDecoration(
            color: playing ? OrinColor.fillMid : OrinColor.fillSoft,
            borderRadius: BorderRadius.circular(OrinRadius.sm),
            border: Border.all(
              color: playing ? OrinColor.brand1 : OrinColor.glassEdge,
            ),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 18,
                child: Text(
                  playing ? '▶' : '${index + 1}',
                  style: OrinType.caption.copyWith(
                    fontSize: 11,
                    color: playing ? OrinColor.brand1 : OrinColor.ink3,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: OrinType.body.copyWith(
                        fontSize: 12.5,
                        fontWeight: playing ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                    if (item.channel.isNotEmpty)
                      Text(
                        item.channel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: OrinType.caption.copyWith(
                          fontSize: 10.5,
                          color: OrinColor.ink3,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              GestureDetector(
                onTap: onRemove,
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: OrinIcon(
                    OrinIcons.x,
                    size: 15,
                    color: OrinColor.ink3,
                  ),
                ),
              ),
              ReorderableDragStartListener(
                index: index,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: OrinIcon(
                    OrinIcons.sliders,
                    size: 15,
                    color: OrinColor.ink3,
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

class _FlatButton extends StatelessWidget {
  const _FlatButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final String icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: OrinColor.fillSoft,
          borderRadius: BorderRadius.circular(OrinRadius.pill),
          border: Border.all(color: OrinColor.glassEdge),
        ),
        child: Row(
          children: [
            OrinIcon(icon, size: 13, color: OrinColor.ink2),
            const SizedBox(width: 5),
            Text(
              label,
              style: OrinType.caption.copyWith(fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}
