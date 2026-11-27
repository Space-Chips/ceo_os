import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/repositories/user_repository.dart';
import 'control_center_setup_models.dart';
import 'control_center_setup_store.dart';

class ControlCenterSetupViewModel extends ChangeNotifier {
  ControlCenterSetupStore? _store;

  ControlCenterSetupState _state = ControlCenterSetupState.initial();
  ControlCenterPath _path = ControlCenterPath.base;
  bool _initialized = false;
  bool _isPersisting = false;

  ControlCenterSetupViewModel({ControlCenterSetupStore? store})
    : _store = store;

  ControlCenterSetupState get uiState => _state;
  ControlCenterPath get path => _path;
  bool get isInitialized => _initialized;
  bool get isPersisting => _isPersisting;

  /// Whether the control at the top of the screen has somewhere to go.
  bool get canGoBack => _previousStep(_state.currentStep) != _state.currentStep;

  /// The steps of the walk in force, for the choices on record. The progress
  /// rule and the step order both read it.
  List<SetupStep> get walk => _path.stepsFor(_state.choices);

  /// Where the God walk opens. It is the walk's first step, so nothing is
  /// resumed on it: the choices on record are loaded and the module choice
  /// comes first.
  static const SetupStep resumeStep = SetupStep.modulePicker;

  /// Where an interrupted base walk picks up.
  ///
  /// Only a step of the base walk counts, and only once the intro's hours are on
  /// record: every step after the intro is built on them, the goal step above
  /// all, which would otherwise quote a goal worked out from zero hours. Without
  /// them the walk starts again at the opening conversation. Anything else, a
  /// step from an older flow or nothing on record, does the same. A step the
  /// choices no longer lead to (the access step without a trap) does too.
  static SetupStep resumeStepFor(
    ControlCenterConfiguration config,
    OnboardingChoices choices,
  ) {
    final reached = config.reachedStep;
    if (choices.declaredHoursPerDay != null &&
        reached != null &&
        ControlCenterPath.base.stepsFor(choices).contains(reached)) {
      return reached;
    }
    return ControlCenterPath.base.firstStep;
  }

  /// Reads what is on the device and opens the walk.
  ///
  /// [god] opens the God walk on the choices already on record. Screen time is
  /// placed first if it is not there yet (D12). Nothing is written until the
  /// user changes something, so a God walk left unfinished stays unfinished.
  Future<void> initialize({bool force = false, bool god = false}) async {
    if (_initialized && !force) return;
    _store ??= await ControlCenterSetupStore.create();
    final config = await _store!.load();
    final choices = await _store!.loadChoices();

    _path = god ? ControlCenterPath.god : ControlCenterPath.base;
    final startStep = god ? resumeStep : resumeStepFor(config, choices);

    var state = config.toState(startStep: startStep).copyWith(
      currentStep: startStep,
      hasCompletedSetup: config.setupCompleted,
      choices: choices,
    );
    if (god) state = _withAlwaysOn(state);

    _state = state;
    _initialized = true;
    notifyListeners();
  }

  /// Screen time first in the centre, whatever the choices on record say.
  ControlCenterSetupState _withAlwaysOn(ControlCenterSetupState state) {
    final always = ControlCenterModuleItem(ControlCenterCatalog.alwaysOnModule);
    if (state.containsItemId(always.id)) return state;
    return state.copyWith(selectedModules: [always, ...state.selectedModules]);
  }

  /// Writes the choices made so far, and where the user is, after every change.
  ///
  /// Best effort: a failed write must never block the flow the user is in.
  Future<void> _persistProgress() async {
    if (!_initialized) return;
    try {
      final store = _store ??= await ControlCenterSetupStore.create();
      await store.save(ControlCenterConfiguration.fromState(_state));
      await store.saveChoices(_state.choices);
    } catch (_) {
      // Losing a checkpoint costs a re-pick; surfacing it costs the flow.
    }
  }

  /// The first name, as typed in the intro. Kept with the other answers, so an
  /// interrupted walk can say it again.
  void setName(String name) {
    if (!_initialized) return;
    _state = _state.copyWith(
      choices: _state.choices.copyWith(name: name.trim()),
    );
    notifyListeners();
    unawaited(_persistProgress());
  }

  /// The hours a day the user declared. Read by the goal step and the intro's
  /// arithmetic, and kept so an interrupted walk can resume past the intro.
  void setDeclaredHours(double hoursPerDay) {
    if (!_initialized) return;
    _state = _state.copyWith(
      choices: _state.choices.copyWith(declaredHoursPerDay: hoursPerDay),
    );
    notifyListeners();
    unawaited(_persistProgress());
  }

  /// The daily target: the declared time less what the user wants back, never
  /// below zero.
  void chooseDailyTarget(int reductionMinutes) {
    if (!_initialized) return;
    final declaredMinutes =
        ((_state.choices.declaredHoursPerDay ?? 0) * 60).round();
    final target = declaredMinutes - reductionMinutes;
    _state = _state.copyWith(
      choices: _state.choices.copyWith(
        dailyTargetMinutes: target < 0 ? 0 : target,
      ),
    );
    notifyListeners();
    unawaited(_persistProgress());
  }

  /// Picks an app as a trap, or takes it back off.
  ///
  /// Any change makes the access answer stale: the apps to block are no longer
  /// the ones on record, so the access step asks again.
  void toggleTrap(String trapId) {
    if (!_initialized) return;
    final current = _state.choices.trapIds;
    final next = current.contains(trapId)
        ? current.where((id) => id != trapId).toList(growable: false)
        : [...current, trapId];
    _state = _state.copyWith(
      choices: _state.choices.copyWith(
        trapIds: next,
        clearPendingBlocks: true,
      ),
    );
    notifyListeners();
    unawaited(_persistProgress());
  }

  /// What the access step settled on: the apps to block once the account exists,
  /// or an empty list when nothing was blocked.
  void setPendingBlocks(List<PendingBlock> blocks) {
    if (!_initialized) return;
    _state = _state.copyWith(
      choices: _state.choices.copyWith(pendingBlocks: blocks),
    );
    notifyListeners();
    unawaited(_persistProgress());
  }

  void addModule(MainModule module) {
    if (!_initialized) return;
    final item = ControlCenterModuleItem(module);
    if (_state.containsItemId(item.id)) return;
    if (_state.remainingSlots <= 0) return;

    final nextModules = [..._state.selectedModules, item];
    _state = _state.copyWith(selectedModules: nextModules);
    notifyListeners();
    unawaited(_persistProgress());
  }

  void removeItem(String itemId) {
    if (!_initialized) return;
    // Screen time is not taken off the God centre (D12). The slot does not
    // offer the control either; this is the rule the control relies on.
    if (ControlCenterCatalog.alwaysOnItemIds.contains(itemId)) return;
    final nextModules = _state.selectedModules
        .where((item) => item.id != itemId)
        .toList(growable: false);
    final nextShortcuts = _state.selectedShortcuts
        .where((item) => item.id != itemId)
        .toList(growable: false);
    if (nextModules.length == _state.selectedModules.length &&
        nextShortcuts.length == _state.selectedShortcuts.length) {
      return;
    }
    _state = _state.copyWith(
      selectedModules: nextModules,
      selectedShortcuts: nextShortcuts,
    );
    notifyListeners();
    unawaited(_persistProgress());
  }

  void goBack() {
    if (!_initialized) return;
    final step = _state.currentStep;
    final previous = _previousStep(step);
    if (previous == step) return;
    _state = _state.copyWith(currentStep: previous);
    notifyListeners();
    // Checkpointed like every other move: going back is a decision too, and
    // resuming a step ahead of the one the user chose to return to would undo
    // it behind their back.
    unawaited(_persistProgress());
  }

  void goNext() {
    if (!_initialized) return;
    final step = _state.currentStep;
    final next = _nextStep(step);
    _state = _state.copyWith(currentStep: next);
    notifyListeners();
    // Also checkpointed on step changes, not only on choices: a user who picks
    // nothing on a screen and moves on has still made progress worth keeping.
    unawaited(_persistProgress());
  }

  Future<void> completeSetup() async {
    if (!_initialized) return;
    if (_isPersisting) return;
    _isPersisting = true;
    notifyListeners();
    try {
      _state = _state.copyWith(hasCompletedSetup: true);
      final config = ControlCenterConfiguration.fromState(_state);
      await _store!.save(config);
      await _store!.saveChoices(_state.choices);
      // Also persist the flag server-side so a returning user reinstalling on
      // a new device is not routed through setup again. Failure here must not
      // block local completion.
      try {
        await UserRepository().markSetupCompletedRemote();
      } catch (_) {
        // Best effort — local completion already succeeded above.
      }
    } finally {
      _isPersisting = false;
      notifyListeners();
    }
  }

  /// The step after [step] on the walk in force. The last step stays where it
  /// is: the screen that ends a walk finishes it, it does not lead anywhere.
  ///
  /// Read off [ControlCenterPathSteps.steps] rather than kept as a second
  /// ordering here, so a step added to a walk is reachable without touching
  /// the transitions.
  SetupStep _nextStep(SetupStep step) {
    final steps = walk;
    final index = steps.indexOf(step);
    if (index < 0 || index == steps.length - 1) return step;
    return steps[index + 1];
  }

  /// The step before [step] on the walk in force, or [step] itself where there
  /// is nothing to go back to.
  ///
  /// The opening conversation is not a place to go back to: it has already been
  /// said, and replaying it would be the app talking over the user's own
  /// decision to move on. So the step right after it stays put too.
  SetupStep _previousStep(SetupStep step) {
    final steps = walk;
    final index = steps.indexOf(step);
    if (index <= 0) return step;
    final previous = steps[index - 1];
    return previous == SetupStep.intro ? step : previous;
  }
}
