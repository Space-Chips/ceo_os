import 'package:ceo_os/core/access/access_config.dart';
import 'package:ceo_os/core/access/access_repository.dart';
import 'package:ceo_os/core/access/access_tier.dart';
import 'package:ceo_os/core/access/blackout_policy.dart';
import 'package:ceo_os/core/access/entitlement_controller.dart';
import 'package:ceo_os/core/access/paid_feature.dart';
import 'package:ceo_os/core/providers/ceo_mode_provider.dart';
import 'package:ceo_os/core/providers/language_provider.dart';
import 'package:ceo_os/core/providers/theme_provider.dart';
import 'package:ceo_os/core/repositories/ceo_mode_repository.dart';
import 'package:ceo_os/core/services/screen_time_service.dart';
import 'package:ceo_os/features/ceo_mode/ceo_mode_screen.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'access/fakes.dart';

/// Starting a Blackout session on the free plan: one a day, 30 minutes at most,
/// checked against fresh reads at the moment of the start. A count that cannot
/// be read is an error, never a free session.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
    );
  });

  var now = DateTime(2026, 10, 10, 12);
  late AccessHarness plan;
  late _FakeSessions sessions;
  late _FakeConfig config;
  late _FakeScreenTime screenTime;
  late CeoModeProvider ceo;
  var released = true;

  /// Builds the provider for a user on [tier].
  Future<void> signIn(
    AccessTier tier, {
    bool resolved = true,
    bool briefingSeen = false,
    bool settle = true,
  }) async {
    SharedPreferences.setMockInitialValues({
      if (briefingSeen) 'ceo_mode_preparation_status': 'completed',
    });
    plan = AccessHarness(
      seed: (repository) {
        repository.serverTierOf['user-a'] = tier;
      },
    );
    sessions = _FakeSessions();
    config = _FakeConfig();
    screenTime = _FakeScreenTime();
    ceo = CeoModeProvider(
      entitlements: plan.controller,
      ceoModeRepository: sessions,
      accessRepository: config,
      screenTimeService: screenTime,
      policy: BlackoutPolicy(clock: () => now),
    );
    released = false;
    if (!resolved) return;
    await plan.controller.ready;
    await ceo.initialize();
    if (settle) await plan.pump();
  }

  Future<void> release() async {
    if (released) return;
    released = true;
    ceo.dispose();
    await plan.dispose();
  }

  setUp(() => now = DateTime(2026, 10, 10, 12));

  tearDown(release);

  group('free plan', () {
    test('the first session of the day starts, for 30 minutes', () async {
      await signIn(AccessTier.free);

      expect(await ceo.startSession(), isTrue);

      expect(ceo.lastStartIssue, isNull);
      expect(sessions.created.map((c) => c.minutes), [30]);
      expect(screenTime.shieldsStarted, 1);
    });

    test(
      'once started, the day is used: the screen announces tomorrow',
      () async {
        await signIn(AccessTier.free);
        await ceo.startSession();

        final allowance = ceo.allowance;

        expect(allowance.canStartNow, isFalse);
        expect(allowance.nextAvailableAt, DateTime(2026, 10, 11));
      },
    );

    test(
      'a second session the same day is refused, toward the paywall',
      () async {
        await signIn(AccessTier.free);
        sessions.starts.add(DateTime(2026, 10, 10, 8));

        expect(await ceo.startSession(), isFalse);

        expect(ceo.lastStartIssue, 'daily_limit');
        expect(sessions.created, isEmpty);
        expect(screenTime.shieldsStarted, 0);
      },
    );

    test('a session that was abandoned still used the day', () async {
      await signIn(AccessTier.free);
      // Started this morning and given up a minute later: the row carries an
      // end and `completed = false`, and the count reads neither.
      sessions.starts.add(DateTime(2026, 10, 10, 7, 30));

      expect(await ceo.startSession(), isFalse);
      expect(ceo.lastStartIssue, 'daily_limit');
    });

    test('yesterday evening does not use today', () async {
      await signIn(AccessTier.free);
      sessions.starts.add(DateTime(2026, 10, 9, 23, 59));

      expect(await ceo.startSession(), isTrue);
    });

    test('the day count is read for today only, from local midnight', () async {
      await signIn(AccessTier.free);

      await ceo.startSession();

      expect(sessions.askedSince, DateTime(2026, 10, 10));
    });

    test(
      'a count that cannot be read refuses the start, without the paywall',
      () async {
        await signIn(AccessTier.free);
        sessions.unreachable = true;

        expect(await ceo.startSession(), isFalse);

        expect(ceo.lastStartIssue, 'quota_unavailable');
        expect(sessions.created, isEmpty);
        expect(screenTime.shieldsStarted, 0);
        expect(ceo.state, CeoModeState.idle);
      },
    );

    test('once the connection is back the same user can start', () async {
      await signIn(AccessTier.free);
      sessions.unreachable = true;
      expect(await ceo.startSession(), isFalse);

      sessions.unreachable = false;

      expect(await ceo.startSession(), isTrue);
      expect(sessions.created, hasLength(1));
    });

    test('a session that cannot be recorded is not started', () async {
      await signIn(AccessTier.free);
      sessions.insertFails = true;

      expect(await ceo.startSession(), isFalse);

      expect(ceo.lastStartIssue, 'quota_unavailable');
      expect(ceo.state, CeoModeState.idle);
      expect(
        screenTime.shieldsStopped,
        1,
        reason: 'the shield is lifted again',
      );
    });

    test('a longer pick is shown and started as 30 minutes', () async {
      await signIn(AccessTier.free);
      ceo.setDuration(120);

      expect(ceo.selectedDurationMinutes, 30);
      expect(await ceo.startSession(), isTrue);

      expect(sessions.created.single.minutes, 30);
      expect(ceo.selectedDurationMinutes, 30);
    });

    test(
      'a duration the plan stopped covering is refused at the start',
      () async {
        await signIn(AccessTier.free);
        config.value = const AccessConfig(blackoutFreeMaxMinutes: 60);
        await ceo.refreshAllowance();
        ceo.setDuration(60);
        expect(ceo.selectedDurationMinutes, 60);

        // By the time the user confirms, the limit is back to 30.
        config.value = const AccessConfig();

        expect(await ceo.startSession(), isFalse);
        expect(ceo.lastStartIssue, 'too_long');
        expect(sessions.created, isEmpty);
      },
    );

    test('the limits come from the config', () async {
      await signIn(AccessTier.free);
      config.value = const AccessConfig(
        blackoutFreeDailySessions: 2,
        blackoutFreeMaxMinutes: 45,
      );
      sessions.starts.add(DateTime(2026, 10, 10, 8));
      await ceo.refreshAllowance();
      ceo.setDuration(45);

      expect(await ceo.startSession(), isTrue);
      expect(sessions.created.single.minutes, 45);
    });

    test(
      'opening the screen shows what is left before anything is tried',
      () async {
        await signIn(AccessTier.free);
        sessions.starts.add(DateTime(2026, 10, 10, 8));

        await ceo.refreshAllowance();

        expect(ceo.allowance.canStartNow, isFalse);
        expect(ceo.allowance.maxMinutes, 30);
      },
    );

    test(
      'unreadable on opening: the screen keeps what it knew and offers the start',
      () async {
        await signIn(AccessTier.free);
        sessions.unreachable = true;

        await ceo.refreshAllowance();

        // Only the display. The start itself would still be refused.
        expect(ceo.allowance.canStartNow, isTrue);
        expect(await ceo.startSession(), isFalse);
        expect(ceo.lastStartIssue, 'quota_unavailable');
      },
    );

    test('the announcement of tomorrow ends at midnight on its own', () async {
      await signIn(AccessTier.free);
      sessions.starts.add(DateTime(2026, 10, 10, 8));
      await ceo.refreshAllowance();
      expect(ceo.allowance.canStartNow, isFalse);

      now = DateTime(2026, 10, 11, 0, 1);

      expect(ceo.allowance.canStartNow, isTrue);
    });

    test('a duration asked for by the widget is brought back to 30', () async {
      await signIn(AccessTier.free);

      final applied = await ceo.applyRequestedDuration(120);

      expect(applied, 30);
      expect(ceo.selectedDurationMinutes, 30);
    });
  });

  group('paid plans', () {
    for (final tier in [AccessTier.pro, AccessTier.god]) {
      test(
        '${tier.name}: sessions of any length, as many as wanted, even offline',
        () async {
          await signIn(tier);
          sessions
            ..unreachable = true
            ..starts.addAll([
              DateTime(2026, 10, 10, 6),
              DateTime(2026, 10, 10, 8),
              DateTime(2026, 10, 10, 10),
            ]);
          ceo.setDuration(240);

          expect(await ceo.startSession(), isTrue);

          expect(sessions.created.single.minutes, 240);
          expect(sessions.reads, 0, reason: 'nothing to count, nothing to ask');
          expect(ceo.allowance.canStartNow, isTrue);
        },
      );

      test('${tier.name}: the widget duration is kept', () async {
        await signIn(tier);

        expect(await ceo.applyRequestedDuration(120), 120);
        expect(ceo.selectedDurationMinutes, 120);
      });
    }

    test(
      'a Pro whose plan is still being read is not treated as free',
      () async {
        await signIn(AccessTier.pro, resolved: false);
        expect(plan.controller.isResolved, isFalse);

        expect(await ceo.startSession(), isTrue);

        expect(sessions.reads, 0);
      },
    );

    test(
      'a Pro who drops to free is limited again, the pick kept for later',
      () async {
        await signIn(AccessTier.pro);
        ceo.setDuration(120);
        expect(ceo.selectedDurationMinutes, 120);

        plan.repository.serverTierOf['user-a'] = AccessTier.free;
        await plan.controller.refresh();

        expect(ceo.selectedDurationMinutes, 30);

        plan.repository.serverTierOf['user-a'] = AccessTier.pro;
        await plan.controller.refresh();

        expect(ceo.selectedDurationMinutes, 120);
      },
    );
  });

  group('screen', () {
    late List<PaidFeature?> paywalls;
    late List<MethodCall> widgetCalls;
    late LanguageProvider language;
    late ThemeProvider theme;

    setUpAll(() => theme = ThemeProvider());

    setUp(() {
      paywalls = [];
      widgetCalls = [];
      // The home-screen widget's storage, which the screen writes to.
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('home_widget'), (
            call,
          ) async {
            widgetCalls.add(call);
            return true;
          });
      // The haptic tap of the start.
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            return null;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('home_widget'), null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    Future<void> pumpScreen(
      WidgetTester tester, {
      String location = '/ceo-mode',
    }) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      language = LanguageProvider();
      addTearDown(language.dispose);
      await language.setLanguage('fr', persistToCloud: false);

      final router = GoRouter(
        initialLocation: location,
        routes: [
          GoRoute(
            path: '/ceo-mode',
            builder: (context, state) => CeoModeScreen(
              openPaywall: (context, {feature}) async => paywalls.add(feature),
            ),
          ),
          GoRoute(path: '/home', builder: (context, state) => const SizedBox()),
        ],
      );
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<EntitlementController>.value(
              value: plan.controller,
            ),
            ChangeNotifierProvider<LanguageProvider>.value(value: language),
            ChangeNotifierProvider<ThemeProvider>.value(value: theme),
            ChangeNotifierProvider<CeoModeProvider>.value(value: ceo),
          ],
          child: CupertinoApp.router(routerConfig: router),
        ),
      );
      // The first frame asks the plan what is left; give the answer time.
      for (var i = 0; i < 4; i++) {
        await tester.pump();
      }
    }

    /// A widget test on an iPhone, the plan released when it ends. The platform
    /// is put back inside the test: the framework checks it before tear-down.
    void screenTest(
      String name,
      Future<void> Function(WidgetTester tester) body,
    ) {
      testWidgets(name, (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        try {
          await body(tester);
          await release();
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pump();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    /// Takes the screen as far as the start, answering the confirmation sheet.
    Future<void> tapStart(WidgetTester tester) async {
      await tap(tester, find.text('Démarrer la session'));
      await tap(tester, find.text('Démarrer la session').last);
      // The haptic tap of the start is a platform call: it needs the clock to
      // move before the start goes on.
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pumpAndSettle();
    }

    screenTest(
      'free, session used: tomorrow is announced, Pro is one tap away',
      (tester) async {
        await signIn(AccessTier.free, settle: false);
        sessions.starts.add(DateTime(2026, 10, 10, 8));
        await pumpScreen(tester);

        expect(find.text('Prochaine session demain'), findsOneWidget);
        expect(find.text('Illimité avec Pro'), findsOneWidget);
        expect(find.text('Démarrer la session'), findsNothing);

        await tap(tester, find.text('Illimité avec Pro'));
        expect(paywalls, [PaidFeature.blackoutUnlimited]);
      },
    );

    screenTest('free, nothing started today: the start button is there', (
      tester,
    ) async {
      await signIn(AccessTier.free, settle: false);
      await pumpScreen(tester);

      expect(find.text('Démarrer la session'), findsOneWidget);
      expect(find.text('Prochaine session demain'), findsNothing);
      expect(find.byIcon(CupertinoIcons.lock_fill), findsWidgets);
    });

    screenTest('pro: no announcement, no lock', (tester) async {
      await signIn(AccessTier.pro, settle: false);
      sessions.starts.add(DateTime(2026, 10, 10, 8));
      await pumpScreen(tester);

      expect(find.text('Démarrer la session'), findsOneWidget);
      expect(find.text('Prochaine session demain'), findsNothing);
      expect(find.byIcon(CupertinoIcons.lock_fill), findsNothing);
    });

    screenTest('the count cannot be read: an error to read, not the paywall', (
      tester,
    ) async {
      await signIn(AccessTier.free, briefingSeen: true, settle: false);
      sessions.unreachable = true;
      await pumpScreen(tester);

      await tapStart(tester);

      expect(find.text('Vérification impossible'), findsOneWidget);
      expect(
        find.textContaining('Vérifie ta connexion et réessaie'),
        findsOneWidget,
      );
      expect(paywalls, isEmpty);
      expect(screenTime.shieldsStarted, 0);
    });

    screenTest('a day used elsewhere since the screen opened: the paywall', (
      tester,
    ) async {
      await signIn(AccessTier.free, briefingSeen: true, settle: false);
      sessions.unreachable = true;
      await pumpScreen(tester);
      expect(find.text('Démarrer la session'), findsOneWidget);

      // Another device started the day's session in the meantime.
      sessions.unreachable = false;
      sessions.starts.add(DateTime(2026, 10, 10, 9));
      await tapStart(tester);

      expect(paywalls, [PaidFeature.blackoutUnlimited]);
      expect(find.text('Vérification impossible'), findsNothing);
      expect(screenTime.shieldsStarted, 0);
    });

    screenTest(
      'the widget link asks for 2 hours: a free user gets 30 minutes',
      (tester) async {
        await signIn(AccessTier.free, settle: false);
        await pumpScreen(tester, location: '/ceo-mode?start=1&duration=120');
        await tester.pump();

        expect(ceo.selectedDurationMinutes, 30);
        final saved = widgetCalls.where((c) => c.method == 'saveWidgetData');
        expect(saved.map((c) => (c.arguments as Map)['data']), [30]);
      },
    );

    screenTest('the widget link asks for 2 hours: a Pro user gets them', (
      tester,
    ) async {
      await signIn(AccessTier.pro, settle: false);
      await pumpScreen(tester, location: '/ceo-mode?start=1&duration=120');
      await tester.pump();

      expect(ceo.selectedDurationMinutes, 120);
      final saved = widgetCalls.where((c) => c.method == 'saveWidgetData');
      expect(saved.map((c) => (c.arguments as Map)['data']), [120]);
    });
  });
}

/// The sessions table: what was started, what can be read, what can be written.
class _FakeSessions extends CeoModeRepository {
  final List<DateTime> starts = [];
  final List<({DateTime at, int minutes})> created = [];
  bool unreachable = false;
  bool insertFails = false;
  int reads = 0;
  DateTime? askedSince;

  @override
  Future<List<DateTime>> sessionStartsSince(DateTime since) async {
    reads++;
    askedSince = since;
    if (unreachable) throw const BlackoutCountUnavailable('offline');
    // What the server filter returns.
    return starts.where((start) => !start.isBefore(since)).toList();
  }

  @override
  Future<String?> createSession({
    required DateTime startTime,
    required int durationMinutes,
    required int approvedAppsCount,
  }) async {
    if (insertFails) return null;
    created.add((at: startTime, minutes: durationMinutes));
    starts.add(startTime);
    return 'session-${created.length}';
  }

  @override
  Future<void> endSession({
    required String sessionId,
    required DateTime endTime,
    required bool completed,
  }) async {}
}

class _FakeConfig extends AccessRepository {
  AccessConfig value = const AccessConfig();

  @override
  Future<AccessConfig> fetchConfig() async => value;
}

class _FakeScreenTime extends ScreenTimeService {
  int shieldsStarted = 0;
  int shieldsStopped = 0;

  @override
  Future<FocusProtectionStatus> getProtectionStatus() async =>
      const FocusProtectionStatus(
        permissionState: FocusPermissionState.approved,
      );

  @override
  Future<bool> requestPermissions() async => true;

  @override
  Future<bool> startCeoShield({required DateTime endsAt}) async {
    shieldsStarted++;
    return true;
  }

  @override
  Future<void> stopShield() async => shieldsStopped++;
}
