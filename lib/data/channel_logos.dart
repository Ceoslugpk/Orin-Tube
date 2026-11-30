import 'models.dart';

/// ─────────────────────────────────────────────────────────────────────────────
/// Remembered channel logos.
///
/// Every surface that carries a video also carries the channel's logo in the
/// same response — `channelThumbnailSupportedRenderers` on a `videoRenderer`,
/// `decoratedAvatarViewModel` on a `lockupViewModel`, `videoOwnerRenderer` on
/// /next. Some surfaces do *not*: the RSS subscription feed has no avatars at
/// all, and watch history only stores what it was given.
///
/// So: whenever a response teaches us a logo, keep it, keyed by channel id (and
/// by name, for the rows that only ever knew the name). Rows that were fetched
/// without one then still show the real logo instead of a coloured circle with
/// a letter in it.
///
/// It is a cache, not a source of truth: bounded, persisted with the library,
/// and silently empty when nothing is known yet.
/// ─────────────────────────────────────────────────────────────────────────────
abstract final class ChannelLogos {
  static const _limit = 800;

  static final Map<String, String> _byChannel = {};
  static final Map<String, String> _byName = {};

  /// Called when something new was learned, so the library can schedule a save.
  static void Function()? onChanged;

  static int get length => _byChannel.length;

  static Map<String, String> get toJson => Map.of(_byChannel);

  static void load(Map<String, dynamic>? saved) {
    if (saved == null) return;
    for (final entry in saved.entries) {
      final url = entry.value;
      if (entry.key.isEmpty || url is! String || url.isEmpty) continue;
      _byChannel[entry.key] = url;
    }
  }

  /// The logo for [channelId], falling back to the channel's name — a row from
  /// RSS or history often knows one and not the other.
  static String of(String channelId, [String name = '']) {
    final byId = channelId.isEmpty ? null : _byChannel[channelId];
    if (byId != null && byId.isNotEmpty) return byId;
    if (name.isEmpty) return '';
    return _byName[name.trim().toLowerCase()] ?? '';
  }

  /// Takes whatever [videos] know. Called from [Video.fromItems], i.e. from
  /// every list the app converts, which is why no page has to remember to do it.
  static void remember(Iterable<Video> videos) {
    var changed = false;
    for (final v in videos) {
      final url = v.channelAvatar;
      if (url.isEmpty) continue;
      if (v.channelId.isNotEmpty && _byChannel[v.channelId] != url) {
        _byChannel[v.channelId] = url;
        changed = true;
      }
      final name = v.channel.trim().toLowerCase();
      if (name.isNotEmpty && _byName[name] != url) {
        _byName[name] = url;
        changed = true;
      }
    }
    if (_byChannel.length > _limit) {
      final drop = _byChannel.keys.take(_byChannel.length - _limit).toList();
      for (final k in drop) {
        _byChannel.remove(k);
      }
      changed = true;
    }
    if (changed) onChanged?.call();
  }

  /// A subscription carries its own avatar; seeding from them means a fresh
  /// install paints real logos on the subscription feed immediately.
  static void rememberChannel(String channelId, String name, String avatar) {
    if (avatar.isEmpty) return;
    var changed = false;
    if (channelId.isNotEmpty && _byChannel[channelId] != avatar) {
      _byChannel[channelId] = avatar;
      changed = true;
    }
    final key = name.trim().toLowerCase();
    if (key.isNotEmpty && _byName[key] != avatar) {
      _byName[key] = avatar;
      changed = true;
    }
    if (changed) onChanged?.call();
  }

  /// Test seam.
  static void clear() {
    _byChannel.clear();
    _byName.clear();
    onChanged = null;
  }
}
