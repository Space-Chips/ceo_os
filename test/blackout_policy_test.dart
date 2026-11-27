import 'package:ceo_os/core/access/access_config.dart';
import 'package:ceo_os/core/access/access_tier.dart';
import 'package:ceo_os/core/access/blackout_policy.dart';
import 'package:ceo_os/core/repositories/ceo_mode_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// Free Blackout is one session a day of at most 30 minutes; Pro and God have no
/// limit. The rule is pure, so it is tested with a clock the test holds.
///
/// Times are built in the device's own zone (`DateTime(...)`, not `.utc`): the
/// day is the user's, and these tests must pass whatever zone they run in.
void main() {
  // A day away from every daylight-saving change.
  final yesterday2359 = DateTime(2026, 10, 9, 23, 59);
  final today0000 = DateTime(2026, 10, 10);
  final today0001 = DateTime(2026, 10, 10, 0, 1);
  final today0800 = DateTime(2026, 10, 10, 8);
  final tomorrow0000 = DateTime(2026, 10, 11);

  const defaults = AccessConfig();

  BlackoutPolicy policyAt(DateTime now) => BlackoutPolicy(clock: () => now);

  /// What the policy says for [tier] when the user already started [starts].
  BlackoutAllowance allowanceAt(
    DateTime now, {
    required AccessTier tier,
    List<DateTime> starts = const [],
    AccessConfig config = defaults,
  }) {
    final policy = policyAt(now);
    return policy.evaluate(
      tier: tier,
      sessionsStartedToday: policy.countStartedToday(starts),
      config: config,
    );
  }

  group('free plan', () {
    test('no session today: can start, 30 minutes at most', () {
      final allowance = allowanceAt(
        DateTime(2026, 10, 10, 12),
        tier: AccessTier.free,
      );

      expect(allowance.canStartNow, isTrue);
      expect(allowance.maxMinutes, 30);
      expect(allowance.nextAvailableAt, isNull);
      expect(allowance.isUnlimited, isFalse);
    });

    test('a session started at 23:59 yesterday does not use today', () {
      final allowance = allowanceAt(
        today0001,
        tier: AccessTier.free,
        starts: [yesterday2359],
      );

      expect(allowance.canStartNow, isTrue);
      expect(allowance.maxMinutes, 30);
    });

    test(
      'a session started at 00:01 today uses it until the next midnight',
      () {
        final allowance = allowanceAt(
          DateTime(2026, 10, 10, 15, 30),
          tier: AccessTier.free,
          starts: [today0001],
        );

        expect(allowance.canStartNow, isFalse);
        expect(allowance.nextAvailableAt, tomorrow0000);
        expect(allowance.maxMinutes, 30);
      },
    );

    test('an abandoned session still counts: only when it began matters', () {
      // Started at 08:00, given up a minute later. Nothing about how it ended
      // is an input: the policy is given when sessions began, and that is all.
      final allowance = allowanceAt(
        DateTime(2026, 10, 10, 20),
        tier: AccessTier.free,
        starts: [today0800],
      );

      expect(allowance.canStartNow, isFalse);
      expect(allowance.nextAvailableAt, tomorrow0000);
    });

    test('the next session opens at midnight, local time', () {
      final allowance = allowanceAt(
        DateTime(2026, 10, 10, 23, 59, 30),
        tier: AccessTier.free,
        starts: [DateTime(2026, 10, 10, 23, 59)],
      );

      expect(allowance.canStartNow, isFalse);
      expect(allowance.nextAvailableAt, tomorrow0000);

      // And a minute later it is a new day with nothing started in it.
      final nextDay = allowanceAt(
        DateTime(2026, 10, 11, 0, 0, 30),
        tier: AccessTier.free,
        starts: [DateTime(2026, 10, 10, 23, 59)],
      );
      expect(nextDay.canStartNow, isTrue);
    });

    test(
      'the day runs from midnight included to the next midnight excluded',
      () {
        final policy = policyAt(DateTime(2026, 10, 10, 12));

        expect(policy.countStartedToday([today0000]), 1);
        expect(policy.countStartedToday([tomorrow0000]), 0);
        expect(
          policy.countStartedToday([
            yesterday2359,
            today0000,
            today0800,
            tomorrow0000,
          ]),
          2,
        );
      },
    );

    test('the day follows the calendar across the end of a month', () {
      final day = BlackoutDay.containing(DateTime(2026, 10, 31, 22));

      expect(day.start, DateTime(2026, 10, 31));
      expect(day.end, DateTime(2026, 11, 1));
    });

    test('a moment given in UTC is placed in the local day it falls in', () {
      final policy = policyAt(DateTime(2026, 10, 10, 12));

      // The same instants, written in UTC, as the server hands them back.
      expect(policy.countStartedToday([today0800.toUtc()]), 1);
      expect(policy.countStartedToday([yesterday2359.toUtc()]), 0);
    });

    test('other config values are respected: 2 sessions, 45 minutes', () {
      const config = AccessConfig(
        blackoutFreeDailySessions: 2,
        blackoutFreeMaxMinutes: 45,
      );
      final now = DateTime(2026, 10, 10, 12);

      final one = allowanceAt(
        now,
        tier: AccessTier.free,
        starts: [today0800],
        config: config,
      );
      expect(one.canStartNow, isTrue);
      expect(one.maxMinutes, 45);

      final two = allowanceAt(
        now,
        tier: AccessTier.free,
        starts: [today0800, DateTime(2026, 10, 10, 10)],
        config: config,
      );
      expect(two.canStartNow, isFalse);
      expect(two.maxMinutes, 45);
      expect(two.nextAvailableAt, tomorrow0000);
    });

    test('a config of no free session at all never lets one start', () {
      final allowance = allowanceAt(
        DateTime(2026, 10, 10, 12),
        tier: AccessTier.free,
        config: const AccessConfig(blackoutFreeDailySessions: 0),
      );

      expect(allowance.canStartNow, isFalse);
    });

    test('durations beyond the limit are not allowed and are brought back', () {
      final allowance = allowanceAt(
        DateTime(2026, 10, 10, 12),
        tier: AccessTier.free,
      );

      expect(allowance.allowsDuration(15), isTrue);
      expect(allowance.allowsDuration(30), isTrue);
      expect(allowance.allowsDuration(45), isFalse);
      expect(allowance.allowsDuration(240), isFalse);
      expect(allowance.clampMinutes(120), 30);
      expect(allowance.clampMinutes(15), 15);
    });
  });

  group('paid plans', () {
    for (final tier in [AccessTier.pro, AccessTier.god]) {
      test('${tier.name}: no limit, whatever the hour or the history', () {
        // Five sessions already today, at every hour of the day.
        final starts = [
          for (var hour = 1; hour <= 5; hour++)
            DateTime(2026, 10, 10, hour, 30),
        ];
        for (final now in [
          today0001,
          DateTime(2026, 10, 10, 12),
          DateTime(2026, 10, 10, 23, 59),
        ]) {
          final allowance = allowanceAt(now, tier: tier, starts: starts);

          expect(allowance.canStartNow, isTrue, reason: '$tier at $now');
          expect(allowance.maxMinutes, isNull);
          expect(allowance.isUnlimited, isTrue);
          expect(allowance.nextAvailableAt, isNull);
          expect(allowance.allowsDuration(240), isTrue);
          expect(allowance.clampMinutes(240), 240);
        }
      });
    }

    test('the config limits are for the free plan only', () {
      final allowance = allowanceAt(
        DateTime(2026, 10, 10, 12),
        tier: AccessTier.pro,
        starts: [today0800],
        config: const AccessConfig(
          blackoutFreeDailySessions: 1,
          blackoutFreeMaxMinutes: 15,
        ),
      );

      expect(allowance.canStartNow, isTrue);
      expect(allowance.maxMinutes, isNull);
    });
  });

  group('instantForDatabase', () {
    test('keeps the exact instant, with the offset of the device', () {
      final moment = DateTime(2026, 10, 10, 23, 30, 15);

      final written = instantForDatabase(moment);

      expect(
        written,
        matches(RegExp(r'^2026-10-10T23:30:15\.\d+[+-]\d{2}:\d{2}$')),
      );
      expect(DateTime.parse(written).isAtSameMomentAs(moment), isTrue);
    });

    test('a moment given in UTC is written as the same instant', () {
      final moment = DateTime.utc(2026, 10, 10, 21, 30);

      expect(
        DateTime.parse(instantForDatabase(moment)).isAtSameMomentAs(moment),
        isTrue,
      );
    });

    test(
      'the day window the app asks for matches the day the policy counts',
      () {
        // What the query is bounded by is the local midnight, as an instant.
        final day = BlackoutDay.containing(DateTime(2026, 10, 10, 12));

        expect(
          DateTime.parse(
            instantForDatabase(day.start),
          ).isAtSameMomentAs(DateTime(2026, 10, 10)),
          isTrue,
        );
      },
    );
  });
}
