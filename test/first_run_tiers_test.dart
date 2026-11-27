import 'package:ceo_os/core/access/access_tier.dart';
import 'package:ceo_os/core/providers/language_overrides.dart';
import 'package:ceo_os/core/services/user_scoped_prefs.dart';
import 'package:ceo_os/features/control_center_setup/control_center_setup_models.dart';
import 'package:ceo_os/features/first_run/first_run_controller.dart';
import 'package:ceo_os/features/first_run/first_run_models.dart';
import 'package:ceo_os/features/first_run/first_run_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What each plan walks, and how a passage between plans brings the guide back.
///
/// The rules only: no widgets, no server. The account is a [_Server] shared by
/// every device a test stands on, so the only thing two prefs stores have in
/// common is the person.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Server server;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    server = _Server();
  });

  const testUser = 'user-under-test';

  Future<FirstRunStore> storeFor(String userId) async => FirstRunStore.open(
    prefs: await UserScopedPrefs.open(userId: userId),
    remote: server.forUser(userId),
  );

  /// A controller on the device of [testUser], initialised for [tier].
  Future<FirstRunController> open({
    required AccessTier tier,
    Set<MainModule> modules = const {},
    FirstRunProbe probe = const FirstRunSnapshot(),
  }) async {
    final controller = FirstRunController();
    addTearDown(controller.dispose);
    await controller.initialize(
      tier: tier,
      enabledModules: modules,
      probe: probe,
      store: await storeFor(testUser),
    );
    return controller;
  }

  /// Every Screen time and Blackout step of the entry, reached and done.
  const walkedEntry = FirstRunSnapshot(
    hasBlockedApp: true,
    hasBlockedSite: true,
    hasBlackoutSession: true,
  );

  /// The look-at-it steps of the entry, reached. The Screen time one is what
  /// reaching the base home ticks (see the base-home group below).
  Future<void> reachEntryLookAtItSteps(FirstRunController controller) async {
    await controller.markVisited(FirstRunStep.screenTimeUsage);
    await controller.markVisited(FirstRunStep.openRank);
    await controller.markVisited(FirstRunStep.openBlackout);
  }

  group('the base plans walk the entry and nothing else', () {
    test(
      'free and Pro walk Screen time then Blackout, whatever is enabled',
      () async {
        for (final tier in [AccessTier.free, AccessTier.pro]) {
          for (final modules in [<MainModule>{}, MainModule.values.toSet()]) {
            final controller = await open(
              tier: tier,
              modules: modules,
              probe: walkedEntry,
            );
            expect(
              controller.applicableSteps,
              const [
                FirstRunStep.screenTimeUsage,
                FirstRunStep.blockApp,
                FirstRunStep.blockSite,
                FirstRunStep.openRank,
                FirstRunStep.openBlackout,
                FirstRunStep.blackoutSession,
              ],
              reason: '$tier with ${modules.length} modules',
            );
          }
        }
      },
    );

    test(
      'the Blackout session is the last line of the base checklist',
      () async {
        final controller = await open(
          tier: AccessTier.free,
          probe: walkedEntry,
        );
        expect(controller.applicableSteps.last, FirstRunStep.blackoutSession);

        await reachEntryLookAtItSteps(controller);
        expect(controller.isComplete, isTrue);
        expect(controller.isFinished, isTrue);
        expect(controller.nextStep, isNull);
      },
    );

    test('Blackout waits for the Screen time steps before it', () async {
      final controller = await open(tier: AccessTier.free);
      await controller.markVisited(FirstRunStep.openBlackout);
      expect(controller.isDone(FirstRunStep.openBlackout), isFalse);
      expect(controller.nextStep, FirstRunStep.screenTimeUsage);

      controller.update(
        enabledModules: const {},
        probe: const FirstRunSnapshot(
          hasBlockedApp: true,
          hasBlockedSite: true,
        ),
        tier: AccessTier.free,
      );
      await controller.markVisited(FirstRunStep.screenTimeUsage);
      await controller.markVisited(FirstRunStep.openRank);
      expect(controller.isDone(FirstRunStep.openBlackout), isTrue);
    });

    test('reaching home ticks the first step, on the base plans only', () {
      for (final tier in [AccessTier.free, AccessTier.pro]) {
        expect(
          firstRunStepForRoute('/home', tier: tier),
          FirstRunStep.screenTimeUsage,
          reason: '$tier lands on the Screen time home',
        );
      }
      expect(firstRunStepForRoute('/home', tier: AccessTier.god), isNull);
    });

    test('the Screen time step is ticked from the base home', () async {
      final controller = await open(tier: AccessTier.free);
      expect(controller.isDone(FirstRunStep.screenTimeUsage), isFalse);

      final step = firstRunStepForRoute('/home', tier: AccessTier.free)!;
      await controller.markVisited(step);
      expect(controller.isDone(FirstRunStep.screenTimeUsage), isTrue);
      expect(controller.nextStep, FirstRunStep.blockApp);
    });

    test('Screen time counts as on the home for the base plans', () async {
      final free = await open(tier: AccessTier.free);
      expect(free.hasModule(MainModule.screenTime), isTrue);

      final pro = await open(tier: AccessTier.pro);
      expect(pro.hasModule(MainModule.screenTime), isTrue);
    });
  });

  group('God adds its checklist after the entry', () {
    test('a God who walked the entry sees only the God checklist', () async {
      // Screen time is on the Control Center here, so its steps would be offered
      // if they belonged to the God checklist. They must not be.
      final controller = await open(
        tier: AccessTier.god,
        modules: {
          MainModule.screenTime,
          MainModule.habits,
          MainModule.todo,
          MainModule.schedule,
        },
        probe: walkedEntry,
      );
      await reachEntryLookAtItSteps(controller);

      expect(controller.applicableSteps, const [
        FirstRunStep.habitGoal,
        FirstRunStep.habitCreate,
        FirstRunStep.habitGrid,
        FirstRunStep.taskCreate,
        FirstRunStep.taskMatrix,
        FirstRunStep.eventCreate,
        FirstRunStep.dashboard,
      ]);
      expect(
        controller.applicableSteps.toSet().intersection(
          firstRunEntrySteps.toSet(),
        ),
        isEmpty,
        reason: 'Screen time and Blackout are not part of the God checklist',
      );
    });

    test('a God who never walked the entry sees it first', () async {
      final controller = await open(
        tier: AccessTier.god,
        modules: {MainModule.screenTime, MainModule.todo},
      );
      expect(controller.applicableSteps, const [
        FirstRunStep.screenTimeUsage,
        FirstRunStep.blockApp,
        FirstRunStep.blockSite,
        FirstRunStep.openRank,
        FirstRunStep.openBlackout,
        FirstRunStep.blackoutSession,
        FirstRunStep.taskCreate,
        FirstRunStep.taskMatrix,
        FirstRunStep.dashboard,
      ]);
      expect(controller.nextStep, FirstRunStep.screenTimeUsage);
    });

    test(
      'God without Screen time on its Control Center is not asked for it',
      () async {
        // The Screen time steps need the app on the home. A God who put it on the
        // Control Center gets them; one who did not gets only Blackout.
        final controller = await open(
          tier: AccessTier.god,
          modules: {MainModule.todo},
        );
        expect(controller.applicableSteps.first, FirstRunStep.openBlackout);
        expect(
          controller.applicableSteps,
          isNot(contains(FirstRunStep.screenTimeUsage)),
        );
        expect(controller.hasModule(MainModule.screenTime), isFalse);
      },
    );
  });

  group('passing between plans', () {
    test(
      'free to God brings the God checklist back, after it was put away',
      () async {
        await FirstRunController.arm(await storeFor(testUser));
        final controller = await open(
          tier: AccessTier.free,
          modules: {MainModule.todo},
          probe: walkedEntry,
        );
        await reachEntryLookAtItSteps(controller);
        await controller.markArrived();
        await controller.dismiss();
        expect(controller.isHidden, isTrue);

        controller.update(
          tier: AccessTier.god,
          enabledModules: {MainModule.todo},
          probe: walkedEntry,
        );

        expect(controller.isHidden, isFalse);
        expect(controller.applicableSteps, const [
          FirstRunStep.taskCreate,
          FirstRunStep.taskMatrix,
          FirstRunStep.dashboard,
        ]);
        expect(
          controller.applicableSteps,
          isNot(contains(FirstRunStep.blockApp)),
        );
        expect(controller.isFinished, isFalse);
      },
    );

    test(
      'God to free takes the God checklist away and keeps the entry',
      () async {
        await FirstRunController.arm(await storeFor(testUser));
        final controller = await open(
          tier: AccessTier.god,
          modules: {MainModule.todo},
          probe: walkedEntry,
        );
        await reachEntryLookAtItSteps(controller);

        controller.update(
          tier: AccessTier.free,
          enabledModules: {MainModule.todo},
          probe: walkedEntry,
        );

        expect(controller.applicableSteps, const [
          FirstRunStep.screenTimeUsage,
          FirstRunStep.blockApp,
          FirstRunStep.blockSite,
          FirstRunStep.openRank,
          FirstRunStep.openBlackout,
          FirstRunStep.blackoutSession,
        ]);
        expect(controller.isDone(FirstRunStep.openRank), isTrue);
        expect(controller.isFinished, isTrue);
      },
    );

    test('God again picks up the God checklist where it was left', () async {
      await FirstRunController.arm(await storeFor(testUser));
      const withATask = FirstRunSnapshot(
        hasTask: true,
        hasBlockedApp: true,
        hasBlockedSite: true,
        hasBlackoutSession: true,
      );
      final controller = await open(
        tier: AccessTier.god,
        modules: {MainModule.todo},
        probe: withATask,
      );
      await reachEntryLookAtItSteps(controller);
      await controller.markVisited(FirstRunStep.taskMatrix);
      expect(controller.nextStep, FirstRunStep.dashboard);

      controller.update(
        tier: AccessTier.free,
        enabledModules: {MainModule.todo},
        probe: withATask,
      );
      controller.update(
        tier: AccessTier.god,
        enabledModules: {MainModule.todo},
        probe: withATask,
      );

      expect(controller.isDone(FirstRunStep.taskMatrix), isTrue);
      expect(controller.nextStep, FirstRunStep.dashboard);
    });

    test(
      'a God who finished, was downgraded and came back is not nagged again',
      () async {
        await FirstRunController.arm(await storeFor(testUser));
        const everything = FirstRunSnapshot(
          hasTask: true,
          hasBlockedApp: true,
          hasBlockedSite: true,
          hasBlackoutSession: true,
        );
        final controller = await open(
          tier: AccessTier.god,
          modules: {MainModule.todo},
          probe: everything,
        );
        await reachEntryLookAtItSteps(controller);
        await controller.markVisited(FirstRunStep.taskMatrix);
        await controller.markVisited(FirstRunStep.dashboard);
        expect(controller.isFinished, isTrue);
        await controller.markArrived();
        await controller.dismiss();

        controller.update(
          tier: AccessTier.free,
          enabledModules: {MainModule.todo},
          probe: everything,
        );
        controller.update(
          tier: AccessTier.god,
          enabledModules: {MainModule.todo},
          probe: everything,
        );

        expect(
          controller.isHidden,
          isTrue,
          reason:
              'nothing is left to walk, so a passage has nothing to bring back',
        );
      },
    );

    test(
      'a passage made while the app was closed is seen on the next launch',
      () async {
        await FirstRunController.arm(await storeFor(testUser));
        final free = await open(
          tier: AccessTier.free,
          modules: {MainModule.todo},
          probe: walkedEntry,
        );
        await reachEntryLookAtItSteps(free);
        await free.markArrived();
        await free.dismiss();
        expect(free.isHidden, isTrue);

        // The next launch, on the same device, after the purchase elsewhere.
        final relaunched = await open(
          tier: AccessTier.god,
          modules: {MainModule.todo},
          probe: walkedEntry,
        );

        expect(relaunched.isHidden, isFalse);
        expect(relaunched.applicableSteps, const [
          FirstRunStep.taskCreate,
          FirstRunStep.taskMatrix,
          FirstRunStep.dashboard,
        ]);
      },
    );

    test('a plan with no record on this device is not a passage', () async {
      // A fresh install of a God account: nothing was handed over, so nothing
      // comes back on its own. The account alone cannot say the guide is new.
      final controller = await open(
        tier: AccessTier.god,
        modules: {MainModule.todo},
      );
      expect(controller.isHidden, isTrue);
    });
  });

  group('the Blackout group is named by the translation table', () {
    test('in English and in French', () {
      expect(
        kTranslationOverrides['en']!['first_run_group_blackout'],
        'Blackout',
      );
      expect(
        kTranslationOverrides['fr']!['first_run_group_blackout'],
        'Blackout',
      );
    });
  });
}

/// Stands in for `profiles.first_run_completed`.
///
/// One map for every account in a test, which is the point: two "devices" are
/// two prefs stores, and the account is the only thing they share.
class _Server {
  final Map<String, bool> _completed = {};

  FirstRunRemote forUser(String userId) => _Account(this, userId);
}

class _Account implements FirstRunRemote {
  final _Server _server;
  final String userId;

  _Account(this._server, this.userId);

  @override
  Future<bool> isCompleted() async => _server._completed[userId] ?? false;

  @override
  Future<void> setCompleted(bool completed) async =>
      _server._completed[userId] = completed;
}
