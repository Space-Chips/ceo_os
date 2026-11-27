import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../repositories/feature_repository.dart';
import '../repositories/habit_repository.dart';
import '../repositories/insights_repository.dart';
import '../repositories/task_repository.dart';
import '../repositories/user_repository.dart';
import '../repositories/win_streak_repository.dart';
import '../../features/insights/data/blackout_history_repository.dart';
import '../../features/screen_time_manager/screen_time_hub_source.dart';
import 'offline_cache.dart';

/// The device copy of an account that was just created (L39).
///
/// A new account holds nothing, and that is known the moment it exists: its
/// lists are written empty on the device, so its screens open on "nothing yet"
/// at once instead of waiting for the server to say so. Each store names what
/// it keeps; nothing the device already holds is overwritten.
abstract final class NewAccountCopy {
  /// How recent the account must be to count as new: a session opened this
  /// long after the account was created is a returning user's.
  static const Duration window = Duration(minutes: 15);

  static String _flagKey(String uid) => 'account_created_here_v1::$uid';

  /// Remembers that [uid] was created from this device: by the sign-up form, or
  /// by a first sign-in with Apple or Google. Only such an account is treated
  /// as new; one made elsewhere (on the website, say) may already own a plan.
  static Future<void> markCreatedHere(String uid) async {
    try {
      final prefs = OfflineCache.memory ?? await SharedPreferences.getInstance();
      await prefs.setString(
        _flagKey(uid),
        DateTime.now().toUtc().toIso8601String(),
      );
    } catch (_) {}
  }

  /// A first sign-in with Apple or Google creates the account on the spot: it
  /// is minutes old at most when the session opens.
  static bool justCreated(User user, {DateTime? now}) {
    // An e-mail account is marked by the sign-up form itself: one opened here
    // from a confirmation link was made on another screen, the website maybe.
    final provider = user.appMetadata['provider'];
    if (provider == null || provider == 'email') return false;
    final age = _age(user, now);
    return age != null && age.abs() < const Duration(minutes: 2);
  }

  /// Created from this device, moments ago.
  static bool isNew(User user, {DateTime? now}) {
    if (OfflineCache.memory?.getString(_flagKey(user.id)) == null) return false;
    final age = _age(user, now);
    // Either way round: the phone's clock may run behind the server's.
    return age != null && age.abs() < window;
  }

  static Duration? _age(User user, DateTime? now) {
    final created = DateTime.tryParse(user.createdAt);
    if (created == null) return null;
    return (now ?? DateTime.now()).toUtc().difference(created.toUtc());
  }

  static Future<void> seed(String uid) async {
    await OfflineCache.seedNewAccount(
      uid,
      lists: const [
        ...TaskRepository.deviceCopyKeys,
        ...FeatureRepository.deviceCopyKeys,
        ...WinStreakRepository.deviceCopyKeys,
        ...UserRepository.deviceCopyKeys,
        ...BlackoutHistoryRepository.deviceCopyKeys,
      ],
      records: {
        ...InsightsRepository.deviceCopyRecords,
        ...WinStreakRepository.deviceCopyRecords,
        ...BlackoutHistoryRepository.deviceCopyRecords,
      },
    );
    await HabitRepository.seedNewAccount(uid);
    await ScreenTimeHubLastKnown.seedNewAccount(uid);
  }
}
