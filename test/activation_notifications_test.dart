import 'package:ceo_os/core/models/user_models.dart';
import 'package:ceo_os/core/notifications/notification_catalog.dart';
import 'package:ceo_os/core/notifications/sources/activation_notifications.dart';
import 'package:ceo_os/core/providers/language_overrides.dart';
import 'package:flutter_test/flutter_test.dart';

/// The days that decide whether there is a user at all.
///
/// Every other source speaks to someone already using the app — it reminds you
/// of events you entered, habits you scheduled, a streak you built. So a user
/// who finished onboarding and put the phone down heard nothing, ever. This
/// source is the only one aimed at them, and its whole design is restraint:
/// three notifications and then silence, stopping the instant a first session
/// completes.
void main() {
  final en = kTranslationOverrides['en']!;

  final signup = DateTime(2026, 3, 2, 14, 30);

  WinStreak streak({
    int current = 0,
    int longest = 0,
    int completed = 0,
    String? lastSession,
  }) {
    return WinStreak(
      id: 'streak',
      createdBy: 'user',
      currentStreak: current,
      longestStreak: longest,
      totalCompletedSessions: completed,
      lastSessionDate: lastSession,
      createdAt: signup,
    );
  }

  ActivationNotificationSource source({
    bool knowsSignupDate = true,
    WinStreak? Function()? winStreak,
    Future<WinStreak?> Function()? winStreakOverride,
  }) {
    return ActivationNotificationSource(
      accountCreatedAt: () => knowsSignupDate ? signup : null,
      winStreak:
          winStreakOverride ??
          () async => winStreak == null ? streak() : winStreak(),
      translator: (key) => en[key] ?? key,
    );
  }

  /// The whole sequence, seen from the moment of signup.
  Future<List<NotifRequest>> wholeSequence(
    ActivationNotificationSource s,
  ) async {
    final out = <NotifRequest>[];
    for (var day = 0; day <= 15; day++) {
      final now = signup.add(Duration(days: day));
      out.addAll(await s.call(now, now.add(const Duration(hours: 72))));
    }
    // The rolling window overlaps, so the same day is offered more than once.
    final seen = <int>{};
    return out.where((r) => seen.add(r.id)).toList();
  }

  group('a user who has never run a session', () {
    test('hears from the app on every named day of the sequence', () async {
      final out = await wholeSequence(source());

      expect(
        out.map((r) => r.when.difference(signup).inDays),
        ActivationNotificationSource.sequence.map((s) => s.day),
      );
      expect(out.map((r) => r.kind).toSet(), {NotifKind.activationNudge});
    });

    test('keeps asking every week, with no last one', () async {
      // The sequence used to stop at day 7. Being forgotten costs more than
      // being insistent, so past the named days the ask simply keeps coming.
      final months = signup.add(const Duration(days: 200));
      final out = await source().call(
        months,
        months.add(const Duration(days: 30)),
      );

      expect(
        out,
        isNotEmpty,
        reason: 'an account silent for months must still be asked',
      );
      for (final request in out) {
        final day = request.when.difference(signup).inDays;
        expect(
          day % ActivationNotificationSource.recurringEveryDays,
          0,
          reason: 'the recurring ask lands on its weekly beat',
        );
      }
    });

    test('an account silent for years costs no more than a young one', () async {
      // The recurring ask jumps straight into the window rather than walking
      // day by day from signup.
      final years = signup.add(const Duration(days: 3000));
      final out = await source().call(years, years.add(const Duration(days: 8)));

      expect(out.length, lessThanOrEqualTo(2));
      expect(out, isNotEmpty);
    });

    test('always in the early evening', () async {
      final out = await wholeSequence(source());

      for (final request in out) {
        expect(request.when.hour, ActivationNotificationSource.fireHour);
      }
    });

    test('with copy, not a raw translation key', () async {
      final out = await wholeSequence(source());

      for (final request in out) {
        expect(request.title, isNotEmpty);
        expect(request.body, isNotEmpty);
        expect(request.title.startsWith('notif_'), isFalse);
        expect(request.body.startsWith('notif_'), isFalse);
      }
    });

    test('never announces that it is giving up', () async {
      // Saying "I will stop asking after this one" is the one line that
      // guarantees nothing happens next: it tells the user the reminders are
      // over, and excuses them from this one too.
      final surrender = RegExp(
        r'stop asking|last reminder|dernier rappel|arrête de te',
        caseSensitive: false,
      );
      for (final key in en.keys.where((k) => k.startsWith('notif_activation'))) {
        expect(
          surrender.hasMatch(en[key]!),
          isFalse,
          reason: '$key gives the user permission to ignore the app',
        );
      }
    });
  });

  group('stops for good once a session lands', () {
    test('a streak running right now', () async {
      final s = source(winStreak: () => streak(current: 2, completed: 2));
      expect(await wholeSequence(s), isEmpty);
    });

    test('a streak that was broken, but existed', () async {
      // Someone who ran ten sessions last month and lapsed is not someone to
      // tell "you have never started" — the current streak is back to zero but
      // the totals remember.
      final s = source(winStreak: () => streak(longest: 10, completed: 10));
      expect(await wholeSequence(s), isEmpty);
    });

    test('a single session, with nothing else on the record', () async {
      final s = source(winStreak: () => streak(lastSession: '2026-03-03'));
      expect(await wholeSequence(s), isEmpty);
    });
  });

  group('says nothing rather than something wrong', () {
    test('when the streak cannot be read', () async {
      // Sending "zero sessions" to someone who has run one is the worst thing
      // this source could do, and a failed read is exactly when it would.
      final s = source(winStreakOverride: () async => throw Exception('offline'));
      expect(await wholeSequence(s), isEmpty);
    });

    test('when the account has no known creation date', () async {
      final s = source(knowsSignupDate: false);
      expect(await wholeSequence(s), isEmpty);
    });

    test('when the streak row does not exist yet', () async {
      // No row is the normal state for a brand-new account — that is a user to
      // reach, not a read to distrust.
      final s = source(winStreakOverride: () async => null);
      expect(
        (await wholeSequence(s)).length,
        ActivationNotificationSource.sequence.length,
      );
    });
  });

  test('never fires for a day already past', () async {
    // Signup is at 14:30 and the ask fires at 19:00, so "day 5 has passed"
    // means the evening of day 5, not the afternoon.
    final now = DateTime(
      signup.year,
      signup.month,
      signup.day,
      ActivationNotificationSource.fireHour + 1,
    ).add(const Duration(days: 5));
    final out = await source().call(now, now.add(const Duration(hours: 72)));

    final days = out.map((r) => r.when.difference(signup).inDays).toList();
    expect(days, everyElement(greaterThan(5)));
    expect(days, contains(7));
  });
}
