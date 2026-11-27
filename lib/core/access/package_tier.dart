import 'package:purchases_flutter/purchases_flutter.dart';

import 'access_tier.dart';

/// RevenueCat entitlement that means God. It keeps its historical name so that
/// subscribers and already-installed versions are untouched.
const String godEntitlementId = 'premium';

/// RevenueCat entitlement that means Pro. God products carry it too.
const String proEntitlementId = 'pro';

/// The plan a package sells, or null for a package this build does not know.
///
/// The `tiers` offering names its packages `god_monthly`, `god_weekly`,
/// `pro_monthly`, `pro_weekly`: the prefix is the plan. The historical
/// `default` offering has none, so the product id decides, with the same table
/// the webhook uses (`com.wakeapp.tier.pro.*` is Pro, `com.wakeapp.pro.*` is
/// God — the older products keep the older ids).
AccessTier? tierOfPackage(Package package) {
  final identifier = package.identifier.trim().toLowerCase();
  if (identifier.startsWith('god_')) return AccessTier.god;
  if (identifier.startsWith('pro_')) return AccessTier.pro;
  return _tierOfProductId(package.storeProduct.identifier);
}

AccessTier? _tierOfProductId(String productId) {
  final id = productId.trim().toLowerCase();
  // Pro first: its prefix contains the God one.
  if (id.startsWith('com.wakeapp.tier.pro.')) return AccessTier.pro;
  if (id.startsWith('com.wakeapp.pro.')) return AccessTier.god;
  return null;
}

/// The plan the active RevenueCat entitlements add up to, or null when none of
/// them is ours. `premium` wins over `pro`, as on the server.
AccessTier? tierOfEntitlements(Iterable<String> activeEntitlementIds) {
  final ids = {for (final id in activeEntitlementIds) id.trim().toLowerCase()};
  if (ids.contains(godEntitlementId)) return AccessTier.god;
  if (ids.contains(proEntitlementId)) return AccessTier.pro;
  return null;
}
