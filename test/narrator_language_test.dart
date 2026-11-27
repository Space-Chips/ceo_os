import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards the narrator and the demo mock-ups against drifting back to English.
///
/// Every surface the narrator speaks on carries an `isFr` flag and picks its
/// copy from it, so the whole conversation stays in one language and follows a
/// language change. The failure mode is not a crash — it is a screen that
/// silently mixes languages, which is what Apple rejected this app for once.
///
/// So this scans the sources rather than the rendered output: a new English
/// literal added without a French branch fails here, at the moment it is
/// written.
void main() {
  /// Files whose user-visible copy must exist in both languages.
  const surfaces = [
    'lib/features/control_center_setup/widgets/module_demos.dart',
    'lib/features/control_center_setup/widgets/dashboard_intro_screen.dart',
    'lib/features/control_center_setup/widgets/dashboard_widgets_screen.dart',
    'lib/features/control_center_setup/control_center_setup_screen.dart',
    'lib/features/first_run/widgets/first_run_overlay.dart',
    'lib/features/first_run/widgets/rank_unlock_overlay.dart',
    'lib/features/ceo_mode/blackout_briefing_screen.dart',
  ];

  /// Words that only appear in English prose. Deliberately narrow: the point is
  /// to catch sentences, not to police every noun the two languages share.
  final english = RegExp(
    r"\b(your|you|the|this|that|these|those|with|from|what|when|here|every|"
    r"and|will|can't|don't|it's|open|opens|choose|pick|create|add|see|block)\b",
    caseSensitive: false,
  );
  final french = RegExp(
    r"\b(le|la|les|tu|ton|ta|tes|de|des|du|une|un|est|sont|pour|avec|que|qui|"
    r"ce|cette|ne|pas|sur|dans|ici|ça|toi|par|au|aux|en|et)\b",
    caseSensitive: false,
  );
  final literal = RegExp(r"'((?:[^'\\\n]|\\.){8,200})'");

  /// How far apart a string and its `isFr` selector may sit. A French/English
  /// list pair is the widest real case in these files.
  const window = 30;

  for (final path in surfaces) {
    test('${path.split('/').last} keeps its copy bilingual', () {
      final file = File(path);
      expect(file.existsSync(), isTrue, reason: '$path moved or was deleted');
      final lines = file.readAsStringSync().split('\n');

      final orphans = <String>[];
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        final trimmed = line.trimLeft();
        if (trimmed.startsWith('//') ||
            trimmed.startsWith('///') ||
            trimmed.startsWith('*') ||
            // Assertion messages are for developers, not users.
            trimmed.startsWith('}) : assert(') ||
            line.contains('assert(') ||
            // Nor are log lines: they never reach the narrator, and a failure
            // worth reporting must not have to be said twice to be allowed.
            line.contains('AppLogger.')) {
          continue;
        }

        final near = lines
            .sublist(
              (i - window).clamp(0, lines.length),
              (i + window).clamp(0, lines.length),
            )
            .join('\n');
        if (near.contains('isFr')) continue;

        for (final m in literal.allMatches(line)) {
          final value = m.group(1)!;
          if (!value.contains(' ') && !value.contains(r'\n')) continue;
          if (english.allMatches(value).length <=
              french.allMatches(value).length) {
            continue;
          }
          orphans.add('  L${i + 1}: $value');
        }
      }

      expect(
        orphans,
        isEmpty,
        reason:
            'English copy with no French branch — the narrator would switch '
            'language mid-conversation:\n${orphans.join('\n')}',
      );
    });
  }
}
