import 'dart:io';

import '../../core/repositories/feature_repository.dart';
import '../../core/services/blocked_apps_service.dart';
import '../../core/utils/app_logger.dart';
import 'control_center_setup_models.dart';
import 'control_center_setup_store.dart';

/// Turns the blocks the onboarding settled on into real blocked apps, once the
/// account exists (D16). Each one gets the daily allowance of [kTrapDailyLimitMinutes].
///
/// Called from the home, so it must never hold the home up, and it never throws:
/// a failure is logged and the home opens as it would have. It is idempotent. An
/// account that already has blocked apps keeps them and only drops the wait, so a
/// run that was cut short can be repeated without making duplicates.
abstract final class OnboardingBlocks {
  static Future<void> claim() async {
    try {
      final store = await ControlCenterSetupStore.create();
      final choices = await store.loadChoices();
      final pending = choices.pendingBlocks;
      // Null: the access step was never answered. Empty: it was answered with
      // nothing to block. Neither has anything to claim.
      if (pending == null || pending.isEmpty) return;

      final repo = FeatureRepository();
      final existing = await repo.getBlockedApps();
      if (existing.isEmpty) {
        final service = BlockedAppsService(repo: repo);
        final platform = Platform.isIOS
            ? BlockPlatform.ios
            : BlockPlatform.android;
        var created = 0;
        for (final block in pending) {
          // A block picked on the other platform means nothing on this device.
          if (block.platform != platform) continue;
          try {
            final record = await service.create(
              name: block.name,
              nativeIdentifier: block.nativeIdentifier,
              nativePayload: block.nativePayload,
              dailyLimitMinutes: kTrapDailyLimitMinutes,
            );
            if (record != null) created++;
          } catch (error) {
            AppLogger.error('Could not block ${block.name} from onboarding.', error);
          }
        }
        if (created > 0) await service.syncNative();
      }

      await store.saveChoices(choices.copyWith(clearPendingBlocks: true));
    } catch (error) {
      AppLogger.error('Could not apply the onboarding blocks.', error);
    }
  }
}
