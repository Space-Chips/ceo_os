import '../../models/task_models.dart';
import '../notification_catalog.dart';
import '../notification_scheduler.dart';

/// The one notification that is about the product's actual argument.
///
/// Everything else here reacts to a time the user set — a habit's reminder, an
/// event's start, a session ending. This one reacts to *nothing happening*: an
/// important task that has been sitting untouched since yesterday. That is
/// precisely the failure the app exists to catch, and it is the only one no
/// clock will ever announce on its own.
///
/// Deliberately one notification, never one per task. A list of five things you
/// have been avoiding is a list you swipe away; the oldest one, named, is a
/// thing you can go and do.
class TaskNotificationSource {
  TaskNotificationSource({
    required List<ParetoTask> Function() tasks,
    required NotifTranslator translator,
  }) : _tasks = tasks,
       _t = translator;

  static const String sourceId = 'tasks';

  /// How long a task has to sit before it counts as neglected.
  ///
  /// A full day, not a few hours: the point is to catch what survived a whole
  /// working day untouched. Anything shorter turns this into a nag about work
  /// the user is plausibly still getting to.
  static const Duration staleAfter = Duration(hours: 24);

  /// Late morning. Early enough that the day can still absorb the task, late
  /// enough that it is not competing with the morning digest for attention —
  /// they share a tier, and firing them a few hours apart is what keeps the
  /// daily cap from having to choose between them most days.
  static const int hour = 11;

  final List<ParetoTask> Function() _tasks;
  final NotifTranslator _t;

  Future<List<NotifRequest>> call(DateTime now, DateTime horizon) async {
    final requests = <NotifRequest>[];

    var day = DateTime(now.year, now.month, now.day);
    while (!day.isAfter(horizon)) {
      final at = DateTime(day.year, day.month, day.day, hour);
      if (at.isAfter(now) && !at.isAfter(horizon)) {
        // Judged as of the moment it would fire, not as of now: a task created
        // this morning is not yet stale, but it will be by tomorrow's slot.
        final stale = staleAt(_tasks(), at);
        if (stale.isNotEmpty) {
          requests.add(
            NotifRequest(
              kind: NotifKind.taskStale,
              entityKey: _dayKey(day),
              title: _title(stale.length),
              body: stale.first.title,
              when: at,
            ),
          );
        }
      }
      day = day.add(const Duration(days: 1));
    }

    return requests;
  }

  /// Important, unfinished, and older than [staleAfter] — oldest first, so the
  /// body names the one that has been waiting longest.
  ///
  /// Pure and public so the rule can be tested without a clock or a plugin.
  static List<ParetoTask> staleAt(List<ParetoTask> tasks, DateTime at) {
    final stale =
        tasks
            .where((t) => !t.completed)
            .where((t) => t.isImportant)
            .where((t) => at.difference(t.createdAt) >= staleAfter)
            .toList()
          ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return stale;
  }

  /// The count carries the weight, so it is in the title where it is read.
  String _title(int count) {
    if (count == 1) return _t('notif_task_stale_title_one');
    return _t('notif_task_stale_title_many').replaceAll('{count}', '$count');
  }

  static String _dayKey(DateTime day) =>
      '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';
}
