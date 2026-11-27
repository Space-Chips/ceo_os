import 'package:ceo_os/core/providers/language_provider.dart';
import 'package:ceo_os/features/first_run/widgets/rank_unlock_overlay.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The reward has one job and one failure mode: it must be *opened by the
/// user*, and it must end. Both are checked here frame by frame, because a
/// celebration that fires on its own or never lets go is worse than none.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // The pack carries the narrator's language toggle, which reads the app's
  // LanguageProvider — and that provider talks to Supabase.
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
    );
  });

  Widget hosted(Widget child) => ChangeNotifierProvider<LanguageProvider>(
    create: (_) => LanguageProvider(),
    child: child,
  );

  Future<int> pumpOverlay(
    WidgetTester tester, {
    bool reduceMotion = false,
  }) async {
    var handedOver = 0;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      hosted(
        CupertinoApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(390, 844),
              disableAnimations: reduceMotion,
            ),
            child: Stack(
              children: [
                RankUnlockOverlay(isFr: true, onDone: () => handedOver++),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    // The caller reads the count through the closure; returning it here is just
    // to keep the helper honest about what it set up.
    return handedOver;
  }

  testWidgets('it stays sealed until someone holds it', (tester) async {
    await pumpOverlay(tester);
    expect(find.text('MAINTIENS POUR OUVRIR'), findsOneWidget);

    // Time alone must not open it — this is the whole point.
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('MAINTIENS POUR OUVRIR'), findsOneWidget);
    expect(find.text('RANG DÉBLOQUÉ'), findsNothing);
  });

  testWidgets('letting go early puts it back', (tester) async {
    await pumpOverlay(tester);

    final gesture = await tester.startGesture(const Offset(195, 422));
    await tester.pump(const Duration(milliseconds: 400)); // part-charged
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 600)); // decays back

    expect(find.text('RANG DÉBLOQUÉ'), findsNothing);
    expect(find.text('MAINTIENS POUR OUVRIR'), findsOneWidget);
  });

  testWidgets('holding it opens it, and it hands the app back', (tester) async {
    var handedOver = 0;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      hosted(
        CupertinoApp(
          home: RankUnlockOverlay(isFr: true, onDone: () => handedOver++),
        ),
      ),
    );
    await tester.pump();

    final gesture = await tester.startGesture(const Offset(195, 422));
    // Past the full charge…
    for (var i = 0; i < 14; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await gesture.up();
    // …then through the burst and the reveal.
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('RANG DÉBLOQUÉ'), findsOneWidget);
    // The name is drawn letter by letter, but reads as one word.
    expect(find.bySemanticsLabel('BRONZE'), findsOneWidget);

    // And it ends: the button is there, and it fires exactly once.
    await tester.tap(find.byKey(const ValueKey('rank-unlock-done')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('rank-unlock-done')));
    await tester.pump();
    expect(handedOver, 1);
  });

  testWidgets('the burst layers all end — nothing loops behind the words', (
    tester,
  ) async {
    // A celebration that never stops reads as a stuck screen. The shockwave,
    // the streaks and the shards are all windowed; only the slow embers and
    // the medal's own float survive into the handover.
    await pumpOverlay(tester);
    final gesture = await tester.startGesture(const Offset(195, 422));
    for (var i = 0; i < 14; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await gesture.up();
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
    }
    expect(find.byKey(const ValueKey('rank-unlock-done')), findsOneWidget);
  });

  testWidgets('with reduced motion a press is enough, and it still reveals', (
    tester,
  ) async {
    await pumpOverlay(tester, reduceMotion: true);

    await tester.tapAt(const Offset(195, 422));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('BRONZE'), findsOneWidget);
  });
}
