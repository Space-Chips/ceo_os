import 'package:ceo_os/core/services/billing_service.dart';
import 'package:purchases_flutter/purchases_flutter.dart';

/// A two-week free introductory offer, the shape the App Store reports for a
/// "2 weeks free trial".
const IntroductoryPrice twoWeeksFree = IntroductoryPrice(
  0,
  '€0.00',
  'P2W',
  1,
  PeriodUnit.week,
  2,
);

StoreProduct product(
  String id, {
  String priceString = '6,99 €',
  double price = 6.99,
  String? period,
  IntroductoryPrice? intro,
}) {
  return StoreProduct(
    id,
    '',
    id,
    price,
    priceString,
    'EUR',
    introductoryPrice: intro,
    subscriptionPeriod: period,
  );
}

Package package(
  String identifier,
  PackageType type,
  StoreProduct storeProduct,
) {
  return Package(
    identifier,
    type,
    storeProduct,
    const PresentedOfferingContext('default', null, null),
  );
}

Package monthly({IntroductoryPrice? intro = twoWeeksFree}) => package(
  r'$rc_monthly',
  PackageType.monthly,
  product(
    'wakeapp.premium.monthly',
    priceString: '7,99 €',
    price: 7.99,
    period: 'P1M',
    intro: intro,
  ),
);

Package weekly({IntroductoryPrice? intro = twoWeeksFree}) => package(
  r'$rc_weekly',
  PackageType.weekly,
  product(
    'wakeapp.premium.weekly',
    priceString: '2,99 €',
    price: 2.99,
    period: 'P1W',
    intro: intro,
  ),
);

Package annual() => package(
  r'$rc_annual',
  PackageType.annual,
  product(
    'wakeapp.premium.annual',
    priceString: '49,99 €',
    price: 49.99,
    period: 'P1Y',
  ),
);

BillingPackageOption option(Package package, {bool trialEligible = true}) =>
    BillingPackageOption.fromPackage(package, trialEligible: trialEligible);
