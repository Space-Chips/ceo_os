import 'dart:io';

import 'package:purchases_flutter/purchases_flutter.dart';

/// The only things the plan system needs to ask the store layer. A seam, so the
/// controller can be tested without RevenueCat and without a device.
abstract interface class PurchasesGateway {
  /// Ids of the entitlements RevenueCat reports as active for its current
  /// customer. Empty when the store layer is unavailable.
  Future<Set<String>> activeEntitlementIds();

  /// RevenueCat's current customer id, or null when it is not configured.
  Future<String?> appUserId();

  /// Calls [onChanged] each time RevenueCat's customer info changes. Returns
  /// the function that stops listening.
  void Function() listen(void Function() onChanged);
}

class RevenueCatGateway implements PurchasesGateway {
  const RevenueCatGateway();

  static bool get _supported => Platform.isIOS || Platform.isAndroid;

  @override
  Future<Set<String>> activeEntitlementIds() async {
    if (!_supported) return const {};
    try {
      final info = await Purchases.getCustomerInfo();
      return info.entitlements.active.keys.toSet();
    } catch (_) {
      return const {};
    }
  }

  @override
  Future<String?> appUserId() async {
    if (!_supported) return null;
    try {
      return await Purchases.appUserID;
    } catch (_) {
      return null;
    }
  }

  @override
  void Function() listen(void Function() onChanged) {
    if (!_supported) return () {};
    void listener(CustomerInfo _) => onChanged();
    Purchases.addCustomerInfoUpdateListener(listener);
    return () => Purchases.removeCustomerInfoUpdateListener(listener);
  }
}
