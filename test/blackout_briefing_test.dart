import 'package:ceo_os/components/typing_narrator.dart';
import 'package:ceo_os/core/providers/language_provider.dart';
import 'package:ceo_os/core/providers/theme_provider.dart';
import 'package:ceo_os/features/ceo_mode/blackout_briefing_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The Blackout briefing replaced a three-page preparation flow. What has to
/// survive that trade is the content: the flow's two instructions still have to
/// be said, and the narrator has to sign off — this is the last thing it says
/// in the whole onboarding.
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

  Future<List<String>> play(WidgetTester tester, {bool isFr = true}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // 'en' is the provider's default, so French has to be asked for.
    final language = LanguageProvider();
    addTearDown(language.dispose);
    await language.setLanguage(isFr ? 'fr' : 'en', persistToCloud: false);
    // ThemeProvider keeps process-wide state, so it is created once and never
    // disposed here — disposing it would poison the next test.
    final theme = _sharedTheme ??= ThemeProvider();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<LanguageProvider>.value(value: language),
          ChangeNotifierProvider<ThemeProvider>.value(value: theme),
        ],
        child: const MaterialApp(home: BlackoutBriefingScreen()),
      ),
    );

    // Typed at reading pace, so the three lines are pumped through rather than
    // settled: `pumpAndSettle` never converges on a screen that is still
    // writing itself.
    for (var i = 0; i < 200; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
    }

    // Read off the conversation, not off the screen: it settles every finished
    // line into a plain Text and keeps only the newest as a [TypingNarrator],
    // so counting narrators would always answer one.
    return tester
        .widget<NarratorConversation>(find.byType(NarratorConversation))
        .entries
        .map((e) => e.text)
        .toList();
  }

  testWidgets('it says what the removed flow used to say, then leaves', (
    tester,
  ) async {
    final lines = await play(tester);
    expect(lines.length, 3);

    // The two instructions the intro and the four-step checklist carried.
    expect(lines[0], contains('apps système'));
    expect(lines[1], contains('dossier'));

    // And the sign-off. The narrator has been talking since the welcome
    // screen; it does not simply stop.
    expect(lines.last, contains('Bon Blackout'));
  });

  testWidgets('there is no way out but reading it', (tester) async {
    // The flow this replaced had a Skip button on every one of its three
    // pages — which is what a flow gets when it is longer than what it has to
    // say. Three sentences do not need an escape hatch.
    await play(tester);
    expect(find.text('Passer'), findsNothing);
    expect(find.text('Skip'), findsNothing);
    expect(find.text('Lancer le Blackout'), findsOneWidget);
  });

  testWidgets('the button waits for the narrator to finish', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final language = LanguageProvider();
    addTearDown(language.dispose);
    await language.setLanguage('fr', persistToCloud: false);
    final theme = _sharedTheme ??= ThemeProvider();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<LanguageProvider>.value(value: language),
          ChangeNotifierProvider<ThemeProvider>.value(value: theme),
        ],
        child: const MaterialApp(home: BlackoutBriefingScreen()),
      ),
    );

    // Mid-sentence: the button holds its space, but is invisible and inert —
    // offering it early is offering the user a way to not read the one thing
    // they have to do by hand.
    await tester.pump(const Duration(milliseconds: 400));
    final early = tester.widget<AnimatedOpacity>(
      find.byType(AnimatedOpacity).first,
    );
    expect(early.opacity, 0);

    for (var i = 0; i < 200; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final late_ = tester.widget<AnimatedOpacity>(
      find.byType(AnimatedOpacity).first,
    );
    expect(late_.opacity, 1);
  });

  testWidgets('it speaks English too', (tester) async {
    final lines = await play(tester, isFr: false);
    expect(lines.length, 3);
    expect(lines[1], contains('folder'));
    expect(lines.last, contains('Blackout'));
  });
}
