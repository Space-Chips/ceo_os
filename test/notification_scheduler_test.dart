import 'package:ceo_os/core/notifications/notification_catalog.dart';
import 'package:ceo_os/core/notifications/notification_prefs.dart';
import 'package:ceo_os/core/notifications/notification_scheduler.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Covers [NotificationScheduler.select] — the filtering and budget logic that
/// decides what actually reaches the OS. Pure, so no plugin is exercised.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late NotificationPrefs prefs;
  late NotificationScheduler scheduler;

  final now = DateTime(2026, 8, 11, 9);
  final horizon = now.add(NotificationScheduler.window);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = NotificationPrefs();
    await prefs.load();
    scheduler = NotificationScheduler(
      plugin: FlutterLocalNotificationsPlugin(),
      prefs: prefs,
      translator: (key) => key,
    );
  });

  NotifRequest req(NotifKind kind, String entityKey, DateTime when) =>
      NotifRequest(
        kind: kind,
        entityKey: entityKey,
        title: entityKey,
        body: entityKey,
        when: when,
      );

  List<NotifRequest> select(List<NotifRequest> candidates) =>
      scheduler.select(candidates, now: now, horizon: horizon);

  test('drops candidates in the past and beyond the window', () {
    final kept = select([
      req(
        NotifKind.agendaEventSoon,
        'past',
        now.subtract(const Duration(hours: 1)),
      ),
      req(NotifKind.agendaEventSoon, 'soon', now.add(const Duration(hours: 2))),
      req(
        NotifKind.agendaEventSoon,
        'far',
        horizon.add(const Duration(hours: 1)),
      ),
    ]);

    expect(kept.map((r) => r.title), ['soon']);
  });

  test('drops candidates on a muted channel', () async {
    await prefs.setChannelEnabled(NotifChannel.agenda, false);

    final kept = select([
      req(NotifKind.agendaEventSoon, 'a', now.add(const Duration(hours: 2))),
    ]);

    expect(kept, isEmpty);
  });

  test('drops non-P0 candidates inside quiet hours', () {
    // Default quiet hours are 22:00 → 07:00.
    final kept = select([
      req(NotifKind.agendaEventSoon, 'night', DateTime(2026, 8, 11, 23)),
      req(NotifKind.agendaEventSoon, 'morning', DateTime(2026, 8, 11, 10)),
    ]);

    expect(kept.map((r) => r.title), ['morning']);
  });

  test('caps non-P0 notifications per calendar day', () async {
    await prefs.setDailyCap(2);

    final kept = select([
      for (var i = 0; i < 5; i++)
        req(
          NotifKind.agendaEventSoon,
          'day1-$i',
          DateTime(2026, 8, 11, 10 + i),
        ),
      for (var i = 0; i < 5; i++)
        req(
          NotifKind.agendaEventSoon,
          'day2-$i',
          DateTime(2026, 8, 12, 10 + i),
        ),
    ]);

    expect(kept.length, 4); // 2 per day, 2 days
    expect(kept.where((r) => r.when.day == 11).length, 2);
    expect(kept.where((r) => r.when.day == 12).length, 2);
  });

  test('keeps the earliest occurrence when the same entity repeats', () {
    final kept = select([
      req(NotifKind.agendaEventSoon, 'same', now.add(const Duration(hours: 5))),
      req(NotifKind.agendaEventSoon, 'same', now.add(const Duration(hours: 2))),
    ]);

    expect(kept.length, 1);
    expect(kept.single.when, now.add(const Duration(hours: 2)));
  });

  test('never exceeds the total budget', () async {
    await prefs.setDailyCap(20);

    final kept = select([
      for (var i = 0; i < 200; i++)
        req(
          NotifKind.agendaEventSoon,
          'e$i',
          now.add(Duration(minutes: 30 + i * 5)),
        ),
    ]);

    expect(kept.length, lessThanOrEqualTo(NotificationScheduler.totalBudget));
  });

  test('the daily cap keeps the streak reminder over habit reminders', () async {
    // Pinned rather than read from the default: this test is about which
    // notification survives a full day, not about how full a day is allowed to
    // get. Raising the default must not quietly stop exercising the eviction.
    await prefs.setDailyCap(5);

    final kept = select([
      req(NotifKind.habitDue, 'h1', DateTime(2026, 8, 11, 17)),
      req(NotifKind.agendaMorning, 'digest', DateTime(2026, 8, 11, 18)),
      req(NotifKind.habitDue, 'h2', DateTime(2026, 8, 11, 18, 30)),
      req(NotifKind.habitDue, 'h3', DateTime(2026, 8, 11, 19)),
      req(NotifKind.agendaEventSoon, 'e1', DateTime(2026, 8, 11, 19, 30)),
      req(NotifKind.streakAtRisk, 'streak', DateTime(2026, 8, 11, 20)),
    ]);

    expect(kept.length, 5);
    expect(
      kept.any((r) => r.kind == NotifKind.streakAtRisk),
      isTrue,
      reason: 'the streak reminder must survive an ordinary day',
    );
    // The event reminder is the one that gives way, not the streak.
    expect(kept.any((r) => r.kind == NotifKind.agendaEventSoon), isFalse);
  });

  test('blocking resuming outranks everything else in its tier', () async {
    await prefs.setDailyCap(1);

    final kept = select([
      req(NotifKind.streakAtRisk, 'streak', DateTime(2026, 8, 11, 20)),
      req(NotifKind.pauseEnding, 'pause', DateTime(2026, 8, 11, 21)),
    ]);

    expect(kept.map((r) => r.kind), [NotifKind.pauseEnding]);
  });

  test('precedence never overrides tier', () async {
    await prefs.setDailyCap(1);

    // habitDue has the worse precedence but the better tier, so it wins.
    final kept = select([
      req(NotifKind.agendaEveningSummary, 'p2', DateTime(2026, 8, 11, 17)),
      req(NotifKind.habitDue, 'p1', DateTime(2026, 8, 11, 19)),
    ]);

    expect(kept.map((r) => r.kind), [NotifKind.habitDue]);
  });

  test('orders by tier before time so lower tiers are evicted first', () {
    final kept = select([
      req(
        NotifKind.agendaEveningSummary,
        'p2',
        now.add(const Duration(hours: 1)),
      ),
      req(NotifKind.agendaEventSoon, 'p1', now.add(const Duration(hours: 8))),
    ]);

    expect(kept.map((r) => r.title), ['p1', 'p2']);
  });
}
