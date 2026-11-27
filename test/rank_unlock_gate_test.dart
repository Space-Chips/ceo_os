import 'dart:async';

import 'package:ceo_os/core/app_events.dart';
import 'package:ceo_os/core/models/user_models.dart';
import 'package:ceo_os/core/providers/language_provider.dart';
import 'package:ceo_os/features/first_run/rank_unlock_gate.dart';
import 'package:ceo_os/features/first_run/widgets/rank_unlock_overlay.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// *When* the pack is offered — the overlay's own behaviour is covered in
/// `rank_unlock_overlay_test.dart`.
///
/// The gate has one moment to get right, and it is the moment the whole guide
/// builds towards: the first completed Blackout. Getting it wrong is invisible
/// — no error, no log, just a reward that never arrives.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
    );
  });

  UserRank rank(String name, int level) => UserRank(
    id: 'r',
    createdBy: 'u',
    rankName: name,
    rankLevel: level,
    createdAt: DateTime(2026),
  );

  Future<void> pumpGate(
    WidgetTester tester,
    Future<UserRank?> Function() readRank, {
    Map<String, Object> prefs = const {},
  }) async {
    SharedPreferences.setMockInitialValues(prefs);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final language = LanguageProvider();
    addTearDown(language.dispose);

    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Stack(
            children: [
              const SizedBox.expand(),
              RankUnlockGate(readRank: readRank),
            ],
          ),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<LanguageProvider>.value(
        value: language,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    // Prefs and the rank read are both async; the gate shows nothing until it
    // knows what has already been celebrated.
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('a rank the user has not been shown opens a pack', (
    tester,
  ) async {
    await pumpGate(tester, () async => rank('Bronze', 1));
    expect(find.byType(RankUnlockOverlay), findsOneWidget);
  });

  testWidgets('a rank already celebrated is not replayed', (tester) async {
    await pumpGate(
      tester,
      () async => rank('Bronze', 1),
      prefs: const {RankUnlockGate.prefKey: 1},
    );
    expect(find.byType(RankUnlockOverlay), findsNothing);
  });

  testWidgets('no rank yet means no pack', (tester) async {
    await pumpGate(tester, () async => null);
    expect(find.byType(RankUnlockOverlay), findsNothing);
  });

  testWidgets('replaying the onboarding brings the packs back', (tester) async {
    // The gate is mounted for the life of the app shell and holds the last
    // read in memory, so clearing the stored flag behind its back would change
    // nothing until the next cold start — which is exactly the kind of reset
    // that looks broken to whoever just tapped it.
    await pumpGate(
      tester,
      () async => rank('Bronze', 1),
      prefs: const {RankUnlockGate.prefKey: 1},
    );
    expect(find.byType(RankUnlockOverlay), findsNothing);

    reportOnboardingReset();
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(RankUnlockOverlay), findsOneWidget);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt(RankUnlockGate.prefKey), isNull);
  });

  testWidgets('the news is not lost when it lands mid-check', (tester) async {
    // The failure this reproduces: the first Blackout is recorded at exactly
    // the moment the gate is already reading — the app has just come back, boot
    // fires one read, and closing the session fires another a beat later. The
    // first read started before the session existed and answers "no rank"; the
    // second used to be dropped for overlapping it. Result: Bronze earned, no
    // pack, and nothing that ever looks again.
    var reads = 0;
    final firstRead = Completer<void>();

    Future<UserRank?> readRank() async {
      reads++;
      if (reads == 1) {
        // Held open so the session can be recorded underneath it.
        await firstRead.future;
        return null;
      }
      return rank('Bronze', 1);
    }

    await pumpGate(tester, readRank);
    expect(reads, 1, reason: 'boot should have started a read');
    expect(find.byType(RankUnlockOverlay), findsNothing);

    // The session lands while that first read is still in flight.
    reportAppDataChange();
    await tester.pump();

    firstRead.complete();
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(reads, 2, reason: 'the dropped signal must be picked back up');
    expect(find.byType(RankUnlockOverlay), findsOneWidget);
  });
}
