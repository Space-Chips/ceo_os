import 'package:ceo_os/core/models/habit_models.dart';
import 'package:ceo_os/core/models/task_models.dart';
import 'package:ceo_os/core/notifications/notification_catalog.dart';
import 'package:ceo_os/core/notifications/sources/agenda_notifications.dart';
import 'package:ceo_os/core/notifications/notification_scheduler.dart';
import 'package:ceo_os/core/notifications/sources/habit_notifications.dart';
import 'package:ceo_os/core/providers/language_overrides.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // 06:00 leaves the 08:00 digest ahead of us.
  final now = DateTime(2026, 8, 11, 6);
  final horizon = now.add(const Duration(hours: 72));

  CalendarEvent event(String id, String date, String time) => CalendarEvent(
    id: id,
    createdBy: 'u',
    title: id,
    eventDate: date,
    eventTime: time,
    createdAt: now,
  );

  ParetoTask task(String id, DateTime? deadline, {bool completed = false}) =>
      ParetoTask(
        id: id,
        createdBy: 'u',
        title: id,
        deadline: deadline,
        completed: completed,
        createdAt: now,
      );

  AgendaNotificationSource agenda({
    List<CalendarEvent> events = const [],
    List<ParetoTask> tasks = const [],
    String Function(String)? translator,
  }) => AgendaNotificationSource(
    events: () => events,
    tasks: () => tasks,
    translator: translator ?? (key) => key,
  );

  /// Resolves against the shipped French copy, so a test that asserts a rendered
  /// body also proves the copy still carries the placeholder it is built around.
  String fr(String key) => kTranslationOverrides['fr']![key]!;

  List<NotifRequest> ofKind(List<NotifRequest> all, NotifKind kind) =>
      all.where((r) => r.kind == kind).toList();

  group('morning digest', () {
    test(
      'aggregates today\'s events and tasks into one notification',
      () async {
        final out = await agenda(
          events: [
            event('e1', '2026-08-11', '10:00'),
            event('e2', '2026-08-11', '15:00'),
          ],
          tasks: [task('t1', DateTime(2026, 8, 11))],
        ).call(now, horizon);

        final digests = ofKind(out, NotifKind.agendaMorning);
        final today = digests.where((d) => d.entityKey == '2026-08-11');
        expect(today.length, 1);
        expect(today.single.when, DateTime(2026, 8, 11, 8));
      },
    );

    test(
      'names the day\'s first timed event instead of saying "Today"',
      () async {
        final out = await agenda(
          events: [
            event('Appel Léa', '2026-08-11', '15:00'),
            event('Réunion client', '2026-08-11', '09:30'),
          ],
          tasks: [task('t1', DateTime(2026, 8, 11))],
          translator: fr,
        ).call(now, horizon);

        final today = ofKind(
          out,
          NotifKind.agendaMorning,
        ).firstWhere((d) => d.entityKey == '2026-08-11');
        expect(today.title, '09:30 · Réunion client');
        // The body still summarises the whole day, first event included.
        expect(today.body, '2 événements · 1 tâche');
      },
    );

    test('falls back to the plain label when no event has a time', () async {
      final out = await agenda(
        events: [event('Congé', '2026-08-11', '')],
        translator: fr,
      ).call(now, horizon);

      final today = ofKind(
        out,
        NotifKind.agendaMorning,
      ).firstWhere((d) => d.entityKey == '2026-08-11');
      expect(today.title, fr('notif_agenda_morning_title'));
    });

    test('is skipped on days with nothing due', () async {
      final out = await agenda().call(now, horizon);
      expect(ofKind(out, NotifKind.agendaMorning), isEmpty);
    });

    test('ignores completed tasks and tasks due another day', () async {
      final out = await agenda(
        tasks: [
          task('done', DateTime(2026, 8, 11), completed: true),
          task('later', DateTime(2026, 8, 20)),
        ],
      ).call(now, horizon);

      expect(ofKind(out, NotifKind.agendaMorning), isEmpty);
    });
  });

  group('event cluster collapse', () {
    test('leaves two reminders in the same hour alone', () async {
      final out = await agenda(
        events: [
          event('a', '2026-08-11', '10:00'),
          event('b', '2026-08-11', '10:30'),
        ],
      ).call(now, horizon);

      expect(ofKind(out, NotifKind.agendaEventSoon).length, 2);
      expect(ofKind(out, NotifKind.agendaEventCluster), isEmpty);
    });

    test('merges three or more into a single cluster', () async {
      final out = await agenda(
        events: [
          event('a', '2026-08-11', '10:00'),
          event('b', '2026-08-11', '10:20'),
          event('c', '2026-08-11', '10:40'),
        ],
      ).call(now, horizon);

      expect(ofKind(out, NotifKind.agendaEventSoon), isEmpty);
      final cluster = ofKind(out, NotifKind.agendaEventCluster).single;
      expect(cluster.when, DateTime(2026, 8, 11, 9)); // T-1h of the earliest
      expect(cluster.body.split('\n').length, 3);
    });

    test('does not merge across different hours', () async {
      final out = await agenda(
        events: [
          event('a', '2026-08-11', '10:00'),
          event('b', '2026-08-11', '10:20'),
          event('c', '2026-08-11', '14:00'),
        ],
      ).call(now, horizon);

      expect(ofKind(out, NotifKind.agendaEventSoon).length, 3);
      expect(ofKind(out, NotifKind.agendaEventCluster), isEmpty);
    });
  });

  group('habit reminders', () {
    Habit habit(
      String id, {
      String? reminderTime,
      bool isDaily = true,
      List<int>? specificDays,
      bool archived = false,
      String targetType = 'all',
      int? targetValue,
      String? targetUnit,
    }) => Habit(
      id: id,
      createdBy: 'u',
      title: id,
      frequencyType: isDaily ? 'daily' : 'specific_days',
      targetType: targetType,
      targetValue: targetValue,
      targetUnit: targetUnit,
      reminderTime: reminderTime,
      isDaily: isDaily,
      specificDays: specificDays,
      archived: archived,
      createdAt: now,
    );

    Future<List<NotifRequest>> run(
      List<Habit> habits, {
      String Function(String)? translator,
    }) => HabitNotificationSource(
      habits: () => habits,
      translator: translator ?? (key) => key,
    ).call(now, now.add(const Duration(hours: 20)));

    test('fires at the time the user picked', () async {
      final out = await run([habit('h1', reminderTime: '07:30')]);
      expect(out.single.when, DateTime(2026, 8, 11, 7, 30));
    });

    test(
      'states the habit\'s own target when it has a measurable one',
      () async {
        final out = await run([
          habit(
            'Lecture',
            reminderTime: '07:30',
            targetType: 'amount',
            targetValue: 10,
            targetUnit: 'pages',
          ),
        ], translator: fr);
        // The wording rotates day to day, so the assertion is about which
        // copy was chosen — the one carrying the target — not about which of
        // its three phrasings today happens to use.
        expect(
          out.single.body,
          fr(
            rotatedKey(kHabitDueBodyTargetKey, out.single.when),
          ).replaceAll('{target}', '10 pages'),
        );
        expect(out.single.body, contains('10 pages'));
      },
    );

    test(
      'states the deadline when the habit has no measurable target',
      () async {
        final out = await run([
          habit('Méditation', reminderTime: '07:30'),
        ], translator: fr);
        expect(out.single.body, fr(rotatedKey(kHabitDueBodyKey, out.single.when)));
      },
    );

    test(
      'ignores an amount target with no unit rather than reading "10"',
      () async {
        final out = await run([
          habit(
            'Pompes',
            reminderTime: '07:30',
            targetType: 'amount',
            targetValue: 10,
          ),
        ], translator: fr);
        expect(out.single.body, fr(rotatedKey(kHabitDueBodyKey, out.single.when)));
      },
    );

    test('skips habits with no reminder time', () async {
      expect(await run([habit('h1')]), isEmpty);
    });

    test('skips archived habits', () async {
      final out = await run([
        habit('h1', reminderTime: '07:30', archived: true),
      ]);
      expect(out, isEmpty);
    });

    test('caps the day, keeping the earliest', () async {
      // Built from the ceiling rather than around a hard-coded three, so
      // raising the cap keeps exercising the eviction instead of quietly
      // handing the test a list shorter than the limit it is meant to hit.
      const over = 2;
      final crowded = [
        for (var i = 0; i < HabitNotificationSource.maxPerDay + over; i++)
          habit('h$i', reminderTime: '07:${i.toString().padLeft(2, '0')}'),
      ];

      final out = await run(crowded);

      expect(out.length, HabitNotificationSource.maxPerDay);
      expect(
        out.map((r) => r.title),
        crowded.take(HabitNotificationSource.maxPerDay).map((h) => h.title),
        reason: 'the earliest reminders win — they are the ones tied to a routine',
      );
    });

    test('honours specific days using the stored 0=Sunday convention', () {
      // 2026-08-16 is a Sunday; the editor stores Sunday as 0.
      final sunday = DateTime(2026, 8, 16);
      expect(sunday.weekday, DateTime.sunday);

      final sundayHabit = habit('h1', isDaily: false, specificDays: [0]);
      expect(
        HabitNotificationSource.isScheduledOn(sundayHabit, sunday),
        isTrue,
      );

      final mondayHabit = habit('h2', isDaily: false, specificDays: [1]);
      expect(
        HabitNotificationSource.isScheduledOn(mondayHabit, sunday),
        isFalse,
      );
    });
  });
}
