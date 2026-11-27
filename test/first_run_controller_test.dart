import 'package:ceo_os/core/access/access_tier.dart';
import 'package:ceo_os/core/services/user_scoped_prefs.dart';
import 'package:ceo_os/features/control_center_setup/control_center_setup_models.dart';
import 'package:ceo_os/features/first_run/first_run_controller.dart';
import 'package:ceo_os/features/first_run/first_run_models.dart';
import 'package:ceo_os/features/first_run/first_run_store.dart';
import 'package:ceo_os/features/first_run/rank_unlock_gate.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Mirrors the beacons wired in `home_screen.dart`. Kept here so adding a step
/// without giving it something to point at fails a test rather than shipping a
/// checklist line that goes nowhere.
const Set<FirstRunGroup> _groupsWithABeacon = {
  FirstRunGroup.setup, // the profile circle, which opens the menu
  FirstRunGroup.habits, // the Habits card
  FirstRunGroup.todo, // the To-Do card
  FirstRunGroup.schedule, // the Schedule card
  FirstRunGroup
      .screenTime, // the Screen Time card, then the home's own controls
  FirstRunGroup
      .blackout, // the Blackout card on the base home and the Control Center
  FirstRunGroup.finish, // the Dashboard card
};

/// The checklist's rules, tested on their own — no widgets, no providers, no
/// device. If these are wrong, no amount of screen polish saves the guide.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// The account behind whichever device a test is standing on. Reset per test
  /// so nothing leaks between them, and shared *within* one so two prefs stores
  /// can be two devices belonging to the same person.
  late _Server server;

  setUp(() => server = _Server());

  Future<FirstRunStore> storeFor(String userId) async => FirstRunStore.open(
    prefs: await UserScopedPrefs.open(userId: userId),
    remote: server.forUser(userId),
  );

  /// The account these tests are about, unless they name another.
  const testUser = 'user-under-test';

  Future<bool> resumeOffered() async =>
      FirstRunController.shouldOfferResume(await storeFor(testUser));

  /// A controller on a device of its own, with an account that knows nothing
  /// about it. Injected rather than defaulted: left to itself the store reaches
  /// for the real profile, and these tests are about the rules, not the server.
  Future<FirstRunController> build({
    Set<MainModule> modules = const {},
    FirstRunProbe probe = const FirstRunSnapshot(),
    Map<String, Object> prefs = const {},
    AccessTier tier = AccessTier.god,
  }) async {
    SharedPreferences.setMockInitialValues(prefs);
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

  group('which steps are proposed', () {
    test('only the modules the user actually enabled', () async {
      // The entry is walked first, as it is by everyone; then only the To-Do
      // steps the user enabled, then the arrival. No habit, no event.
      final controller = await build(modules: {MainModule.todo});
      expect(controller.applicableSteps, [
        FirstRunStep.openBlackout,
        FirstRunStep.blackoutSession,
        FirstRunStep.taskCreate,
        FirstRunStep.taskMatrix,
        FirstRunStep.dashboard,
      ]);
    });

    test(
      'habits walks goal, then habit, then the week grid — in that order',
      () async {
        final controller = await build(modules: {MainModule.habits});
        expect(controller.applicableSteps, [
          FirstRunStep.openBlackout,
          FirstRunStep.blackoutSession,
          FirstRunStep.habitGoal,
          FirstRunStep.habitCreate,
          FirstRunStep.habitGrid,
          FirstRunStep.dashboard,
        ]);
      },
    );

    test('screen time walks usage and blocking, then the Blackout entry, then '
        'the arrival', () async {
      // Screen time's steps come from the Screen time app on the Control Center
      // of a God user, and Blackout closes the entry. Rank is inside the app, so
      // it is walked with it — before Blackout, not after.
      final controller = await build(modules: {MainModule.screenTime});
      expect(controller.applicableSteps, [
        FirstRunStep.screenTimeUsage,
        FirstRunStep.blockApp,
        FirstRunStep.blockSite,
        FirstRunStep.openRank,
        FirstRunStep.openBlackout,
        FirstRunStep.blackoutSession,
        FirstRunStep.dashboard,
      ]);
    });

    test('the closing mission is asked whatever the user enabled', () async {
      // The point of the whole reshuffle: someone who never put Screen time on
      // their home is still walked to a first Blackout session, because that is
      // what earns Bronze.
      for (final module in MainModule.values) {
        final controller = await build(modules: {module});
        expect(
          controller.applicableSteps,
          containsAll([
            FirstRunStep.openBlackout,
            FirstRunStep.blackoutSession,
          ]),
          reason: 'missing the Blackout mission with only ${module.name}',
        );
      }
    });

    test(
      'without screen time there is nowhere to send them for a rank',
      () async {
        final controller = await build(modules: {MainModule.todo});
        expect(
          controller.applicableSteps,
          isNot(contains(FirstRunStep.openRank)),
        );
        expect(controller.hasModule(MainModule.screenTime), isFalse);
      },
    );

    test(
      'nothing enabled sends a God user back to the picker, after the entry',
      () async {
        // Without a module there is nothing to create, so the picker is the God
        // step. The entry still comes first: Blackout needs nothing enabled.
        final controller = await build(modules: const {});
        expect(controller.applicableSteps, [
          FirstRunStep.openBlackout,
          FirstRunStep.blackoutSession,
          FirstRunStep.addApp,
          FirstRunStep.dashboard,
        ]);
        expect(controller.nextStep, FirstRunStep.openBlackout);
      },
    );

    test('creating an event type is not a step — it is premium', () async {
      // A first-run checklist must never contain a line a free user cannot
      // tick. The type picker inside the event sheet is premium, so the guide
      // asks for the event and nothing else.
      final controller = await build(modules: {MainModule.schedule});
      expect(controller.applicableSteps, [
        FirstRunStep.openBlackout,
        FirstRunStep.blackoutSession,
        FirstRunStep.eventCreate,
        FirstRunStep.dashboard,
      ]);
      expect(
        FirstRunStep.values.map((s) => s.name),
        isNot(contains('eventType')),
      );
    });

    test('every step belongs to a group that has somewhere to blink', () async {
      final controller = await build(modules: MainModule.values.toSet());
      final orphans = [
        ...controller.applicableSteps,
        FirstRunStep.addApp,
      ].where((step) => !_groupsWithABeacon.contains(step.group));
      expect(orphans, isEmpty);
    });
  });

  group('grouping', () {
    test('groups are ordered and carry their own count', () async {
      final controller = await build(
        modules: {MainModule.habits, MainModule.todo},
        probe: const FirstRunSnapshot(hasGoal: true),
      );
      final groups = controller.groups;
      // The entry's Blackout group comes first: it is walked before the modules.
      expect(groups.map((g) => g.group), [
        FirstRunGroup.blackout,
        FirstRunGroup.habits,
        FirstRunGroup.todo,
        FirstRunGroup.finish,
      ]);
      final habits = groups.firstWhere((g) => g.group == FirstRunGroup.habits);
      expect(habits.total, 3);
      expect(habits.doneCount, 1);
      expect(habits.isComplete, isFalse);
    });

    test('the current group is the one holding the next step', () async {
      final controller = await build(
        modules: {MainModule.habits, MainModule.todo},
        probe: const FirstRunSnapshot(
          hasGoal: true,
          hasHabit: true,
          hasBlackoutSession: true,
        ),
      );
      await controller.markVisited(FirstRunStep.openBlackout);
      // Only the week grid is left in habits.
      expect(controller.currentGroup, FirstRunGroup.habits);
      await controller.markVisited(FirstRunStep.habitGrid);
      expect(controller.currentGroup, FirstRunGroup.todo);
    });
  });

  group('done is read from the data, not from the flow', () {
    test('a user who already has data starts with steps ticked', () async {
      final controller = await build(
        modules: {MainModule.habits, MainModule.todo},
        probe: const FirstRunSnapshot(
          hasGoal: true,
          hasHabit: true,
          hasBlackoutSession: true,
        ),
      );
      await controller.markVisited(FirstRunStep.openBlackout);
      expect(controller.isDone(FirstRunStep.habitGoal), isTrue);
      expect(controller.isDone(FirstRunStep.habitCreate), isTrue);
      expect(controller.nextStep, FirstRunStep.habitGrid);
    });

    test('a step un-does itself if the data goes away', () async {
      final controller = await build(
        modules: {MainModule.todo},
        probe: const FirstRunSnapshot(hasTask: true),
      );
      expect(controller.isDone(FirstRunStep.taskCreate), isTrue);

      controller.update(
        enabledModules: {MainModule.todo},
        probe: const FirstRunSnapshot(),
      );
      expect(controller.isDone(FirstRunStep.taskCreate), isFalse);
    });

    test('navigation cannot tick a step the data must vouch for', () async {
      final controller = await build(modules: {MainModule.todo});
      // Being on /tasks does not mean a task exists.
      await controller.markVisited(FirstRunStep.taskCreate);
      expect(controller.isDone(FirstRunStep.taskCreate), isFalse);
    });

    test(
      'seeing your week only counts once the week has something in it',
      () async {
        // The bug this pins: opening Habits to create the goal put the user on
        // the grid, which ticked "see your week" on an empty grid — or, once the
        // visit was gated, never ticked at all.
        final controller = await build(modules: {MainModule.habits});
        await controller.markVisited(FirstRunStep.habitGrid);
        expect(controller.isDone(FirstRunStep.habitGrid), isFalse);

        controller.update(
          enabledModules: {MainModule.habits},
          probe: const FirstRunSnapshot(hasGoal: true, hasHabit: true),
        );
        // Same visit, now that there is a habit to see. No second trip needed.
        expect(controller.isDone(FirstRunStep.habitGrid), isTrue);
      },
    );

    test('there is no way to settle a step without doing it', () async {
      // Skipping is gone: every line is something the user needs in order to
      // use the app they chose, so a "done enough" state would be a lie.
      final controller = await build(modules: {MainModule.todo});
      await controller.markVisited(FirstRunStep.taskMatrix);
      expect(controller.isDone(FirstRunStep.taskMatrix), isFalse);
      expect(controller.isComplete, isFalse);
      // taskCreate, taskMatrix, and the two closing Blackout lines. The
      // dashboard is not counted — it is an arrival, not a chore.
      expect(controller.outstandingCount, 4);
    });

    test(
      'a look-at-it step is ticked by getting there, and survives a restart',
      () async {
        const withATask = FirstRunSnapshot(hasTask: true);
        final first = await build(modules: {MainModule.todo}, probe: withATask);
        await first.markVisited(FirstRunStep.taskMatrix);
        expect(first.isDone(FirstRunStep.taskMatrix), isTrue);

        final second = FirstRunController();
        addTearDown(second.dispose);
        // The same device and the same account — a restart, not a new phone.
        await second.initialize(
          tier: AccessTier.god,
          enabledModules: {MainModule.todo},
          probe: withATask,
          store: await storeFor(testUser),
        );
        expect(second.isDone(FirstRunStep.taskMatrix), isTrue);
      },
    );
  });

  group('reading the saved control-center configuration', () {
    test('maps stored slot ids back to modules', () {
      final ids = [
        ControlCenterModuleItem(MainModule.habits).id,
        '',
        ControlCenterModuleItem(MainModule.screenTime).id,
      ];
      expect(enabledModulesFromSlotIds(ids), {
        MainModule.habits,
        MainModule.screenTime,
      });
    });

    test('empty slots and shortcut ids yield no modules', () {
      expect(
        enabledModulesFromSlotIds(const ['', '', 'shortcut_notes']),
        isEmpty,
      );
    });
  });

  group('skipping and completion', () {
    /// Everything a To-Do-only user has to do, in order, ending on the session.
    Future<FirstRunController> walkTheWholeGuide() async {
      final controller = await build(
        modules: {MainModule.todo},
        probe: const FirstRunSnapshot(hasTask: true, hasBlackoutSession: true),
      );
      await controller.markVisited(FirstRunStep.taskMatrix);
      await controller.markVisited(FirstRunStep.dashboard);
      await controller.markVisited(FirstRunStep.openBlackout);
      return controller;
    }

    test('the dashboard arrival is not counted as work', () async {
      final controller = await walkTheWholeGuide();
      // The entry is walked and out of the God checklist, so two chores remain:
      // the arrival is shown but never counted, and "2 of 2" means two things
      // the user actually did.
      expect(controller.actionCount, 2);
      expect(
        controller.actionItems.map((item) => item.step),
        isNot(contains(FirstRunStep.dashboard)),
      );
      expect(controller.isComplete, isTrue);
    });

    test('the guide is not over until the arrival is seen', () async {
      // The arrival closes the God checklist. Everything before it being done is
      // not enough on its own: the panel has to keep pointing at it.
      final controller = await build(
        modules: {MainModule.todo},
        probe: const FirstRunSnapshot(hasTask: true, hasBlackoutSession: true),
      );
      await controller.markVisited(FirstRunStep.openBlackout);
      await controller.markVisited(FirstRunStep.taskMatrix);
      expect(controller.nextStep, FirstRunStep.dashboard);
      expect(controller.isComplete, isTrue);
      expect(controller.isFinished, isFalse);

      await controller.markVisited(FirstRunStep.dashboard);
      expect(controller.isDone(FirstRunStep.dashboard), isTrue);
      expect(controller.isFinished, isTrue);
      expect(controller.nextStep, isNull);
    });

    test('a God who never walked the entry is walked through it first', () async {
      // The base checklist is the app's entry, so it comes before the modules
      // even on God. The Blackout session is what it ends on.
      final controller = await build(
        modules: {MainModule.todo},
        probe: const FirstRunSnapshot(hasTask: true),
      );
      await controller.markVisited(FirstRunStep.taskMatrix);
      expect(controller.applicableSteps.first, FirstRunStep.openBlackout);
      expect(controller.nextStep, FirstRunStep.openBlackout);
      expect(controller.isDone(FirstRunStep.taskMatrix), isTrue);
      expect(controller.isFinished, isFalse);

      await controller.markVisited(FirstRunStep.openBlackout);
      expect(controller.nextStep, FirstRunStep.blackoutSession);

      // And the session itself is read from the data — visiting cannot fake it.
      await controller.markVisited(FirstRunStep.blackoutSession);
      expect(controller.isDone(FirstRunStep.blackoutSession), isFalse);
      controller.update(
        enabledModules: {MainModule.todo},
        probe: const FirstRunSnapshot(hasTask: true, hasBlackoutSession: true),
      );
      expect(controller.nextStep, FirstRunStep.dashboard);
    });

    test('arriving with steps left open keeps the guide resumable', () async {
      final controller = await build(
        modules: {MainModule.todo, MainModule.schedule},
        probe: const FirstRunSnapshot(hasTask: true),
      );
      await controller.markArrived();
      expect(await resumeOffered(), isTrue);
    });

    test('finishing the guide does not award the rank', () async {
      // The last mission earns Bronze, but the checklist is not what grants it:
      // the server does, off the completed session, and `RankUnlockGate` reads
      // the real rank. The controller must know nothing about it — a guide that
      // wrote the flag itself could celebrate a rank the user does not hold.
      final controller = await walkTheWholeGuide();
      await controller.markArrived();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(RankUnlockGate.prefKey), isNull);
    });

    test('arriving with everything settled closes it for good', () async {
      final controller = await walkTheWholeGuide();
      await controller.markArrived();
      // Arrival stops the guide offering itself on later launches, but leaves
      // the panel up: it still owes its farewell, and the button on it is what
      // closes the guide.
      expect(await resumeOffered(), isFalse);
      expect(controller.isDismissed, isFalse);
      await controller.dismiss();
      expect(controller.isDismissed, isTrue);
    });

    test(
      'the arrival is the last line of the God checklist, not a silent ending',
      () async {
        final controller = await walkTheWholeGuide();
        expect(controller.isFinished, isTrue);
        expect(controller.nextStep, isNull);
        expect(controller.applicableSteps.last, FirstRunStep.dashboard);
      },
    );

    test('replaying puts the whole guide back, data untouched', () async {
      // What the profile's "replay the guide" action leans on. The visits go;
      // the user's data does not — so the lines their data already vouches for
      // come straight back ticked, and only the walking-around is asked again.
      final controller = await walkTheWholeGuide();
      expect(controller.isFinished, isTrue);
      await controller.dismiss();

      await controller.reset();

      expect(controller.isDismissed, isFalse);
      expect(controller.isFinished, isFalse);
      expect(await resumeOffered(), isTrue);
      // The task still exists, so its line is still ticked. Only the steps that
      // were only ever "you went there" have gone back to outstanding.
      expect(controller.isDone(FirstRunStep.taskCreate), isTrue);
      expect(controller.isDone(FirstRunStep.taskMatrix), isFalse);
      // The entry is walked again first, as it is for anyone who has not walked it.
      expect(controller.nextStep, FirstRunStep.openBlackout);
    });

    test('an early trip to the dashboard does not tick the arrival', () async {
      // The line is "open your dashboard, now that it has something in it".
      final controller = await build(modules: {MainModule.todo});
      await controller.markVisited(FirstRunStep.dashboard);
      expect(controller.isDone(FirstRunStep.dashboard), isFalse);
      expect(controller.isFinished, isFalse);
    });
  });

  /// The guide remembers per account, not per device.
  ///
  /// Unscoped and device-only, its three keys said the wrong thing in both
  /// directions: a second account on the same phone inherited the first one's
  /// walked guide, and the person who had actually walked it lost that the
  /// moment they signed in somewhere else.
  group('the guide belongs to the walk out of setup', () {
    Future<FirstRunController> open(String userId) async {
      final controller = FirstRunController();
      addTearDown(controller.dispose);
      await controller.initialize(
        tier: AccessTier.god,
        enabledModules: {MainModule.todo},
        probe: const FirstRunSnapshot(),
        store: await storeFor(userId),
      );
      return controller;
    }

    test('stays hidden for a user who did not just finish setup', () async {
      // The exact report: signing back in on a device already used, with a step
      // still outstanding, put the checklist back over a home in daily use.
      final controller = await open(testUser);
      expect(controller.isHidden, isTrue);
      expect(
        controller.isDismissed,
        isFalse,
        reason:
            'hidden because it was never handed over, not because it was '
            'put away — the two must stay tellable apart',
      );
    });

    test('shows once setup hands it over', () async {
      await FirstRunController.arm(await storeFor(testUser));
      final controller = await open(testUser);
      expect(controller.isHidden, isFalse);
    });

    test('signing out puts it away, so the next sign-in is clean', () async {
      await FirstRunController.arm(await storeFor(testUser));
      expect((await open(testUser)).isHidden, isFalse);

      await FirstRunController.disarm(await storeFor(testUser));

      expect(
        (await open(testUser)).isHidden,
        isTrue,
        reason: 'an unfinished guide is not resumed by the next sign-in',
      );
    });

    test('arming one account leaves another alone', () async {
      await FirstRunController.arm(await storeFor('someone-else'));
      expect((await open(testUser)).isHidden, isTrue);
    });

    test('dismissing hides it even while armed', () async {
      await FirstRunController.arm(await storeFor(testUser));
      final controller = await open(testUser);
      await controller.dismiss();
      expect(controller.isHidden, isTrue);
    });

    test('replaying the guide re-arms it', () async {
      final controller = await open(testUser);
      expect(controller.isHidden, isTrue);
      await controller.reset();
      expect(
        controller.isHidden,
        isFalse,
        reason: 'a reset that cannot show the guide is not a reset',
      );
    });
  });

  group('whose guide it is', () {
    Future<FirstRunController> open(
      String userId, {
      FirstRunProbe probe = const FirstRunSnapshot(),
    }) async {
      final controller = FirstRunController();
      addTearDown(controller.dispose);
      await controller.initialize(
        tier: AccessTier.god,
        enabledModules: {MainModule.todo},
        probe: probe,
        store: await storeFor(userId),
      );
      return controller;
    }

    /// The whole guide, walked and closed, as [userId].
    Future<FirstRunController> walkAs(String userId) async {
      final controller = await open(
        userId,
        probe: const FirstRunSnapshot(hasTask: true, hasBlackoutSession: true),
      );
      await controller.markVisited(FirstRunStep.taskMatrix);
      await controller.markVisited(FirstRunStep.dashboard);
      await controller.markVisited(FirstRunStep.openBlackout);
      await controller.markArrived();
      return controller;
    }

    Future<bool> offeredTo(String userId) async =>
        FirstRunController.shouldOfferResume(await storeFor(userId));

    test('a second account on the device is asked, not skipped', () async {
      SharedPreferences.setMockInitialValues({});
      final first = await walkAs('user-a');
      await first.dismiss();
      expect(await offeredTo('user-a'), isFalse);

      // Someone else signs in on the same phone, with an empty account. They
      // have walked nothing, so they are walked through everything.
      final second = await open('user-b');
      expect(await offeredTo('user-b'), isTrue);
      expect(second.isDismissed, isFalse);
      expect(second.isFinished, isFalse);
      expect(second.nextStep, FirstRunStep.openBlackout);
    });

    test('finishing on one account does not reopen the other', () async {
      SharedPreferences.setMockInitialValues({});
      await walkAs('user-a');
      await walkAs('user-b');
      expect(await offeredTo('user-a'), isFalse);
      expect(await offeredTo('user-b'), isFalse);
    });

    test('the same account on a new device is not guided again', () async {
      SharedPreferences.setMockInitialValues({});
      await walkAs('user-a');

      // A different phone: nothing local at all. Only the account can say the
      // guide is behind this user — which is the whole reason it is on the
      // account and not just in prefs.
      SharedPreferences.setMockInitialValues({});
      expect(await offeredTo('user-a'), isFalse);

      final again = await open(
        'user-a',
        probe: const FirstRunSnapshot(hasTask: true, hasBlackoutSession: true),
      );
      // Not merely finished — put away. The panel owes no farewell to a guide
      // this user closed on another device.
      expect(again.isDismissed, isTrue);
    });

    test('a new device with no account flag still guides', () async {
      // The mirror image, and the one that must not be broken by the flag: a
      // brand-new account on a brand-new phone is guided normally.
      SharedPreferences.setMockInitialValues({});
      final fresh = await open('user-new');
      expect(fresh.isDismissed, isFalse);
      expect(fresh.nextStep, FirstRunStep.openBlackout);
    });

    test('replaying clears the account flag too', () async {
      // Otherwise the next launch reads the server and puts the guide straight
      // back away — which is exactly what "replay the guide" is asking us not
      // to do.
      SharedPreferences.setMockInitialValues({});
      final controller = await walkAs('user-a');
      expect(await offeredTo('user-a'), isFalse);

      await controller.reset();
      expect(await offeredTo('user-a'), isTrue);

      SharedPreferences.setMockInitialValues({});
      expect(await offeredTo('user-a'), isTrue);
    });
  });

  /// Keys written before the guide knew about accounts. They are on real
  /// phones, so the scoped build has to take them over rather than start over.
  group('migrating the unscoped keys', () {
    const legacy = {
      'first_run_visited_steps': ['taskMatrix', 'dashboard', 'openBlackout'],
      'first_run_dismissed': true,
      'first_run_arrived': true,
    };

    Future<FirstRunController> open(String userId, FirstRunProbe probe) async {
      final controller = FirstRunController();
      addTearDown(controller.dispose);
      await controller.initialize(
        tier: AccessTier.god,
        enabledModules: {MainModule.todo},
        probe: probe,
        store: await storeFor(userId),
      );
      return controller;
    }

    test('an update does not replay the guide for whoever walked it', () async {
      SharedPreferences.setMockInitialValues(legacy);
      final controller = await open(
        'user-a',
        const FirstRunSnapshot(hasTask: true, hasBlackoutSession: true),
      );
      expect(controller.isDismissed, isTrue);
      expect(controller.isFinished, isTrue);
      expect(
        await FirstRunController.shouldOfferResume(await storeFor('user-a')),
        isFalse,
      );
    });

    test('the values are claimed once, not handed to everyone', () async {
      SharedPreferences.setMockInitialValues(legacy);
      final first = await open(
        'user-a',
        const FirstRunSnapshot(hasTask: true, hasBlackoutSession: true),
      );
      expect(first.isDismissed, isTrue);

      // The originals go with the first claim, so the next account to sign in
      // on this phone inherits nothing and is walked through properly.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.get('first_run_arrived'), isNull);
      expect(prefs.get('first_run_visited_steps'), isNull);
      expect(prefs.get('first_run_dismissed'), isNull);

      final second = await open('user-b', const FirstRunSnapshot());
      expect(second.isDismissed, isFalse);
      expect(second.isFinished, isFalse);
      expect(
        await FirstRunController.shouldOfferResume(await storeFor('user-b')),
        isTrue,
      );
    });

    test('nobody signed in yet, so nothing is claimed', () async {
      // Spending the unattributed values on the `guest` scope would burn them:
      // the real user signing in a moment later would find them already gone.
      SharedPreferences.setMockInitialValues(legacy);
      await storeFor(UserScopedPrefs.guestId);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.get('first_run_arrived'), isTrue);

      final controller = await open(
        'user-a',
        const FirstRunSnapshot(hasTask: true, hasBlackoutSession: true),
      );
      expect(controller.isDismissed, isTrue);
    });

    test('real progress outlives a stale legacy key', () async {
      // The scoped value is newer by construction. Adopting over it would put
      // a finished guide back in front of someone mid-walk.
      SharedPreferences.setMockInitialValues({
        ...legacy,
        'first_run_arrived::user-a': false,
        'first_run_dismissed::user-a': false,
      });
      final controller = await open('user-a', const FirstRunSnapshot());
      expect(controller.isDismissed, isFalse);
      expect(
        await FirstRunController.shouldOfferResume(await storeFor('user-a')),
        isTrue,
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
