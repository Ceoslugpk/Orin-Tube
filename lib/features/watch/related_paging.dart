import '../../data/models.dart';

/// One page of "Up next" appended to the shelf already on screen.
///
/// YouTube's related feed overlaps between pages — the same video turns up in
/// the first and second response often enough that appending blindly shows it
/// twice, and a duplicate key in the sidebar's list is a widget-tree error. Ids
/// present in [existing] win, order is preserved, and the page's own order is
/// kept for everything new.
List<Video> mergeRelated(List<Video> existing, List<Video> page) {
  final seen = {for (final v in existing) v.id};
  return [
    ...existing,
    ...page.where((v) => v.id.isNotEmpty && seen.add(v.id)),
  ];
}
