import 'dart:async';

import 'package:ceo_os/core/access/access_repository.dart';
import 'package:ceo_os/core/access/access_tier.dart';
import 'package:ceo_os/core/access/paid_feature.dart';
import 'package:ceo_os/core/app_events.dart';
import 'package:ceo_os/core/providers/connectivity_provider.dart';
import 'package:ceo_os/core/providers/language_provider.dart';
import 'package:ceo_os/core/providers/theme_provider.dart';
import 'package:ceo_os/core/access/entitlement_controller.dart';
import 'package:ceo_os/features/base_home/base_home_screen.dart';
import 'package:ceo_os/components/private_screen_time_summary.dart';
import 'package:ceo_os/features/base_home/base_home_top_bar.dart';
import 'package:ceo_os/features/ceo_mode/widgets/blackout_hero_card.dart';
import 'package:ceo_os/features/home/home_entry.dart';
import 'package:ceo_os/features/screen_time_manager/screen_time_hub.dart';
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

/// The home follows the plan: God lands on the Control Center, everyone else on
/// the Screen Time block with Blackout at the bottom — and the swap happens
/// live, on the route that is already open.
///
/// The Control Center itself talks to Supabase from its first frame, so these
/// tests stand a marker in its place; what is under test is *which* home the
/// plan selects and what the base home shows and does, not the Control Center.
ThemeProvider? _sharedTheme;

const _controlCenterKey = Key('control-center-stand-in');

class _FakeHubSource implements ScreenTimeHubSource {
  _FakeHubSource(this.snapshot);

  final ScreenTimeHubSnapshot snapshot;

  @override
  Future<ScreenTimeHubSnapshot> load() async => snapshot;
}

/// The setup controller with the permission set by hand. It overrides the
/// primitives the real one derives everything from, so nothing here can answer
/// differently from the real thing.
///
/// Asking for the access is recorded in [asks]; [grantOnAsk] says what Apple's
/// sheet would answer.
class _FakeAccess extends ScreenTimeSetupController {
  _FakeAccess({
    this.authorized = false,
    this.supported = true,
    this.grantOnAsk = false,
    this.denied = false,
  });

  bool authorized;
  final bool supported;
  final bool grantOnAsk;

  /// Refused before (or by the sheet, once asked): Apple answers nothing more,
  /// the way to go is the Settings.
  bool denied;

  int asks = 0;
  int settingsOpened = 0;

  @override
  bool get isLoading => false;

  @override
  bool get isAuthorized => authorized;

  @override
  bool get isSupported => supported;

  @override
  bool get shouldOpenSettings => denied;

  @override
  Future<void> initialize() async {}

  @override
  Future<void> refreshAndSync() async {}

  @override
  Future<void> requestScreenTimeAccess() async {
    asks++;
    if (denied) return;
    if (grantOnAsk) {
      authorized = true;
    } else {
      denied = true;
    }
  }

  @override
  Future<void> openSystemSettings() async {
    settingsOpened++;
  }
}

/// Runs [body] as an iPhone: the hub only asks for the access there.
Future<void> onIos(Future<void> Function() body) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  try {
    await body();
  } finally {
    debugDefaultTargetPlatformOverride = null;
  }
}

class _PaywallCall {
  _PaywallCall(this.feature);
  final PaidFeature? feature;
}

const _statsSnapshot = ScreenTimeHubSnapshot(
  logs: [],
  rankName: 'Bronze',
  blockedTargets: 3,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
    );
  });

  late AccessHarness access;
  late LanguageProvider language;
  late GoRouter router;
  late int winStreak;
  final paywalls = <_PaywallCall>[];

  /// Mounts `/home` the way the router does, with the plan under the test's
  /// control. [plan] is what the server answers before the first frame.
  Future<void> pumpHome(
    WidgetTester tester, {
    AccessTier plan = AccessTier.free,
    ScreenTimeSetupController? screenTimeAccess,
    String languageCode = 'en',
    Size size = const Size(390, 844),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    paywalls.clear();
    winStreak = 12;
    access = AccessHarness(
      seed: (repository) => repository.serverTierOf['user-a'] = plan,
    );
    addTearDown(access.dispose);
    await access.controller.ready;

    language = LanguageProvider();
    addTearDown(language.dispose);
    await language.setLanguage(languageCode, persistToCloud: false);
    final theme = _sharedTheme ??= ThemeProvider();

    final hubSource = _FakeHubSource(
      ScreenTimeHubSnapshot(
        logs: [
          {'date': DateTime.now().toIso8601String(), 'duration_seconds': 5400},
        ],
        rankName: 'Bronze',
        blockedTargets: 3,
      ),
    );

    router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(
          path: '/home',
          builder: (context, state) => HomeEntry(
            controlCenter: const SizedBox.expand(key: _controlCenterKey),
            baseHome: BaseHomeScreen(
              hubSource: hubSource,
              loadWinStreak: () async => winStreak,
              openPaywall: (context, {feature}) async =>
                  paywalls.add(_PaywallCall(feature)),
            ),
          ),
        ),
        for (final path in const [
          '/insights',
          '/profile',
          '/widget-configuration',
          '/win-streak',
          '/ceo-mode',
          '/screen-time',
          '/rank',
        ])
          GoRoute(path: path, builder: (context, state) => Text('ROUTE $path')),
      ],
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<EntitlementController>.value(
            value: access.controller,
          ),
          ChangeNotifierProvider<LanguageProvider>.value(value: language),
          ChangeNotifierProvider<ThemeProvider>.value(value: theme),
          ChangeNotifierProvider<ConnectivityProvider>(
            create: (_) => ConnectivityProvider(),
          ),
          ChangeNotifierProvider<ScreenTimeSetupController>.value(
            value: screenTimeAccess ?? ScreenTimeSetupController(),
          ),
        ],
        child: CupertinoApp.router(routerConfig: router),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  /// The server changes its answer and the app is told, as it is on a purchase,
  /// an expiration or a return to the foreground.
  Future<void> changePlan(WidgetTester tester, AccessTier plan) async {
    access.repository.serverTierOf['user-a'] = plan;
    await access.controller.refresh();
    await tester.pump();
    await tester.pump();
  }

  String location() => router.routeInformationProvider.value.uri.path;

  const godOnlyWords = [
    'Notes',
    'To-Do',
    'Tasks',
    'Habits',
    'Calendar',
    'Dashboard',
  ];

  void expectNoGodModule(WidgetTester tester) {
    for (final word in godOnlyWords) {
      expect(
        find.text(word, findRichText: true),
        findsNothing,
        reason: '"$word" belongs to God',
      );
    }
    expect(find.byIcon(CupertinoIcons.doc_text_fill), findsNothing);
  }

  group('the home follows the plan', () {
    testWidgets('free: the base home, Blackout in reach, nothing of God', (
      tester,
    ) async {
      await pumpHome(tester, plan: AccessTier.free);

      expect(find.byType(BaseHomeScreen), findsOneWidget);
      expect(find.byType(ScreenTimeHub), findsOneWidget);
      expect(find.byType(BlackoutHeroCard), findsOneWidget);
      expect(find.text('Blackout Mode'), findsOneWidget);
      expect(find.byKey(_controlCenterKey), findsNothing);
      expectNoGodModule(tester);

      // The plan pill invites to Pro.
      expect(find.text('Go Pro'), findsOneWidget);
      expect(find.text('12'), findsOneWidget, reason: 'the win streak');
    });

    testWidgets('pro: the same home, the pill says Pro', (tester) async {
      await pumpHome(tester, plan: AccessTier.pro);

      expect(find.byType(BaseHomeScreen), findsOneWidget);
      expect(find.byType(BlackoutHeroCard), findsOneWidget);
      expect(find.byKey(_controlCenterKey), findsNothing);
      expectNoGodModule(tester);
      expect(find.text('Pro'), findsOneWidget);
      expect(find.text('Go Pro'), findsNothing);
    });

    testWidgets('god: the Control Center, not the base home', (tester) async {
      await pumpHome(tester, plan: AccessTier.god);

      expect(find.byKey(_controlCenterKey), findsOneWidget);
      expect(find.byType(BaseHomeScreen), findsNothing);
      expect(find.byType(BlackoutHeroCard), findsNothing);
    });

    testWidgets('free to god and back to free: the home swaps on its own', (
      tester,
    ) async {
      await pumpHome(tester, plan: AccessTier.free);
      expect(find.byType(BaseHomeScreen), findsOneWidget);
      expect(location(), '/home');

      await changePlan(tester, AccessTier.god);
      expect(find.byKey(_controlCenterKey), findsOneWidget);
      expect(find.byType(BaseHomeScreen), findsNothing);
      expect(location(), '/home', reason: 'no navigation happened');

      await changePlan(tester, AccessTier.free);
      expect(find.byType(BaseHomeScreen), findsOneWidget);
      expect(find.byKey(_controlCenterKey), findsNothing);
      expect(location(), '/home', reason: 'no navigation happened');
    });

    testWidgets('pro to god: the Control Center takes over', (tester) async {
      await pumpHome(tester, plan: AccessTier.pro);
      await changePlan(tester, AccessTier.god);
      expect(find.byKey(_controlCenterKey), findsOneWidget);
      expect(find.byType(BaseHomeScreen), findsNothing);
    });

    testWidgets('plan not known yet: neither home, then the right one', (
      tester,
    ) async {
      // Nothing remembered, and the server has not answered.
      final answer = Completer<AccessSnapshot>();
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repository = FakeAccessRepository()
        ..signedInAs = 'user-a'
        ..onFetch = (_) => answer.future;
      final controller = EntitlementController(
        repository: repository,
        purchases: FakePurchases()..customerId = 'user-a',
        currentUserId: () => 'user-a',
        userChanges: const Stream<String?>.empty(),
        clock: () => DateTime.utc(2026, 10, 10, 12),
      );
      addTearDown(controller.dispose);
      await tester.pump();
      expect(controller.isResolved, isFalse);

      language = LanguageProvider();
      addTearDown(language.dispose);
      final theme = _sharedTheme ??= ThemeProvider();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<EntitlementController>.value(
              value: controller,
            ),
            ChangeNotifierProvider<LanguageProvider>.value(value: language),
            ChangeNotifierProvider<ThemeProvider>.value(value: theme),
            ChangeNotifierProvider<ConnectivityProvider>(
              create: (_) => ConnectivityProvider(),
            ),
            ChangeNotifierProvider<ScreenTimeSetupController>(
              create: (_) => ScreenTimeSetupController(),
            ),
          ],
          child: const CupertinoApp(
            home: HomeEntry(
              controlCenter: SizedBox.expand(key: _controlCenterKey),
              baseHome: Text('BASE HOME', key: Key('base-home-stand-in')),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('home-entry-loading')), findsOneWidget);
      expect(find.byKey(_controlCenterKey), findsNothing);
      expect(find.byKey(const Key('base-home-stand-in')), findsNothing);

      answer.complete(const AccessSnapshot(tier: AccessTier.god));
      await tester.pump();
      await tester.pump();

      expect(find.byKey(const Key('home-entry-loading')), findsNothing);
      expect(find.byKey(_controlCenterKey), findsOneWidget);
    });
  });

  group('the base home', () {
    testWidgets('the plan pill opens the paywall on the next plan up', (
      tester,
    ) async {
      await pumpHome(tester, plan: AccessTier.free);
      await tester.tap(find.byKey(const Key('base-home-plan')));
      await tester.pump();
      expect(paywalls.single.feature, PaidFeature.blackoutUnlimited);
      expect(
        PaidFeature.blackoutUnlimited.requiredTier,
        AccessTier.pro,
        reason: 'Free is sent to Pro',
      );
    });

    testWidgets('on Pro the pill opens the paywall on God', (tester) async {
      await pumpHome(tester, plan: AccessTier.pro);
      await tester.tap(find.byKey(const Key('base-home-plan')));
      await tester.pump();
      expect(paywalls.single.feature, PaidFeature.notes);
      expect(
        PaidFeature.notes.requiredTier,
        AccessTier.god,
        reason: 'Pro is sent to God',
      );
    });

    testWidgets('the streak and Blackout lead where they did', (tester) async {
      await pumpHome(tester);

      await tester.tap(find.byKey(const Key('base-home-streak')));
      await tester.pumpAndSettle();
      expect(find.text('ROUTE /win-streak'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();

      await tester.tap(find.byType(BlackoutHeroCard));
      await tester.pumpAndSettle();
      expect(find.text('ROUTE /ceo-mode'), findsOneWidget);
    });

    testWidgets('Today and the 7-day average open /insights', (tester) async {
      await pumpHome(tester);

      for (final key in const [
        'screen-time-hub-today',
        'screen-time-hub-average',
      ]) {
        await tester.tap(find.byKey(Key(key)));
        await tester.pumpAndSettle();
        expect(
          find.text('ROUTE /insights'),
          findsOneWidget,
          reason: '$key should open /insights',
        );
        router.pop();
        await tester.pumpAndSettle();
      }
    });

    testWidgets('no blocking-log shortcut is left on the tiles', (
      tester,
    ) async {
      await pumpHome(tester);
      await tester.tap(find.byKey(const Key('screen-time-hub-today')));
      await tester.pumpAndSettle();
      expect(find.text('ROUTE /screen-time'), findsNothing);
    });

    testWidgets('no Screen Time invitation on the home, access or not', (
      tester,
    ) async {
      for (final authorized in [false, true]) {
        await onIos(() async {
          await pumpHome(
            tester,
            screenTimeAccess: _FakeAccess(authorized: authorized),
          );
          expect(find.text('Turn on Screen Time'), findsNothing);
          expect(find.text('Allow'), findsNothing);
          expect(find.text('Access'), findsNothing);
          expect(find.text('Approved'), findsNothing);
          expect(find.byKey(const Key('screen-time-hub-access-card')), findsNothing);
        });
      }
    });

    testWidgets('Blocking asks for Screen Time on the first tap; refused, it explains why', (
      tester,
    ) async {
      final setup = _FakeAccess();
      await onIos(() async {
        await pumpHome(tester, screenTimeAccess: setup);
        await tester.tap(find.byKey(const Key('screen-time-hub-block')));
        await tester.pumpAndSettle();

        expect(setup.asks, 1, reason: 'the system request is made on the tap');
        expect(find.text('ROUTE /screen-time'), findsNothing);
        expect(find.text('Setup Required'), findsOneWidget);
        expect(find.text('Open Settings'), findsOneWidget);
        expect(find.byType(BaseHomeScreen), findsOneWidget);
      });
    });

    testWidgets('a refused access: the tap explains it, and Open Settings opens the Settings', (
      tester,
    ) async {
      final setup = _FakeAccess(denied: true);
      await onIos(() async {
        await pumpHome(tester, screenTimeAccess: setup);
        await tester.tap(find.byKey(const Key('screen-time-hub-block')));
        await tester.pumpAndSettle();

        expect(find.text('Setup Required'), findsOneWidget);
        expect(
          find.text(
            'Enable Screen Time / Family Controls permissions to block apps and sites.',
          ),
          findsOneWidget,
        );
        expect(find.text('ROUTE /screen-time'), findsNothing);

        await tester.tap(find.text('Open Settings'));
        await tester.pumpAndSettle();
        expect(setup.settingsOpened, 1);
        expect(
          setup.asks,
          1,
          reason: 'the call is made; once refused, Apple answers at once',
        );
      });
    });

    testWidgets('a refused access: OK closes the explanation and leaves the home as it was', (
      tester,
    ) async {
      final setup = _FakeAccess(denied: true);
      await onIos(() async {
        await pumpHome(tester, screenTimeAccess: setup);
        await tester.tap(find.byKey(const Key('screen-time-hub-block')));
        await tester.pumpAndSettle();

        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(find.text('Setup Required'), findsNothing);
        expect(setup.settingsOpened, 0);
        expect(find.byType(BaseHomeScreen), findsOneWidget);
        expect(find.byType(BlackoutHeroCard), findsOneWidget);
      });
    });

    testWidgets('no access on iPhone: the native summary is left out, the home keeps its parts', (
      tester,
    ) async {
      await onIos(() async {
        await pumpHome(tester, screenTimeAccess: _FakeAccess());
        expect(find.byType(PrivateScreenTimeSummary), findsNothing);
        expect(find.byKey(const Key('screen-time-hub-today')), findsNothing);
        expect(find.byKey(const Key('screen-time-hub-block')), findsOneWidget);
        expect(find.byType(ScreenTimeRankTile), findsOneWidget);
        expect(find.byType(BlackoutHeroCard), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    });

    testWidgets('access granted on iPhone: the summary is there', (tester) async {
      await onIos(() async {
        await pumpHome(tester, screenTimeAccess: _FakeAccess(authorized: true));
        expect(find.byType(PrivateScreenTimeSummary), findsOneWidget);
        expect(find.byKey(const Key('screen-time-hub-today')), findsOneWidget);
      });
    });

    testWidgets('off iPhone the summary is always there, it is the private tiles', (
      tester,
    ) async {
      await pumpHome(tester, screenTimeAccess: _FakeAccess());
      expect(find.byType(PrivateScreenTimeSummary), findsOneWidget);
      expect(find.byKey(const Key('screen-time-hub-today')), findsOneWidget);
    });

    testWidgets('Blocking asks, and opens the editor once it is granted', (
      tester,
    ) async {
      final setup = _FakeAccess(grantOnAsk: true);
      await onIos(() async {
        await pumpHome(tester, screenTimeAccess: setup);
        await tester.tap(find.byKey(const Key('screen-time-hub-block')));
        await tester.pumpAndSettle();

        expect(setup.asks, 1);
        expect(find.text('ROUTE /screen-time'), findsOneWidget);
      });
    });

    testWidgets('Blocking with the access already granted opens the editor, no ask', (
      tester,
    ) async {
      final setup = _FakeAccess(authorized: true);
      await onIos(() async {
        await pumpHome(tester, screenTimeAccess: setup);
        await tester.tap(find.byKey(const Key('screen-time-hub-block')));
        await tester.pumpAndSettle();

        expect(setup.asks, 0);
        expect(find.text('ROUTE /screen-time'), findsOneWidget);
      });
    });

    testWidgets('off iPhone, Blocking opens the editor with no ask', (
      tester,
    ) async {
      final setup = _FakeAccess();
      await pumpHome(tester, screenTimeAccess: setup);
      await tester.tap(find.byKey(const Key('screen-time-hub-block')));
      await tester.pumpAndSettle();

      expect(setup.asks, 0, reason: 'nothing to ask outside iOS');
      expect(find.text('ROUTE /screen-time'), findsOneWidget);
    });

    testWidgets('a device that cannot grant it opens the editor, as before', (
      tester,
    ) async {
      final setup = _FakeAccess(supported: false);
      await onIos(() async {
        await pumpHome(tester, screenTimeAccess: setup);
        await tester.tap(find.byKey(const Key('screen-time-hub-block')));
        await tester.pumpAndSettle();

        expect(setup.asks, 0);
        expect(find.text('ROUTE /screen-time'), findsOneWidget);
      });
    });

    testWidgets('a finished Blackout session refreshes the streak', (
      tester,
    ) async {
      await pumpHome(tester);
      expect(find.text('12'), findsOneWidget);

      winStreak = 13;
      reportAppDataChange();
      await tester.pump();
      await tester.pump();

      expect(find.text('13'), findsOneWidget);
      expect(find.text('12'), findsNothing);
    });

    testWidgets('French: the pill reads Passer Pro, the block is translated', (
      tester,
    ) async {
      await pumpHome(tester, languageCode: 'fr');
      expect(find.text('Passer Pro'), findsOneWidget);
      expect(find.text('Mode Blackout'), findsOneWidget);
      expect(find.text('Bloquer apps\net sites'), findsOneWidget);
    });
  });

  group('one screen, nothing scrolls', () {
    const sizes = [
      Size(375, 667),
      Size(393, 852),
      Size(440, 956),
      Size(1024, 1366),
    ];

    for (final size in sizes) {
      final name = '${size.width.toInt()} × ${size.height.toInt()}';

      testWidgets('$name: no overflow, Blackout whole on the screen (fr)', (
        tester,
      ) async {
        await pumpHome(tester, languageCode: 'fr', size: size);

        expect(tester.takeException(), isNull);
        final blackout = tester.getRect(find.byType(BlackoutHeroCard));
        expect(blackout.top, greaterThanOrEqualTo(0));
        expect(blackout.bottom, lessThanOrEqualTo(size.height));
        expect(blackout.left, greaterThanOrEqualTo(0));
        expect(blackout.right, lessThanOrEqualTo(size.width));
      });

      testWidgets('$name: no overflow, Blackout whole on the screen (en)', (
        tester,
      ) async {
        await pumpHome(tester, size: size);

        expect(tester.takeException(), isNull);
        final blackout = tester.getRect(find.byType(BlackoutHeroCard));
        expect(blackout.top, greaterThanOrEqualTo(0));
        expect(blackout.bottom, lessThanOrEqualTo(size.height));
      });
    }

    for (final size in sizes) {
      final name = '${size.width.toInt()} × ${size.height.toInt()}';

      testWidgets('$name on iPhone without access: no overflow, Blackout whole on the screen', (
        tester,
      ) async {
        await onIos(() async {
          await pumpHome(
            tester,
            languageCode: 'fr',
            size: size,
            screenTimeAccess: _FakeAccess(),
          );

          expect(tester.takeException(), isNull);
          final blackout = tester.getRect(find.byType(BlackoutHeroCard));
          expect(blackout.top, greaterThanOrEqualTo(0));
          expect(blackout.bottom, lessThanOrEqualTo(size.height));
        });
      });
    }

    testWidgets('the home holds no scrollable at all', (tester) async {
      await pumpHome(tester, size: const Size(375, 667));
      expect(
        find.descendant(
          of: find.byType(BaseHomeScreen),
          matching: find.byType(Scrollable),
        ),
        findsNothing,
      );
    });

    testWidgets('block, then today and the rank, then Blackout at the bottom', (
      tester,
    ) async {
      await pumpHome(tester, size: const Size(440, 956));
      final block = tester.getTopLeft(
        find.byKey(const Key('screen-time-hub-block')),
      );
      final today = tester.getTopLeft(
        find.byKey(const Key('screen-time-hub-today')),
      );
      final blackout = tester.getTopLeft(find.byType(BlackoutHeroCard));
      expect(block.dy, lessThan(today.dy));
      expect(today.dy, lessThan(blackout.dy));
    });

    testWidgets('no Stats row, no coming-soon rows on the home', (tester) async {
      await pumpHome(tester);
      expect(find.byKey(const Key('screen-time-hub-stats')), findsNothing);
      expect(find.text('Stats'), findsNothing);
      expect(find.text('Offline Together'), findsNothing);
      expect(find.text('Friends & Leaderboard'), findsNothing);
      expect(find.text('SOON'), findsNothing);
    });
  });

  group('the screen speaks the language of the user', () {
    // Tall enough for the whole home to be built and checked.
    const tall = Size(390, 1800);

    List<String> visibleTexts(WidgetTester tester) => [
      for (final text in tester.widgetList<Text>(find.byType(Text)))
        (text.data ?? text.textSpan?.toPlainText() ?? '').trim(),
    ].where((text) => text.isNotEmpty).toList();

    /// What the French home used to show in English, lowercased. Matched as
    /// substrings, so a longer English sentence cannot slip through.
    const english = [
      'access',
      'approved',
      'allow',
      'rank',
      '7d avg',
      'last 7 days',
      'private on-device',
      'today',
      'offline together',
      'shared no-phone',
      'friends & leaderboard',
      'global rankings',
      'coming soon',
      'soon',
      'block apps',
      'and sites',
      'protected on this device',
      'blackout mode',
      'max focus',
      'go pro',
      'turn on screen time',
      'blackout history',
      'unlimited',
    ];

    void expectNoEnglish(WidgetTester tester) {
      for (final text in visibleTexts(tester)) {
        for (final word in english) {
          expect(
            text.toLowerCase(),
            isNot(contains(word)),
            reason: 'English "$word" in French: "$text"',
          );
        }
      }
    }

    testWidgets('French: nothing of the home is left in English', (
      tester,
    ) async {
      await pumpHome(tester, languageCode: 'fr', size: tall);
      expectNoEnglish(tester);

      expect(find.text('Passer Pro'), findsOneWidget);
      expect(find.text('Aujourd\'hui'.toUpperCase()), findsOneWidget);
      expect(find.text('MOY. 7 J'), findsOneWidget);
      expect(find.text('7 derniers jours'), findsOneWidget);
      expect(find.text('Rang'), findsOneWidget);
      expect(find.text('1 h 30 min'), findsNWidgets(2));
      expect(find.text('3 protégés sur cet appareil'), findsOneWidget);
      expect(find.text('Bloquer apps\net sites'), findsOneWidget);
    });

    testWidgets('a text that is the same in English and in French is a leak', (
      tester,
    ) async {
      await pumpHome(tester, languageCode: 'en', size: tall);
      final inEnglish = visibleTexts(tester).toSet();
      await pumpHome(tester, languageCode: 'fr', size: tall);
      final inFrench = visibleTexts(tester).toSet();

      // What is the same in both languages on purpose: a rank name, a number.
      const sameOnPurpose = {'Bronze', '12'};
      expect(
        inEnglish.intersection(inFrench).difference(sameOnPurpose),
        isEmpty,
        reason: 'shown identically in both languages: not translated',
      );
    });

    testWidgets('English: the same screen reads in English', (tester) async {
      await pumpHome(tester, languageCode: 'en', size: tall);
      expect(find.text('TODAY'), findsOneWidget);
      expect(find.text('7D AVG'), findsOneWidget);
      expect(find.text('1h 30m'), findsNWidgets(2));
      expect(find.text('3 protected on this device'), findsOneWidget);
      expect(find.text('Block Apps\nAnd Sites'), findsOneWidget);
    });
  });

  group('the Screen Time manager keeps its rows for God', () {
    /// `/screen-time-manager`: the same hub, in the list God has always had.
    Future<void> pumpManager(
      WidgetTester tester, {
      required _FakeAccess setup,
      String languageCode = 'en',
    }) async {
      tester.view.physicalSize = const Size(390, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      language = LanguageProvider();
      addTearDown(language.dispose);
      await language.setLanguage(languageCode, persistToCloud: false);
      final theme = _sharedTheme ??= ThemeProvider();

      router = GoRouter(
        initialLocation: '/screen-time-manager',
        routes: [
          GoRoute(
            path: '/screen-time-manager',
            builder: (context, state) => CupertinoPageScaffold(
              child: ScreenTimeHub(
                padding: const EdgeInsets.fromLTRB(20, 64, 20, 24),
                source: _FakeHubSource(_statsSnapshot),
              ),
            ),
          ),
          for (final path in const ['/insights', '/screen-time', '/rank'])
            GoRoute(path: path, builder: (context, state) => Text('ROUTE $path')),
        ],
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<LanguageProvider>.value(value: language),
            ChangeNotifierProvider<ThemeProvider>.value(value: theme),
            ChangeNotifierProvider<ScreenTimeSetupController>.value(
              value: setup,
            ),
          ],
          child: CupertinoApp.router(routerConfig: router),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    testWidgets('keeps the Stats row and the two coming-soon rows', (tester) async {
      await pumpManager(tester, setup: _FakeAccess());
      expect(find.byKey(const Key('screen-time-hub-stats')), findsOneWidget);
      expect(find.text('Offline Together'), findsOneWidget);
      expect(find.text('Friends & Leaderboard'), findsOneWidget);
    });

    testWidgets('still no invitation to turn Screen Time on', (tester) async {
      await pumpManager(tester, setup: _FakeAccess());
      expect(find.text('Turn on Screen Time'), findsNothing);
      expect(find.text('Allow'), findsNothing);
      expect(find.text('Access'), findsNothing);
    });

    testWidgets('its coming-soon dialogs are translated', (tester) async {
      await pumpManager(tester, setup: _FakeAccess(), languageCode: 'fr');
      await tester.tap(find.text('Hors ligne, ensemble').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('BIENTÔT DISPONIBLE'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    });

    testWidgets('blocking asks for access on the first tap there too', (tester) async {
      final setup = _FakeAccess(grantOnAsk: true);
      await onIos(() async {
        await pumpManager(tester, setup: setup);
        await tester.tap(find.byKey(const Key('screen-time-hub-block')));
        await tester.pumpAndSettle();
        expect(setup.asks, 1);
        expect(find.text('ROUTE /screen-time'), findsOneWidget);
      });
    });
  });

  group('which feature the plan pill asks for', () {
    test('Free is sent to Pro, Pro to God', () {
      expect(upgradeFeatureFor(AccessTier.free).requiredTier, AccessTier.pro);
      expect(upgradeFeatureFor(AccessTier.pro).requiredTier, AccessTier.god);
    });
  });

  group('what the hub reads from the logs', () {
    final now = DateTime(2026, 10, 10, 12);

    String day(int daysAgo) => DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(Duration(days: daysAgo)).toIso8601String();

    test('today counts only today, in whole minutes', () {
      final snapshot = ScreenTimeHubSnapshot(
        logs: [
          {'date': day(0), 'duration_seconds': 1800},
          {'date': day(0), 'duration_seconds': 659},
          {'date': day(1), 'duration_seconds': 9999},
        ],
      );
      expect(snapshot.todayMinutes(now: now), 40);
    });

    test('the average is over the days that have a log, newest seven', () {
      final snapshot = ScreenTimeHubSnapshot(
        logs: [
          for (var i = 0; i < 10; i++)
            {'date': day(i), 'duration_seconds': i < 7 ? 3600 : 36000},
        ],
      );
      expect(snapshot.averageDailyMinutes(), 60);
    });

    test('no logs: zero, not an error', () {
      expect(ScreenTimeHubSnapshot.empty.todayMinutes(), 0);
      expect(ScreenTimeHubSnapshot.empty.averageDailyMinutes(), 0);
    });
  });
}
