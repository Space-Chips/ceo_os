import '../app_events.dart';
import '../models/settings_models.dart';
import '../repositories/feature_repository.dart';
import 'classic_blocking_coordinator.dart';
import 'classic_blocking_local_store.dart';

/// Creates blocked apps, and pushes the blocks in force to the native side.
///
/// The blocking editor and the onboarding both create apps through here, so a
/// blocked app is never made two ways: one row, one binding on this device, and
/// the daily limit it was given.
class BlockedAppsService {
  BlockedAppsService({
    FeatureRepository? repo,
    ClassicBlockingLocalStore? localStore,
    ClassicBlockingCoordinator? coordinator,
  }) : _repo = repo ?? FeatureRepository(),
       _localStore = localStore ?? ClassicBlockingLocalStore(),
       _coordinator = coordinator ?? ClassicBlockingCoordinator();

  final FeatureRepository _repo;
  final ClassicBlockingLocalStore _localStore;
  final ClassicBlockingCoordinator _coordinator;

  /// One blocked app.
  ///
  /// [nativeIdentifier] is what the native side reads on Android (a package or a
  /// category selector) and the bundle id on iOS; [nativePayload] is the iOS
  /// selection token. A [dailyLimitMinutes] makes it an allowance for the day
  /// rather than a full block. Returns null when the repository declines the name.
  Future<BlockedApp?> create({
    required String name,
    String? nativeIdentifier,
    String? nativePayload,
    int? dailyLimitMinutes,
  }) async {
    final record = await _repo.createBlockedAppRecord(name);
    if (record == null) return null;
    await _localStore.saveAppBinding(
      rowId: record.id,
      nativeIdentifier: nativeIdentifier,
      nativePayload: nativePayload,
    );
    if (dailyLimitMinutes != null) {
      await _repo.setBlockedAppTime(record.id, dailyLimitMinutes);
    }
    // The first-run checklist waits on blocked apps, and it reads them through
    // the repository rather than a provider: tell it something changed.
    reportAppDataChange();
    return record;
  }

  /// Brings the native shield in line with what the repositories hold, the same
  /// figures the Screen Time hub syncs. The adult filter is read from the sites
  /// list here, as the hub reads it, so a sync never switches it off.
  Future<void> syncNative() async {
    final apps = await _repo.getBlockedApps();
    final websites = await _repo.getBlockedWebsites();
    final restPeriods = await _repo.getRestPeriods();
    final adultShieldEnabled = websites.any(
      (site) =>
          (site.urlDomain ?? '').trim() ==
          FeatureRepository.adultContentShieldMarker,
    );
    await _coordinator.syncNativeState(
      apps: apps,
      websites: websites,
      restPeriods: restPeriods,
      adultShieldEnabled: adultShieldEnabled,
    );
  }
}
