import 'package:ceo_os/core/access/access_tier.dart';
import 'package:ceo_os/core/access/package_tier.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

import '../support/billing_fixtures.dart';

/// A package as the `tiers` offering names it, sold by [productId].
Package named(String identifier, String productId) =>
    package(identifier, PackageType.custom, product(productId));

void main() {
  group('tierOfPackage', () {
    test('the package name is the plan in the tiers offering', () {
      expect(
        tierOfPackage(named('god_monthly', 'com.wakeapp.pro.monthly')),
        AccessTier.god,
      );
      expect(
        tierOfPackage(named('god_weekly', 'com.wakeapp.pro.weekly')),
        AccessTier.god,
      );
      expect(
        tierOfPackage(named('pro_monthly', 'com.wakeapp.tier.pro.monthly')),
        AccessTier.pro,
      );
      expect(
        tierOfPackage(named('pro_weekly', 'com.wakeapp.tier.pro.weekly')),
        AccessTier.pro,
      );
    });

    test('the name wins over the product, whatever the product is', () {
      expect(tierOfPackage(named('pro_weekly', 'anything')), AccessTier.pro);
      expect(tierOfPackage(named('GOD_Monthly', 'anything')), AccessTier.god);
    });

    test('with no usable name, the product id decides, as on the server', () {
      // The historical `default` offering: RevenueCat's own package names.
      expect(
        tierOfPackage(named(r'$rc_monthly', 'com.wakeapp.pro.monthly')),
        AccessTier.god,
      );
      expect(
        tierOfPackage(named(r'$rc_weekly', 'com.wakeapp.pro.weekly')),
        AccessTier.god,
      );
      expect(
        tierOfPackage(named(r'$rc_yearly', 'com.wakeapp.pro.yearly')),
        AccessTier.god,
      );
      expect(
        tierOfPackage(named(r'$rc_monthly', 'com.wakeapp.tier.pro.monthly')),
        AccessTier.pro,
        reason: 'the Pro prefix contains the God one: it must be tried first',
      );
    });

    test('a product id we do not know is no plan at all', () {
      expect(
        tierOfPackage(named(r'$rc_monthly', 'wakeapp.premium.monthly')),
        isNull,
      );
      expect(
        tierOfPackage(named('weekly', 'com.other.app.pro.weekly')),
        isNull,
      );
      expect(tierOfPackage(named('weekly', 'com.wakeapp.pro')), isNull);
      expect(tierOfPackage(named('', '')), isNull);
    });
  });

  group('tierOfEntitlements', () {
    test('premium is God, pro is Pro, and God wins when both are there', () {
      expect(tierOfEntitlements({'premium'}), AccessTier.god);
      expect(tierOfEntitlements({'pro'}), AccessTier.pro);
      expect(tierOfEntitlements({'premium', 'pro'}), AccessTier.god);
      expect(tierOfEntitlements({'pro', 'premium'}), AccessTier.god);
    });

    test('ids are compared without regard to case or padding', () {
      expect(tierOfEntitlements({' Premium '}), AccessTier.god);
      expect(tierOfEntitlements({'PRO'}), AccessTier.pro);
    });

    test('entitlements that are not ours give no plan', () {
      expect(tierOfEntitlements(const {}), isNull);
      expect(tierOfEntitlements({'beta', 'premium_plus'}), isNull);
    });
  });
}
