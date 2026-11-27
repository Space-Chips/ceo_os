import 'package:ceo_os/core/access/access_tier.dart';
import 'package:ceo_os/core/access/entitlement_controller.dart';
import 'package:ceo_os/core/providers/connectivity_provider.dart';
import 'package:ceo_os/core/providers/language_provider.dart';
import 'package:ceo_os/core/providers/theme_provider.dart';
import 'package:ceo_os/features/base_home/base_home_screen.dart';
import 'package:ceo_os/features/home/widgets/side_menu.dart';
import 'package:ceo_os/features/screen_time_manager/screen_time_hub_source.dart';
import 'package:ceo_os/features/screen_time_setup/screen_time_setup_controller.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'access/fakes.dart';

/// The four System Modules the God menu switches, as the Control Center lists
/// them.
const _systemModules = [
  SideMenuModule(
    moduleId: 'Pareto',
    titleKey: 'tasks',
    icon: CupertinoIcons.check_mark_circled,
  ),
  SideMenuModule(
    moduleId: 'Habits',
    titleKey: 'habits',
    icon: CupertinoIcons.checkmark_circle,
  ),
  SideMenuModule(
    moduleId: 'Calendar',
    titleKey: 'calendar',
    icon: CupertinoIcons.calendar,
  ),
  SideMenuModule(
    moduleId: 'ScreenTimeManager',
    titleKey: 'screen_time',
    icon: CupertinoIcons.shield,
  ),
];

/// The one side menu, shared by the Control Center and the base home. The plan
/// decides what it lists; the host decides what a tap does.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
    );
  });

  group('what the menu lists, by plan', () {
    test('free and pro: exactly Settings, Widgets and Stats', () {
      for (final tier in [AccessTier.free, AccessTier.pro]) {
        expect(
          sideMenuEntriesFor(tier).map((entry) => entry.route),
          ['/profile', '/widget-configuration', '/insights'],
          reason: '$tier',
        );
      }
    });

    test('god: the same three, Stats included, then Upgrade', () {
      expect(
        sideMenuEntriesFor(AccessTier.god).map((entry) => entry.route),
        ['/profile', '/widget-configuration', '/insights', '/upgrade'],
      );
    });
  });

  /// Opens the menu from a button, the way both homes do.
  Future<void> openMenu(
    WidgetTester tester, {
    required AccessTier tier,
    String languageCode = 'en',
    SideMenuModules? modules,
    required void Function(String route) onOpen,
    Size size = const Size(390, 844),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final language = LanguageProvider();
    addTearDown(language.dispose);
    await language.setLanguage(languageCode, persistToCloud: false);

    await tester.pumpWidget(
      ChangeNotifierProvider<LanguageProvider>.value(
        value: language,
        child: CupertinoApp(
          home: Builder(
            builder: (context) => CupertinoPageScaffold(
              child: Center(
                child: CupertinoButton(
                  key: const Key('open-menu'),
                  onPressed: () => showSideMenu(
                    context,
                    entries: sideMenuEntriesFor(tier),
                    onOpen: onOpen,
                    modules: modules,
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('open-menu')));
    await tester.pumpAndSettle();
  }

  /// The labels the menu shows, top to bottom, without the WakeApp title.
  List<String> menuLabels(WidgetTester tester) => [
    for (final text in tester.widgetList<Text>(
      find.descendant(
        of: find.byType(SideMenu),
        matching: find.byType(Text),
      ),
    ))
      if (text.data != null && text.data != 'WakeApp') text.data!,
  ];

  group('the menu on screen', () {
    testWidgets('free: exactly Settings, Widgets and Stats, no switches', (
      tester,
    ) async {
      await openMenu(tester, tier: AccessTier.free, onOpen: (_) {});

      expect(menuLabels(tester), ['Settings', 'Widgets', 'Stats']);
      expect(find.byType(CupertinoSwitch), findsNothing);
      expect(find.text('Upgrade'), findsNothing);
    });

    testWidgets('god: the Control Center entries, Stats included', (
      tester,
    ) async {
      await openMenu(
        tester,
        tier: AccessTier.god,
        modules: SideMenuModules(
          options: _systemModules,
          maxActive: 4,
          initialActiveApps: const {'Pareto'},
          onToggle: (moduleId, enabled) async => true,
        ),
        onOpen: (_) {},
      );

      expect(
        menuLabels(tester).take(4).toList(),
        ['Settings', 'Widgets', 'Stats', 'Upgrade'],
      );
      expect(find.text('System Modules'), findsOneWidget);
      expect(find.byType(CupertinoSwitch), findsNWidgets(4));
    });

    testWidgets('god: Stats is listed on iPhone too, not hidden there', (
      tester,
    ) async {
      await onIos(() async {
        await openMenu(tester, tier: AccessTier.god, onOpen: (_) {});
        expect(menuLabels(tester), contains('Stats'));
      });
    });

    testWidgets('French: the same menu reads in French', (tester) async {
      await openMenu(
        tester,
        tier: AccessTier.free,
        languageCode: 'fr',
        onOpen: (_) {},
      );

      expect(menuLabels(tester), ['Paramètres', 'Widgets', 'Stats']);
    });
  });

  group('what a tap does', () {
    testWidgets('Stats closes the menu and hands /insights to the host', (
      tester,
    ) async {
      final opened = <String>[];
      await openMenu(tester, tier: AccessTier.free, onOpen: opened.add);

      await tester.tap(find.text('Stats'));
      await tester.pumpAndSettle();

      expect(opened, ['/insights']);
      expect(find.text('Settings'), findsNothing, reason: 'the menu closed');
    });

    testWidgets('Settings and Widgets hand their own routes to the host', (
      tester,
    ) async {
      final opened = <String>[];
      await openMenu(tester, tier: AccessTier.free, onOpen: opened.add);
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();

      await openMenu(tester, tier: AccessTier.free, onOpen: opened.add);
      await tester.tap(find.text('Widgets'));
      await tester.pumpAndSettle();

      expect(opened, ['/profile', '/widget-configuration']);
    });

    testWidgets('a System Modules switch asks the host, and shows its answer', (
      tester,
    ) async {
      final asked = <(String, bool)>[];
      await openMenu(
        tester,
        tier: AccessTier.god,
        modules: SideMenuModules(
          options: _systemModules,
          maxActive: 4,
          initialActiveApps: const {},
          onToggle: (moduleId, enabled) async {
            asked.add((moduleId, enabled));
            return true;
          },
        ),
        onOpen: (_) {},
      );

      // The fourth switch is Screen Time.
      await tester.tap(find.byType(CupertinoSwitch).at(3));
      await tester.pumpAndSettle();

      expect(asked, [('ScreenTimeManager', true)]);
      expect(
        tester.widget<CupertinoSwitch>(find.byType(CupertinoSwitch).at(3)).value,
        isTrue,
      );
    });

    testWidgets('a switch the host refuses goes back where it was', (
      tester,
    ) async {
      await openMenu(
        tester,
        tier: AccessTier.god,
        modules: SideMenuModules(
          options: _systemModules,
          maxActive: 4,
          initialActiveApps: const {},
          onToggle: (moduleId, enabled) async => false,
        ),
        onOpen: (_) {},
      );

      await tester.tap(find.byType(CupertinoSwitch).at(3));
      await tester.pumpAndSettle();

      expect(
        tester.widget<CupertinoSwitch>(find.byType(CupertinoSwitch).at(3)).value,
        isFalse,
      );
    });
  });

  group('the base home icon', () {
    testWidgets('taps open the menu, not Profile', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final access = AccessHarness(
        seed: (repository) => repository.serverTierOf['user-a'] = AccessTier.free,
      );
      addTearDown(access.dispose);
      await access.controller.ready;

      final language = LanguageProvider();
      addTearDown(language.dispose);
      await language.setLanguage('en', persistToCloud: false);

      final router = GoRouter(
        initialLocation: '/home',
        routes: [
          GoRoute(
            path: '/home',
            builder: (context, state) => const BaseHomeScreen(
              hubSource: _EmptyHub(),
              loadWinStreak: _noStreak,
            ),
          ),
          GoRoute(
            path: '/profile',
            builder: (context, state) => const Text('ROUTE /profile'),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<EntitlementController>.value(
              value: access.controller,
            ),
            ChangeNotifierProvider<LanguageProvider>.value(value: language),
            ChangeNotifierProvider<ThemeProvider>(create: (_) => ThemeProvider()),
            ChangeNotifierProvider<ConnectivityProvider>(
              create: (_) => ConnectivityProvider(),
            ),
            ChangeNotifierProvider<ScreenTimeSetupController>(
              create: (_) => ScreenTimeSetupController(),
            ),
          ],
          child: CupertinoApp.router(routerConfig: router),
        ),
      );
      await tester.pump();
      await tester.pump();

      await tester.tap(find.byKey(const Key('base-home-menu')));
      await tester.pumpAndSettle();

      expect(menuLabels(tester), ['Settings', 'Widgets', 'Stats']);
      expect(find.text('ROUTE /profile'), findsNothing);
      expect(router.routeInformationProvider.value.uri.path, '/home');
    });
  });
}

/// Runs [body] as an iPhone, where the God menu used to hide Stats.
Future<void> onIos(Future<void> Function() body) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  try {
    await body();
  } finally {
    debugDefaultTargetPlatformOverride = null;
  }
}

class _EmptyHub implements ScreenTimeHubSource {
  const _EmptyHub();

  @override
  Future<ScreenTimeHubSnapshot> load() async => ScreenTimeHubSnapshot.empty;
}

Future<int> _noStreak() async => 0;
