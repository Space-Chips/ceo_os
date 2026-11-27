import 'package:flutter/widgets.dart';

import '../../components/premium_paywall.dart';
import 'paid_feature.dart';

/// Opens the paywall: for the feature that was refused, with the plan that opens
/// it preselected (Pro for Blackout, God for the rest), or with no feature for a
/// plain upgrade, which preselects God. [fullScreen] is the onboarding upsell.
///
/// The one door every locked screen goes through, so the paywall can change
/// shape without touching any of them.
Future<void> showPaywall(
  BuildContext context, {
  PaidFeature? feature,
  bool fullScreen = false,
}) {
  return showPremiumPaywallSheet(
    context: context,
    feature: feature,
    fullScreen: fullScreen,
  );
}
