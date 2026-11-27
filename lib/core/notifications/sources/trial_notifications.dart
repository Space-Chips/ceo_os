import 'package:purchases_flutter/purchases_flutter.dart';

import '../../services/trial_offer.dart';
import '../../utils/app_logger.dart';
import '../notification_catalog.dart';
import '../notification_scheduler.dart';

/// What the store knows about the user's premium entitlement, reduced to the
/// four facts the reminder depends on.
class TrialSnapshot {
  final bool isActive;
  final PeriodType periodType;
  final bool willRenew;

  /// When the store takes the first payment: the end of the trial.
  final DateTime? expiration;

  /// The store product, to look its price up for the copy.
  final String? productIdentifier;

  const TrialSnapshot({
    required this.isActive,
    required this.periodType,
    required this.willRenew,
    required this.expiration,
    this.productIdentifier,
  });
}

/// The warning the paywall promised: two days before a free trial turns into a
/// paid subscription.
///
/// The paywall spells out "day 5: we remind you". That sentence is a promise
/// the app makes before any money is at stake, so this source is deliberately
/// driven by the *store's* record of the trial rather than by anything the app
/// stored when the purchase happened — a reinstall, a restored purchase or a
/// second device still gets the warning, and a trial the user already cancelled
/// gets none (see [trialReminderFor]).
class TrialNotificationSource {
  TrialNotificationSource({
    required Future<TrialSnapshot?> Function() snapshot,
    required NotifTranslator translator,
    String? Function(String productIdentifier)? priceFor,
  }) : _snapshot = snapshot,
       _t = translator,
       _priceFor = priceFor;

  static const String sourceId = 'trial';

  final Future<TrialSnapshot?> Function() _snapshot;
  final NotifTranslator _t;
  final String? Function(String productIdentifier)? _priceFor;

  Future<List<NotifRequest>> call(DateTime now, DateTime horizon) async {
    final TrialSnapshot? trial;
    try {
      trial = await _snapshot();
    } catch (e) {
      AppLogger.error('trial notifications: entitlement', e);
      return const [];
    }
    if (trial == null) return const [];

    final when = trialReminderFor(
      isActive: trial.isActive,
      periodType: trial.periodType,
      willRenew: trial.willRenew,
      expiration: trial.expiration,
      now: now,
    );
    if (when == null) return const [];

    final charge = trial.expiration!;
    final isFr = _t('notif_trial_locale') == 'fr';
    final date = shortDate(charge, isFr: isFr);
    final productId = trial.productIdentifier;
    final price = productId == null ? null : _priceFor?.call(productId);

    return [
      NotifRequest(
        kind: NotifKind.trialEnding,
        // The charge date, not the day it is shown: if the store moves the
        // renewal, the old reminder is replaced rather than left beside the new.
        entityKey: charge.toIso8601String(),
        title: _t('notif_trial_ending_title'),
        body: price == null
            ? _t('notif_trial_ending_body_noprice').replaceAll('{date}', date)
            : _t('notif_trial_ending_body')
                  .replaceAll('{price}', price)
                  .replaceAll('{date}', date),
        when: when,
      ),
    ];
  }
}
