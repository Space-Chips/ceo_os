import 'package:ceo_os/core/services/trial_offer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

import 'support/billing_fixtures.dart';

void main() {
  group('freeTrialDaysOf', () {
    test('a two-week free introductory offer is a 14-day trial', () {
      expect(freeTrialDaysOf(product('p', intro: twoWeeksFree)), 14);
    });

    test('a one-week free introductory offer is a 7-day trial', () {
      const oneWeek = IntroductoryPrice(0, '€0.00', 'P1W', 1, PeriodUnit.week, 1);
      expect(freeTrialDaysOf(product('p', intro: oneWeek)), 7);
    });

    test('seven free days is the same trial as one free week', () {
      const sevenDays = IntroductoryPrice(0, '€0.00', 'P7D', 1, PeriodUnit.day, 7);
      expect(freeTrialDaysOf(product('p', intro: sevenDays)), 7);
    });

    test('a paid introductory price is not a trial', () {
      const paid = IntroductoryPrice(0.99, '€0.99', 'P1W', 1, PeriodUnit.week, 1);
      expect(freeTrialDaysOf(product('p', intro: paid)), isNull);
    });

    test('a free offer spread over several billing cycles is not a trial', () {
      const twoCycles = IntroductoryPrice(0, '€0.00', 'P1W', 2, PeriodUnit.week, 1);
      expect(freeTrialDaysOf(product('p', intro: twoCycles)), isNull);
    });

    test('a month-long free offer is not described as a day-by-day trial', () {
      const month = IntroductoryPrice(0, '€0.00', 'P1M', 1, PeriodUnit.month, 1);
      expect(freeTrialDaysOf(product('p', intro: month)), isNull);
    });

    test('a product with no introductory offer has no trial', () {
      expect(freeTrialDaysOf(product('p')), isNull);
    });
  });

  group('shouldShowTrial', () {
    const eligible = IntroEligibilityStatus.introEligibilityStatusEligible;
    const ineligible = IntroEligibilityStatus.introEligibilityStatusIneligible;
    const unknown = IntroEligibilityStatus.introEligibilityStatusUnknown;
    const none = IntroEligibilityStatus.introEligibilityStatusNoIntroOfferExists;

    test('shows the trial only when the store says the user is eligible', () {
      expect(shouldShowTrial(status: eligible, isAndroid: false), isTrue);
      expect(shouldShowTrial(status: ineligible, isAndroid: false), isFalse);
      expect(shouldShowTrial(status: none, isAndroid: false), isFalse);
    });

    test('an unanswered iOS lookup promises nothing, an Android one defers to Play', () {
      expect(shouldShowTrial(status: unknown, isAndroid: false), isFalse);
      expect(shouldShowTrial(status: null, isAndroid: false), isFalse);
      expect(shouldShowTrial(status: unknown, isAndroid: true), isTrue);
      expect(shouldShowTrial(status: ineligible, isAndroid: true), isFalse);
    });
  });

  group('TrialTimeline', () {
    test('a 14-day trial reminds on day 12 and charges on day 14, same time of day', () {
      final t = TrialTimeline.plan(DateTime(2026, 10, 5, 14, 30), 14);
      expect(t.start, DateTime(2026, 10, 5, 14, 30));
      expect(t.reminderAt, DateTime(2026, 10, 17, 14, 30));
      expect(t.reminderDay, 12);
      expect(t.chargeAt, DateTime(2026, 10, 19, 14, 30));
    });

    test('dates roll over the end of the month', () {
      final t = TrialTimeline.plan(DateTime(2026, 10, 28, 10), 7);
      expect(t.reminderAt, DateTime(2026, 11, 2, 10));
      expect(t.chargeAt, DateTime(2026, 11, 4, 10));
    });

    test('the charge stays on the 7th calendar day across a DST change', () {
      // Europe leaves summer time on 25 Oct 2026; 7 × 24 h would land an hour off.
      final t = TrialTimeline.plan(DateTime(2026, 10, 22, 12), 7);
      expect(t.chargeAt.day, 29);
      expect(t.chargeAt.hour, 12);
    });

    test('the reminder never lands at night and always leaves a full day to cancel', () {
      for (var hour = 0; hour < 24; hour++) {
        final t = TrialTimeline.plan(DateTime(2026, 10, 5, hour, 15), 7);
        final r = t.reminderAt!;
        expect(r.hour, inInclusiveRange(reminderEarliestHour, reminderLatestHour),
            reason: 'start at $hour:15');
        expect(
          t.chargeAt.difference(r),
          greaterThanOrEqualTo(const Duration(hours: 24)),
          reason: 'start at $hour:15',
        );
      }
    });

    test('a trial too short to leave a day to cancel gets no reminder', () {
      expect(TrialTimeline.plan(DateTime(2026, 10, 5, 12), 2).reminderAt, isNull);
      expect(TrialTimeline.plan(DateTime(2026, 10, 5, 12), 3).reminderDay, 1);
    });
  });

  group('trialReminderFor', () {
    final now = DateTime(2026, 10, 6, 12);
    final expiration = DateTime(2026, 10, 12, 14, 30);

    DateTime? remind({
      bool isActive = true,
      PeriodType periodType = PeriodType.trial,
      bool willRenew = true,
      DateTime? exp,
      DateTime? at,
    }) => trialReminderFor(
      isActive: isActive,
      periodType: periodType,
      willRenew: willRenew,
      expiration: exp ?? expiration,
      now: at ?? now,
    );

    test('a live trial that will renew is warned two days before the charge', () {
      expect(remind(), DateTime(2026, 10, 10, 14, 30));
    });

    test('a trial the user already cancelled is not warned about a charge', () {
      expect(remind(willRenew: false), isNull);
    });

    test('only a trial is warned: a paid period, an inactive or unknown one is not', () {
      expect(remind(periodType: PeriodType.normal), isNull);
      expect(remind(periodType: PeriodType.intro), isNull);
      expect(remind(isActive: false), isNull);
    });

    test('no expiration date means nothing to schedule', () {
      expect(
        trialReminderFor(
          isActive: true,
          periodType: PeriodType.trial,
          willRenew: true,
          expiration: null,
          now: now,
        ),
        isNull,
      );
    });

    test('a reminder moment already in the past is not scheduled late', () {
      expect(remind(at: DateTime(2026, 10, 11, 9)), isNull);
    });
  });

  group('sellable packages', () {
    test('the annual plan is never sellable, however the store names it', () {
      final custom = package(
        'yearly_pack',
        PackageType.custom,
        product('wakeapp.premium.year', period: 'P1Y'),
      );
      final named = package(
        'wakeapp_annual_plan',
        PackageType.custom,
        product('x', period: 'P1M'),
      );
      expect(
        sellablePackages([annual(), custom, named, monthly()])
            .map((p) => p.identifier),
        [r'$rc_monthly'],
      );
    });

    test('monthly comes first, weekly second, whatever order the store lists them', () {
      final ids = sellablePackages([annual(), weekly(), monthly()])
          .map((p) => p.identifier)
          .toList();
      expect(ids, [r'$rc_monthly', r'$rc_weekly']);
    });

    test('a weekly plan is kept when it is all that is left besides the annual', () {
      expect(
        sellablePackages([annual(), weekly()]).map((p) => p.identifier),
        [r'$rc_weekly'],
      );
    });

    test('lifetime goes last, other plans keep the store order between', () {
      final life = package(
        r'$rc_lifetime',
        PackageType.lifetime,
        product('life', period: null),
      );
      final threeMonths = package(
        r'$rc_three_month',
        PackageType.threeMonth,
        product('q', period: 'P3M'),
      );
      expect(
        sellablePackages([life, threeMonths, weekly(), monthly()])
            .map((p) => p.identifier),
        [r'$rc_monthly', r'$rc_weekly', r'$rc_three_month', r'$rc_lifetime'],
      );
    });

    test('a package listed twice appears once', () {
      expect(sellablePackages([monthly(), monthly(), weekly()]).length, 2);
    });

    test('the default purchase is monthly, never the annual plan', () {
      expect(
        defaultSellablePackage([annual(), weekly(), monthly()])?.identifier,
        r'$rc_monthly',
      );
      expect(defaultSellablePackage([annual()]), isNull);
      expect(defaultSellablePackage(const []), isNull);
    });
  });

  group('display helpers', () {
    test('cadenceOf reads the store period', () {
      expect(cadenceOf('P1W'), BillingCadence.week);
      expect(cadenceOf('P1M'), BillingCadence.month);
      expect(cadenceOf('P1Y'), BillingCadence.other);
      expect(cadenceOf(null), BillingCadence.other);
    });

    test('shortDate is written for the reader and needs no locale setup', () {
      final d = DateTime(2026, 10, 12);
      expect(shortDate(d, isFr: true), '12\u00A0oct.');
      expect(shortDate(d, isFr: false), 'Oct\u00A012');
    });
  });
}
