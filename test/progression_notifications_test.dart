import 'package:ceo_os/core/models/user_models.dart';
import 'package:ceo_os/core/notifications/notification_catalog.dart';
import 'package:ceo_os/core/notifications/sources/progression_notifications.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Well before the 20:00 reminder, so the default case has it still ahead.
  final now = DateTime(2026, 8, 11, 9);
  final horizon = now.add(const Duration(hours: 72));

  String dayKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  WinStreak streak({required int current, String? lastSessionDate}) =>
      WinStreak(
        id: 'ws',
        createdBy: 'u',
        currentStreak: current,
        lastSessionDate: lastSessionDate,
        createdAt: now,
      );

  ProgressionNotificationSource source(
    WinStreak? value, {
    Future<WinStreak?> Function()? override,
  }) => ProgressionNotificationSource(
    winStreak: override ?? () async => value,
    translator: (key) => key,
  );

  test(
    'reminds at 20:00 when a streak is running and today is unvalidated',
    () async {
      final out = await source(
        streak(
          current: 12,
          lastSessionDate: dayKey(now.subtract(const Duration(days: 1))),
        ),
      ).call(now, horizon);

      expect(out.single.kind, NotifKind.streakAtRisk);
      expect(
        out.single.when,
        DateTime(2026, 8, 11, ProgressionNotificationSource.atRiskHour),
      );
    },
  );

  test('stays silent once today has been validated', () async {
    final out = await source(
      streak(current: 12, lastSessionDate: dayKey(now)),
    ).call(now, horizon);

    expect(out, isEmpty);
  });

  test('stays silent when there is no streak to lose', () async {
    final out = await source(streak(current: 0)).call(now, horizon);
    expect(out, isEmpty);
  });

  test('stays silent when no streak row exists yet', () async {
    expect(await source(null).call(now, horizon), isEmpty);
  });

  test('does not schedule once 20:00 has passed', () async {
    final evening = DateTime(2026, 8, 11, 21);
    final out = await source(
      streak(
        current: 5,
        lastSessionDate: dayKey(evening.subtract(const Duration(days: 1))),
      ),
    ).call(evening, evening.add(const Duration(hours: 72)));

    expect(out, isEmpty);
  });

  test(
    'schedules only today, never a future day whose count is unknown',
    () async {
      final out = await source(
        streak(
          current: 3,
          lastSessionDate: dayKey(now.subtract(const Duration(days: 1))),
        ),
      ).call(now, horizon);

      expect(out.length, 1);
      expect(out.single.entityKey, dayKey(now));
    },
  );

  test('a failing streak lookup yields nothing rather than throwing', () async {
    final out = await source(
      null,
      override: () async => throw Exception('offline'),
    ).call(now, horizon);

    expect(out, isEmpty);
  });
}
