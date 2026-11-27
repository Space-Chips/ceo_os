import 'package:ceo_os/core/services/win_streak_math.dart';
import 'package:flutter_test/flutter_test.dart';

/// The clock is injected everywhere below: a streak test that reads
/// DateTime.now() passes in the morning and fails at midnight.
void main() {
  // A fixed "today" every case is written against.
  final now = DateTime(2026, 8, 17, 14, 30);

  DateTime day(int d, {int hour = 20, int minute = 0}) =>
      DateTime(2026, 8, d, hour, minute);

  WinStreakTally tally(
    List<DateTime> completed, {
    int failed = 0,
    DateTime? at,
  }) => computeWinStreak(
    completedEndTimes: completed,
    completedCount: completed.length,
    failedCount: failed,
    now: at ?? now,
  );

  group('consecutive days', () {
    test('three days in a row ending today count as a streak of three', () {
      final result = tally([day(15), day(16), day(17)]);

      expect(result.currentStreak, 3);
      expect(result.longestStreak, 3);
      expect(result.lastSessionDate, '2026-08-17');
    });

    test('a run is measured in days even when the order is shuffled', () {
      final result = tally([day(17), day(15), day(16)]);

      expect(result.currentStreak, 3);
    });
  });

  group('gaps', () {
    test('a missing day cuts the current streak back to the days after it', () {
      // 12, 13 — nothing on the 14th — then 15, 16, 17.
      final result = tally([day(12), day(13), day(15), day(16), day(17)]);

      expect(result.currentStreak, 3);
      expect(result.longestStreak, 3);
    });

    test('the longest streak survives a lapse the current one does not', () {
      // A four-day run in the past, then a single day today.
      final result = tally([day(1), day(2), day(3), day(4), day(17)]);

      expect(result.currentStreak, 1);
      expect(result.longestStreak, 4);
    });
  });

  group('the day after', () {
    test('a session yesterday and none today keeps the streak alive', () {
      // Nothing today yet — the user still has until midnight.
      final result = tally([day(15), day(16)]);

      expect(result.currentStreak, 2);
      expect(result.lastSessionDate, '2026-08-16');
    });

    test('a full day missed kills the current streak but not the record', () {
      // Last session on the 15th, so the 16th passed empty.
      final result = tally([day(14), day(15)]);

      expect(result.currentStreak, 0);
      expect(result.longestStreak, 2);
      expect(result.lastSessionDate, '2026-08-15');
    });
  });

  group('same day', () {
    test('two sessions on one day count as one day', () {
      final result = tally([
        day(17, hour: 9),
        day(17, hour: 14),
        day(17, hour: 21),
      ]);

      expect(result.currentStreak, 1);
      expect(result.longestStreak, 1);
      // Sessions are still counted as sessions, unlike the streak itself.
      expect(result.totalCompleted, 3);
    });

    test('duplicates never inflate a run', () {
      final result = tally([day(16), day(16), day(17), day(17)]);

      expect(result.currentStreak, 2);
    });
  });

  group('midnight', () {
    test('a session that ends after midnight belongs to the new day', () {
      // Started the evening of the 16th, finished at 00:10 on the 17th.
      final result = tally([day(15), day(16), day(17, hour: 0, minute: 10)]);

      expect(result.currentStreak, 3);
      expect(result.lastSessionDate, '2026-08-17');
    });

    test('a session ending at 23:59 stays on its own day', () {
      final result = tally([day(16, hour: 23, minute: 59)]);

      expect(result.lastSessionDate, '2026-08-16');
      expect(result.currentStreak, 1);
    });
  });

  group('empty and failed', () {
    test('no completed session means no streak at all', () {
      final result = tally([], failed: 4);

      expect(result.currentStreak, 0);
      expect(result.longestStreak, 0);
      expect(result.lastSessionDate, isNull);
      expect(result.totalFailed, 4);
    });

    test('failed sessions never feed the streak', () {
      // Only the 17th completed; the failures are counted but earn no day.
      final result = tally([day(17)], failed: 9);

      expect(result.currentStreak, 1);
      expect(result.totalCompleted, 1);
      expect(result.totalFailed, 9);
    });
  });

  group('daylight saving', () {
    test('a run across the spring-forward night stays unbroken', () {
      // In Europe/Paris the clocks jump on 2026-03-29, making that local day
      // 23 hours long. Day arithmetic done on local DateTimes truncates that
      // to a zero-day gap and silently drops a day from the run.
      final result = computeWinStreak(
        completedEndTimes: [
          DateTime(2026, 3, 28, 21),
          DateTime(2026, 3, 29, 21),
          DateTime(2026, 3, 30, 21),
        ],
        completedCount: 3,
        failedCount: 0,
        now: DateTime(2026, 3, 30, 23),
      );

      expect(result.currentStreak, 3);
      expect(result.longestStreak, 3);
    });

    test('a run across the autumn fall-back night stays unbroken', () {
      // 2026-10-25 is 25 hours long in Europe/Paris.
      final result = computeWinStreak(
        completedEndTimes: [
          DateTime(2026, 10, 24, 21),
          DateTime(2026, 10, 25, 21),
          DateTime(2026, 10, 26, 21),
        ],
        completedCount: 3,
        failedCount: 0,
        now: DateTime(2026, 10, 26, 23),
      );

      expect(result.currentStreak, 3);
    });
  });

  group('formatStreakDay', () {
    test('pads month and day to the stored yyyy-MM-dd shape', () {
      expect(formatStreakDay(DateTime(2026, 1, 5)), '2026-01-05');
    });
  });
}
