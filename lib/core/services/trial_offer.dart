/// Everything the paywall and the reminder need to know about a free trial,
/// with no UI and no plugin calls so it can be tested directly.
///
/// The rule behind every function here: the app only ever *repeats* what the
/// store says. A trial is shown when the product carries a free introductory
/// offer and the store says this user can still use it — never because the
/// app was told "we have a trial" by a constant.
library;

import 'package:purchases_flutter/purchases_flutter.dart';

/// Length in days of the free trial attached to [product], or null when the
/// product has none the paywall can describe honestly.
///
/// Only a single-cycle, zero-price introductory period counts. A paid intro
/// price ("€0.99 for the first month") is not a trial, and a month- or
/// year-long free period is not something the day-by-day timeline can state.
int? freeTrialDaysOf(StoreProduct product) {
  final intro = product.introductoryPrice;
  if (intro == null) return null;
  if (intro.price != 0) return null;
  if (intro.cycles != 1) return null;
  final units = intro.periodNumberOfUnits;
  if (units < 1) return null;
  return switch (intro.periodUnit) {
    PeriodUnit.day => units,
    PeriodUnit.week => units * 7,
    PeriodUnit.month || PeriodUnit.year || PeriodUnit.unknown => null,
  };
}

/// Whether to put the trial in front of the user.
///
/// iOS answers eligibility precisely, so only `eligible` shows a trial: an
/// `unknown` there means the lookup failed, and promising a free week that the
/// store then refuses is worse than staying quiet. Google Play does not expose
/// eligibility to RevenueCat at all (always `unknown`); the Play purchase
/// sheet states the real terms, so a product that carries a free phase is
/// shown there.
bool shouldShowTrial({
  required IntroEligibilityStatus? status,
  required bool isAndroid,
}) {
  return switch (status) {
    IntroEligibilityStatus.introEligibilityStatusEligible => true,
    IntroEligibilityStatus.introEligibilityStatusUnknown => isAndroid,
    _ => false,
  };
}

/// The three moments the paywall spells out before the user commits.
class TrialTimeline {
  /// When the trial starts: the purchase.
  final DateTime start;

  /// When the warning notification goes out. Null for a trial too short to
  /// leave a full day to cancel after the warning.
  final DateTime? reminderAt;

  /// First charge, if the user has not cancelled.
  final DateTime chargeAt;

  final int trialDays;

  const TrialTimeline({
    required this.start,
    required this.reminderAt,
    required this.chargeAt,
    required this.trialDays,
  });

  /// Day number the warning lands on (day 12 of a 14-day trial).
  int? get reminderDay => reminderAt == null ? null : trialDays - reminderLeadDays;

  /// Plans the timeline for a trial that starts at [start].
  ///
  /// Calendar arithmetic, not `Duration`: adding 7 × 24 h across a DST change
  /// would land the charge an hour off the day the store actually bills.
  factory TrialTimeline.plan(DateTime start, int trialDays) {
    final chargeAt = DateTime(
      start.year,
      start.month,
      start.day + trialDays,
      start.hour,
      start.minute,
    );
    return TrialTimeline(
      start: start,
      reminderAt: trialReminderTime(expiration: chargeAt, now: start),
      chargeAt: chargeAt,
      trialDays: trialDays,
    );
  }
}

/// How many days before the first charge the warning is sent.
const int reminderLeadDays = 2;

/// Earliest and latest local hour the warning may land on. It is a billing
/// notice, not an alarm: a 03:00 buzz is the fastest way to be remembered for
/// the wrong reason.
const int reminderEarliestHour = 9;
const int reminderLatestHour = 20;

/// When to warn the user that the trial is about to convert, given the moment
/// the store will take the first payment ([expiration]).
///
/// Returns null when there is nothing useful to schedule: the moment already
/// passed, or less than 24 h would remain to cancel — Apple closes cancellation
/// 24 h before renewal, so a warning inside that window warns of something the
/// user can no longer stop.
DateTime? trialReminderTime({
  required DateTime expiration,
  required DateTime now,
}) {
  final hour = expiration.hour < reminderEarliestHour
      ? reminderEarliestHour
      : (expiration.hour > reminderLatestHour
            ? reminderLatestHour
            : expiration.hour);
  final minute = hour == expiration.hour ? expiration.minute : 0;
  final reminder = DateTime(
    expiration.year,
    expiration.month,
    expiration.day - reminderLeadDays,
    hour,
    minute,
  );
  if (!reminder.isAfter(now)) return null;
  if (expiration.difference(reminder) < const Duration(hours: 24)) return null;
  return reminder;
}

/// Whether the active entitlement is a free trial that will really convert,
/// and if so when to warn.
///
/// A trial the user already cancelled (`willRenew == false`) gets no warning:
/// telling someone who cancelled that they are about to be charged is both
/// wrong and alarming.
DateTime? trialReminderFor({
  required bool isActive,
  required PeriodType periodType,
  required bool willRenew,
  required DateTime? expiration,
  required DateTime now,
}) {
  if (!isActive) return null;
  if (periodType != PeriodType.trial) return null;
  if (!willRenew) return null;
  if (expiration == null) return null;
  return trialReminderTime(expiration: expiration, now: now);
}

// ── Package selection ─────────────────────────────────────────────────────────

bool _isAnnual(Package package) {
  if (package.packageType == PackageType.annual) return true;
  if (package.identifier.toLowerCase().contains('annual')) return true;
  return package.storeProduct.subscriptionPeriod == 'P1Y';
}

/// The packages the paywall may offer, in display order: monthly, weekly,
/// anything else, one-time purchase last. The annual plan is never among them,
/// even if the store still lists it — retiring it is a store setting, and the
/// app must not sell it in the meantime.
List<Package> sellablePackages(Iterable<Package> all) {
  int rank(Package p) => switch (p.packageType) {
    PackageType.monthly => 0,
    PackageType.weekly => 1,
    PackageType.lifetime => 3,
    _ => 2,
  };
  final seen = <String>{};
  final kept = <Package>[
    for (final p in all)
      if (!_isAnnual(p) && seen.add(p.identifier)) p,
  ];
  // Dart's sort is not stable; carry the original index as the tiebreaker.
  final indexed = [for (var i = 0; i < kept.length; i++) (i, kept[i])];
  indexed.sort((a, b) {
    final byRank = rank(a.$2).compareTo(rank(b.$2));
    return byRank != 0 ? byRank : a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}

/// What a purchase falls back to when no identifier is given or it is not
/// found: the first sellable package, which is monthly whenever it exists.
Package? defaultSellablePackage(Iterable<Package> all) {
  final sellable = sellablePackages(all);
  return sellable.isEmpty ? null : sellable.first;
}

// ── Display helpers ───────────────────────────────────────────────────────────

/// Billing cadence read from the store's ISO-8601 period.
enum BillingCadence { week, month, other }

BillingCadence cadenceOf(String? isoPeriod) => switch (isoPeriod) {
  'P1W' || 'P7D' => BillingCadence.week,
  'P1M' => BillingCadence.month,
  _ => BillingCadence.other,
};

const List<String> _monthsFr = [
  'janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin',
  'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.',
];
const List<String> _monthsEn = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// "14 oct." / "Oct 14". Hand-rolled because the paywall must not depend on
/// `initializeDateFormatting` having run before it first builds. The space is
/// non-breaking so a date is never split across two lines of a disclosure.
String shortDate(DateTime date, {required bool isFr}) {
  return isFr
      ? '${date.day}\u00A0${_monthsFr[date.month - 1]}'
      : '${_monthsEn[date.month - 1]}\u00A0${date.day}';
}
