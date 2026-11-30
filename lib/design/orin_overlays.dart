import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'orin_glass.dart';
import 'orin_icon.dart';
import 'tokens.dart';

/// ─────────────────────────────────────────────────────────────────────────────
/// Orin Tube · one pop-up, one material (round 20)
///
/// The audit that started this file found four different pop-up looks in the
/// app: glass panels in the header and the player's menus, flat `bg1` slabs for
/// the thirteen bottom sheets, `showDialog`'s default surface (which is Material
/// grey, not the palette) for the three text prompts, and a bare `Dialog` for the
/// shortcut sheet. They were all reachable from the same screen, so the app
/// changed material depending on which button you pressed.
///
/// Everything that floats above the page now goes through this file:
///
///   * [showOrinSheet]      — rising sheet, glass, drag handle, wide windows get
///                            a centred card instead of a full-width slab,
///   * [showOrinDialog]     — centred prompt/question, glass, scales in,
///   * [OrinPopupSurface]   — the one panel: `OrinGlass(lg)` + rim + shadow,
///   * [OrinSheetFrame] / [OrinDialogFrame] — the shared header/footer chrome.
///
/// Motion comes from the M3 tokens in `tokens.dart`: enter on emphasized
/// decelerate, exit on emphasized accelerate, and nothing at all when the user
/// asked for reduced motion (`OrinMotion.of`).
///
/// Why glass rather than a solid slab: a pop-up that rises over a video or over
/// the aurora should look like it is in front of the thing, not like a pasted
/// rectangle. The rules that keep that legible are in `docs/round20-research.md`
/// — 12–20 px blur, a fill that is opaque enough for 4.5:1 body contrast, a 1 px
/// rim to define the edge, and no more than a handful of these on one screen.
/// ─────────────────────────────────────────────────────────────────────────────

/// The one floating panel.
///
/// `maxWidth` is applied inside as a constraint so a sheet can be a full-width
/// slab on a phone and a 520 px card on a desktop window without the caller
/// doing the branch.
class OrinPopupSurface extends StatelessWidget {
  const OrinPopupSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(OrinSpace.x4),
    this.radius,
    this.maxWidth,
    this.tier = OrinGlassTier.lg,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double? radius;
  final double? maxWidth;
  final OrinGlassTier tier;

  @override
  Widget build(BuildContext context) {
    final surface = OrinGlass(
      tier: tier,
      radius: radius,
      padding: padding,
      // Not `sweep: true`: the highlight repeats forever and forces its subtree
      // to repaint for as long as the pop-up is open. See OrinGlass.sweep.
      child: child,
    );
    if (maxWidth == null) return surface;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth!),
      child: surface,
    );
  }
}

/// The drag-handle + title + subtitle header every sheet uses.
class OrinSheetFrame extends StatelessWidget {
  const OrinSheetFrame({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(
      OrinSpace.x5,
      OrinSpace.x3,
      OrinSpace.x5,
      OrinSpace.x5,
    ),
    this.maxWidth = 520,
    this.handle = true,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double maxWidth;
  final bool handle;

  @override
  Widget build(BuildContext context) {
    return OrinPopupSurface(
      padding: padding,
      maxWidth: maxWidth,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (handle)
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
            if (handle) const SizedBox(height: OrinSpace.x4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: OrinType.title.copyWith(fontSize: 17),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 3),
                        Text(
                          subtitle!,
                          style: OrinType.caption.copyWith(
                            fontSize: 11,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (trailing != null) trailing!,
              ],
            ),
            child,
          ],
        ),
      ),
    );
  }
}

/// A glass dialog body: title, optional message, and a row of actions.
class OrinDialogFrame extends StatelessWidget {
  const OrinDialogFrame({
    super.key,
    required this.title,
    this.message,
    this.body,
    required this.actions,
    this.maxWidth = 420,
  });

  final String title;
  final String? message;

  /// Anything richer than a paragraph — a text field, a colour row.
  final Widget? body;
  final List<Widget> actions;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: OrinPopupSurface(
        maxWidth: maxWidth,
        radius: OrinRadius.lg,
        padding: const EdgeInsets.fromLTRB(
          OrinSpace.x5,
          OrinSpace.x4,
          OrinSpace.x5,
          OrinSpace.x4,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: OrinType.title.copyWith(fontSize: 17)),
            if (message != null) ...[
              const SizedBox(height: OrinSpace.x2),
              Text(
                message!,
                style: OrinType.body.copyWith(fontSize: 12.5, height: 1.45),
              ),
            ],
            if (body != null) ...[
              const SizedBox(height: OrinSpace.x3),
              body!,
            ],
            const SizedBox(height: OrinSpace.x4),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                for (var i = 0; i < actions.length; i++) ...[
                  if (i > 0) const SizedBox(width: OrinSpace.x2),
                  actions[i],
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A glass button for dialog actions.
class OrinDialogAction extends StatelessWidget {
  const OrinDialogAction({
    super.key,
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: OrinMotion.of(context, OrinMotion.short4),
        curve: OrinMotion.standard,
        padding: const EdgeInsets.symmetric(
          horizontal: OrinSpace.x4,
          vertical: 10,
        ),
        decoration: BoxDecoration(
          color: primary ? OrinColor.brand1 : OrinColor.fillSoft,
          borderRadius: BorderRadius.circular(OrinRadius.pill),
          border: Border.all(
            color: primary ? Colors.transparent : OrinColor.glassEdge,
          ),
        ),
        child: Text(
          label,
          style: OrinType.caption.copyWith(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: primary ? OrinColor.onBrand : OrinColor.ink,
          ),
        ),
      ),
    );
  }
}

/// Animation style shared by sheets and dialogs: M3 durations, reduced to zero
/// when the user asked for less motion.
AnimationStyle? _styleFor(BuildContext context) {
  final enter = OrinMotion.of(context, OrinMotion.medium2);
  final exit = OrinMotion.of(context, OrinMotion.short4);
  if (enter == Duration.zero && exit == Duration.zero) {
    return const AnimationStyle(
      duration: Duration.zero,
      reverseDuration: Duration.zero,
    );
  }
  return AnimationStyle(duration: enter, reverseDuration: exit);
}

/// Shows a glass sheet. Wide windows get a centred card, phones a rising sheet —
/// the same branch every previous sheet re-implemented, now written once.
Future<T?> showOrinSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  double? maxWidth,
  bool dismissible = true,
  bool isScrollControlled = true,
  bool surface = true,
}) {
  final wide = MediaQuery.sizeOf(context).width > 760;
  final width = maxWidth ?? (wide ? 520.0 : double.infinity);
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: Colors.transparent,
    // No elevation and no Material surface: the glass panel is the surface, and
    // a Material wrapper behind it would paint an opaque grey slab behind the
    // blur, cancelling the whole effect.
    elevation: 0,
    barrierColor: OrinColor.scrim,
    isDismissible: dismissible,
    enableDrag: dismissible,
    isScrollControlled: isScrollControlled,
    useSafeArea: false,
    sheetAnimationStyle: _styleFor(context),
    builder: (context) => Align(
      alignment: wide ? Alignment.center : Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width),
        child: _surfaced(context, builder, surface),
      ),
    ),
  );
}

/// Wraps a sheet body in the one glass panel — unless the body already *is* a
/// panel.
///
/// The guard is not paranoia: [OrinSheetFrame] is itself an [OrinPopupSurface],
/// so a caller writing the obvious
/// `showOrinSheet(builder: (_) => OrinSheetFrame(…))` would otherwise get two
/// panels stacked, which doubles the rim, doubles the blur cost and is exactly
/// the nesting the design rules forbid. Checking the built widget means the
/// obvious thing is also the correct thing.
Widget _surfaced(BuildContext context, WidgetBuilder builder, bool wrap) {
  final built = builder(context);
  if (!wrap) return built;
  if (built is OrinPopupSurface || built is OrinSheetFrame) return built;
  return OrinPopupSurface(padding: EdgeInsets.zero, child: built);
}

/// Shows a glass dialog.
///
/// `showGeneralDialog` rather than `showDialog`, for two reasons: Material's
/// `Dialog` paints its own surface from the ColorScheme (a flat grey that
/// ignores the palette), and its default transition is a fade with no scale,
/// which is the one motion M3 does not use for a dialog.
Future<T?> showOrinDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  final enter = OrinMotion.of(context, OrinMotion.medium2);
  final exit = OrinMotion.of(context, OrinMotion.short4);
  final reduce = enter == Duration.zero;
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: 'Dismiss',
    barrierColor: OrinColor.scrim,
    transitionDuration: reduce ? Duration.zero : enter + exit,
    pageBuilder: (context, _, __) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(OrinSpace.x4),
        child: Material(
          // Transparent: the glass panel is the surface. `Material` is here only
          // so text fields and ink inside the dialog have an ancestor.
          type: MaterialType.transparency,
          child: builder(context),
        ),
      ),
    ),
    transitionBuilder: (context, animation, secondary, child) {
      if (reduce) return child;
      // Two halves, so the exit accelerates instead of easing out: M3 pairs
      // emphasized decelerate on the way in with emphasized accelerate out.
      final entering = animation.status != AnimationStatus.reverse;
      final curved = CurvedAnimation(
        parent: animation,
        curve: entering
            ? OrinMotion.emphasizedDecelerate
            : OrinMotion.emphasizedAccelerate,
        reverseCurve: OrinMotion.emphasizedAccelerate,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          // 96 % → 100 %: enough to read as "placed on top", not a zoom.
          scale: Tween<double>(begin: .96, end: 1).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// Replaces `showDialog<bool>` for a yes/no question.
Future<bool> showOrinConfirm(
  BuildContext context, {
  required String title,
  String? message,
  String confirm = 'Confirm',
  String cancel = 'Cancel',
}) async {
  final result = await showOrinDialog<bool>(
    context: context,
    builder: (context) => OrinDialogFrame(
      title: title,
      message: message,
      actions: [
        OrinDialogAction(
          label: cancel,
          onTap: () => Navigator.of(context).pop(false),
        ),
        OrinDialogAction(
          label: confirm,
          primary: true,
          onTap: () => Navigator.of(context).pop(true),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Replaces `showDialog<String>` for the "type a name" prompts.
Future<String?> showOrinPrompt(
  BuildContext context, {
  required String title,
  String? message,
  required String initial,
  String hint = 'Name',
  String confirm = 'Save',
}) async {
  final controller = TextEditingController(text: initial)
    ..selection = TextSelection(baseOffset: 0, extentOffset: initial.length);
  final result = await showOrinDialog<String>(
    context: context,
    builder: (context) => OrinDialogFrame(
      title: title,
      message: message,
      body: TextField(
        controller: controller,
        autofocus: true,
        style: OrinType.body.copyWith(fontSize: 13),
        cursorColor: OrinColor.brand1,
        decoration: InputDecoration(
          isDense: true,
          hintText: hint,
          hintStyle: OrinType.body.copyWith(
            fontSize: 13,
            color: OrinColor.ink3,
          ),
          filled: true,
          fillColor: OrinColor.fillSoft,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: OrinSpace.x3,
            vertical: 12,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(OrinRadius.sm),
            borderSide: BorderSide(color: OrinColor.glassEdge),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(OrinRadius.sm),
            borderSide: BorderSide(color: OrinColor.glassEdge),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(OrinRadius.sm),
            borderSide: BorderSide(color: OrinColor.brand1),
          ),
        ),
        onSubmitted: (v) => Navigator.of(context).pop(v.trim()),
      ),
      actions: [
        OrinDialogAction(
          label: 'Cancel',
          onTap: () => Navigator.of(context).pop(),
        ),
        OrinDialogAction(
          label: confirm,
          primary: true,
          onTap: () => Navigator.of(context).pop(controller.text.trim()),
        ),
      ],
    ),
  );
  controller.dispose();
  return (result == null || result.isEmpty) ? null : result;
}

/// Glass toast: what a confirmation looks like in this app.
///
/// `SnackBar` is Material's surface, and it never fitted: full-width, opaque, in
/// the same corner as the player's own chrome, and dressed in the theme's
/// contrast colours. Every "Added to queue" in the app now goes through this one
/// function, so a confirmation is a small glass pill — a few words, a hairline
/// edge, gone in two seconds — wherever it comes from.
///
/// One toast at a time: a second call replaces the first rather than stacking,
/// which is what a message this small needs.
void showOrinToast(
  BuildContext context,
  String message, {
  String? asset,
  String? action,
  VoidCallback? onAction,
}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  _activeToast?.remove();
  _activeToast = null;
  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (context) => _OrinToastHost(
      message: message,
      asset: asset,
      action: action,
      onAction: onAction,
      onDone: () {
        if (entry.mounted) entry.remove();
        if (_activeToast == entry) _activeToast = null;
      },
    ),
  );
  _activeToast = entry;
  overlay.insert(entry);
}

/// The toast currently on screen, so a new one can take its place.
OverlayEntry? _activeToast;

class _OrinToastHost extends StatefulWidget {
  const _OrinToastHost({
    required this.message,
    required this.onDone,
    this.asset,
    this.action,
    this.onAction,
  });

  final String message;
  final VoidCallback onDone;
  final String? asset;

  /// One word on the right — "Undo", "Cancel". A toast you can act on stays
  /// longer, because a button you cannot reach is not a button.
  final String? action;
  final VoidCallback? onAction;

  @override
  State<_OrinToastHost> createState() => _OrinToastHostState();
}

class _OrinToastHostState extends State<_OrinToastHost>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: OrinMotion.medium2,
    reverseDuration: OrinMotion.short4,
  );
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _c.forward();
    _timer = Timer(
      Duration(seconds: widget.action == null ? 2 : 5),
      () async {
        if (!mounted) return;
        await _c.reverse();
        widget.onDone();
      },
    );
  }

  void _run() {
    _timer?.cancel();
    widget.onAction?.call();
    _c.reverse().then((_) {
      if (mounted) widget.onDone();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = OrinMotion.reduce(context);
    final action = widget.action;
    return Positioned(
      left: 0,
      right: 0,
      bottom: 28,
      child: IgnorePointer(
        ignoring: false,
        child: Align(
          child: FadeTransition(
            opacity: _c,
            child: ScaleTransition(
              scale: Tween<double>(begin: reduce ? 1 : .96, end: 1).animate(
                CurvedAnimation(
                  parent: _c,
                  curve: OrinMotion.emphasizedDecelerate,
                ),
              ),
              // `sm`, not `md`: a toast is a whisper, and the blur behind a pill
              // this size costs a full-screen backdrop read for 12 visible
              // characters.
              child: OrinPopupSurface(
                tier: OrinGlassTier.sm,
                radius: OrinRadius.pill,
                padding: EdgeInsets.only(
                  left: widget.asset == null ? 12 : 10,
                  right: action == null ? 12 : 6,
                  top: 6,
                  bottom: 6,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.asset != null) ...[
                      OrinIcon(
                        widget.asset!,
                        size: 13,
                        color: OrinColor.brand1,
                      ),
                      const SizedBox(width: 7),
                    ],
                    Text(
                      widget.message,
                      style: OrinType.caption.copyWith(
                        fontSize: 11.5,
                        height: 1.2,
                      ),
                    ),
                    if (action != null && widget.onAction != null) ...[
                      const SizedBox(width: 10),
                      GestureDetector(
                        onTap: _run,
                        behavior: HitTestBehavior.opaque,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          child: Text(
                            action,
                            style: OrinType.caption.copyWith(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: OrinColor.brand1,
                            ),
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
    );
  }
}
