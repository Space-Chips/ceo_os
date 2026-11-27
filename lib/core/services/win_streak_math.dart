/// Pure win-streak arithmetic, deliberately free of Supabase and of the wall
/// clock so every rule below can be tested without a network or a fixed date.
///
/// Two rules drive everything here:
///
/// * **A streak counts days, not sessions.** Three Blackout sessions in one
///   evening are one day of streak.
/// * **A session belongs to the day it ended**, read on the user's own local
///   clock. A session started at 23:50 and finished at 00:10 counts for the new
///   day — that is the day the user experienced finishing it.
library;

/// The result of recomputing a streak from scratch.
///
/// Mirrors the columns of the `win_streaks` table one-for-one so the repository
/// can hand it straight to an upsert without a second mapping step.
class WinStreakTally {
  const WinStreakTally({
    required this.currentStreak,
    required this.longestStreak,
    required this.totalCompleted,
    required this.totalFailed,
    required this.lastSessionDate,
  });

  /// Days in the run that is still alive today. Zero once a full day is missed.
  final int currentStreak;

  /// Longest run ever recorded, which a lapse never takes away.
  final int longestStreak;

  /// Completed sessions, counted as sessions — unlike the streak itself.
  final int totalCompleted;

  /// Sessions abandoned before their planned end.
  final int totalFailed;

  /// `yyyy-MM-dd` of the most recent completed day, or null when there is none.
  final String? lastSessionDate;
}

/// Formats a day the way `win_streaks.last_session_date` stores it.
String formatStreakDay(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';

/// Collapses a timestamp to the calendar day it falls on.
///
/// The result is a UTC date used purely as a key: arithmetic on local dates
/// breaks twice a year, because a DST day lasts 23 or 25 hours and
/// `Duration.inDays` truncates that to 0 or 1 day of difference. Anchoring the
/// key in UTC — after the local calendar day has already been read off the
/// timestamp — makes every gap an exact multiple of 24 hours again.
DateTime streakDayKey(DateTime timestamp) {
  final local = timestamp.isUtc ? timestamp.toLocal() : timestamp;
  return DateTime.utc(local.year, local.month, local.day);
}

/// Rebuilds a whole streak from the days on which a session was completed.
///
/// [completedEndTimes] may contain duplicates, be unsorted, and mix sources —
/// callers are expected to pour in Blackout sessions and the historical Focus
/// sessions together. [now] is injected rather than read so that "is the streak
/// still alive?" is decidable in a test.
WinStreakTally computeWinStreak({
  required Iterable<DateTime> completedEndTimes,
  required int completedCount,
  required int failedCount,
  required DateTime now,
}) {
  final days = <DateTime>{for (final t in completedEndTimes) streakDayKey(t)}
      .toList()
    ..sort();

  if (days.isEmpty) {
    return WinStreakTally(
      currentStreak: 0,
      longestStreak: 0,
      totalCompleted: completedCount,
      totalFailed: failedCount,
      lastSessionDate: null,
    );
  }

  var longestStreak = 0;
  var run = 0;
  DateTime? previous;
  for (final day in days) {
    run = (previous != null && day.difference(previous).inDays == 1) ? run + 1 : 1;
    if (run > longestStreak) longestStreak = run;
    previous = day;
  }

  // A streak survives the day after its last session: you have until the end of
  // today to keep a run going that you last fed yesterday. It only dies once a
  // full day has passed with nothing in it.
  final latest = days.last;
  final today = streakDayKey(now);
  var currentStreak = 0;
  if (today.difference(latest).inDays <= 1) {
    currentStreak = 1;
    for (var i = days.length - 2; i >= 0; i--) {
      if (days[i + 1].difference(days[i]).inDays != 1) break;
      currentStreak += 1;
    }
  }

  return WinStreakTally(
    currentStreak: currentStreak,
    longestStreak: longestStreak,
    totalCompleted: completedCount,
    totalFailed: failedCount,
    lastSessionDate: formatStreakDay(latest),
  );
}
