import '../../models/user_models.dart';
import '../../utils/app_logger.dart';
import '../notification_catalog.dart';
import '../notification_scheduler.dart';

/// Streak protection.
///
/// A streak day is validated by completing one Blackout session (see
/// `WinStreakRepository.getOrRepair`). So the reminder is due whenever there is
/// a streak to lose and today has not been validated yet.
///
/// Rank promotions and demotions are deliberately absent. Rank is recomputed
/// server-side by `refresh_user_gamification`, which only ever runs because the
/// client called it — the change is therefore always discovered while the user
/// is already in the app, where the UI shows it. A local notification would
/// duplicate what is on screen. Making those useful requires a server push, and
/// that belongs with `rank.overtaken` in the push milestone.
class ProgressionNotificationSource {
  ProgressionNotificationSource({
    required Future<WinStreak?> Function() winStreak,
    required NotifTranslator translator,
  }) : _winStreak = winStreak,
       _t = translator;

  static const String sourceId = 'progression';

  /// Late enough to mean "the day is nearly gone", early enough to still allow
  /// a session before quiet hours.
  static const int atRiskHour = 20;

  final Future<WinStreak?> Function() _winStreak;
  final NotifTranslator _t;

  Future<List<NotifRequest>> call(DateTime now, DateTime horizon) async {
    final WinStreak? streak;
    try {
      streak = await _winStreak();
    } catch (e) {
      AppLogger.error('progression notifications: win streak', e);
      return const [];
    }

    if (streak == null) return const [];
    // Nothing at stake yet — a first session is a different, gentler ask than
    // "don't break a run", and this notification should not pretend otherwise.
    if (streak.currentStreak < 1) return const [];

    final todayKey = _dayKey(now);
    if (streak.lastSessionDate?.trim() == todayKey) return const [];

    final fireAt = DateTime(now.year, now.month, now.day, atRiskHour);
    if (!fireAt.isAfter(now) || fireAt.isAfter(horizon)) return const [];

    // Only today is scheduled. A future day's streak count cannot be known —
    // it depends on whether today ends up validated — and a streak reminder
    // quoting the wrong number destroys the one thing that makes it work.
    return [
      NotifRequest(
        kind: NotifKind.streakAtRisk,
        entityKey: todayKey,
        title: _t(
          'notif_streak_at_risk_title',
        ).replaceAll('{days}', '${streak.currentStreak}'),
        body: _t(
          rotatedKey(kStreakAtRiskBodyKey, now),
        ).replaceAll('{hours}', '$_hoursLeft'),
        when: fireAt,
      ),
    ];
  }

  /// Hours from the reminder until midnight, so the copy states the real
  /// deadline rather than a vague "tonight".
  static const int _hoursLeft = 24 - atRiskHour;

  static String _dayKey(DateTime day) =>
      '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';
}
