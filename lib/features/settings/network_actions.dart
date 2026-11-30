import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../data/browser_cookies.dart';
import '../../data/session.dart';
import '../../design/orin_icon.dart';
import '../../design/orin_icons.dart';
import '../../design/tokens.dart';
import '../../design/orin_overlays.dart';

/// The three things the app can say or do about its YouTube session, in one
/// place.
///
/// They used to live inside `_SettingsPageState`, which meant the only way to
/// import cookies was to find Settings → Network. The account button in the
/// header shows the same three actions, so they are shared rather than copied:
/// two implementations of "import cookies" would drift, and the one in the
/// popover would be the one that rots.
abstract final class NetworkActions {
  /// What the session is, in a sentence.
  static String summary() {
    final jar = Session.api.cookies;
    if (jar == null) {
      return 'Signed out. YouTube bot-checks some videos — importing the browser '
          'session is the fix, and it needs no password.';
    }
    if (!jar.signedIn) {
      return 'A cookie file is loaded (${jar.cookies.length} cookies) but it has '
          'no sign-in cookie, so YouTube still sees an anonymous request.';
    }
    return 'Signed in with a session YouTube will not bot-check '
        '(${jar.cookies.length} cookies). It expires with the browser session.';
  }

  static bool get signedIn => Session.api.cookies?.signedIn ?? false;

  /// The path Orin looks in first.
  static String path() {
    final tried = Session.api.cookiePathsTried;
    return tried.isEmpty ? '${Session.dataDir}/cookies.txt' : tried.first;
  }

  static void reload() => Session.api.reloadCookies(dataDir: Session.dataDir);

  /// Detect the browser profiles, let the user pick one, import it.
  ///
  /// Returns a message to show, and whether anything changed: the caller
  /// decides how to present that, because Settings uses a snackbar and the
  /// account popover prints the same sentence inline.
  static Future<({String message, bool changed})> importFromBrowser(
    BuildContext context,
  ) async {
    final importer = BrowserCookies();
    final profiles = importer.detect();
    if (profiles.isEmpty) {
      return (
        message: 'No browser cookie store found. You can still drop a '
            'cookies.txt at ${path()}',
        changed: false,
      );
    }
    final picked = await showOrinSheet<CookieProfile>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(OrinSpace.x4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Import YouTube cookies',
                style: OrinType.title.copyWith(fontSize: 17),
              ),
              const SizedBox(height: OrinSpace.x2),
              Text(
                'Read from the browser profile you are signed in with. Orin '
                'keeps only the YouTube and Google session cookies, in a '
                'cookies.txt inside its own data folder.',
                style: OrinType.caption.copyWith(height: 1.4),
              ),
              const SizedBox(height: OrinSpace.x3),
              for (final p in profiles)
                GestureDetector(
                  onTap: () => Navigator.of(sheet).pop(p),
                  behavior: HitTestBehavior.opaque,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      children: [
                        OrinIcon(
                          p.firefox ? OrinIcons.orbit : OrinIcons.shield,
                          size: 16,
                          color: OrinColor.brand1,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            p.label,
                            style: OrinType.body.copyWith(fontSize: 13.5),
                          ),
                        ),
                        OrinIcon(
                          OrinIcons.chevR,
                          size: 14,
                          color: OrinColor.ink3,
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: OrinSpace.x2),
            ],
          ),
        ),
      ),
    );
    if (picked == null) return (message: 'Cancelled', changed: false);

    try {
      final password = picked.firefox
          ? ''
          : BrowserCookies.keyringPassword(
              switch (picked.browser) {
                'Chrome' => 'chrome',
                'Brave' => 'brave-browser',
                'Edge' => 'microsoft-edge',
                'Vivaldi' => 'vivaldi',
                _ => 'chromium',
              },
            );
      final jar = importer.import(picked, keyringPassword: password);
      if (jar == null) {
        return (
          message: 'Could not read cookies from ${picked.label}. Firefox works '
              'best; Chromium stores encrypted with v20 cannot be read.',
          changed: false,
        );
      }
      importer.write(jar, Session.dataDir);
      reload();
      return (
        message: jar.signedIn
            ? 'Imported ${jar.cookies.length} cookies — signed in.'
            : 'Imported ${jar.cookies.length} cookies, but none of them are a '
                'sign-in. Import the profile you are actually logged in with.',
        changed: true,
      );
    } catch (e) {
      return (message: 'Import failed: $e', changed: false);
    }
  }

  static Future<void> copyPath() =>
      Clipboard.setData(ClipboardData(text: path()));
}
