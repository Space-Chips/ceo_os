import 'dart:io';

import 'package:ceo_os/components/narrator_language_toggle.dart';
import 'package:ceo_os/components/typing_narrator.dart';
import 'package:ceo_os/core/providers/language_provider.dart';
import 'package:ceo_os/core/providers/theme_provider.dart';
import 'package:ceo_os/features/ceo_mode/blackout_briefing_screen.dart';
import 'package:ceo_os/features/control_center_setup/widgets/module_demos.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The language toggle is only worth putting on a narrated screen if it works
/// *while the narrator is speaking*. Two things have to hold, and neither is
/// visible from a screenshot:
///
///  1. the lines already said switch too — otherwise the screen ends up half
///     English and half French, which is what Apple rejected this app for;
///  2. the sentence being typed does not start over — it changes language
///     under the reader and carries on from where they had got to.
///
/// [narrator_language_test.dart] guards that the copy exists in both
/// languages. This one guards that switching between them actually lands.
ThemeProvider? _sharedTheme;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
    );
  });

  Future<LanguageProvider> mount(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final language = LanguageProvider();
    addTearDown(language.dispose);
    await language.setLanguage('en', persistToCloud: false);
    final theme = _sharedTheme ??= ThemeProvider();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<LanguageProvider>.value(value: language),
          ChangeNotifierProvider<ThemeProvider>.value(value: theme),
        ],
        child: MaterialApp(home: screen),
      ),
    );
    return language;
  }

  List<String> spoken(WidgetTester tester) => tester
      .widget<NarratorConversation>(find.byType(NarratorConversation))
      .entries
      .map((e) => e.text)
      .toList();

  /// How much of the newest line has been written so far.
  int typedLength(WidgetTester tester) {
    final narrator = find.byType(TypingNarrator);
    final rendered = tester.widget<Text>(
      find.descendant(of: narrator, matching: find.byType(Text)).first,
    );
    return (rendered.textSpan?.toPlainText() ?? '').length;
  }

  group('blackout briefing', () {
    testWidgets('the toggle is on the screen the narrator speaks on', (
      tester,
    ) async {
      await mount(tester, const BlackoutBriefingScreen());
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(NarratorLanguageToggle), findsOneWidget);
      expect(find.text('English'), findsOneWidget);
    });

    testWidgets('switching mid-sentence re-says every line, including the '
        'settled ones', (tester) async {
      final language = await mount(tester, const BlackoutBriefingScreen());

      // Far enough in that a line has settled and another is being written.
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final before = spoken(tester);
      expect(before.length, greaterThan(1), reason: 'nothing has settled yet');
      expect(before.first, contains('system apps'));

      await language.setLanguage('fr', persistToCloud: false);
      await tester.pump();

      final after = spoken(tester);
      expect(after.length, before.length, reason: 'the flow restarted');
      // The whole conversation moved, not just the line still being typed.
      for (final line in after) {
        expect(line, isNot(anyOf(before)));
      }
      expect(after.first, contains('apps système'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the line being typed keeps its place instead of starting '
        'over', (tester) async {
      final language = await mount(tester, const BlackoutBriefingScreen());

      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final progress = typedLength(tester);
      expect(progress, greaterThan(4), reason: 'it has barely started');
      final wholeLine = spoken(tester).last.length;
      expect(progress, lessThan(wholeLine), reason: 'it already finished');

      await language.setLanguage('fr', persistToCloud: false);
      await tester.pump();

      final resumed = typedLength(tester);
      final expected = (progress / wholeLine * spoken(tester).last.length)
          .round();
      // Same fraction of the sentence, not the same character count: French
      // runs about a fifth longer, so carrying the index over would rewind.
      expect(resumed, closeTo(expected, 1));
      expect(resumed, greaterThan(0), reason: 'the line started over');
    });

    testWidgets('switching after the narrator has finished leaves it '
        'finished', (tester) async {
      final language = await mount(tester, const BlackoutBriefingScreen());

      for (var i = 0; i < 200; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Start the Blackout'), findsOneWidget);

      await language.setLanguage('fr', persistToCloud: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // The last line is whole in French, and the button that waits on it did
      // not go back into hiding.
      expect(typedLength(tester), spoken(tester).last.length);
      expect(find.text('Lancer le Blackout'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('demos', () {
    /// A demo's phases are exactly as long as the sentences they carry, so the
    /// other language is a different tempo — not the same one relabelled.
    /// Rebuilding the playback would restart the demo from phase 0, which is
    /// the one thing a mid-demo switch must not do.
    testWidgets('a language switch re-times the demo where it stands', (
      tester,
    ) async {
      DemoClock? seen;
      // Phase 1's sentence is three times longer in the second language; the
      // rest are unchanged. Uniform weights would be indistinguishable — the
      // weights are relative, so doubling them all changes nothing.
      var weights = <double>[1, 1, 1, 1];
      late StateSetter reweight;

      await tester.pumpWidget(
        CupertinoApp(
          home: SizedBox(
            height: 400,
            child: StatefulBuilder(
              builder: (context, setState) {
                reweight = setState;
                return DemoPlayback(
                  phaseCount: 4,
                  phaseWeights: weights,
                  replayLabel: 'again',
                  builder: (context, clock) {
                    seen = clock;
                    return const SizedBox.expand();
                  },
                );
              },
            ),
          ),
        ),
      );

      // 4.5s into a 12s run: halfway through phase 1.
      await tester.pump(const Duration(milliseconds: 4500));
      final before = seen!;
      expect(before.phase, 1);
      expect(before.linear, closeTo(0.5, 0.02));

      reweight(() => weights = <double>[1, 3, 1, 1]);
      await tester.pump();

      // Same place in the demo's own story — the only coordinate that means
      // the same thing at either tempo.
      expect(seen!.phase, 1, reason: 'the demo restarted');
      expect(seen!.linear, closeTo(before.linear, 0.02));

      // And it genuinely runs to the new clock: under the old weights the run
      // would end at exactly this point.
      await tester.pump(const Duration(milliseconds: 7500));
      expect(
        seen!.loop,
        lessThan(1),
        reason: 'still playing to the old timing',
      );
    });
  });

  /// Structural, like [narrator_language_test.dart]: mounting all five
  /// surfaces would need most of the app booted, and the failure being guarded
  /// against is someone adding a sixth narrated screen and forgetting the
  /// switch — which shows up in the source, not in a rendered frame.
  test('every surface the narrator speaks on carries the toggle', () {
    const surfaces = [
      // The welcome intro is no longer a surface of its own: it is the first
      // step of the setup screen below, and speaks through that screen's
      // narrator — so it is covered by the entry that follows.
      'lib/features/control_center_setup/control_center_setup_screen.dart',
      'lib/features/control_center_setup/widgets/module_info_sheet.dart',
      'lib/features/ceo_mode/blackout_briefing_screen.dart',
      'lib/features/first_run/widgets/first_run_overlay.dart',
      'lib/features/first_run/widgets/rank_unlock_overlay.dart',
    ];
    for (final path in surfaces) {
      final file = File(path);
      expect(file.existsSync(), isTrue, reason: '$path moved or was deleted');
      expect(
        file.readAsStringSync(),
        contains('NarratorLanguageToggle('),
        reason:
            '$path narrates but offers no way out of the wrong language. '
            'Place the shared NarratorLanguageToggle top-right.',
      );
    }
  });
}
