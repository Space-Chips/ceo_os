import 'package:ceo_os/core/models/habit_models.dart';
import 'package:ceo_os/core/models/task_models.dart';
import 'package:ceo_os/core/notifications/notification_catalog.dart';
import 'package:ceo_os/core/notifications/sources/habit_notifications.dart';
import 'package:ceo_os/core/notifications/sources/task_notifications.dart';
import 'package:flutter_test/flutter_test.dart';

/// The two notifications that fire because *nothing happened*.
///
/// Every other notification in the app reacts to a time the user set. These two
/// react to an absence — an important task nobody touched, a habit nobody
/// ticked off — which makes them the only ones that can nag someone who has
/// done nothing wrong. So the rules are pinned here rather than left to a
/// device test that would only ever exercise one afternoon's data.
void main() {
  final monday = DateTime(2026, 9, 7, 11);

  ParetoTask task({
    required String title,
    required String importance,
    required DateTime createdAt,
    bool completed = false,
  }) => ParetoTask(
    id: title,
    createdBy: 'u',
    title: title,
    importanceLevel: importance,
    completed: completed,
    createdAt: createdAt,
  );

  group('a task nobody has touched', () {
    test('is stale once it has sat for a full day', () {
      final tasks = [
        task(
          title: 'old',
          importance: 'crucial',
          createdAt: monday.subtract(const Duration(hours: 25)),
        ),
        task(
          title: 'fresh',
          importance: 'crucial',
          createdAt: monday.subtract(const Duration(hours: 5)),
        ),
      ];

      final stale = TaskNotificationSource.staleAt(tasks, monday);

      expect(stale.map((t) => t.title), ['old']);
    });

    test('is never a task the user already finished', () {
      final tasks = [
        task(
          title: 'done',
          importance: 'crucial',
          createdAt: monday.subtract(const Duration(days: 4)),
          completed: true,
        ),
      ];

      expect(TaskNotificationSource.staleAt(tasks, monday), isEmpty);
    });

    test('ignores what the user did not mark as important', () {
      // The whole point is the important half of the matrix. Chasing every
      // forgotten errand would make this notification worthless within a week.
      final tasks = [
        task(
          title: 'errand',
          importance: 'low',
          createdAt: monday.subtract(const Duration(days: 3)),
        ),
        task(
          title: 'average',
          importance: 'average',
          createdAt: monday.subtract(const Duration(days: 3)),
        ),
      ];

      expect(TaskNotificationSource.staleAt(tasks, monday), isEmpty);
    });

    test('names the one that has waited longest first', () {
      final tasks = [
        task(
          title: 'recent',
          importance: 'essential',
          createdAt: monday.subtract(const Duration(days: 2)),
        ),
        task(
          title: 'ancient',
          importance: 'crucial',
          createdAt: monday.subtract(const Duration(days: 9)),
        ),
      ];

      final stale = TaskNotificationSource.staleAt(tasks, monday);

      expect(stale.first.title, 'ancient');
    });

    test('produces one notification for the day, not one per task', () async {
      final source = TaskNotificationSource(
        tasks: () => [
          task(
            title: 'a',
            importance: 'crucial',
            createdAt: monday.subtract(const Duration(days: 3)),
          ),
          task(
            title: 'b',
            importance: 'crucial',
            createdAt: monday.subtract(const Duration(days: 3)),
          ),
        ],
        translator: (key) => key,
      );

      final requests = await source.call(
        DateTime(2026, 9, 7, 8),
        DateTime(2026, 9, 7, 23),
      );

      expect(requests, hasLength(1));
      expect(requests.single.kind, NotifKind.taskStale);
      expect(requests.single.when.hour, TaskNotificationSource.hour);
    });
  });

  group('yesterday\'s habits', () {
    Habit habit(String id) =>
        Habit(id: id, createdBy: 'u', title: id, createdAt: DateTime(2026));

    Future<List<NotifRequest>> run({
      required List<Habit> habits,
      required bool Function(String, DateTime)? completedOn,
    }) {
      final source = HabitNotificationSource(
        habits: () => habits,
        translator: (key) => key,
        completedOn: completedOn,
      );
      return source.call(DateTime(2026, 9, 7, 7), DateTime(2026, 9, 7, 23));
    }

    test('are asked about the next morning when left unticked', () async {
      final requests = await run(
        habits: [habit('reading')],
        completedOn: (_, _) => false,
      );

      final catchUp = requests.where((r) => r.kind == NotifKind.habitCatchUp);
      expect(catchUp, hasLength(1));
      expect(catchUp.single.when.hour, HabitNotificationSource.catchUpHour);
    });

    test('are left alone when they were ticked', () async {
      final requests = await run(
        habits: [habit('reading')],
        completedOn: (_, _) => true,
      );

      expect(requests.where((r) => r.kind == NotifKind.habitCatchUp), isEmpty);
    });

    test('say nothing at all when completions cannot be read', () async {
      // Without the lookup, every habit looks untouched. Accusing someone of
      // skipping a habit they actually did is worse than staying quiet, so the
      // reminder disappears rather than guessing.
      final requests = await run(habits: [habit('reading')], completedOn: null);

      expect(requests.where((r) => r.kind == NotifKind.habitCatchUp), isEmpty);
    });
  });
}
