import 'access_tier.dart';

/// Everything a plan can lock, with the cheapest plan that opens it.
///
/// Screens never compare tiers themselves: they ask
/// `EntitlementController.can(feature)` and, when the answer is no, open the
/// paywall for that same feature.
enum PaidFeature {
  blackoutUnlimited(AccessTier.pro),
  advancedStats(AccessTier.pro),
  advancedThemes(AccessTier.pro),
  notes(AccessTier.god),
  tasks(AccessTier.god),
  habits(AccessTier.god),
  schedule(AccessTier.god),
  dashboard(AccessTier.god),
  godHomeWidgets(AccessTier.god);

  const PaidFeature(this.requiredTier);

  final AccessTier requiredTier;
}
