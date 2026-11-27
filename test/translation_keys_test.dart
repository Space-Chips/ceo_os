import 'dart:io';

import 'package:ceo_os/core/providers/language_overrides.dart';
import 'package:ceo_os/features/control_center_setup/control_center_setup_models.dart';
import 'package:flutter_test/flutter_test.dart';

/// Guards every `t('...')` call site in the app.
///
/// `LanguageProvider.t()` falls back to the key itself when a lookup misses,
/// and then swaps underscores for spaces — so a missing key does not throw, it
/// silently renders as a sentence-shaped string. `screen_time_blocked_app`
/// reached production that way and became the visible name of a blocked app:
/// the app was stored under "Screen time blocked app 3", the automatic name
/// repair did not recognise that as a placeholder, and the daily-limit
/// notification announced it to the user.
///
/// Scanning the source is what makes this permanent. A new `t('...')` with no
/// entry in the tables fails here rather than shipping as English-looking
/// filler — the exact defect Apple rejected this app for once already.
void main() {
  final libDir = Directory('lib');

  /// Keys declared in either translation source, in any locale table.
  Set<String> definedKeys() {
    final defined = <String>{};
    for (final path in const [
      'lib/core/providers/language_overrides.dart',
      'lib/core/providers/language_provider.dart',
    ]) {
      final src = File(path).readAsStringSync();
      for (final m in RegExp(
        r"^\s*'([a-z0-9_]+)'\s*:",
        multiLine: true,
      ).allMatches(src)) {
        defined.add(m.group(1)!);
      }
    }
    return defined;
  }

  /// Every literal key passed to `t(...)` or `_t(...)` outside the tables.
  Map<String, String> usedKeys() {
    final used = <String, String>{};
    final call = RegExp(r"\b_?t\(\s*'([a-z0-9_]+)'\s*\)");
    for (final entity in libDir.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.path.contains('language_overrides') ||
          entity.path.contains('language_provider')) {
        continue;
      }
      for (final m in call.allMatches(entity.readAsStringSync())) {
        used.putIfAbsent(m.group(1)!, () => entity.path);
      }
    }
    return used;
  }

  /// Keys declared **for one locale**, across both translation sources.
  ///
  /// [definedKeys] deliberately does not care which table a key came from — a
  /// missing English key still renders as itself, which is all it guards. That
  /// is too weak for a name the user reads in French: `t()` falls back to the
  /// English table, so a French entry can simply be absent and the French app
  /// shows the English word without anything failing.
  Set<String> keysForLocale(String locale) {
    final keys = <String>{};
    for (final path in const [
      'lib/core/providers/language_overrides.dart',
      'lib/core/providers/language_provider.dart',
    ]) {
      final src = File(path).readAsStringSync();
      var from = 0;
      while (true) {
        final header = src.indexOf("  '$locale': {", from);
        if (header < 0) break;
        var depth = 0;
        var end = src.indexOf('{', header);
        final open = end;
        for (var i = open; i < src.length; i++) {
          if (src[i] == '{') depth++;
          if (src[i] == '}') {
            depth--;
            if (depth == 0) {
              end = i;
              break;
            }
          }
        }
        for (final m in RegExp(
          r"^\s*'([a-z0-9_]+)'\s*:",
          multiLine: true,
        ).allMatches(src.substring(open, end))) {
          keys.add(m.group(1)!);
        }
        from = end;
      }
    }
    return keys;
  }

  /// Every module and shortcut the control-center setup can put on screen.
  List<ControlCenterItem> catalogItems() => [
    for (final module in ControlCenterCatalog.mainModules)
      ControlCenterModuleItem(module),
    for (final shortcut in ControlCenterCatalog.shortcuts)
      ControlCenterShortcutItem(shortcut),
  ];

  test('every translation key used in lib/ is defined', () {
    final defined = definedKeys();
    final missing =
        usedKeys().entries
            .where((e) => !defined.contains(e.key))
            .map((e) => '${e.key}  (${e.value})')
            .toList()
          ..sort();

    expect(
      missing,
      isEmpty,
      reason:
          'these keys would render as their own name with the underscores '
          'swapped for spaces:\n${missing.join('\n')}',
    );
  });

  test('the placeholder names the repair pass looks for stay in sync', () {
    // `_isGenericAppName` in screen_time_screen.dart compares against the
    // *rendered* placeholder. If this copy changes without that list changing,
    // stored placeholder names stop being recognised as placeholders and the
    // real app name is never fetched — which is how the bug started.
    final source = File(
      'lib/features/legacy/screen_time_screen.dart',
    ).readAsStringSync();
    for (final locale in const ['en', 'fr']) {
      final placeholder =
          kTranslationOverrides[locale]!['screen_time_blocked_app']!;
      expect(
        source.contains("'${placeholder.toLowerCase()}'"),
        isTrue,
        reason:
            '_isGenericAppName must list "${placeholder.toLowerCase()}" so a '
            'stored $locale placeholder is still recognised as one',
      );
    }
  });

  /// The names of the apps the user picks during onboarding.
  ///
  /// These are the one piece of setup copy that is *not* narrator prose: the
  /// same four modules and four shortcuts are named again on the home menu, in
  /// the first-run checklist and in the home widget. They used to be typed out
  /// wherever they appeared — the picker held English-only literals, the side
  /// menu held a second English-only map, and the checklist a third, already
  /// bilingual, set of spellings. So the picker stayed English in French, and
  /// no two surfaces agreed on what "Screen Time" is called.
  ///
  /// They now hold a translation key instead, which is what these two tests
  /// pin: the key resolves in both languages, and the home menu asks for the
  /// same keys the picker does.
  test('every control-center item is named in both languages', () {
    final en = keysForLocale('en');
    final fr = keysForLocale('fr');

    final missing = <String>[];
    for (final item in catalogItems()) {
      if (!en.contains(item.titleKey)) {
        missing.add('${item.id}: en/${item.titleKey}');
      }
      if (!fr.contains(item.titleKey)) {
        missing.add('${item.id}: fr/${item.titleKey}');
      }
    }

    expect(
      missing,
      isEmpty,
      reason:
          'a missing entry does not throw — `t()` falls through to the English '
          'table, so the picker shows the English name to a French user:\n'
          '${missing.join('\n')}',
    );
  });

  test('the home menu names the modules the way setup named them', () {
    final source = File(
      'lib/features/home/home_screen.dart',
    ).readAsStringSync();
    final moduleKeys = {
      for (final module in ControlCenterCatalog.mainModules)
        ControlCenterModuleItem(module).titleKey,
    };

    // The side-menu toggles.
    final toggleKeys = RegExp(
      r"titleKey: '([a-z0-9_]+)'",
    ).allMatches(source).map((m) => m.group(1)!).toSet();
    expect(
      toggleKeys,
      moduleKeys,
      reason:
          'the side menu and the setup picker must ask the translation table '
          'for the same names, or the app the user chose is called something '
          'else the moment they reach the home screen',
    );

    // The home cards themselves.
    final called = RegExp(
      r"\bt\(\s*'([a-z0-9_]+)'\s*\)",
    ).allMatches(source).map((m) => m.group(1)!).toSet();
    expect(
      moduleKeys.difference(called),
      isEmpty,
      reason: 'these module names are no longer read by the home cards',
    );
  });
}
