import 'package:material_ui/material_ui.dart';

/// True when a text field has the keyboard.
///
/// Every app-wide shortcut in this app is a bare letter — `s` for the sleep
/// timer, `f` for fullscreen, `c` for captions, `1`–`6` for tabs — so a single
/// missing guard turns the search field into a remote control: type "silk" and
/// the sleep timer opens on the character after the s. That was reported from a
/// real session: *"while searching, the shortcut keys should stay disabled."*
///
/// Only *ancestors* of the focused element are inspected. Walking the focused
/// element's descendants instead looks tempting and is wrong: when nothing has
/// focus the primary node is the root scope, whose subtree contains every field
/// in the app, so the guard would answer "typing" forever and kill every key —
/// the opposite failure, and a silent one.
bool orinIsTyping() {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return false;
  if (context.widget is EditableText) return true;
  if (context.findAncestorWidgetOfExactType<EditableText>() != null) {
    return true;
  }
  return context.findAncestorStateOfType<EditableTextState>() != null;
}
