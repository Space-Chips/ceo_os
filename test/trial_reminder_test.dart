import 'package:ceo_os/core/notifications/notification_catalog.dart';
import 'package:ceo_os/core/notifications/notification_prefs.dart';
import 'package:ceo_os/core/notifications/notification_scheduler.dart';
import 'package:ceo_os/core/notifications/sources/trial_notifications.dart';
import 'package:ceo_os/core/providers/language_overrides.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The paywall promises "day 5: we remind you". These tests hold the app to it:
/// the reminder must survive the filters that thin every other notification,
/// and must only ever be sent for a trial that is really about to convert.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late NotificationPrefs prefs;
  late NotificationScheduler scheduler;

  // Trial bought on 6 Oct at 14:30 → first charge 20 Oct, reminder 18 Oct.
  final now = DateTime(2026, 10, 6, 14, 30);
  final horizon = now.add(NotificationScheduler.window);
  final charge = DateTime(2026, 10, 20, 14, 30);
  final reminderAt = DateTime(2026, 10, 18, 14, 30);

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

  NotifTranslator translatorFor(String locale) {
    final table = kTranslationOverrides[locale]!;
    return (key) => table[key] ?? key;
  }

  TrialNotificationSource source(
    TrialSnapshot? snapshot, {
    String locale = 'fr',
    String? price = '7,99 €/mois',
  }) => TrialNotificationSource(
    snapshot: () async => snapshot,
    translator: translatorFor(locale),
    priceFor: (_) => price,
  );

  TrialSnapshot trial({
    bool isActive = true,
    PeriodType periodType = PeriodType.trial,
    bool willRenew = true,
    DateTime? expiration,
  }) => TrialSnapshot(
    isActive: isActive,
    periodType: periodType,
    willRenew: willRenew,
    expiration: expiration ?? charge,
    productIdentifier: 'wakeapp.premium.monthly',
  );

  group('the reminder survives what thins other notifications', () {
    test('it is kept 5 days out while an ordinary notification that far out is dropped', () {
      expect(reminderAt.isAfter(horizon), isTrue, reason: 'premise: beyond 72 h');
      final kept = select([
        req(NotifKind.trialEnding, 'trial', reminderAt),
        req(NotifKind.streakAtRisk, 'streak', reminderAt),
      ]);
      expect(kept.map((r) => r.kind), [NotifKind.trialEnding]);
    });

    test('muting the channel it sits in does not silence it', () async {
      await prefs.setChannelEnabled(NotifChannel.progression, false);
      final kept = select([
        req(NotifKind.trialEnding, 'trial', reminderAt),
        req(NotifKind.streakAtRisk, 'streak', now.add(const Duration(hours: 5))),
      ]);
      expect(kept.map((r) => r.kind), [NotifKind.trialEnding]);
    });

    test('quiet hours do not hold it back', () async {
      await prefs.setQuietHours(start: 12, end: 16);
      final kept = select([
        req(NotifKind.trialEnding, 'trial', reminderAt),
        req(NotifKind.agendaEventSoon, 'event', now.add(const Duration(hours: 1))),
      ]);
      expect(prefs.isQuiet(reminderAt), isTrue, reason: 'premise');
      expect(kept.map((r) => r.kind), [NotifKind.trialEnding]);
    });

    test('the daily cap neither counts it nor cuts it', () async {
      await prefs.setDailyCap(1);
      final day = DateTime(2026, 10, 7, 10);
      final kept = select([
        req(NotifKind.trialEnding, 'trial', DateTime(2026, 10, 7, 16)),
        req(NotifKind.agendaEventSoon, 'a', day),
        req(NotifKind.habitDue, 'b', day.add(const Duration(hours: 1))),
      ]);
      expect(kept.any((r) => r.kind == NotifKind.trialEnding), isTrue);
      expect(
        kept.where((r) => r.kind != NotifKind.trialEnding),
        hasLength(1),
        reason: 'a cap of 1 still limits the ordinary notifications that day',
      );
    });

    test('only the trial reminder is exempt — the exemption is not a loophole', () {
      final exempt = kNotifCatalog.entries
          .where((e) => e.value.transactional)
          .map((e) => e.key)
          .toList();
      expect(exempt, [NotifKind.trialEnding]);
      expect(kNotifCatalog[NotifKind.trialEnding]!.route, '/upgrade');
    });
  });

  group('the source only warns about a trial that will really convert', () {
    test('a live trial that will renew yields one reminder two days before the charge', () async {
      final out = await source(trial()).call(now, horizon);
      expect(out, hasLength(1));
      expect(out.single.kind, NotifKind.trialEnding);
      expect(out.single.when, reminderAt);
    });

    test('French copy carries the real date and price', () async {
      final r = (await source(trial()).call(now, horizon)).single;
      expect(r.title, 'Ton essai gratuit se termine dans 2 jours');
      expect(r.body, contains('20\u00A0oct.'));
      expect(r.body, contains('7,99 €/mois'));
      expect(r.body, isNot(contains('{')));
    });

    test('English copy carries the real date and price', () async {
      final r = (await source(trial(), locale: 'en').call(now, horizon)).single;
      expect(r.title, 'Your free trial ends in 2 days');
      expect(r.body, contains('Oct\u00A020'));
      expect(r.body, contains('7,99 €/mois'));
      expect(r.body, isNot(contains('{')));
    });

    test('with no known price the copy still states the date and drops the amount', () async {
      final r = (await source(trial(), price: null).call(now, horizon)).single;
      expect(r.body, contains('20\u00A0oct.'));
      expect(r.body, isNot(contains('{')));
      expect(r.body, isNot(contains('€')));
    });

    test('a trial the user cancelled gets no warning of a charge', () async {
      expect(await source(trial(willRenew: false)).call(now, horizon), isEmpty);
    });

    test('a paid period, an inactive entitlement or no entitlement gets none', () async {
      expect(await source(trial(periodType: PeriodType.normal)).call(now, horizon), isEmpty);
      expect(await source(trial(isActive: false)).call(now, horizon), isEmpty);
      expect(await source(null).call(now, horizon), isEmpty);
    });

    test('a reminder moment that already passed is not sent late', () async {
      final late = DateTime(2026, 10, 19, 9);
      expect(await source(trial()).call(late, late.add(NotificationScheduler.window)), isEmpty);
    });

    test('a failing store lookup yields nothing instead of breaking the schedule', () async {
      final failing = TrialNotificationSource(
        snapshot: () async => throw StateError('offline'),
        translator: translatorFor('fr'),
      );
      expect(await failing.call(now, horizon), isEmpty);
    });

    test('the request keeps one stable OS id for a given charge date', () async {
      final a = (await source(trial()).call(now, horizon)).single;
      final b = (await source(trial()).call(now.add(const Duration(hours: 3)), horizon)).single;
      expect(a.id, b.id);
      final base = kNotifCatalog[NotifKind.trialEnding]!.idBase;
      expect(a.id, inInclusiveRange(base, base + 0x7FFFFF));
    });
  });
}
