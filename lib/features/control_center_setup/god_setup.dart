import '../../core/repositories/feature_repository.dart';
import 'control_center_setup_models.dart';
import 'control_center_setup_store.dart';

/// What God's first activation needs to know about a control centre that may
/// already exist. Both questions are answered from what the account keeps.
abstract final class GodSetup {
  /// Whether the centre has been built already, here or on another device.
  ///
  /// A real app on the centre means the user chose it, so the God setup does
  /// not come back. The local record is read first; the account's mirror of the
  /// same choice answers for a reinstall or a second phone.
  ///
  /// An unreadable account answers "chosen": asking someone who has a centre to
  /// build it again because of a network blip is the worse mistake. The
  /// question is asked again on the next launch.
  static Future<bool> isChosen() async {
    try {
      final store = await ControlCenterSetupStore.create();
      final config = await store.load();
      if (config.slotItems.any((id) => id.trim().isNotEmpty)) return true;
    } catch (_) {
      // Unreadable on this device: the account still gets its say below.
    }
    try {
      final settings = await FeatureRepository().getAppSettings();
      return (settings?.activeApps ?? const <String>[]).isNotEmpty;
    } catch (_) {
      return true;
    }
  }

  /// Puts Screen time back at the head of a God centre that was built without
  /// it (D12). Older centres have no Screen time, and the rule is that it is
  /// always there, so this runs on each God launch and does nothing when it is
  /// already placed.
  ///
  /// A centre chosen only on another device has nothing on this device to
  /// repair: its mirror on the account already carries Screen time.
  static Future<void> keepScreenTimeOnCentre() async {
    final store = await ControlCenterSetupStore.create();
    final config = await store.load();

    final placed = [
      for (final id in config.slotItems)
        if (id.trim().isNotEmpty) id.trim(),
    ];
    if (placed.isEmpty) return;

    final alwaysOn = ControlCenterModuleItem(
      ControlCenterCatalog.alwaysOnModule,
    ).id;
    if (placed.contains(alwaysOn)) return;

    // Four slots at most. Screen time takes the first, so whatever falls off
    // the end is the last item on the centre, never the one that stays.
    final kept = [alwaysOn, ...placed].take(4).toList(growable: false);
    await store.save(
      ControlCenterConfiguration(
        slotItems: kept,
        enabledWidgets: config.enabledWidgets,
        setupCompleted: config.setupCompleted,
        reachedStep: config.reachedStep,
      ),
    );

    final homeApps = [
      for (final id in kept)
        if (ControlCenterCatalog.moduleIdToHomeApp[id] != null)
          ControlCenterCatalog.moduleIdToHomeApp[id]!,
    ];
    try {
      await FeatureRepository().saveActiveApps(homeApps);
    } catch (_) {
      // The local record is what this device answers from; the account's
      // mirror catches up on the next save.
    }
  }
}
