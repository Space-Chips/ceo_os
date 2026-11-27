import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../components/narrator_language_toggle.dart';
import '../../core/access/access_tier.dart';
import '../../core/access/entitlement_controller.dart';
import '../../core/app_events.dart';
import '../../core/providers/habit_provider.dart';
import '../../core/providers/task_provider.dart';
import '../../core/repositories/feature_repository.dart';
import '../../core/repositories/win_streak_repository.dart';
import '../control_center_setup/control_center_setup_models.dart';
import '../control_center_setup/control_center_setup_store.dart';
import '../control_center_setup/god_setup.dart';
import 'first_run_controller.dart';
import 'first_run_models.dart';
import 'first_run_probe.dart';
import 'widgets/first_run_beacon.dart';
import 'widgets/first_run_overlay.dart';

/// Hosts the first-run checklist inside the app shell.
///
/// It owns the controller and re-reads the user's data; it does **not** open
/// anything. The guide points (via `FirstRunBeacon`, which blinks the real
/// control) and the user does the work in the real screens. That is what makes
/// it a guide rather than a macro — and it is why none of the create-sheets are
/// wired here any more.
class FirstRunPage extends StatefulWidget {
  const FirstRunPage({super.key});

  @override
  State<FirstRunPage> createState() => _FirstRunPageState();
}

class _FirstRunPageState extends State<FirstRunPage> {
  final FirstRunController _controller = FirstRunController();
  final FeatureRepository _featureRepository = FeatureRepository();
  final WinStreakRepository _winStreakRepository = WinStreakRepository();

  late final EntitlementController _access;
  HabitProvider? _habits;
  TaskProvider? _tasks;
  bool _listening = false;
  bool _booting = false;
  bool _ready = false;

  /// Facts that live behind repositories rather than providers: read on boot
  /// and whenever the guide refreshes, never guessed.
  bool _hasGoal = false;
  bool _hasBlockedApp = false;
  bool _hasBlockedSite = false;
  bool _hasBlackoutSession = false;

  Set<MainModule> _modules = const {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final habits = context.read<HabitProvider>();
    final tasks = context.read<TaskProvider>();
    if (!identical(habits, _habits)) {
      _habits?.removeListener(_refresh);
      _habits = habits..addListener(_refresh);
    }
    if (!identical(tasks, _tasks)) {
      _tasks?.removeListener(_refresh);
      _tasks = tasks..addListener(_refresh);
    }
    // Listening starts here, not in initState: the probe needs both providers,
    // and relying on an async gap to have run didChangeDependencies first is
    // the kind of ordering luck that breaks later.
    if (!_listening) {
      _listening = true;
      _access = context.read<EntitlementController>()
        ..addListener(_onAccessChanged);
      firstRunVisited.addListener(_onScreenReported);
      firstRunDataChanged.addListener(_refresh);
      onboardingReset.addListener(_replay);
      // Navigation has to be *listened* to, not read at build time: this page
      // only rebuilds when the controller changes, so reading the location in
      // build meant a route step could only tick if something else had already
      // ticked. Every look-at-it step was silently dead.
      _routes = GoRouter.of(context).routeInformationProvider
        ..addListener(_onRouteChanged);
      _maybeBoot();
    }
  }

  GoRouteInformationProvider? _routes;

  /// The guide waits for the plan. Until it is resolved the plan is only the
  /// free default, and a God would be walked through the base checklist first.
  void _maybeBoot() {
    if (_booting || !_access.isResolved) return;
    _booting = true;
    unawaited(_boot());
  }

  void _onAccessChanged() {
    if (_ready) {
      _onRouteChanged();
      _settleGodCentreIfOwed();
    } else {
      _maybeBoot();
    }
  }

  /// God's centre, settled once per session, the first time the plan is God.
  ///
  /// A centre already on record is only checked: Screen time is put back if an
  /// older build left it off. One never built is handed to the God setup, which
  /// opens on the module choice. A setup walked out of is offered again on the
  /// next launch, not in a loop now.
  bool _godCentreSettled = false;

  void _settleGodCentreIfOwed() {
    if (_godCentreSettled || !_ready || _access.tier != AccessTier.god) return;
    _godCentreSettled = true;
    unawaited(_runGodCentre());
  }

  Future<void> _runGodCentre() async {
    final chosen = await GodSetup.isChosen();
    if (!mounted) return;
    if (chosen) {
      await GodSetup.keepScreenTimeOnCentre();
    } else {
      await GoRouter.of(context).push('/control-center-setup?edit=true');
    }
    if (!mounted) return;
    _modules = await _loadEnabledModules();
    _refresh();
  }

  /// The user reached a screen a look-at-it step is about.
  void _onRouteChanged() {
    // Before the controller is initialized there is nowhere to record it — and
    // initialize() would wipe it anyway. `_boot` replays the current route.
    if (!_ready) return;
    // Arriving anywhere is a moment the data may have moved — the user is
    // coming back from having done something.
    _refresh();
    final step = firstRunStepForRoute(
      _routes?.value.uri.path,
      tier: _access.tier,
    );
    if (step == null) return;
    // Settled after the visit is recorded, not before: reaching the last
    // look-at-it screen can itself be what finishes the guide.
    unawaited(_controller.markVisited(step).then((_) => _settleIfFinished()));
  }

  /// The user asked to walk the guide again from the profile.
  ///
  /// Goes through the live controller rather than the stored keys: this page
  /// holds the only instance, and clearing prefs underneath it would leave the
  /// panel showing the finished checklist until the next cold start.
  void _replay() {
    if (!_ready) return;
    unawaited(_controller.reset().then((_) => _refresh()));
  }

  /// The guide stops offering itself once there is nothing left to point at.
  ///
  /// Asked after every change rather than on arriving at the dashboard: the
  /// last mission — running a Blackout session — happens *after* that screen,
  /// and often minutes later. Keyed to the route, the guide came back on every
  /// launch for anyone who finished in that order.
  ///
  /// The Bronze pack is *not* awarded here. It belongs to the first completed
  /// Blackout session, granted server-side and read by `RankUnlockGate` — the
  /// guide celebrates nothing it hasn't been told actually happened.
  void _settleIfFinished() {
    if (_ready && _controller.isFinished) {
      unawaited(_controller.markArrived());
    }
  }

  /// A screen reported that the user reached somewhere the router can't see.
  void _onScreenReported() {
    final step = firstRunVisited.value;
    if (step != null && _ready) {
      unawaited(_controller.markVisited(step).then((_) => _settleIfFinished()));
    }
  }

  @override
  void dispose() {
    if (_listening) {
      _access.removeListener(_onAccessChanged);
      _routes?.removeListener(_onRouteChanged);
      firstRunDataChanged.removeListener(_refresh);
      onboardingReset.removeListener(_replay);
      firstRunVisited.removeListener(_onScreenReported);
    }
    _habits?.removeListener(_refresh);
    _tasks?.removeListener(_refresh);
    _controller.dispose();
    super.dispose();
  }

  FirstRunProbe get _probe => ProviderFirstRunProbe(
    habits: _habits!,
    tasks: _tasks!,
    goalKnownPresent: _hasGoal,
    blockedAppKnownPresent: _hasBlockedApp,
    blockedSiteKnownPresent: _hasBlockedSite,
    blackoutSessionKnownPresent: _hasBlackoutSession,
  );

  Future<void> _boot() async {
    _modules = await _loadEnabledModules();
    await _reloadRepositoryFacts();
    await _controller.initialize(
      tier: _access.tier,
      enabledModules: _modules,
      probe: _probe,
    );
    if (!mounted) return;
    setState(() => _ready = true);
    _onRouteChanged(); // the screen the user is already on counts too
    _settleGodCentreIfOwed();
  }

  Future<Set<MainModule>> _loadEnabledModules() async {
    try {
      final store = await ControlCenterSetupStore.create();
      final configuration = await store.load();
      return enabledModulesFromSlotIds(configuration.slotItems);
    } catch (_) {
      return const {};
    }
  }

  /// Each read is guarded on its own: one failing call must not wipe the four
  /// others. Failing leaves the step outstanding — asking again is recoverable,
  /// ticking wrongly is not.
  Future<void> _reloadRepositoryFacts() async {
    _hasGoal = await _isNotEmpty(() => _featureRepository.getObjectives());
    _hasBlockedApp = await _isNotEmpty(
      () => _featureRepository.getBlockedApps(),
    );
    _hasBlockedSite = await _isNotEmpty(
      () => _featureRepository.getBlockedWebsites(),
    );
    try {
      _hasBlackoutSession =
          await _winStreakRepository.completedSessionCount() > 0;
    } catch (_) {
      _hasBlackoutSession = false;
    }
  }

  Future<bool> _isNotEmpty(Future<List<Object?>> Function() read) async {
    try {
      return (await read()).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Re-reads the data whenever a provider changes, so a habit or task created
  /// anywhere in the app ticks its line off. The plan rides along, so a change
  /// of plan is seen at the same time.
  void _refresh() {
    if (!mounted) return;
    unawaited(
      _reloadRepositoryFacts().then((_) {
        if (mounted) {
          _push();
          _settleIfFinished();
        }
      }),
    );
    _push();
    _settleIfFinished();
  }

  void _push() => _controller.update(
    tier: _access.tier,
    enabledModules: _modules,
    probe: _probe,
  );

  // watch, not read: the overlay now carries the language toggle, so a switch
  // has to rebuild the host that feeds it `isFr` — otherwise the toggle would
  // change the stored language and nothing on screen.
  bool get _isFr => NarratorLanguageToggle.watch(context);

  @override
  Widget build(BuildContext context) {
    if (!_ready) return const SizedBox.shrink();
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) =>
          FirstRunOverlay(controller: _controller, isFr: _isFr),
    );
  }
}
