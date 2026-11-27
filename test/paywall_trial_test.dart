import 'package:ceo_os/components/premium_paywall.dart';
import 'package:ceo_os/core/access/access_tier.dart';
import 'package:ceo_os/core/providers/language_provider.dart';
import 'package:ceo_os/core/services/billing_service.dart';
import 'package:ceo_os/core/services/trial_offer.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/billing_fixtures.dart';

/// What the paywall must tell someone before they start a free trial: when it
/// starts, when they get a warning, when the first payment is taken and for how
/// much — all of it read from the store's own product data, never typed in.
///
/// The trial belongs to God alone; these cases open the page on God.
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

  /// The options the store would hand the paywall for God: monthly and weekly,
  /// both carrying the 14-day trial. The annual plan is in the store's list;
  /// [sellablePackages] is what keeps it off the screen.
  List<BillingPackageOption> storeOptions({
    bool trialEligible = true,
    bool withIntroOffer = true,
  }) {
    final intro = withIntroOffer ? twoWeeksFree : null;
    final god = [
      package(
        'god_weekly',
        PackageType.weekly,
        product(
          'com.wakeapp.pro.weekly',
          priceString: '3,99 €',
          price: 3.99,
          period: 'P1W',
          intro: intro,
        ),
      ),
      package(
        'god_monthly',
        PackageType.monthly,
        product(
          'com.wakeapp.pro.monthly',
          priceString: '12,99 €',
          price: 12.99,
          period: 'P1M',
          intro: intro,
        ),
      ),
    ];
    return [
      for (final p in sellablePackages([annual(), ...god]))
        option(p, trialEligible: trialEligible),
    ];
  }

  Future<void> pumpPaywall(
    WidgetTester tester, {
    required List<BillingPackageOption> options,
    bool isFr = true,
    bool compact = false,
    AccessTier tier = AccessTier.free,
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
              feature: null,
              loadOptions: () async => options,
              clock: () => now,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder inStep(String key, String text) => find.descendant(
    of: find.byKey(Key(key)),
    matching: find.textContaining(text, findRichText: true),
  );

  testWidgets('FR: the timeline states the three dates and the price taken at the end', (
    tester,
  ) async {
    await pumpPaywall(tester, options: storeOptions());

    expect(find.byKey(const Key('trial-heading')), findsOneWidget);
    expect(inStep('trial-step-start', "Aujourd'hui"), findsOneWidget);
    expect(inStep('trial-step-start', '5 oct.'), findsOneWidget);
    expect(inStep('trial-step-reminder', 'Jour 12'), findsOneWidget);
    expect(inStep('trial-step-reminder', '17 oct.'), findsOneWidget);
    expect(inStep('trial-step-charge', 'Jour 14'), findsOneWidget);
    expect(inStep('trial-step-charge', '19 oct.'), findsOneWidget);
    expect(inStep('trial-step-charge', '12,99 €/mois'), findsOneWidget);
  });

  testWidgets('EN: the same three moments, in English', (tester) async {
    await pumpPaywall(tester, options: storeOptions(), isFr: false);

    expect(inStep('trial-step-start', 'Today'), findsOneWidget);
    expect(inStep('trial-step-start', 'Oct 5'), findsOneWidget);
    expect(inStep('trial-step-reminder', 'Day 12'), findsOneWidget);
    expect(inStep('trial-step-reminder', 'Oct 17'), findsOneWidget);
    expect(inStep('trial-step-charge', 'Day 14'), findsOneWidget);
    expect(inStep('trial-step-charge', 'Oct 19'), findsOneWidget);
    expect(inStep('trial-step-charge', r'12,99 €/month'), findsOneWidget);
  });

  testWidgets('the button and the disclosure name the trial, the date and the amount (FR)', (
    tester,
  ) async {
    await pumpPaywall(tester, options: storeOptions());

    expect(find.text('Essayer 14 jours gratuitement'), findsOneWidget);
    final disclosure = tester.widget<Text>(
      find.byKey(const Key('paywall-renewal-disclosure')),
    );
    final text = disclosure.data!;
    expect(text, contains('14 jours gratuits'));
    expect(text, contains('12,99 €/mois'));
    expect(text, contains('19 oct.'));
    expect(text, contains('24 h avant'));
  });

  testWidgets('the button reads as a trial in English too', (tester) async {
    await pumpPaywall(tester, options: storeOptions(), isFr: false);
    expect(find.text('Start 14-day free trial'), findsOneWidget);
  });

  testWidgets('monthly and weekly are both offered with the store prices, annual is not', (
    tester,
  ) async {
    await pumpPaywall(tester, options: storeOptions());

    expect(find.text('Mensuel'), findsOneWidget);
    expect(find.text('Hebdomadaire'), findsOneWidget);
    expect(find.text('12,99 €'), findsWidgets);
    expect(find.text('3,99 €'), findsOneWidget);
    expect(find.text('49,99 €'), findsNothing);
    expect(find.textContaining('Annuel'), findsNothing);
    expect(find.textContaining('Annual'), findsNothing);
    expect(find.textContaining('12 mois'), findsNothing);

    // Monthly is listed above weekly.
    final monthlyY = tester.getTopLeft(find.text('Mensuel')).dy;
    final weeklyY = tester.getTopLeft(find.text('Hebdomadaire')).dy;
    expect(monthlyY, lessThan(weeklyY));
  });

  testWidgets('picking weekly re-prices the timeline and the disclosure', (
    tester,
  ) async {
    await pumpPaywall(tester, options: storeOptions());

    await tester.tap(find.text('Hebdomadaire'));
    await tester.pumpAndSettle();

    expect(inStep('trial-step-charge', '3,99 €/semaine'), findsOneWidget);
    final disclosure = tester.widget<Text>(
      find.byKey(const Key('paywall-renewal-disclosure')),
    );
    expect(disclosure.data, contains('3,99 €/semaine'));
  });

  testWidgets('a user the store says cannot use the trial is shown no trial at all', (
    tester,
  ) async {
    await pumpPaywall(tester, options: storeOptions(trialEligible: false));

    expect(find.byKey(const Key('trial-heading')), findsNothing);
    expect(find.byKey(const Key('trial-step-charge')), findsNothing);
    expect(find.text('Accéder à God'), findsOneWidget);
    expect(find.textContaining('Essayer'), findsNothing);
    expect(find.textContaining('jours gratuits'), findsNothing);
    final disclosure = tester.widget<Text>(
      find.byKey(const Key('paywall-renewal-disclosure')),
    );
    expect(disclosure.data, contains('Abonnement auto-renouvelable'));
  });

  testWidgets('a product with no free offer in the store cannot be sold as a trial', (
    tester,
  ) async {
    // Eligibility says yes, the product itself carries no free period: the
    // paywall must not invent one.
    await pumpPaywall(tester, options: storeOptions(withIntroOffer: false));

    expect(find.byKey(const Key('trial-heading')), findsNothing);
    expect(find.text('Accéder à God'), findsOneWidget);
  });

  testWidgets('the compact (onboarding) paywall keeps all three dates on one short row each', (
    tester,
  ) async {
    await pumpPaywall(tester, options: storeOptions(), compact: true);

    expect(inStep('trial-step-start', "Aujourd'hui · 5 oct."), findsOneWidget);
    expect(inStep('trial-step-reminder', 'Jour 12 · 17 oct.'), findsOneWidget);
    expect(inStep('trial-step-charge', 'Jour 14 · 19 oct.'), findsOneWidget);
    expect(inStep('trial-step-charge', '12,99 €/mois'), findsOneWidget);
  });
}
