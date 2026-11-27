import '../../models/habit_models.dart';
import '../notification_catalog.dart';
import '../notification_scheduler.dart';

/// Habit reminders, at the time the user picked for each habit.
///
/// These are not folded into the morning digest: a reminder time on a habit is
/// an explicit choice ("wake-up stretch at 07:00"), and moving it to 08:00
/// destroys the point of it. What is capped instead is how many fire per day.
class HabitNotificationSource {
  HabitNotificationSource({
    required List<Habit> Function() habits,
    required NotifTranslator translator,
    bool Function(String habitId, DateTime day)? completedOn,
  }) : _habits = habits,
       _t = translator,
       _completedOn = completedOn;

  static const String sourceId = 'habits';

  /// The morning catch-up. An hour after the agenda digest, so the two share a
  /// morning without arriving together — they sit in the same precedence band,
  /// and the cap should rarely have to choose between them.
  static const int catchUpHour = 9;

  /// Past this many in a day, the rest are covered by the morning digest.
  /// Earliest reminders win — they are the ones tied to a routine.
  ///
  /// Set high on purpose: a reminder time on a habit is something the user
  /// typed in, and silently dropping it past the third was the app deciding it
  /// knew better. Enough of a ceiling to stop a runaway list, not enough to
  /// swallow an ordinary day.
  static const int maxPerDay = 8;

  final List<Habit> Function() _habits;
  final NotifTranslator _t;
  final bool Function(String habitId, DateTime day)? _completedOn;

  Future<List<NotifRequest>> call(DateTime now, DateTime horizon) async {
    final requests = <NotifRequest>[];

    var day = DateTime(now.year, now.month, now.day);
    while (!day.isAfter(horizon)) {
      _addCatchUp(requests, day: day, now: now, horizon: horizon);
      final forDay = <NotifRequest>[];
      for (final habit in _habits()) {
        if (habit.archived) continue;
        if (!isScheduledOn(habit, day)) continue;
        final at = _reminderAt(habit, day);
        if (at == null) continue;
        if (!at.isAfter(now) || at.isAfter(horizon)) continue;
        forDay.add(
          NotifRequest(
            kind: NotifKind.habitDue,
            entityKey: '${habit.id}-${_dayKey(day)}',
            title: habit.title,
            body: _body(habit, day),
            when: at,
          ),
        );
      }
      forDay.sort((a, b) => a.when.compareTo(b.when));
      requests.addAll(forDay.take(maxPerDay));
      day = day.add(const Duration(days: 1));
    }

    return requests;
  }

  /// Yesterday's habits, never ticked off, asked about this morning.
  ///
  /// Not a second reminder: the reminder already fired yesterday and was not
  /// acted on. This one exists because ticking a habit off is bookkeeping the
  /// user does *after* the fact, and a habit they genuinely did but never
  /// recorded is a streak they lose for nothing.
  ///
  /// Silent when completions are unknown. [_completedOn] reads loaded history
  /// only, so a habit whose history has not been fetched looks untouched — and
  /// accusing someone of skipping a habit they actually did is worse than
  /// saying nothing. Without the lookup wired in, this never fires at all.
  void _addCatchUp(
    List<NotifRequest> requests, {
    required DateTime day,
    required DateTime now,
    required DateTime horizon,
  }) {
    final completedOn = _completedOn;
    if (completedOn == null) return;

    final at = DateTime(day.year, day.month, day.day, catchUpHour);
    if (!at.isAfter(now) || at.isAfter(horizon)) return;

    final yesterday = day.subtract(const Duration(days: 1));
    final missed = <Habit>[];
    for (final habit in _habits()) {
      if (habit.archived) continue;
      if (!isScheduledOn(habit, yesterday)) continue;
      if (completedOn(habit.id, yesterday)) continue;
      missed.add(habit);
    }
    if (missed.isEmpty) return;

    requests.add(
      NotifRequest(
        kind: NotifKind.habitCatchUp,
        entityKey: _dayKey(day),
        title: missed.length == 1
            ? _t('notif_habit_catchup_title_one')
            : _t(
                'notif_habit_catchup_title_many',
              ).replaceAll('{count}', '${missed.length}'),
        body: missed.length == 1
            ? missed.first.title
            : _t('notif_habit_catchup_body'),
        when: at,
      ),
    );
  }

  /// The title already carries the habit's name, so the body's only job is to
  /// say what counts as done. When the habit has a measurable target that is a
  /// real number the user set, so it goes in; otherwise the body states the
  /// deadline rather than padding with encouragement.
  ///
  /// Worded differently from one day to the next: this is the notification that
  /// repeats most in the whole app, so it is the one a single fixed sentence
  /// would blind the user to fastest.
  String _body(Habit habit, DateTime day) {
    final value = habit.targetValue;
    final unit = habit.targetUnit?.trim();
    if (habit.targetType == 'amount' &&
        value != null &&
        value > 0 &&
        unit != null &&
        unit.isNotEmpty) {
      return _t(
        rotatedKey(kHabitDueBodyTargetKey, day),
      ).replaceAll('{target}', '$value $unit');
    }
    return _t(rotatedKey(kHabitDueBodyKey, day));
  }

  /// Mirrors the habits screen and the stored format: `specificDays` uses
  /// 0=Sunday..6=Saturday, which is what the habit editor writes and what SQL
  /// `extract(dow)` returns.
  static bool isScheduledOn(Habit habit, DateTime day) {
    if (habit.isDaily) return true;
    final days = habit.specificDays;
    if (days == null || days.isEmpty) return true;
    return days.contains(day.weekday % 7);
  }

  static DateTime? _reminderAt(Habit habit, DateTime day) {
    final raw = habit.reminderTime?.trim();
    if (raw == null || raw.isEmpty) return null;
    final parts = raw.split(':');
    final hour = int.tryParse(parts.first);
    final minute = parts.length > 1 ? int.tryParse(parts[1]) : 0;
    if (hour == null || hour < 0 || hour > 23) return null;
    return DateTime(day.year, day.month, day.day, hour, minute ?? 0);
  }

  static String _dayKey(DateTime day) =>
      '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';
}
