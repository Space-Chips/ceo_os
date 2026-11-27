import '../../models/user_models.dart';
import '../../utils/app_logger.dart';
import '../notification_catalog.dart';
import '../notification_scheduler.dart';

/// The first days, for someone who has never run a session.
///
/// Every other source in this app speaks to a user who is already using it: it
/// reminds you of events you entered, habits you scheduled, a streak you built.
/// Which meant the days that decide whether there is a user at all were silent.
/// Someone could finish onboarding, put the phone down, and hear nothing ever
/// again — the one stretch where a notification is unambiguously worth sending.
///
/// Three notifications, then silence forever. The count is the whole design:
/// this app's argument is that your phone manipulates you, so a nagging
/// activation drip would cost more than the installs it recovers. Three is
/// enough to be heard and few enough to stay honest — and the last one says out
/// loud that it is the last, because it is.
///
/// It stops the moment a first session completes. Not "converts to a different
/// message" — stops: from then on the streak source has something real to
/// protect and speaks instead.
class ActivationNotificationSource {
  ActivationNotificationSource({
    required DateTime? Function() accountCreatedAt,
    required Future<WinStreak?> Function() winStreak,
    required NotifTranslator translator,
  }) : _accountCreatedAt = accountCreatedAt,
       _winStreak = winStreak,
       _t = translator;

  static const String sourceId = 'activation';

  /// Days after signup, and the copy each one carries.
  ///
  /// Spread rather than consecutive: day 2 would still be the same silence the
  /// user chose on day 1, and a reminder that arrives before anything has
  /// changed reads as pestering. A week is the outer edge of when someone still
  /// remembers installing this.
  static const List<({int day, String titleKey, String bodyKey})> sequence = [
    (
      day: 1,
      titleKey: 'notif_activation_d1_title',
      bodyKey: 'notif_activation_d1_body',
    ),
    (
      day: 3,
      titleKey: 'notif_activation_d3_title',
      bodyKey: 'notif_activation_d3_body',
    ),
    (
      day: 5,
      titleKey: 'notif_activation_d5_title',
      bodyKey: 'notif_activation_d5_body',
    ),
    (
      day: 7,
      titleKey: 'notif_activation_d7_title',
      bodyKey: 'notif_activation_d7_body',
    ),
    (
      day: 10,
      titleKey: 'notif_activation_d10_title',
      bodyKey: 'notif_activation_d10_body',
    ),
    (
      day: 14,
      titleKey: 'notif_activation_d14_title',
      bodyKey: 'notif_activation_d14_body',
    ),
  ];

  /// After the named days, the ask keeps coming — weekly, for as long as the
  /// account has never run a session.
  ///
  /// The sequence used to stop at day 7, and its last line said so out loud.
  /// Announcing that you are giving up is the one thing that guarantees nothing
  /// happens afterwards: it tells the user the reminders are over, and it hands
  /// them permission to ignore this one too. An app nobody opens is not saved by
  /// good manners.
  static const int recurringEveryDays = 7;

  /// Bodies for the recurring ask, rotated so a weekly reminder does not become
  /// the same sentence forever. Each one opens on the count of days, which is
  /// the only thing that changes — and the only thing that stings.
  static const List<({String titleKey, String bodyKey})> recurring = [
    (
      titleKey: 'notif_activation_again_1_title',
      bodyKey: 'notif_activation_again_1_body',
    ),
    (
      titleKey: 'notif_activation_again_2_title',
      bodyKey: 'notif_activation_again_2_body',
    ),
    (
      titleKey: 'notif_activation_again_3_title',
      bodyKey: 'notif_activation_again_3_body',
    ),
  ];

  /// Early evening. Late enough that the day has happened and can be reported
  /// on, an hour before the streak reminder's slot so the two never stack —
  /// though by construction they cannot both apply.
  static const int fireHour = 19;

  final DateTime? Function() _accountCreatedAt;
  final Future<WinStreak?> Function() _winStreak;
  final NotifTranslator _t;

  Future<List<NotifRequest>> call(DateTime now, DateTime horizon) async {
    final createdAt = _accountCreatedAt();
    if (createdAt == null) return const [];

    final WinStreak? streak;
    try {
      streak = await _winStreak();
    } catch (e) {
      AppLogger.error('activation notifications: win streak', e);
      // Silence beats guessing. Sending "zero sessions" to someone who has run
      // one is the single worst thing this source could do, and a failed read
      // is exactly when that would happen.
      return const [];
    }

    if (hasActivated(streak)) return const [];

    final signupDay = DateTime(createdAt.year, createdAt.month, createdAt.day);
    final requests = <NotifRequest>[];
    for (final step in sequence) {
      final fireAt = DateTime(
        signupDay.year,
        signupDay.month,
        signupDay.day,
        fireHour,
      ).add(Duration(days: step.day));
      if (!fireAt.isAfter(now) || fireAt.isAfter(horizon)) continue;
      requests.add(
        NotifRequest(
          kind: NotifKind.activationNudge,
          entityKey: 'd${step.day}',
          title: _t(step.titleKey),
          body: _t(step.bodyKey),
          when: fireAt,
        ),
      );
    }

    requests.addAll(_recurring(signupDay, now, horizon));
    return requests;
  }

  /// The weekly ask, from the day after the named sequence ends until the user
  /// finally runs a session.
  ///
  /// Jumps straight to the days inside the window instead of walking from day
  /// one: an account that has been silent for two years must cost the same
  /// handful of iterations as one silent for two weeks.
  Iterable<NotifRequest> _recurring(
    DateTime signupDay,
    DateTime now,
    DateTime horizon,
  ) sync* {
    var day = sequence.last.day + recurringEveryDays;
    final elapsed = now.difference(signupDay).inDays;
    if (elapsed > day) {
      day += ((elapsed - day) ~/ recurringEveryDays) * recurringEveryDays;
    }

    while (true) {
      final fireAt = DateTime(
        signupDay.year,
        signupDay.month,
        signupDay.day,
        fireHour,
      ).add(Duration(days: day));
      if (fireAt.isAfter(horizon)) return;
      if (fireAt.isAfter(now)) {
        final step = recurring[(day ~/ recurringEveryDays) % recurring.length];
        yield NotifRequest(
          kind: NotifKind.activationNudge,
          entityKey: 'd$day',
          title: _t(step.titleKey),
          body: _t(step.bodyKey).replaceAll('{days}', '$day'),
          when: fireAt,
        );
      }
      day += recurringEveryDays;
    }
  }

  /// Whether the user has ever finished a session.
  ///
  /// Read from the totals rather than the current streak: a streak resets to
  /// zero after a missed day, and someone who ran ten sessions last month is
  /// not someone to tell "you have never started".
  static bool hasActivated(WinStreak? streak) {
    if (streak == null) return false;
    return streak.totalCompletedSessions > 0 ||
        streak.currentStreak > 0 ||
        streak.longestStreak > 0 ||
        (streak.lastSessionDate?.trim().isNotEmpty ?? false);
  }
}
