import 'package:flutter/foundation.dart';

import 'access_config.dart';
import 'access_tier.dart';
import 'paid_feature.dart';

/// One calendar day on the clock of the device: from its midnight, included,
/// to the next one, excluded.
///
/// Free Blackout is rationed per day, and "a day" is the user's: someone who
/// starts a session at 23:59 has not used tomorrow's.
@immutable
class BlackoutDay {
  const BlackoutDay._(this.start, this.end);

  /// The day [moment] falls in.
  factory BlackoutDay.containing(DateTime moment) {
    final local = moment.toLocal();
    return BlackoutDay._(
      DateTime(local.year, local.month, local.day),
      // Built from the calendar, not by adding 24 hours: on the day the clocks
      // change, a day is 23 or 25 hours long.
      DateTime(local.year, local.month, local.day + 1),
    );
  }

  final DateTime start;
  final DateTime end;

  bool contains(DateTime moment) =>
      !moment.isBefore(start) && moment.isBefore(end);

  @override
  bool operator ==(Object other) =>
      other is BlackoutDay && other.start == start;

  @override
  int get hashCode => start.hashCode;
}

/// What a plan lets the user do with Blackout right now.
@immutable
class BlackoutAllowance {
  const BlackoutAllowance({
    this.maxMinutes,
    required this.canStartNow,
    this.nextAvailableAt,
  });

  /// The longest session, in minutes. Null: no limit.
  final int? maxMinutes;

  /// False once the day's sessions are used up.
  final bool canStartNow;

  /// When a session becomes available again (the next local midnight). Set only
  /// when [canStartNow] is false.
  final DateTime? nextAvailableAt;

  bool get isUnlimited => maxMinutes == null;

  bool allowsDuration(int minutes) => isUnlimited || minutes <= maxMinutes!;

  /// [minutes] brought back to the longest session allowed.
  int clampMinutes(int minutes) =>
      allowsDuration(minutes) ? minutes : maxMinutes!;
}

/// The rule for Blackout, free of any screen, network or storage: given a plan
/// and how many sessions the user already started today, what is allowed.
///
/// Free gets `blackoutFreeDailySessions` sessions a day of at most
/// `blackoutFreeMaxMinutes`; the plan that unlocks `blackoutUnlimited` and the
/// ones above get no limit at all.
///
/// A session counts the moment it is **started**, whether it is finished or
/// abandoned. Leaving a session early does not give the day's session back.
class BlackoutPolicy {
  BlackoutPolicy({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;

  DateTime get now => _clock();

  /// The day the clock is in.
  BlackoutDay get today => BlackoutDay.containing(_clock());

  /// How many of [startTimes] fall in today. A session is counted by when it
  /// began and by nothing else: how it ended is not an input.
  int countStartedToday(Iterable<DateTime> startTimes) {
    final day = today;
    return startTimes.where(day.contains).length;
  }

  BlackoutAllowance evaluate({
    required AccessTier tier,
    required int sessionsStartedToday,
    required AccessConfig config,
  }) {
    if (tier.atLeast(PaidFeature.blackoutUnlimited.requiredTier)) {
      return const BlackoutAllowance(canStartNow: true);
    }
    final canStart = sessionsStartedToday < config.blackoutFreeDailySessions;
    return BlackoutAllowance(
      maxMinutes: config.blackoutFreeMaxMinutes,
      canStartNow: canStart,
      nextAvailableAt: canStart ? null : today.end,
    );
  }
}
