import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';
import '../../data/session.dart';
import '../../design/media_widgets.dart';
import '../../design/orin_glass.dart';
import '../../design/orin_icon.dart';
import '../../design/orin_icons.dart';
import '../../design/tokens.dart';

/// Subscription groups: create, rename, delete, and pick which channels belong.
///
/// One screen, because the whole feature is a name and a set of channel ids.
/// Editing happens here rather than inline on the subscriptions feed — a checkbox
/// list is a clearer way to say "these five channels" than five long-presses.
class GroupsPage extends StatefulWidget {
  const GroupsPage({super.key});

  @override
  State<GroupsPage> createState() => _GroupsPageState();
}

class _GroupsPageState extends State<GroupsPage> {
  String? _editing;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Session.library,
      builder: (context, _) {
        final library = Session.library;
        final groups = library.groups;
        return Scaffold(
          backgroundColor: OrinColor.bg0,
          appBar: AppBar(
            backgroundColor: OrinColor.bg0,
            elevation: 0,
            title: Text(
              'Subscription groups',
              style: OrinType.headline.copyWith(fontSize: 17),
            ),
            actions: [
              IconButton(
                icon: OrinIcon(OrinIcons.plus, size: 20, color: OrinColor.ink),
                onPressed: () => _create(context),
              ),
            ],
          ),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                OrinSpace.x4,
                OrinSpace.x2,
                OrinSpace.x4,
                120,
              ),
              children: [
                Text(
                  'Groups filter the Subscriptions tab. A channel can be in more '
                  'than one, and stays subscribed either way.',
                  style: OrinType.caption.copyWith(fontSize: 11.5, height: 1.4),
                ),
                const SizedBox(height: OrinSpace.x4),
                if (groups.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: OrinSpace.x6),
                    child: EmptyState(
                      icon: OrinIcons.library,
                      title: 'No groups yet',
                      body: 'Make one to read a handful of channels at a time '
                          'instead of everything you follow.',
                      onAction: () => _create(context),
                      action: 'New group',
                    ),
                  )
                else
                  for (final g in groups) _groupTile(context, g),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _groupTile(BuildContext context, SubscriptionGroup g) {
    final open = _editing == g.id;
    final members = g.channelIds.length;
    return Padding(
      padding: const EdgeInsets.only(bottom: OrinSpace.x3),
      child: OrinGlass(
        radius: OrinRadius.md,
        sweep: false,
        child: Column(
          children: [
            InkWell(
              onTap: () => setState(() => _editing = open ? null : g.id),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  OrinSpace.x3,
                  12,
                  OrinSpace.x3,
                  12,
                ),
                child: Row(
                  children: [
                    OrinIcon(
                      open ? OrinIcons.chevD : OrinIcons.chevR,
                      size: 15,
                      color: OrinColor.ink3,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            g.name,
                            style: OrinType.body.copyWith(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            members == 1 ? '1 channel' : '$members channels',
                            style: OrinType.caption.copyWith(fontSize: 10.5),
                          ),
                        ],
                      ),
                    ),
                    _iconAction(
                      OrinIcons.settings,
                      () => _rename(context, g),
                    ),
                    _iconAction(OrinIcons.trash, () => _delete(context, g)),
                  ],
                ),
              ),
            ),
            if (open)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  OrinSpace.x3,
                  0,
                  OrinSpace.x3,
                  OrinSpace.x3,
                ),
                child: Column(
                  children: [
                    if (Session.library.subscriptions.isEmpty)
                      Text(
                        'Subscribe to a channel first.',
                        style: OrinType.caption.copyWith(fontSize: 11),
                      )
                    else
                      for (final s in Session.library.subscriptions)
                        InkWell(
                          onTap: () => Session.library.toggleChannelInGroup(
                            g.id,
                            s.channelId,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(
                              children: [
                                OrinIcon(
                                  g.contains(s.channelId)
                                      ? OrinIcons.check
                                      : OrinIcons.plus,
                                  size: 15,
                                  color: g.contains(s.channelId)
                                      ? OrinColor.brand1
                                      : OrinColor.ink3,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    s.name.isEmpty ? s.channelId : s.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style:
                                        OrinType.body.copyWith(fontSize: 12.5),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _iconAction(String icon, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(left: 6),
        child: InkResponse(
          onTap: onTap,
          child: OrinIcon(icon, size: 16, color: OrinColor.ink3),
        ),
      );

  Future<void> _create(BuildContext context) async {
    final name = await _prompt(context, title: 'New group', initial: '');
    if (!mounted || name == null) return;
    final group = Session.library.createGroup(name);
    if (group == null) {
      ScaffoldMessenger.of(this.context).showSnackBar(
        const SnackBar(
          content: Text('A group needs a name, and not one you already have.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    setState(() => _editing = group.id);
  }

  Future<void> _rename(BuildContext context, SubscriptionGroup g) async {
    final name = await _prompt(context, title: 'Rename group', initial: g.name);
    if (name == null) return;
    Session.library.renameGroup(g.id, name);
  }

  Future<void> _delete(BuildContext context, SubscriptionGroup g) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: OrinColor.bg1,
        title: Text('Delete “${g.name}”?', style: OrinType.body),
        content: Text(
          'The channels stay subscribed. Only the group goes away.',
          style: OrinType.caption,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) Session.library.deleteGroup(g.id);
  }

  Future<String?> _prompt(
    BuildContext context, {
    required String title,
    required String initial,
  }) async {
    final controller = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: OrinColor.bg1,
        title: Text(title, style: OrinType.body),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: OrinType.body.copyWith(fontSize: 14),
          decoration: const InputDecoration(hintText: 'Group name'),
          onSubmitted: (v) => Navigator.of(context).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }
}
