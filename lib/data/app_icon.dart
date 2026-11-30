import 'dart:io' show Platform;

import 'package:flutter/services.dart';

/// Launcher icon variants — Android only, because only Android lets an installed
/// app change its own launcher entry after install (via enabled
/// `activity-alias` components; see `OrinIconAlias.kt`).
///
/// Everything here degrades honestly: on iOS/desktop, or on an Android build
/// whose manifest has no aliases, [available] returns an empty list and Settings
/// shows nothing rather than a row that does nothing.
class AppIcon {
  const AppIcon._();

  static const _channel = MethodChannel('tube.orin/icon');

  static bool get isSupportedPlatform => Platform.isAndroid;

  static List<IconVariant>? _cache;

  /// The variants this build declares. Empty on any platform or build without
  /// aliases.
  static Future<List<IconVariant>> available() async {
    if (!isSupportedPlatform) return const [];
    if (_cache != null) return _cache!;
    try {
      final raw = await _channel.invokeListMethod<Map<Object?, Object?>>(
        'available',
      );
      final list = <IconVariant>[];
      for (final row in raw ?? const <Map<Object?, Object?>>[]) {
        final id = row['id'] as String?;
        if (id == null || id.isEmpty) continue;
        list.add(IconVariant(id: id, label: row['label'] as String? ?? id));
      }
      return _cache = list;
    } on MissingPluginException {
      // A Dart-only test run, or a build without the Kotlin side.
      return _cache = const [];
    } on PlatformException {
      return _cache = const [];
    }
  }

  /// The enabled alias, or null when it cannot be read.
  static Future<String?> current() async {
    if (!isSupportedPlatform) return null;
    try {
      return await _channel.invokeMethod<String>('current');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Switches the launcher icon. Returns false rather than throwing: a failed
  /// icon switch is cosmetic, and a crash over one would not be.
  static Future<bool> set(String id) async {
    if (!isSupportedPlatform) return false;
    try {
      return await _channel.invokeMethod<bool>('set', {'id': id}) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}

class IconVariant {
  const IconVariant({required this.id, required this.label});

  final String id;
  final String label;
}
