/// One Blackout session as the stats need it: when it started and ended, how
/// long it was planned to run, and how it finished.
///
/// Times are local. A session that is still running has no outcome yet and is
/// counted nowhere.
class BlackoutSession {
  const BlackoutSession({
    required this.startedAt,
    required this.endedAt,
    required this.minutes,
    required this.completed,
    required this.active,
  });

  final DateTime startedAt;
  final DateTime? endedAt;

  /// Planned length. For a completed session it is the time it actually ran,
  /// which is what the rank adds up.
  final int minutes;
  final bool completed;
  final bool active;

  /// The day a session belongs to: the day it ended, as the win streak counts
  /// it.
  DateTime get day => endedAt ?? startedAt;

  /// Closed before its planned end. Such a session counts for nothing except
  /// the early-exit tally.
  bool get isEarlyExit => !completed && !active && endedAt != null;

  /// Null when the start cannot be read: such a session cannot be placed on any
  /// day, so it is left out rather than guessed.
  static BlackoutSession? fromRow(Map<String, dynamic> row) {
    final startedAt = DateTime.tryParse('${row['start_time']}');
    if (startedAt == null) return null;
    final endedRaw = row['end_time'];
    final endedAt = endedRaw == null ? null : DateTime.tryParse('$endedRaw');
    return BlackoutSession(
      startedAt: startedAt.toLocal(),
      endedAt: endedAt?.toLocal(),
      minutes: (row['duration_minutes'] as num?)?.toInt() ?? 0,
      completed: row['completed'] == true,
      active: row['active'] == true,
    );
  }
}
