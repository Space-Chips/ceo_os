import 'package:ceo_os/core/access/entitlement_controller.dart';
import 'package:ceo_os/core/providers/auth_provider.dart';
import 'package:ceo_os/core/providers/ceo_mode_provider.dart';
import 'package:ceo_os/core/providers/connectivity_provider.dart';
import 'package:ceo_os/core/providers/habit_provider.dart';
import 'package:ceo_os/core/providers/language_provider.dart';
import 'package:ceo_os/core/providers/task_provider.dart';
import 'package:ceo_os/core/providers/theme_provider.dart';
import 'package:ceo_os/core/router/app_router.dart';
import 'package:ceo_os/features/first_run/first_run_page.dart';
import 'package:ceo_os/features/screen_time_setup/screen_time_setup_controller.dart';
import 'package:ceo_os/features/setup/setup_flow_controller.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'access/fakes.dart';

/// Probe for the debug-launch crash:
///
///   navigator.dart: '!keyReservation.contains(key)': is not true
///
/// That assertion means two `Page`s carrying the *same non-null key* reached
/// one `Navigator`. Two questions, answered separately:
///
///  1. Can the route *table* produce it? (pure configuration, no widgets)
///  2. Can *navigating* produce it? (the real shell, mounted and walked)
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
    );
  });

  /// The real route table, read off a real router.
  Future<(GoRouter, List<String>)> realRoutes(WidgetTester tester) async {
    final auth = AuthProvider();
    addTearDown(auth.dispose);

    late GoRouter router;
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>.value(
        value: auth,
        child: Builder(
          builder: (context) {
            router = AppRouter.create(context);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    addTearDown(router.dispose);

    final paths = <String>[];
    void collect(List<RouteBase> routes) {
      for (final route in routes) {
        if (route is GoRoute && !route.path.contains(':')) paths.add(route.path);
        collect(route.routes);
      }
    }

    collect(router.configuration.routes);
    return (router, paths);
  }

  testWidgets('the route table alone yields no duplicate page key', (
    tester,
  ) async {
    final (router, paths) = await realRoutes(tester);
    expect(paths, isNotEmpty);

    final failures = <String>[];
    for (final path in paths) {
      final matchList = router.configuration.findMatch(Uri.parse(path));
      if (matchList.isError) {
        failures.add('$path -> no match');
        continue;
      }

      void walk(List<RouteMatchBase> matches, String navigator) {
        final seen = <String, String>{};
        for (final match in matches) {
          final key = match.pageKey.value;
          final owner = '${match.runtimeType}(${match.matchedLocation})';
          if (seen.containsKey(key)) {
            failures.add(
              'DUPLICATE for "$path" in navigator $navigator: '
              'key "$key" claimed by ${seen[key]} and by $owner',
            );
          }
          seen[key] = owner;
          if (match is ShellRouteMatch) {
            walk(match.matches, '$navigator/${match.matchedLocation}');
          }
        }
      }

      walk(matchList.matches, 'root');
    }

    expect(failures, isEmpty, reason: failures.join('\n'));
  });

  testWidgets('walking every route through the real shell keeps keys unique', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final (configRouter, paths) = await realRoutes(tester);

    // Nobody is signed in: the plan is free and nothing is fetched.
    final access = AccessHarness(signedInAs: null);
    addTearDown(access.dispose);
    final entitlements = access.controller;

    // The app's own route table, but without the auth redirect: the crash is
    // reported on a launch that lands *inside* the shell, and this harness has
    // no session to get there with. Everything else — the shell, the first-run
    // guide, the rank gate, the screens — is the real thing.
    final router = GoRouter(
      initialLocation: '/home',
      routes: configRouter.configuration.routes,
    );
    addTearDown(router.dispose);

    final errors = <FlutterErrorDetails>[];
    final errorPath = <FlutterErrorDetails, String>{};
    var currentPath = '(boot)';
    final previousOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      errors.add(details);
      errorPath[details] = currentPath;
    };
    addTearDown(() => FlutterError.onError = previousOnError);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => ConnectivityProvider()),
          ChangeNotifierProvider(create: (_) => AuthProvider()),
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider(create: (_) => LanguageProvider()),
          ChangeNotifierProvider<EntitlementController>.value(
            value: entitlements,
          ),
          ChangeNotifierProvider(lazy: false, create: (_) => TaskProvider()),
          ChangeNotifierProvider(lazy: false, create: (_) => HabitProvider()),
          ChangeNotifierProvider(
            lazy: false,
            create: (_) => CeoModeProvider(entitlements: entitlements),
          ),
          ChangeNotifierProvider(create: (_) => SetupFlowController()),
          ChangeNotifierProvider(create: (_) => ScreenTimeSetupController()),
        ],
        child: CupertinoApp.router(routerConfig: router),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    // Shell routes and top-level routes, told apart by asking the router.
    final shellPaths = <String>[];
    final rootPaths = <String>[];
    for (final path in paths) {
      final matchList = router.configuration.findMatch(Uri.parse(path));
      if (matchList.isError) continue;
      (matchList.matches.any((m) => m is ShellRouteMatch)
              ? shellPaths
              : rootPaths)
          .add(path);
    }
    debugPrint('${shellPaths.length} shell routes, ${rootPaths.length} root');

    // The assertion under investigation, evaluated by hand on every frame:
    // `Navigator._debugCheckDuplicatedPageKeys` walks `widget.pages` and
    // refuses two non-null keys that are equal. Checking it here names the
    // navigator and the key instead of only failing.
    final pageKeyClashes = <String>[];
    void checkNavigators(String where) {
      for (final navigator in tester.widgetList<Navigator>(
        find.byType(Navigator),
      )) {
        final seen = <Key, String>{};
        for (final page in navigator.pages) {
          final key = page.key;
          if (key == null) continue;
          final owner = '${page.runtimeType}(${page.name})';
          if (seen.containsKey(key)) {
            pageKeyClashes.add(
              'DUPLICATE PAGE KEY at $where: $key held by '
              '${seen[key]} and by $owner',
            );
          }
          seen[key] = owner;
        }
      }
    }

    // Crossing the shell boundary is what puts two `_AppShell`s on screen at
    // once. Pumped one frame at a time so the outgoing route is still alive
    // when the next navigation lands — the "rebuilt during a transition" case.
    for (final root in rootPaths) {
      for (final shell in shellPaths.take(4)) {
        currentPath = '$shell -> $root';
        router.go(shell);
        await tester.pump();
        checkNavigators('$shell (in)');
        router.go(root);
        await tester.pump();
        checkNavigators('$shell -> $root');
        router.go(shell);
        await tester.pump();
        checkNavigators('$root -> $shell');
      }
    }
    await tester.pump(const Duration(seconds: 1));
    checkNavigators('settled');

    // Restored before any expect(): a live override makes the binding fail the
    // test with its own assertion instead of the one being investigated.
    FlutterError.onError = previousOnError;

    bool interesting(FlutterErrorDetails details) {
      final text = details.exceptionAsString();
      return text.contains('keyReservation') ||
          text.contains('Duplicate GlobalKey') ||
          text.contains('multiple widgets used the same GlobalKey');
    }

    // Screens in this harness have no plugins and no session, so they throw
    // freely. Only key collisions are this probe's business — the rest is
    // reported for context, never asserted on.
    debugPrint('walked ${paths.length} routes; ${errors.length} errors total');
    debugPrint('page-key clashes: ${pageKeyClashes.length}');
    for (final clash in pageKeyClashes.toSet().take(10)) {
      debugPrint('  $clash');
    }
    final globalKeyClashes = errors.where(interesting).toList();
    debugPrint('shell-navigator GlobalKey clashes: ${globalKeyClashes.length}');
    for (final error in globalKeyClashes.take(3)) {
      debugPrint('  first seen on ${errorPath[error]}');
    }

    expect(pageKeyClashes, isEmpty, reason: pageKeyClashes.join('\n'));

    // Crossing the shell boundary used to raise this 40 times over this same
    // walk, because the shell was wrapped in an animated page and the outgoing
    // shell outlived the incoming one. Asserting it keeps the shell's
    // NoTransitionPage from being "tidied up" back into a builder later.
    expect(
      globalKeyClashes,
      isEmpty,
      reason: globalKeyClashes
          .map((e) => '${errorPath[e]}: ${e.exceptionAsString()}')
          .join('\n'),
    );
  });

  testWidgets('signing in does not leave two shells on screen', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final (configRouter, _) = await realRoutes(tester);

    final access = AccessHarness(signedInAs: null);
    addTearDown(access.dispose);
    final entitlements = access.controller;

    // The reported crash happens on sign-in, and sign-in is not a tap on a
    // link: `AuthProvider` notifies, go_router re-runs its redirect, and the
    // redirect moves the user from a top-level auth page into the shell. That
    // is a different code path from `go()` — it can land mid-frame — so it is
    // reproduced here the way the app does it, through refreshListenable.
    // Sign-in resolves in two steps, and that is the point. `AuthProvider`
    // knows the user is signed in before it knows whether their control centre
    // is set up, so the redirect answers `/home` first and can answer
    // `/control-center-setup` a beat later — in and straight back out of the
    // shell. `setupKnown` models that second, late answer.
    final signedIn = ValueNotifier<bool>(false);
    var setupKnownNotDone = false;
    addTearDown(signedIn.dispose);

    final router = GoRouter(
      initialLocation: '/login',
      routes: configRouter.configuration.routes,
      refreshListenable: signedIn,
      redirect: (context, state) {
        const authPages = {'/login', '/signup', '/signup-code', '/welcome'};
        final loggingIn = authPages.contains(state.matchedLocation);
        if (!signedIn.value) return loggingIn ? null : '/welcome';
        if (loggingIn) return setupKnownNotDone ? '/control-center-setup' : '/home';
        return null;
      },
    );
    addTearDown(router.dispose);

    final errors = <FlutterErrorDetails>[];
    final previousOnError = FlutterError.onError;
    FlutterError.onError = errors.add;

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => ConnectivityProvider()),
          ChangeNotifierProvider(create: (_) => AuthProvider()),
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
          ChangeNotifierProvider(create: (_) => LanguageProvider()),
          ChangeNotifierProvider<EntitlementController>.value(
            value: entitlements,
          ),
          ChangeNotifierProvider(lazy: false, create: (_) => TaskProvider()),
          ChangeNotifierProvider(lazy: false, create: (_) => HabitProvider()),
          ChangeNotifierProvider(
            lazy: false,
            create: (_) => CeoModeProvider(entitlements: entitlements),
          ),
          ChangeNotifierProvider(create: (_) => SetupFlowController()),
          ChangeNotifierProvider(create: (_) => ScreenTimeSetupController()),
        ],
        child: CupertinoApp.router(routerConfig: router),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    final shellsPerFrame = <int>[];
    void sample() =>
        shellsPerFrame.add(tester.widgetList(find.byType(FirstRunPage)).length);

    // Step 1: signed in, setup state still unknown -> the shell.
    signedIn.value = true;
    await tester.pump();
    sample();

    // Step 2: the setup lookup lands one frame later and changes the answer,
    // pulling the user straight back out of the shell.
    setupKnownNotDone = true;
    signedIn.notifyListeners();
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      sample();
    }

    // Step 3: setup finishes and hands them back to the shell.
    setupKnownNotDone = false;
    router.go('/home');
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      sample();
    }

    // Unmount before asserting: screens started timers, and a pending timer at
    // teardown fails the test for a reason that has nothing to do with this.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 5));
    FlutterError.onError = previousOnError;

    final duplicateShellFrames = shellsPerFrame.where((n) => n > 1).length;
    final keyErrors = errors
        .where((e) => e.exceptionAsString().contains('Duplicate GlobalKey'))
        .length;
    debugPrint('shells per frame: $shellsPerFrame');
    debugPrint('frames with 2+ shells: $duplicateShellFrames');
    debugPrint('duplicate GlobalKey errors: $keyErrors');

    // One shell, always. Two means the outgoing shell and the incoming one are
    // alive together, and go_router hands both the same navigator key — which
    // is what tears the tree.
    expect(shellsPerFrame.where((n) => n > 1), isEmpty);
    expect(keyErrors, 0);
  });
}
