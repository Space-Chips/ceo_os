import 'dart:convert';

import '../../core/app_events.dart';
import '../../core/services/user_scoped_prefs.dart';
import 'control_center_setup_models.dart';

class ControlCenterSetupStore {
  static const _keySlots = 'control_center.slot_items.v1';
  static const _keyWidgets = 'control_center.enabled_widgets.v1';
  static const _keyStep = 'control_center.reached_step.v1';
  static const _keyDailyTarget = 'onboarding.daily_target_minutes.v1';
  static const _keyTraps = 'onboarding.traps.v1';
  static const _keyName = 'onboarding.name.v1';
  static const _keyDeclaredHours = 'onboarding.declared_hours.v1';
  static const _keyPendingBlocks = 'onboarding.pending_blocks.v1';
  static const keyCompleted = 'control_center.setup_completed.v1';

  /// What a guest can have decided before there is an account.
  ///
  /// The guest walk is the base one: what it leaves behind is that onboarding is
  /// finished, where it stopped, and what the user answered on it: the name, the
  /// hours a day, the daily goal and the traps. The centre's apps and widgets are
  /// chosen after sign-up, on the God plan, and never travel with a guest. These
  /// keys are handed to the account at sign-up (or thrown away when the user
  /// signs into an existing one instead); the callers doing that must not carry
  /// their own copy of this list.
  static const List<String> scopedKeys = [
    keyCompleted,
    _keyStep,
    _keyDailyTarget,
    _keyTraps,
    _keyName,
    _keyDeclaredHours,
    _keyPendingBlocks,
  ];

  final UserScopedPrefs _prefs;

  const ControlCenterSetupStore._(this._prefs);

  static Future<ControlCenterSetupStore> create() async {
    return ControlCenterSetupStore._(await UserScopedPrefs.open());
  }

  /// The store, without waiting, for a page's first frame (L39). Null before
  /// the device's preferences are loaded.
  static ControlCenterSetupStore? peek() {
    final prefs = UserScopedPrefs.peek();
    return prefs == null ? null : ControlCenterSetupStore._(prefs);
  }

  Future<ControlCenterConfiguration> load() async => loadNow();

  /// [load], read from memory at once.
  ControlCenterConfiguration loadNow() {
    return ControlCenterConfiguration(
      slotItems: _prefs.getStringList(_keySlots) ?? const [],
      enabledWidgets: (_prefs.getStringList(_keyWidgets) ?? const []).toSet(),
      setupCompleted: _prefs.getBool(keyCompleted) ?? false,
      reachedStep: _stepFromName(_prefs.getString(_keyStep)),
    );
  }

  /// Stored by name, and read back by looking that name up.
  ///
  /// Never by index: the steps are an enum in flow order, so inserting one
  /// would silently re-point every configuration already on a device at the
  /// wrong screen. An unknown name simply answers null — the caller then falls
  /// back to the choices on record, which is what an older build did anyway.
  static SetupStep? _stepFromName(String? name) {
    if (name == null || name.isEmpty) return null;
    for (final step in SetupStep.values) {
      if (step.name == name) return step;
    }
    return null;
  }

  /// The one read of what onboarding decided. The home and the blocking screen
  /// both come here, so the keys are spelled out in this file alone.
  Future<OnboardingChoices> loadChoices() async {
    return OnboardingChoices(
      // Stored as text: UserScopedPrefs has no integer or number accessor. A
      // value that does not parse reads as never written.
      dailyTargetMinutes: int.tryParse(_prefs.getString(_keyDailyTarget) ?? ''),
      trapIds: _prefs.getStringList(_keyTraps) ?? const [],
      name: _prefs.getString(_keyName) ?? '',
      declaredHoursPerDay: double.tryParse(
        _prefs.getString(_keyDeclaredHours) ?? '',
      ),
      pendingBlocks: _readPendingBlocks(),
    );
  }

  /// Null when the access step has not been answered, which is also what a
  /// value that does not read back means: the step is asked again.
  List<PendingBlock>? _readPendingBlocks() {
    final raw = _prefs.getString(_keyPendingBlocks);
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      final blocks = <PendingBlock>[];
      for (final entry in decoded) {
        if (entry is! Map<String, dynamic>) continue;
        final block = PendingBlock.fromJson(entry);
        if (block != null) blocks.add(block);
      }
      return blocks;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveChoices(OnboardingChoices choices) async {
    final minutes = choices.dailyTargetMinutes;
    if (minutes == null) {
      await _prefs.remove(_keyDailyTarget);
    } else {
      await _prefs.setString(_keyDailyTarget, '$minutes');
    }
    await _prefs.setStringList(_keyTraps, choices.trapIds);
    if (choices.name.isEmpty) {
      await _prefs.remove(_keyName);
    } else {
      await _prefs.setString(_keyName, choices.name);
    }
    final hours = choices.declaredHoursPerDay;
    if (hours == null) {
      await _prefs.remove(_keyDeclaredHours);
    } else {
      await _prefs.setString(_keyDeclaredHours, '$hours');
    }
    final pending = choices.pendingBlocks;
    if (pending == null) {
      await _prefs.remove(_keyPendingBlocks);
    } else {
      await _prefs.setString(
        _keyPendingBlocks,
        jsonEncode([for (final block in pending) block.toJson()]),
      );
    }
  }

  Future<void> save(ControlCenterConfiguration configuration) async {
    await _prefs.setStringList(_keySlots, configuration.slotItems);
    await _prefs.setStringList(
      _keyWidgets,
      configuration.enabledWidgets.toList(growable: false),
    );
    await _prefs.setBool(keyCompleted, configuration.setupCompleted);
    final step = configuration.reachedStep;
    if (step != null) await _prefs.setString(_keyStep, step.name);
    reportCentreConfigurationChange();
  }

  Future<void> markSetupCompleted() => _prefs.setBool(keyCompleted, true);
}
