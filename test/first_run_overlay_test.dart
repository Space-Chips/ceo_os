import 'package:ceo_os/components/narrator_language_toggle.dart';
import 'package:ceo_os/components/typing_narrator.dart';
import 'package:ceo_os/core/access/access_tier.dart';
import 'package:ceo_os/features/control_center_setup/control_center_setup_models.dart';
import 'package:ceo_os/features/first_run/first_run_controller.dart';
import 'package:ceo_os/features/first_run/first_run_models.dart';
import 'package:ceo_os/core/theme/app_colors.dart';
import 'package:ceo_os/features/first_run/widgets/first_run_beacon.dart';
import 'package:ceo_os/features/first_run/widgets/first_run_overlay.dart';
import 'package:ceo_os/core/providers/language_provider.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// What the panel must get right, in Stripe's terms: it stays small, it shows
/// progress, it offers exactly one action, and it never does the action itself.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // The panel carries the narrator's language toggle, which reads the app's
  // LanguageProvider — and that provider talks to Supabase. Booting a stub is
  // what every other narrated-surface test does.
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
    );
  });

  /// Hosts the panel under a **French** provider.
  ///
  /// The panel is handed `isFr: true` here, and in the app that flag is read
  /// off this very provider — `first_run_page.dart` passes
  /// `NarratorLanguageToggle.watch(context)`. So the two can never disagree in
  /// production, and they must not disagree here either: the checklist now
  /// takes its group names from the control-center catalog, which resolves
  /// them through the provider's translation table. An English host with a
  /// French panel is a state the app cannot be in.
  Future<Widget> hosted(Widget child) async {
    final language = LanguageProvider();
    addTearDown(language.dispose);
    await language.setLanguage('fr', persistToCloud: false);
    return ChangeNotifierProvider<LanguageProvider>.value(
      value: language,
      child: child,
    );
  }

  /// A controller on the God plan, with [modules] on the Control Center.
  ///
  /// By default the entry (Screen time, then Blackout) is already walked, so
  /// what the panel shows is the God checklist these tests are about. Pass
  /// `entryWalked: false` to see the entry first, as a God who never walked it
  /// does.
  Future<FirstRunController> controllerWith({
    required Set<MainModule> modules,
    FirstRunSnapshot probe = const FirstRunSnapshot(),
    bool entryWalked = true,
  }) async {
    SharedPreferences.setMockInitialValues({'language_preference_v1': 'fr'});
    // Armed first: the panel only shows for a user who has just walked out of
    // setup, so a controller built cold stays hidden — which is the point of
    // the arming, and would otherwise make every test here assert on an empty
    // screen.
    await FirstRunController.arm();
    final controller = FirstRunController();
    addTearDown(controller.dispose);
    await controller.initialize(
      tier: AccessTier.god,
      enabledModules: modules,
      probe: entryWalked ? _withBlackoutSession(probe) : probe,
    );
    if (entryWalked) await controller.markVisited(FirstRunStep.openBlackout);
    return controller;
  }

  Future<void> pump(
    WidgetTester tester,
    FirstRunController controller, {
    Size size = const Size(390, 844),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      await hosted(
        CupertinoApp(
          home: CupertinoPageScaffold(
            child: Stack(
              children: [
                // Stands in for the product underneath: it must stay reachable.
                Center(
                  child: CupertinoButton(
                    onPressed: () {},
                    child: const Text('PRODUIT'),
                  ),
                ),
                // The real control the guide points at.
                Align(
                  alignment: Alignment.topCenter,
                  child: FirstRunBeacon(
                    step: FirstRunStep.taskCreate,
                    child: Container(
                      key: const ValueKey('target'),
                      width: 80,
                      height: 80,
                      color: AppColors.cardBase,
                    ),
                  ),
                ),
                AnimatedBuilder(
                  animation: controller,
                  builder: (context, _) =>
                      FirstRunOverlay(controller: controller, isFr: true),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('the guide says hello before it gives an order', (tester) async {
    // The checklist opens by itself the moment setup ends. Opening on "go and
    // do this" reads as being handed a chore before anyone has said hello.
    final controller = await controllerWith(modules: {MainModule.habits});
    await pump(tester, controller);
    // The narrator writes letter by letter, so a prefix is what is on screen
    // first — and the whole line would not be there before the interlude ends.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));

    expect(find.textContaining('Ton centre'), findsOneWidget);
  });

  testWidgets('finishing something is acknowledged before the next order', (
    tester,
  ) async {
    // Without this, ticking a mission off was answered only by being sent
    // somewhere else — a machine advancing, rather than someone noticing.
    final controller = await controllerWith(modules: {MainModule.todo});
    await pump(tester, controller);
    // Let the opening have its moment and clear.
    await tester.pump(const Duration(milliseconds: 2600));

    controller.update(
      enabledModules: {MainModule.todo},
      probe: const FirstRunSnapshot(hasTask: true, hasBlackoutSession: true),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.textContaining('Tâche'), findsOneWidget);
  });

  testWidgets('it needs a full box, and the shell must give it one', (
    tester,
  ) async {
    // The bug this pins: the shell handed the overlay a bottom-pinned strip.
    // A Stack whose only child is positioned collapses to nothing, so the
    // panel came up squashed — it looked folded before anyone touched it.
    final controller = await controllerWith(modules: {MainModule.habits});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      await hosted(
        CupertinoApp(
          home: Stack(
            children: [
              const Positioned.fill(child: SizedBox()),
              // Exactly how `app_router.dart` mounts it.
              Positioned.fill(
                child: FirstRunOverlay(controller: controller, isFr: true),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    final panel = tester.getRect(find.byKey(const ValueKey('first-run-panel')));
    expect(
      panel.height,
      greaterThan(120),
      reason: 'the panel must open at its natural height, not squashed',
    );
    expect(find.text('Créer un objectif'), findsOneWidget);
  });

  testWidgets('it opens unfolded', (tester) async {
    final controller = await controllerWith(modules: {MainModule.habits});
    await pump(tester, controller);

    // Folding is the user's choice; nothing may pre-empt it.
    expect(find.text('Créer un objectif'), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.chevron_down), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.chevron_up), findsNothing);
  });

  testWidgets('the panel leaves the product visible', (tester) async {
    final controller = await controllerWith(
      modules: {MainModule.habits, MainModule.todo},
    );
    await pump(tester, controller);

    // The whole point of the redesign: the guide is a panel, not a screen.
    expect(find.text('PRODUIT'), findsOneWidget);

    final panel = tester.getRect(find.byKey(const ValueKey('first-run-panel')));
    expect(
      panel.height,
      lessThan(844 * 0.5),
      reason: 'the panel must not grow into a screen',
    );
  });

  testWidgets('it stays a panel even in the worst case', (tester) async {
    // Every app on, and the longest group (screen time, six steps) open. This
    // is the configuration the folding was invented for.
    final controller = await controllerWith(
      modules: MainModule.values.toSet(),
      probe: const FirstRunSnapshot(
        hasGoal: true,
        hasHabit: true,
        hasTask: true,
        hasEvent: true,
      ),
    );
    await controller.markVisited(FirstRunStep.habitGrid);
    await controller.markVisited(FirstRunStep.taskMatrix);
    await pump(tester, controller);

    expect(find.text('PRODUIT'), findsOneWidget);
    final panel = tester.getRect(find.byKey(const ValueKey('first-run-panel')));
    expect(panel.height, lessThan(844 * 0.5));
    expect(panel.width, lessThanOrEqualTo(288));
  });

  testWidgets('only the group being worked through is opened', (tester) async {
    final controller = await controllerWith(
      modules: {MainModule.habits, MainModule.todo},
      probe: const FirstRunSnapshot(hasHabit: true),
    );
    await pump(tester, controller);

    // Overall progress, then the current group's own count. Five chores: three
    // habits and two To-Do. The Blackout entry was walked before, so it is not
    // listed.
    expect(find.text('1/5'), findsOneWidget);
    expect(find.text('Habitudes'), findsOneWidget);
    expect(find.text('1/3'), findsOneWidget);

    // Its steps are listed…
    expect(find.text('Créer un objectif'), findsOneWidget);
    expect(find.text('Créer une habitude'), findsOneWidget);
    expect(find.text('Voir ta semaine'), findsOneWidget);

    // …and the others stay one folded line each. Thirteen open lines would be
    // a wall, which is exactly what the redesign was avoiding.
    expect(find.text('To-Do'), findsOneWidget);
    expect(find.text('Ajouter une tâche'), findsNothing);
    expect(find.text('Ouvrir ton dashboard'), findsNothing);
  });

  testWidgets('a God who never walked the entry is walked through it first', (
    tester,
  ) async {
    // The base checklist is the entry of the app, so it comes before the
    // modules even on God — and its group is named from the translation table.
    final controller = await controllerWith(
      modules: {MainModule.habits},
      entryWalked: false,
    );
    await pump(tester, controller);

    expect(find.text('Blackout'), findsOneWidget);
    expect(find.text('Ouvrir Blackout'), findsOneWidget);
    expect(find.text('Créer un objectif'), findsNothing);
  });

  testWidgets('finishing a group opens the next one', (tester) async {
    final controller = await controllerWith(
      modules: {MainModule.habits, MainModule.todo},
      probe: const FirstRunSnapshot(hasGoal: true, hasHabit: true),
    );
    await pump(tester, controller);
    expect(find.text('Voir ta semaine'), findsOneWidget);

    await controller.markVisited(FirstRunStep.habitGrid);
    await tester.pump();

    expect(find.text('Voir ta semaine'), findsNothing);
    expect(find.text('Ajouter une tâche'), findsOneWidget);
  });

  testWidgets('no shortcut button — the guide points, it does not jump', (
    tester,
  ) async {
    final controller = await controllerWith(
      modules: {MainModule.habits, MainModule.todo},
    );
    await pump(tester, controller);

    expect(find.textContaining('Aller à'), findsNothing);
    // One button inside the guide, and it is the language toggle — not a
    // "go there for me" shortcut. (The other CupertinoButton on screen is the
    // product stand-in underneath.)
    expect(
      find.descendant(
        of: find.byType(FirstRunOverlay),
        matching: find.byType(CupertinoButton),
      ),
      findsOneWidget,
    );
    expect(find.byType(NarratorLanguageToggle), findsOneWidget);
  });

  testWidgets('the current step makes the real control blink', (tester) async {
    final controller = await controllerWith(modules: {MainModule.todo});
    await pump(tester, controller);
    await tester.pump();

    // The beacon publishes on the frame after build.
    expect(firstRunTarget.value, FirstRunStep.taskCreate);

    // And it stops pointing once the step is satisfied.
    controller.update(
      enabledModules: {MainModule.todo},
      probe: const FirstRunSnapshot(hasTask: true, hasBlackoutSession: true),
    );
    await tester.pump();
    await tester.pump();
    expect(firstRunTarget.value, isNot(FirstRunStep.taskCreate));
  });

  testWidgets('one control can answer for several steps', (tester) async {
    // "Block apps and sites" is one door behind two checklist lines; it has to
    // keep blinking while either of them is outstanding.
    const both = {FirstRunStep.blockApp, FirstRunStep.blockSite};
    final controller = await controllerWith(
      modules: {MainModule.screenTime},
      probe: const FirstRunSnapshot(),
    );

    await tester.pumpWidget(
      await hosted(
        CupertinoApp(
          home: AnimatedBuilder(
            animation: controller,
            builder: (context, _) => Stack(
              children: [
                const FirstRunBeacon(steps: both, child: SizedBox(width: 40)),
                FirstRunOverlay(controller: controller, isFr: true),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    // Screen time opens on "see your usage" — not a blocking step yet.
    expect(firstRunTarget.value, FirstRunStep.screenTimeUsage);
    expect(both.contains(firstRunTarget.value), isFalse);

    await controller.markVisited(FirstRunStep.screenTimeUsage);
    await tester.pump();
    await tester.pump();
    expect(firstRunTarget.value, FirstRunStep.blockApp);

    // Blocking an app moves to the site line — same control, still lit.
    controller.update(
      enabledModules: {MainModule.screenTime},
      probe: const FirstRunSnapshot(hasBlockedApp: true),
    );
    await tester.pump();
    await tester.pump();
    expect(firstRunTarget.value, FirstRunStep.blockSite);
    expect(both.contains(firstRunTarget.value), isTrue);
  });

  testWidgets(
    'reaching the dashboard does not end the guide while a session is owed',
    (tester) async {
      // Reaching the dashboard used to end the guide. The Blackout entry comes
      // before the God checklist, so with the session still owed the panel has to
      // keep pointing at it rather than swapping to its farewell.
      final controller = await controllerWith(
        modules: {MainModule.todo},
        probe: const FirstRunSnapshot(hasTask: true),
        entryWalked: false,
      );
      await controller.markVisited(FirstRunStep.taskMatrix);
      await controller.markVisited(FirstRunStep.dashboard);
      await controller.markVisited(FirstRunStep.openBlackout);
      await pump(tester, controller);

      expect(controller.isFinished, isFalse);
      expect(find.text('Faire ta première session'), findsOneWidget);
      expect(find.byKey(const ValueKey('first-run-finish')), findsNothing);
    },
  );

  testWidgets('without screen time it says where the ranks are', (
    tester,
  ) async {
    // The last mission earns Bronze whatever the user enabled — but the rank
    // is only reachable from the Screen time app, so the guide has to say so
    // rather than hand out a reward with nowhere to go and see it.
    final controller = await controllerWith(
      modules: {MainModule.todo},
      probe: const FirstRunSnapshot(hasTask: true, hasBlackoutSession: true),
    );
    await controller.markVisited(FirstRunStep.taskMatrix);
    await controller.markVisited(FirstRunStep.dashboard);
    await controller.markVisited(FirstRunStep.openBlackout);
    await pump(tester, controller);

    expect(controller.isFinished, isTrue);
    // Read off the widget, not off the screen: the farewell is typed out a
    // character at a time, so what is painted on the first frame is a prefix.
    final farewell = tester.widget<TypingNarrator>(
      find.byKey(const ValueKey('first-run-farewell')),
    );
    expect(farewell.text, contains("Temps d'écran"));
    expect(farewell.text, contains('rangs'));
  });

  testWidgets('it says goodbye instead of vanishing', (tester) async {
    // Disappearing on the last tick reads as a bug, not an ending.
    final controller = await controllerWith(
      modules: {MainModule.todo, MainModule.screenTime},
      probe: const FirstRunSnapshot(
        hasTask: true,
        hasBlockedApp: true,
        hasBlockedSite: true,
        hasBlackoutSession: true,
      ),
    );
    await controller.markVisited(FirstRunStep.taskMatrix);
    await controller.markVisited(FirstRunStep.screenTimeUsage);
    await controller.markVisited(FirstRunStep.dashboard);
    await controller.markVisited(FirstRunStep.openBlackout);
    await controller.markVisited(FirstRunStep.openRank);
    await pump(tester, controller);

    expect(controller.isFinished, isTrue);
    // The entry was walked before the God checklist, so the count is that
    // checklist's own: the two modules' actions, not the eight in total.
    expect(find.text('2 étapes terminées'), findsOneWidget);
    // With Screen time on their home the rank is reachable, so the guide has
    // nothing extra to explain and simply takes its leave.
    expect(
      tester
          .widget<TypingNarrator>(
            find.byKey(const ValueKey('first-run-farewell')),
          )
          .text,
      'Tout est en place. À toi de jouer.',
    );
    expect(find.byKey(const ValueKey('first-run-finish')), findsOneWidget);
    // And no checklist rows behind it — the work is over.
    expect(find.text('Ajouter une tâche'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('first-run-finish')));
    await tester.pump();
    await tester.pump();
    expect(controller.isDismissed, isTrue);
    expect(find.byKey(const ValueKey('first-run-panel')), findsNothing);
  });

  testWidgets('nothing can be skipped', (tester) async {
    final controller = await controllerWith(modules: {MainModule.todo});
    await pump(tester, controller);

    // Every line is something the user needs in order to use the app they
    // chose. There is no way to wave one away.
    expect(find.text('Passer'), findsNothing);
    expect(find.text('Skip'), findsNothing);
  });

  testWidgets('it folds to a single line and comes back', (tester) async {
    final controller = await controllerWith(modules: {MainModule.screenTime});
    await pump(tester, controller);
    final open = tester.getRect(find.byKey(const ValueKey('first-run-panel')));

    await tester.tap(find.byIcon(CupertinoIcons.chevron_down));
    await tester.pump(const Duration(milliseconds: 400));

    // Folded: the step to do, and nothing that could cover anything.
    expect(find.text("Voir ton temps d'écran"), findsOneWidget);
    expect(find.text('Bloquer une app'), findsNothing);
    final folded = tester.getRect(
      find.byKey(const ValueKey('first-run-panel')),
    );
    expect(folded.height, lessThan(56));
    expect(folded.height, lessThan(open.height / 2));

    await tester.tap(find.text("Voir ton temps d'écran"));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Bloquer une app'), findsOneWidget);
  });

  testWidgets('it can be dragged, and cannot be dragged off screen', (
    tester,
  ) async {
    final controller = await controllerWith(modules: {MainModule.todo});
    await pump(tester, controller);
    final before = tester.getRect(
      find.byKey(const ValueKey('first-run-panel')),
    );

    // A normal move.
    await tester.drag(
      find.byKey(const ValueKey('first-run-panel')),
      const Offset(40, -160),
    );
    await tester.pump();
    final moved = tester.getRect(find.byKey(const ValueKey('first-run-panel')));
    expect(moved.top, lessThan(before.top));
    expect(moved.left, greaterThan(before.left));

    // And a shove at the corner: it stays reachable.
    await tester.drag(
      find.byKey(const ValueKey('first-run-panel')),
      const Offset(-900, -900),
    );
    await tester.pump();
    final shoved = tester.getRect(
      find.byKey(const ValueKey('first-run-panel')),
    );
    expect(shoved.left, greaterThanOrEqualTo(0));
    expect(shoved.top, greaterThanOrEqualTo(0));
  });

  testWidgets('the open group never lists more than three steps', (
    tester,
  ) async {
    // The Screen time group has four steps: see your usage, block an app, block
    // a site, see your rank. Listing them all made the panel tall enough to
    // cover the controls it was pointing at, so the open group shows three and
    // says how many are left.
    final controller = await controllerWith(
      modules: {MainModule.screenTime},
      probe: const FirstRunSnapshot(hasBlockedApp: true, hasBlockedSite: true),
      entryWalked: false,
    );
    await pump(tester, controller);

    expect(find.text("Voir ton temps d'écran"), findsOneWidget);
    expect(find.text('Bloquer une app'), findsOneWidget);
    expect(find.text('Bloquer un site'), findsOneWidget);
    expect(find.text('Voir ton rang'), findsNothing);
    expect(find.text('+ 1 ensuite'), findsOneWidget);

    final panel = tester.getRect(find.byKey(const ValueKey('first-run-panel')));
    expect(
      panel.height,
      lessThan(844 * 0.36),
      reason: 'the panel must not cover the screen it is guiding',
    );
  });
}

/// [probe] with the Blackout session read as done: the entry walked.
FirstRunSnapshot _withBlackoutSession(FirstRunSnapshot probe) =>
    FirstRunSnapshot(
      hasGoal: probe.hasGoal,
      hasHabit: probe.hasHabit,
      hasTask: probe.hasTask,
      hasEvent: probe.hasEvent,
      hasBlockedApp: probe.hasBlockedApp,
      hasBlockedSite: probe.hasBlockedSite,
      hasBlackoutSession: true,
    );
