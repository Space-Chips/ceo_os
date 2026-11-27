import 'dart:io';

import 'package:ceo_os/components/premium_paywall.dart';
import 'package:ceo_os/core/access/access_tier.dart';
import 'package:ceo_os/core/access/paid_feature.dart';
import 'package:ceo_os/core/providers/language_provider.dart';
import 'package:ceo_os/core/services/billing_service.dart';
import 'package:ceo_os/core/services/trial_offer.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/billing_fixtures.dart';

/// The paywall sells two plans. What it shows, what it offers and what it
/// promises depends on the plan the page is on, and on the plan the user has.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
    );
  });

  final now = DateTime(2026, 10, 5, 14, 30);

  // The store's products, as the `tiers` offering names them. Prices are the
  // ones the store would send: nothing here is a price the paywall writes.
  Package godMonthly({IntroductoryPrice? intro}) => package(
    'god_monthly',
    PackageType.monthly,
    product(
      'com.wakeapp.pro.monthly',
      priceString: '12,99 €',
      price: 12.99,
      period: 'P1M',
      intro: intro,
    ),
  );

  Package godWeekly({IntroductoryPrice? intro}) => package(
    'god_weekly',
    PackageType.weekly,
    product(
      'com.wakeapp.pro.weekly',
      priceString: '3,99 €',
      price: 3.99,
      period: 'P1W',
      intro: intro,
    ),
  );

  Package proMonthly({IntroductoryPrice? intro}) => package(
    'pro_monthly',
    PackageType.monthly,
    product(
      'com.wakeapp.tier.pro.monthly',
      priceString: '5,99 €',
      price: 5.99,
      period: 'P1M',
      intro: intro,
    ),
  );

  Package proWeekly({IntroductoryPrice? intro}) => package(
    'pro_weekly',
    PackageType.weekly,
    product(
      'com.wakeapp.tier.pro.weekly',
      priceString: '1,99 €',
      price: 1.99,
      period: 'P1W',
      intro: intro,
    ),
  );

  /// A package that names no plan: the paywall must never place it.
  Package unknownPlan() => package(
    r'$rc_monthly',
    PackageType.monthly,
    product('wakeapp.premium.monthly', priceString: '7,99 €', price: 7.99),
  );

  /// The options the paywall gets from the service: the annual plan is kept out
  /// by [sellablePackages], as in production.
  List<BillingPackageOption> storeOptions({
    bool godIntro = true,
    bool proIntro = false,
    bool trialEligible = true,
    bool includeUnknown = false,
  }) {
    // Not filtered by plan here: a package that names no plan reaches the page
    // on purpose, to prove the page refuses it by itself.
    final packages = sellablePackages([
      annual(),
      godWeekly(intro: godIntro ? twoWeeksFree : null),
      godMonthly(intro: godIntro ? twoWeeksFree : null),
      proWeekly(intro: proIntro ? twoWeeksFree : null),
      proMonthly(intro: proIntro ? twoWeeksFree : null),
      if (includeUnknown) unknownPlan(),
    ]);
    return [
      for (final p in packages) option(p, trialEligible: trialEligible),
    ];
  }

  Future<void> pumpPaywall(
    WidgetTester tester, {
    required List<BillingPackageOption> options,
    AccessTier tier = AccessTier.free,
    PaidFeature? feature,
    bool isFr = true,
    bool compact = false,
  }) async {
    tester.view.physicalSize = const Size(900, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final language = LanguageProvider();
    addTearDown(language.dispose);
    await language.setLanguage(isFr ? 'fr' : 'en', persistToCloud: false);
    await tester.pumpWidget(
      ChangeNotifierProvider<LanguageProvider>.value(
        value: language,
        child: CupertinoApp(
          home: CupertinoPageScaffold(
            child: PremiumPaywallContent(
              tier: tier,
              feature: feature,
              loadOptions: () async => options,
              clock: () => now,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pickPlan(WidgetTester tester, String plan) async {
    await tester.tap(find.byKey(Key('paywall-plan-$plan')));
    await tester.pumpAndSettle();
  }

  group('what a purchase buys', () {
    Offering offer(List<Package> packages) =>
        Offering('tiers', '', const <String, Object>{}, packages);

    test('a Pro identifier the offering does not carry buys nothing, never God', () {
      expect(packageForPurchase(offer([godMonthly(), godWeekly()]), 'pro_monthly'), isNull);
    });

    test('the identifier picked is the package bought, on either plan', () {
      final both = offer([godMonthly(), godWeekly(), proMonthly(), proWeekly()]);
      expect(packageForPurchase(both, 'pro_weekly')?.identifier, 'pro_weekly');
      expect(packageForPurchase(both, 'god_weekly')?.identifier, 'god_weekly');
    });

    test('no identifier buys God monthly, never Pro, even when Pro is listed first', () {
      final proFirst = offer([proMonthly(), godMonthly()]);
      expect(packageForPurchase(proFirst, null)?.identifier, 'god_monthly');
      expect(packageForPurchase(proFirst, '')?.identifier, 'god_monthly');
    });

    test('the annual plan is never bought, even by its own identifier', () {
      expect(packageForPurchase(offer([annual(), godMonthly()]), r'$rc_annual'), isNull);
    });

    test('a package that names no plan is never bought', () {
      expect(packageForPurchase(offer([unknownPlan(), godMonthly()]), r'$rc_monthly'), isNull);
    });

    test('no offering, nothing to buy', () {
      expect(packageForPurchase(null, 'god_monthly'), isNull);
    });

    test('the sellable list is monthly first, weekly second, no annual, no unknown', () {
      final sellable = sellableOfferingPackages(
        offer([annual(), godWeekly(), unknownPlan(), proMonthly()]),
      );
      expect(sellable.map((p) => p.identifier), ['pro_monthly', 'god_weekly']);
    });
  });

  group('start-up', () {
    test('BillingService.initialize() is called once, at start-up, and never awaited', () {
      final main = File('lib/main.dart').readAsStringSync();
      expect(RegExp(r'BillingService\(\)\.initialize\(\)').allMatches(main).length, 1);
      expect(main, contains('unawaited(BillingService().initialize());'));
    });
  });

  group('where the paywall opens', () {
    test('a feature opens on the plan that owns it, a plain upgrade on God', () {
      expect(paywallInitialTier(PaidFeature.blackoutUnlimited), AccessTier.pro);
      expect(paywallInitialTier(PaidFeature.habits), AccessTier.god);
      expect(paywallInitialTier(null), AccessTier.god);
      for (final feature in PaidFeature.values) {
        expect(paywallInitialTier(feature), feature.requiredTier);
      }
    });

    testWidgets('Blackout opens on Pro, with the feature first and why it is there', (
      tester,
    ) async {
      await pumpPaywall(
        tester,
        options: storeOptions(),
        feature: PaidFeature.blackoutUnlimited,
      );

      expect(find.text('Inclus avec Pro'), findsOneWidget);
      expect(find.text('Inclus avec God'), findsNothing);
      expect(
        tester.widget<Text>(find.byKey(const Key('paywall-feature-why'))).data,
        'Blackout illimité est inclus avec Pro.',
      );
      final blackoutY = tester
          .getTopLeft(find.text('Blackout illimité (fréquence et durée)'))
          .dy;
      final statsY = tester.getTopLeft(find.text('Stats avancées')).dy;
      expect(blackoutY, lessThan(statsY));
    });

    testWidgets('habits opens on God, with the reason', (tester) async {
      await pumpPaywall(
        tester,
        options: storeOptions(),
        feature: PaidFeature.habits,
      );

      expect(find.text('Inclus avec God'), findsOneWidget);
      expect(find.text('Les habitudes sont incluses avec God.'), findsOneWidget);
    });

    testWidgets('a plain upgrade opens on God, with no reason line', (tester) async {
      await pumpPaywall(tester, options: storeOptions());

      expect(find.text('Inclus avec God'), findsOneWidget);
      expect(find.byKey(const Key('paywall-feature-why')), findsNothing);
    });

    testWidgets('Pro lists only Pro content, God adds the modules on top', (
      tester,
    ) async {
      await pumpPaywall(
        tester,
        options: storeOptions(),
        feature: PaidFeature.blackoutUnlimited,
      );
      expect(find.text('Notes'), findsNothing);
      expect(find.text('Tableau de bord'), findsNothing);

      await pickPlan(tester, 'god');
      expect(find.text('Notes'), findsOneWidget);
      expect(find.text('Tableau de bord'), findsOneWidget);
      expect(find.text('Tout ce qui est inclus avec Pro'), findsOneWidget);
    });
  });

  group('which packages each plan sells', () {
    testWidgets('God offers only god_* packages, Pro only pro_*', (tester) async {
      await pumpPaywall(tester, options: storeOptions(), tier: AccessTier.free);

      // God is the page's plan at first.
      expect(find.text('12,99 €'), findsWidgets);
      expect(find.text('3,99 €'), findsOneWidget);
      expect(find.text('5,99 €'), findsNothing);
      expect(find.text('1,99 €'), findsNothing);

      await pickPlan(tester, 'pro');
      expect(find.text('5,99 €'), findsOneWidget);
      expect(find.text('1,99 €'), findsOneWidget);
      expect(find.text('12,99 €'), findsNothing);
      expect(find.text('3,99 €'), findsNothing);
    });

    testWidgets('a package that names no plan is never offered, on either plan', (
      tester,
    ) async {
      await pumpPaywall(
        tester,
        options: storeOptions(includeUnknown: true),
        tier: AccessTier.free,
      );
      expect(find.text('7,99 €'), findsNothing);

      await pickPlan(tester, 'pro');
      expect(find.text('7,99 €'), findsNothing);
    });

    testWidgets('the annual plan is never offered', (tester) async {
      await pumpPaywall(tester, options: storeOptions());
      expect(find.text('49,99 €'), findsNothing);
      expect(find.textContaining('Annuel'), findsNothing);
      expect(find.textContaining('Annual'), findsNothing);
    });
  });

  group('the button follows the plan the user has', () {
    testWidgets('a Pro subscriber who picks Pro sees "your current plan", and manage', (
      tester,
    ) async {
      await pumpPaywall(
        tester,
        options: storeOptions(),
        tier: AccessTier.pro,
        feature: PaidFeature.blackoutUnlimited,
      );

      expect(find.text('Ton plan actuel'), findsOneWidget);
      expect(find.byKey(const Key('paywall-manage')), findsOneWidget);
      expect(find.text('Passer à God'), findsNothing);
      expect(find.text('Essayer 14 jours gratuitement'), findsNothing);
    });

    testWidgets('a Pro subscriber who picks God is offered the upgrade', (tester) async {
      await pumpPaywall(
        tester,
        options: storeOptions(godIntro: false),
        tier: AccessTier.pro,
        feature: PaidFeature.blackoutUnlimited,
      );
      await pickPlan(tester, 'god');

      expect(find.text('Passer à God'), findsOneWidget);
      expect(find.text('Ton plan actuel'), findsNothing);
    });

    testWidgets('a God subscriber who picks Pro is sent to manage, never sold Pro', (
      tester,
    ) async {
      await pumpPaywall(tester, options: storeOptions(), tier: AccessTier.god);
      expect(find.text('Ton plan actuel'), findsOneWidget);

      await pickPlan(tester, 'pro');
      expect(find.text("Gérer l'abonnement"), findsOneWidget);
      expect(find.text('Passer à Pro'), findsNothing);
      expect(find.text('Accéder à Pro'), findsNothing);
      expect(find.text('Ton plan actuel'), findsNothing);
    });

    testWidgets('a free user is offered access to the plan picked', (tester) async {
      await pumpPaywall(tester, options: storeOptions(godIntro: false));
      expect(find.text('Accéder à God'), findsOneWidget);

      await pickPlan(tester, 'pro');
      expect(find.text('Accéder à Pro'), findsOneWidget);
    });
  });

  group('the trial belongs to God alone', () {
    testWidgets('the timeline shows on God when the store says the trial is open', (
      tester,
    ) async {
      await pumpPaywall(tester, options: storeOptions());
      expect(find.byKey(const Key('trial-heading')), findsOneWidget);
      expect(find.text('Essayer 14 jours gratuitement'), findsOneWidget);
    });

    testWidgets('never on Pro, even when the store lists a trial on the Pro product', (
      tester,
    ) async {
      await pumpPaywall(tester, options: storeOptions(proIntro: true));
      await pickPlan(tester, 'pro');

      expect(find.byKey(const Key('trial-heading')), findsNothing);
      expect(find.textContaining('jours gratuits'), findsNothing);
      expect(find.text('Accéder à Pro'), findsOneWidget);
    });
  });

  group('Apple 3.1.2 disclosures are on both plans, in both languages', () {
    for (final plan in ['pro', 'god']) {
      for (final isFr in [true, false]) {
        testWidgets('plan $plan, ${isFr ? 'FR' : 'EN'}: restore, terms, privacy, renewal', (
          tester,
        ) async {
          // Restore is an iOS duty (3.1.1); the test runs as an iPhone.
          debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
          try {
            // No trial here: the generic renewal line is the one under test.
            await pumpPaywall(
              tester,
              options: storeOptions(godIntro: false),
              isFr: isFr,
            );
            if (plan == 'pro') await pickPlan(tester, 'pro');

            expect(
              find.text(isFr ? 'Restaurer les achats' : 'Restore purchases'),
              findsOneWidget,
            );
            expect(find.text(isFr ? 'Conditions' : 'Terms'), findsOneWidget);
            expect(
              find.text(isFr ? 'Confidentialité' : 'Privacy'),
              findsOneWidget,
            );
            final disclosure = tester.widget<Text>(
              find.byKey(const Key('paywall-renewal-disclosure')),
            );
            expect(disclosure.data, contains('24 h'));
            expect(
              disclosure.data,
              contains(isFr ? 'auto-renouvelable' : 'Auto-renewable'),
            );
          } finally {
            debugDefaultTargetPlatformOverride = null;
          }
        });
      }
    }
  });
}
