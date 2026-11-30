import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';
import '../../data/playback_queue.dart';
import '../../design/orin_icon.dart';
import '../../design/orin_icons.dart';
import '../../design/tokens.dart';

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
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: OrinColor.scrim,
    isScrollControlled: true,
    builder: (context) => Align(
      alignment: wide ? Alignment.center : Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: wide ? 520 : double.infinity),
        child: Container(
          decoration: BoxDecoration(
            color: OrinColor.bg1,
            borderRadius: BorderRadius.circular(OrinRadius.lg),
            border: Border.all(color: OrinColor.glassEdge),
            boxShadow: OrinShadow.glass,
          ),
          padding: const EdgeInsets.fromLTRB(
            OrinSpace.x4,
            OrinSpace.x3,
            OrinSpace.x4,
            OrinSpace.x4,
          ),
          child: SafeArea(
            top: false,
            child: _QueueBody(onPlay: onPlay),
          ),
        ),
      ),
    ),
  );
}

class _QueueBody extends StatelessWidget {
  const _QueueBody({required this.onPlay});

  final void Function(QueuedVideo) onPlay;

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
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Queue',
                    style: OrinType.title.copyWith(fontSize: 17),
                  ),
                ),
                Text(
                  '${items.length}',
                  style: OrinType.caption.copyWith(fontSize: 11),
                ),
                if (items.isNotEmpty) ...[
                  const SizedBox(width: OrinSpace.x3),
                  _FlatButton(
                    icon: OrinIcons.trash,
                    label: 'Clear',
                    onTap: queue.clear,
                  ),
                ],
              ],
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
              Flexible(
                child: ConstrainedBox(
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
                        onTap: () {
                          Navigator.of(context).pop();
                          onPlay(item);
                        },
                        onRemove: () => queue.remove(item.videoId),
                      );
                    },
                  ),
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
