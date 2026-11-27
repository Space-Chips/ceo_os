import '../../core/access/access_tier.dart';
import '../control_center_setup/control_center_setup_models.dart';

/// The guided first run, grouped by app.
///
/// Grouping is what keeps the checklist honest at this length: thirteen loose
/// lines would be a wall, but "Habitudes 2/3" with its three lines open only
/// while it is the current group stays readable.
///
/// Declaration order is the order the panel shows the groups in, which is also
/// the order of the walk: the Screen time app, then Blackout, then the God
/// modules, then the arrival.
enum FirstRunGroup {
  screenTime,
  blackout,
  setup,
  habits,
  todo,
  schedule,
  finish,
}

/// The first real things a new user is walked through.
///
/// Order inside a group matters — you cannot hang a habit on a goal that does
/// not exist yet, and you cannot see the week grid before there is a habit in
/// it. The order across groups is [firstRunEntrySteps] then [firstRunGodSteps].
enum FirstRunStep {
  // ── Screen time: the entry, on every plan ──

  /// Reaching the Screen time app. Ticked by the route, see
  /// [firstRunStepForRoute].
  screenTimeUsage,
  blockApp,
  blockSite,

  /// The rank tile lives inside the Screen time app, so the guide points there
  /// rather than at a control it can offer on its own.
  openRank,

  // ── Blackout: closes the entry, on every plan ──

  /// Blackout: open it, then actually run one.
  ///
  /// Neither is gated on the Screen time app: Blackout is its own screen,
  /// reachable whatever the user enabled.
  openBlackout,

  /// The session is the last thing the entry asks for. It is what the server
  /// turns into Bronze, so the entry ends on a reward rather than on a tour.
  blackoutSession,

  // ── God modules: after the entry, on the God plan only ──

  /// Only when the user enabled nothing at all: send them back to the picker.
  addApp,

  habitGoal,
  habitCreate,
  habitGrid,

  taskCreate,
  taskMatrix,

  /// Creating an event *type* is premium, so it is deliberately not a step: a
  /// first-run checklist must never contain a line a free user cannot tick.
  eventCreate,

  /// The arrival: open the dashboard, now that it has something in it. It is
  /// the last line of the God checklist.
  dashboard,
}

/// Walked by every plan: the Screen time app, then one Blackout session to
/// finish.
const List<FirstRunStep> firstRunEntrySteps = [
  FirstRunStep.screenTimeUsage,
  FirstRunStep.blockApp,
  FirstRunStep.blockSite,
  FirstRunStep.openRank,
  FirstRunStep.openBlackout,
  FirstRunStep.blackoutSession,
];

/// What God adds after the entry, in walk order. The arrival comes last.
const List<FirstRunStep> firstRunGodSteps = [
  FirstRunStep.habitGoal,
  FirstRunStep.habitCreate,
  FirstRunStep.habitGrid,
  FirstRunStep.taskCreate,
  FirstRunStep.taskMatrix,
  FirstRunStep.eventCreate,
  FirstRunStep.dashboard,
];

extension FirstRunStepMeta on FirstRunStep {
  FirstRunGroup get group => switch (this) {
    FirstRunStep.screenTimeUsage ||
    FirstRunStep.blockApp ||
    FirstRunStep.blockSite ||
    FirstRunStep.openRank => FirstRunGroup.screenTime,
    FirstRunStep.openBlackout ||
    FirstRunStep.blackoutSession => FirstRunGroup.blackout,
    FirstRunStep.addApp => FirstRunGroup.setup,
    FirstRunStep.habitGoal ||
    FirstRunStep.habitCreate ||
    FirstRunStep.habitGrid => FirstRunGroup.habits,
    FirstRunStep.taskCreate || FirstRunStep.taskMatrix => FirstRunGroup.todo,
    FirstRunStep.eventCreate => FirstRunGroup.schedule,
    FirstRunStep.dashboard => FirstRunGroup.finish,
  };

  /// The module whose app the step lives in, when that app has to be on the
  /// home for the step to be worth proposing.
  ///
  /// Screen time is the exception to "God only": on the base plans that app is
  /// the home itself, so its steps are offered there without any module. The
  /// controller works that out from the plan.
  MainModule? get requiredModule => switch (this) {
    FirstRunStep.screenTimeUsage ||
    FirstRunStep.blockApp ||
    FirstRunStep.blockSite ||
    FirstRunStep.openRank => MainModule.screenTime,
    FirstRunStep.habitGoal ||
    FirstRunStep.habitCreate ||
    FirstRunStep.habitGrid => MainModule.habits,
    FirstRunStep.taskCreate || FirstRunStep.taskMatrix => MainModule.todo,
    FirstRunStep.eventCreate => MainModule.schedule,
    FirstRunStep.addApp ||
    FirstRunStep.openBlackout ||
    FirstRunStep.blackoutSession ||
    FirstRunStep.dashboard => null,
  };

  /// Whether the user's data can vouch for this step.
  ///
  /// The rest are "go and look at it" steps: nothing is created, so they are
  /// marked when the user actually reaches the screen — never guessed.
  bool get isDataBacked => switch (this) {
    FirstRunStep.habitGoal ||
    FirstRunStep.habitCreate ||
    FirstRunStep.taskCreate ||
    FirstRunStep.eventCreate ||
    FirstRunStep.blockApp ||
    FirstRunStep.blockSite ||
    FirstRunStep.blackoutSession => true,
    _ => false,
  };
}

/// The step a route ticks for a look-at-it step, on the plan the user is on.
///
/// Read from the route rather than wired into each screen: one place to keep
/// correct, and no feature has to know the guide exists. On the base plans the
/// home *is* the Screen time app, so reaching home ticks the first step.
FirstRunStep? firstRunStepForRoute(String? path, {required AccessTier tier}) =>
    switch (path) {
      '/home' when tier != AccessTier.god => FirstRunStep.screenTimeUsage,
      '/screen-time-manager' => FirstRunStep.screenTimeUsage,
      '/habits' => FirstRunStep.habitGrid,
      '/ceo-mode' => FirstRunStep.openBlackout,
      '/rank' => FirstRunStep.openRank,
      '/dashboard' => FirstRunStep.dashboard,
      _ => null,
    };

/// The modules a saved control-center configuration has on screen.
///
/// The configuration stores slot **item ids**, so this maps them back rather
/// than letting every caller re-derive the id format.
Set<MainModule> enabledModulesFromSlotIds(Iterable<String> slotItemIds) {
  final ids = slotItemIds.toSet();
  return {
    for (final module in MainModule.values)
      if (ids.contains(ControlCenterModuleItem(module).id)) module,
  };
}

/// What the user's data says about each step. Kept as an interface so the
/// controller can be unit-tested without providers, a database, or a device.
abstract class FirstRunProbe {
  bool get hasGoal;
  bool get hasHabit;
  bool get hasTask;
  bool get hasEvent;
  bool get hasBlockedApp;
  bool get hasBlockedSite;
  bool get hasBlackoutSession;
}

/// A plain snapshot of a probe — handy for tests and for passing a frozen
/// reading around.
class FirstRunSnapshot implements FirstRunProbe {
  @override
  final bool hasGoal;
  @override
  final bool hasHabit;
  @override
  final bool hasTask;
  @override
  final bool hasEvent;
  @override
  final bool hasBlockedApp;
  @override
  final bool hasBlockedSite;
  @override
  final bool hasBlackoutSession;

  const FirstRunSnapshot({
    this.hasGoal = false,
    this.hasHabit = false,
    this.hasTask = false,
    this.hasEvent = false,
    this.hasBlockedApp = false,
    this.hasBlockedSite = false,
    this.hasBlackoutSession = false,
  });
}

/// One line of the checklist.
class FirstRunItem {
  final FirstRunStep step;

  /// True when the user's data (or, for look-at-it steps, their having been
  /// there) satisfies this step.
  final bool done;

  const FirstRunItem({required this.step, required this.done});

  /// There is no third state. A step is either done or still to do — a guide
  /// whose lines can be dismissed teaches the app to nobody, and every step
  /// here is something the user needs in order to use what they chose.
  bool get isOutstanding => !done;
}

/// A group of steps, as the checklist shows it.
class FirstRunGroupState {
  final FirstRunGroup group;
  final List<FirstRunItem> items;

  const FirstRunGroupState({required this.group, required this.items});

  int get doneCount => items.where((item) => item.done).length;
  int get total => items.length;
  bool get isComplete => items.every((item) => !item.isOutstanding);
}
