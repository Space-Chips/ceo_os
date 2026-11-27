import '../data/blackout_session.dart';

/// Whole days on the calendar of [local], counted from a fixed origin.
///
/// Day arithmetic runs on these indices rather than on durations, so a day that
/// is 23 or 25 hours long because of a daylight-saving change still counts once.
int dayIndex(DateTime local) =>
    DateTime.utc(local.year, local.month, local.day).millisecondsSinceEpoch ~/
    Duration.millisecondsPerDay;

/// The hour-based ranks, in the order they are reached. Same thresholds as the
/// rank screen. Hours only: each rank also asks for a win streak, which the rank
/// screen shows.
enum InsightsRankStep {
  platinum(60),
  diamond(200),
  immortal(300),
  awakened(500);

  const InsightsRankStep(this.requiredHours);

  final int requiredHours;

  int get requiredMinutes => requiredHours * 60;
}

/// The first hour-based rank not reached yet, with the minutes still missing
/// to it. Null once the top of the ladder is reached.
({InsightsRankStep rank, int remainingMinutes})? nextHourRank(
  int completedMinutes,
) {
  for (final step in InsightsRankStep.values) {
    if (completedMinutes < step.requiredMinutes) {
      return (
        rank: step,
        remainingMinutes: step.requiredMinutes - completedMinutes,
      );
    }
  }
  return null;
}

/// What the free plan sees: the last seven days.
class BlackoutWeekStats {
  const BlackoutWeekStats({
    required this.completedSessions,
    required this.completedMinutes,
  });

  final int completedSessions;
  final int completedMinutes;
}

/// One day of the activity map.
class BlackoutHeatCell {
  const BlackoutHeatCell({required this.minutes, required this.future});

  /// Completed minutes that day. A day without a session is 0.
  final int minutes;

  /// The day has not come yet: drawn empty, whatever it holds.
  final bool future;
}

/// What Pro and God see on top of the base figures.
class BlackoutAdvancedStats {
  const BlackoutAdvancedStats({
    required this.minutesLast30Days,
    required this.rankMinutes,
    required this.weeklyMinutes,
    required this.heatmap,
    required this.completedSessions,
    required this.earlyExits,
    required this.bestStartHour,
  });

  final int minutesLast30Days;

  /// Hours cumulated for the rank: completed Blackout sessions over all time,
  /// plus the frozen Focus history. The rank server sums the same two sources,
  /// so this is the figure the next hour rank is measured against.
  final int rankMinutes;

  /// Eight calendar weeks, Monday first, oldest first. The last entry is the
  /// week that contains today.
  final List<int> weeklyMinutes;

  /// Twelve weeks, column by column: each column is one week, Monday on top.
  /// Eighty-four entries.
  final List<BlackoutHeatCell> heatmap;

  final int completedSessions;

  /// Sessions closed before their planned end. Shown as a number only.
  final int earlyExits;

  /// The start hour (0 to 23, local) where the most sessions were completed,
  /// the earliest one on a tie. Null with no completed session yet.
  final int? bestStartHour;

  int get closedSessions => completedSessions + earlyExits;
}

/// The seven days ending today. A session that did not complete counts for
/// nothing here.
BlackoutWeekStats computeBlackoutWeek(
  List<BlackoutSession> sessions, {
  required DateTime now,
}) {
  final today = dayIndex(now);
  var count = 0;
  var minutes = 0;
  for (final session in sessions) {
    if (!session.completed) continue;
    final day = dayIndex(session.day);
    if (day < today - 6 || day > today) continue;
    count++;
    minutes += session.minutes;
  }
  return BlackoutWeekStats(completedSessions: count, completedMinutes: minutes);
}

/// The advanced figures over the whole history. Only completed sessions feed
/// the minutes, the activity map and the best hour. Early exits are tallied on
/// their own and nothing else reads them.
///
/// [focusHistoryMinutes] is the frozen Focus history. It counts toward the
/// hour total only, never toward the calendar figures.
BlackoutAdvancedStats computeBlackoutAdvanced(
  List<BlackoutSession> sessions, {
  required DateTime now,
  required int focusHistoryMinutes,
}) {
  final today = dayIndex(now);
  final monday = today - (now.weekday - 1);
  final firstWeekOfBars = monday - 7 * 7;
  final firstWeekOfMap = monday - 7 * 11;

  final minutesByDay = <int, int>{};
  final startHours = List<int>.filled(24, 0);
  final weekly = List<int>.filled(8, 0);
  var allTime = 0;
  var last30 = 0;
  var completed = 0;
  var earlyExits = 0;

  for (final session in sessions) {
    if (session.completed) {
      final day = dayIndex(session.day);
      completed++;
      allTime += session.minutes;
      minutesByDay[day] = (minutesByDay[day] ?? 0) + session.minutes;
      if (day >= today - 29 && day <= today) last30 += session.minutes;
      if (day >= firstWeekOfBars && day <= monday + 6) {
        weekly[(day - firstWeekOfBars) ~/ 7] += session.minutes;
      }
      startHours[session.startedAt.hour]++;
    } else if (session.isEarlyExit) {
      earlyExits++;
    }
  }

  int? bestHour;
  var bestCount = 0;
  for (var hour = 0; hour < 24; hour++) {
    if (startHours[hour] > bestCount) {
      bestCount = startHours[hour];
      bestHour = hour;
    }
  }

  final heatmap = <BlackoutHeatCell>[];
  for (var week = 0; week < 12; week++) {
    for (var weekday = 0; weekday < 7; weekday++) {
      final day = firstWeekOfMap + 7 * week + weekday;
      heatmap.add(
        BlackoutHeatCell(minutes: minutesByDay[day] ?? 0, future: day > today),
      );
    }
  }

  return BlackoutAdvancedStats(
    minutesLast30Days: last30,
    rankMinutes: allTime + focusHistoryMinutes,
    weeklyMinutes: weekly,
    heatmap: heatmap,
    completedSessions: completed,
    earlyExits: earlyExits,
    bestStartHour: bestHour,
  );
}
