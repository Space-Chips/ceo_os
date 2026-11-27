class DashboardSnapshot {
  final int totalTasks;
  final int completedTasks;
  final int crucialTasksTotal;
  final int crucialTasksCompleted;
  final int estimatedTaskMinutesPlanned;
  final int estimatedTaskMinutesCompleted;
  final int tasksDueToday;
  final int overdueTasks;
  final int totalHabits;
  final int habitsCompletedToday;
  final double weeklyHabitCompletionRate;
  final int activeHabitDays;
  final int currentHabitStreak;
  final int bestHabitStreak;
  final int totalBlackoutMinutes7d;
  final int blackoutSessions7d;
  final int attentionScoreToday;
  final int deepWorkMinutesToday;
  final int blackoutSessionsCompletedToday;
  final int earlyExitsToday;
  final int distractionsBlockedToday;
  final int recoveredTimeMinutesToday;
  final int eventsNext7d;
  final int rankLevel;
  final String rankName;
  final int rankPoints;
  final int percentile;
  final List<String> insights;

  const DashboardSnapshot({
    required this.totalTasks,
    required this.completedTasks,
    required this.crucialTasksTotal,
    required this.crucialTasksCompleted,
    required this.estimatedTaskMinutesPlanned,
    required this.estimatedTaskMinutesCompleted,
    required this.tasksDueToday,
    required this.overdueTasks,
    required this.totalHabits,
    required this.habitsCompletedToday,
    required this.weeklyHabitCompletionRate,
    required this.activeHabitDays,
    required this.currentHabitStreak,
    required this.bestHabitStreak,
    required this.totalBlackoutMinutes7d,
    required this.blackoutSessions7d,
    required this.attentionScoreToday,
    required this.deepWorkMinutesToday,
    required this.blackoutSessionsCompletedToday,
    required this.earlyExitsToday,
    required this.distractionsBlockedToday,
    required this.recoveredTimeMinutesToday,
    required this.eventsNext7d,
    required this.rankLevel,
    required this.rankName,
    required this.rankPoints,
    required this.percentile,
    required this.insights,
  });

  /// What an account that has done nothing yet shows.
  static const DashboardSnapshot empty = DashboardSnapshot(
    totalTasks: 0,
    completedTasks: 0,
    crucialTasksTotal: 0,
    crucialTasksCompleted: 0,
    estimatedTaskMinutesPlanned: 0,
    estimatedTaskMinutesCompleted: 0,
    tasksDueToday: 0,
    overdueTasks: 0,
    totalHabits: 0,
    habitsCompletedToday: 0,
    weeklyHabitCompletionRate: 0,
    activeHabitDays: 0,
    currentHabitStreak: 0,
    bestHabitStreak: 0,
    totalBlackoutMinutes7d: 0,
    blackoutSessions7d: 0,
    attentionScoreToday: 0,
    deepWorkMinutesToday: 0,
    blackoutSessionsCompletedToday: 0,
    earlyExitsToday: 0,
    distractionsBlockedToday: 0,
    recoveredTimeMinutesToday: 0,
    eventsNext7d: 0,
    rankLevel: 0,
    rankName: 'Asleep',
    rankPoints: 0,
    percentile: 0,
    insights: [],
  );

  /// The device's copy of the snapshot (L39).
  Map<String, dynamic> toJson() => {
    'totalTasks': totalTasks,
    'completedTasks': completedTasks,
    'crucialTasksTotal': crucialTasksTotal,
    'crucialTasksCompleted': crucialTasksCompleted,
    'estimatedTaskMinutesPlanned': estimatedTaskMinutesPlanned,
    'estimatedTaskMinutesCompleted': estimatedTaskMinutesCompleted,
    'tasksDueToday': tasksDueToday,
    'overdueTasks': overdueTasks,
    'totalHabits': totalHabits,
    'habitsCompletedToday': habitsCompletedToday,
    'weeklyHabitCompletionRate': weeklyHabitCompletionRate,
    'activeHabitDays': activeHabitDays,
    'currentHabitStreak': currentHabitStreak,
    'bestHabitStreak': bestHabitStreak,
    'totalBlackoutMinutes7d': totalBlackoutMinutes7d,
    'blackoutSessions7d': blackoutSessions7d,
    'attentionScoreToday': attentionScoreToday,
    'deepWorkMinutesToday': deepWorkMinutesToday,
    'blackoutSessionsCompletedToday': blackoutSessionsCompletedToday,
    'earlyExitsToday': earlyExitsToday,
    'distractionsBlockedToday': distractionsBlockedToday,
    'recoveredTimeMinutesToday': recoveredTimeMinutesToday,
    'eventsNext7d': eventsNext7d,
    'rankLevel': rankLevel,
    'rankName': rankName,
    'rankPoints': rankPoints,
    'percentile': percentile,
    'insights': insights,
  };

  factory DashboardSnapshot.fromJson(Map<String, dynamic> json) {
    return DashboardSnapshot(
      totalTasks: ((json['totalTasks'] as num?) ?? 0).toInt(),
      completedTasks: ((json['completedTasks'] as num?) ?? 0).toInt(),
      crucialTasksTotal: ((json['crucialTasksTotal'] as num?) ?? 0).toInt(),
      crucialTasksCompleted: ((json['crucialTasksCompleted'] as num?) ?? 0).toInt(),
      estimatedTaskMinutesPlanned: ((json['estimatedTaskMinutesPlanned'] as num?) ?? 0).toInt(),
      estimatedTaskMinutesCompleted: ((json['estimatedTaskMinutesCompleted'] as num?) ?? 0).toInt(),
      tasksDueToday: ((json['tasksDueToday'] as num?) ?? 0).toInt(),
      overdueTasks: ((json['overdueTasks'] as num?) ?? 0).toInt(),
      totalHabits: ((json['totalHabits'] as num?) ?? 0).toInt(),
      habitsCompletedToday: ((json['habitsCompletedToday'] as num?) ?? 0).toInt(),
      weeklyHabitCompletionRate: ((json['weeklyHabitCompletionRate'] as num?) ?? 0).toDouble(),
      activeHabitDays: ((json['activeHabitDays'] as num?) ?? 0).toInt(),
      currentHabitStreak: ((json['currentHabitStreak'] as num?) ?? 0).toInt(),
      bestHabitStreak: ((json['bestHabitStreak'] as num?) ?? 0).toInt(),
      totalBlackoutMinutes7d: ((json['totalBlackoutMinutes7d'] as num?) ?? 0).toInt(),
      blackoutSessions7d: ((json['blackoutSessions7d'] as num?) ?? 0).toInt(),
      attentionScoreToday: ((json['attentionScoreToday'] as num?) ?? 0).toInt(),
      deepWorkMinutesToday: ((json['deepWorkMinutesToday'] as num?) ?? 0).toInt(),
      blackoutSessionsCompletedToday: ((json['blackoutSessionsCompletedToday'] as num?) ?? 0).toInt(),
      earlyExitsToday: ((json['earlyExitsToday'] as num?) ?? 0).toInt(),
      distractionsBlockedToday: ((json['distractionsBlockedToday'] as num?) ?? 0).toInt(),
      recoveredTimeMinutesToday: ((json['recoveredTimeMinutesToday'] as num?) ?? 0).toInt(),
      eventsNext7d: ((json['eventsNext7d'] as num?) ?? 0).toInt(),
      rankLevel: ((json['rankLevel'] as num?) ?? 0).toInt(),
      rankName: (json['rankName'] as String?) ?? '',
      rankPoints: ((json['rankPoints'] as num?) ?? 0).toInt(),
      percentile: ((json['percentile'] as num?) ?? 0).toInt(),
      insights: [for (final item in (json['insights'] as List?) ?? const []) '$item'],
    );
  }

  double get taskCompletionRate =>
      totalTasks == 0 ? 0 : completedTasks / totalTasks;

  double get habitCompletionRate =>
      totalHabits == 0 ? 0 : habitsCompletedToday / totalHabits;

  int get productivityScore {
    final taskScore = (taskCompletionRate * 35).round();
    final habitScore = (habitCompletionRate * 25).round();
    final focusScore = (attentionScoreToday * 0.4).round();
    return (taskScore + habitScore + focusScore).clamp(0, 100);
  }
}
