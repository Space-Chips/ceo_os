import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/access/access_tier.dart';
import '../control_center_setup/control_center_setup_models.dart';
import 'first_run_models.dart';
import 'first_run_store.dart';

/// Drives the guided first run: what is left to do, in what order, grouped by
/// app.
///
/// Holds no widgets, no providers and no repositories: it takes the plan, the
/// enabled modules and a [FirstRunProbe], and answers. That is what makes the
/// rules testable on their own, before any screen exists.
///
/// Two checklists. The entry (Screen time, then Blackout) is walked by every
/// plan. God adds its module steps after it, and a God who never walked the
/// entry is walked through it first. Progress is shared between plans: a step
/// ticked on one plan is still ticked when the user comes back to it.
class FirstRunController extends ChangeNotifier {
  /// Whether the guide is still worth offering. Answered from the store alone,
  /// so a caller can ask without building a controller or reading the user's
  /// data.
  static Future<bool> shouldOfferResume([FirstRunStore? store]) async {
    final memory = store ?? await FirstRunStore.open();
    return !await memory.resolveArrivedOnAccount();
  }

  /// Hands the guide to the user. Called once, when setup ends.
  static Future<void> arm([FirstRunStore? store]) async =>
      (store ?? await FirstRunStore.open()).arm();

  /// Puts the guide away for good on this device until setup hands it over
  /// again. Called when the session ends.
  static Future<void> disarm([FirstRunStore? store]) async =>
      (store ?? await FirstRunStore.open()).disarm();

  FirstRunStore? _store;

  bool _armed = false;

  /// Look-at-it steps: nothing is created, so the only truth is that the user
  /// went there.
  final Set<FirstRunStep> _visited = {};

  bool _dismissed = false;

  AccessTier _tier = AccessTier.free;
  Set<MainModule> _enabledModules = const {};
  FirstRunProbe _probe = const FirstRunSnapshot();

  bool get isDismissed => _dismissed;

  /// Whether the panel stays off screen.
  ///
  /// Two ways to be hidden, and they mean different things: never handed over
  /// (the user did not just come out of setup or a plan change), or handed over
  /// and put away.
  bool get isHidden => !_armed || _dismissed;

  /// Whether the user has this app on their home.
  ///
  /// Screen time is always on the home: it is the home on the base plans, and
  /// on God it is placed first and cannot be taken off the Control Center (D12).
  /// The other apps are on only when the user put them on the centre.
  bool hasModule(MainModule module) => switch (module) {
    MainModule.screenTime => true,
    _ => _enabledModules.contains(module),
  };

  /// Opens the guide for [tier] and the account's progress.
  ///
  /// The plan the device last recorded is read first, so a God granted since
  /// then reads as a passage: the God checklist comes back the same as if the
  /// purchase had been made in this session.
  Future<void> initialize({
    required Set<MainModule> enabledModules,
    required FirstRunProbe probe,
    AccessTier tier = AccessTier.free,
    FirstRunStore? store,
  }) async {
    final memory = store ?? await FirstRunStore.open();
    _store = memory;
    // Asked before anything is read: on a device that has never seen this user
    // the account is the only thing that knows the guide is already behind
    // them, and it closes the panel itself when it says so.
    await memory.resolveArrivedOnAccount();
    _dismissed = memory.dismissed;
    _armed = memory.armed;
    _visited
      ..clear()
      ..addAll(memory.visited);
    // Read before it is written: the write below is what the next launch will
    // read, and reading after it would make every launch look like no passage.
    final recorded = memory.lastTier;
    if (recorded != tier) unawaited(memory.setLastTier(tier));
    _tier = recorded ?? tier;
    update(tier: tier, enabledModules: enabledModules, probe: probe);
  }

  /// Re-reads the world. Called whenever the user comes back from an action, or
  /// when the plan changes.
  ///
  /// A null [tier] keeps the plan in force: a caller that only refreshes the
  /// data cannot silently drop someone to the free plan.
  void update({
    AccessTier? tier,
    required Set<MainModule> enabledModules,
    required FirstRunProbe probe,
  }) {
    final previous = _tier;
    _tier = tier ?? _tier;
    _enabledModules = enabledModules;
    _probe = probe;
    if (_tier != previous) {
      unawaited(_store?.setLastTier(_tier));
      if (previous != AccessTier.god && _tier == AccessTier.god) {
        _handOverGod();
      }
    }
    notifyListeners();
  }

  /// A plan that has just granted God brings the guide back for the God
  /// checklist, even if the user put it away on the plan below. Nothing comes
  /// back when that checklist is already settled.
  void _handOverGod() {
    if (!_godSteps.any((step) => !isDone(step))) return;
    _armed = true;
    _dismissed = false;
    unawaited(_store?.arm());
    unawaited(_store?.setDismissed(false));
  }

  /// Whether a step is offered at all, for the plan and modules in force.
  ///
  /// Screen time's steps and the step-less ones are offered on every plan: Screen
  /// time is always on the home (D12). Module steps are God only, and only for
  /// the modules on the centre.
  bool _offered(FirstRunStep step) {
    final module = step.requiredModule;
    if (module == null || module == MainModule.screenTime) return true;
    return _tier == AccessTier.god && _enabledModules.contains(module);
  }

  /// The entry, offered to this plan. Never depends on [isDone], so that a
  /// step's own ground can be read without going round in circles.
  List<FirstRunStep> get _entry => [
    for (final step in firstRunEntrySteps)
      if (_offered(step)) step,
  ];

  /// What God adds after the entry. Nothing enabled sends the user back to the
  /// picker, once the entry is walked.
  List<FirstRunStep> get _godSteps {
    if (_tier != AccessTier.god) return const [];
    if (_enabledModules.isEmpty) {
      return const [FirstRunStep.addApp, FirstRunStep.dashboard];
    }
    return [
      for (final step in firstRunGodSteps)
        if (_offered(step)) step,
    ];
  }

  /// Every offered step in walk order, done or not.
  List<FirstRunStep> get _walk => [..._entry, ..._godSteps];

  /// The steps worth showing, in order.
  ///
  /// God gets its entry first, until the entry is settled; after that, its own
  /// checklist alone. The base plans only ever get the entry.
  List<FirstRunStep> get applicableSteps {
    if (_tier != AccessTier.god) return _entry;
    if (_entry.every(isDone)) return _godSteps;
    return _walk;
  }

  List<FirstRunItem> get items => [
    for (final step in applicableSteps)
      FirstRunItem(step: step, done: isDone(step)),
  ];

  /// The checklist as the panel shows it: one section per app, in walk order,
  /// empty groups dropped.
  List<FirstRunGroupState> get groups {
    final byGroup = <FirstRunGroup, List<FirstRunItem>>{};
    for (final item in items) {
      byGroup.putIfAbsent(item.step.group, () => []).add(item);
    }
    return [
      for (final group in FirstRunGroup.values)
        if (byGroup[group] != null)
          FirstRunGroupState(group: group, items: byGroup[group]!),
    ];
  }

  /// The group the user is working through — the one holding the next step.
  FirstRunGroup? get currentGroup => nextStep?.group;

  /// Read from the user's data, never from "the sheet closed" — someone can
  /// cancel a sheet, or create something and delete it again.
  bool isDone(FirstRunStep step) {
    if (!step.isDataBacked) {
      return _visited.contains(step) && _groundIsLaid(step);
    }
    return switch (step) {
      FirstRunStep.habitGoal => _probe.hasGoal,
      FirstRunStep.habitCreate => _probe.hasHabit,
      FirstRunStep.taskCreate => _probe.hasTask,
      FirstRunStep.eventCreate => _probe.hasEvent,
      FirstRunStep.blockApp => _probe.hasBlockedApp,
      FirstRunStep.blockSite => _probe.hasBlockedSite,
      FirstRunStep.blackoutSession => _probe.hasBlackoutSession,
      _ => false,
    };
  }

  /// Whether everything this step stands on is settled.
  ///
  /// A look-at-it step is about seeing something, so it cannot tick before that
  /// something exists: opening Habits to create a goal would otherwise tick
  /// "see your week" on a week that is still empty. The visit is remembered
  /// either way — the tick simply appears once the grid has something in it.
  ///
  /// Two steps stand on more than their own group: Blackout, which closes the
  /// entry, and the arrival, which closes God. Both wait for everything offered
  /// before them.
  bool _groundIsLaid(FirstRunStep step) {
    final closes =
        step == FirstRunStep.openBlackout || step == FirstRunStep.dashboard;
    final walk = _walk;
    for (final other in walk) {
      if (other == step) return true;
      if (!closes && other.group != step.group) continue;
      if (!isDone(other)) return false;
    }
    return true;
  }

  /// The arrival is not work, so it is excluded from every count — "2 of 3"
  /// means three things to actually do.
  List<FirstRunItem> get actionItems =>
      items.where((item) => item.step != FirstRunStep.dashboard).toList();

  int get outstandingCount =>
      actionItems.where((item) => item.isOutstanding).length;

  int get doneCount => actionItems.where((item) => item.done).length;

  int get actionCount => actionItems.length;

  /// Every action has been done. The arrival doesn't gate it: it is not work,
  /// and the counts must not pretend otherwise.
  bool get isComplete => actionItems.every((item) => !item.isOutstanding);

  /// The guide has nothing left to point at: the work is done *and* nothing is
  /// left in the walk, arrival included.
  ///
  /// Distinct from [isComplete] on purpose. Ticking the last action is not the
  /// end of a God checklist — it still owes its last line, "open your
  /// dashboard".
  bool get isFinished => isComplete && nextStep == null;

  /// The next thing to suggest — simply the first outstanding step.
  FirstRunStep? get nextStep {
    for (final item in items) {
      if (item.isOutstanding) return item.step;
    }
    return null;
  }

  /// The user reached the screen a look-at-it step is about. No-op for steps
  /// the data can vouch for — those must not be tickable by navigation.
  Future<void> markVisited(FirstRunStep step) async {
    if (step.isDataBacked) return;
    if (!_visited.add(step)) return;
    await _store?.setVisited(_visited);
    notifyListeners();
  }

  Future<void> dismiss() async {
    _dismissed = true;
    await _store?.setDismissed(true);
    notifyListeners();
  }

  /// Nothing is left to point at: the guide has done its job and stops offering
  /// itself on later launches. Called with steps still open it does nothing —
  /// the guide stays resumable, and they may well come back.
  ///
  /// It does **not** dismiss the panel. Vanishing on arrival reads as a bug;
  /// the farewell card is the guide taking its leave, and [dismiss] — the
  /// "Finish" button on that card — is what closes it.
  Future<void> markArrived() async {
    if (!isFinished) return;
    await _store?.markArrived();
    notifyListeners();
  }

  Future<void> reset() async {
    _visited.clear();
    _dismissed = false;
    _armed = true;
    await _store?.reset();
    notifyListeners();
  }
}
