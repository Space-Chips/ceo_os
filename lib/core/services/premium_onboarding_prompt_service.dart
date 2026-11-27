import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../access/access_tier.dart';
import '../access/entitlement_controller.dart';
import '../access/paywall_launcher.dart';
import 'billing_service.dart';

class PremiumOnboardingPromptService {
  static const String _keyPrefix = 'premium_onboarding_prompt_shown_v1';

  /// True while the onboarding paywall is covering the app.
  ///
  /// A brand-new user meets two things at once on their first menu: this sheet,
  /// and the first-run checklist behind it. The checklist starts talking
  /// immediately, so its opening line was typed out under a full-screen sheet
  /// and finished before anybody could see it — the one line whose whole job is
  /// to say hello.
  ///
  /// Anything that wants to wait its turn watches this.
  static final ValueNotifier<bool> isShowing = ValueNotifier<bool>(false);

  /// Claims the screen before anyone knows whether the sheet will open.
  ///
  /// Raising the flag inside [maybeShow] was too late. That method runs several
  /// awaits deep into the menu's start-up — preferences, entitlements, prices —
  /// while the checklist is drawn on the very first frame and starts talking
  /// straight away. By the time the sheet went up, the line it was meant to
  /// wait for had already been said to nobody.
  ///
  /// Called synchronously by the screen that is *about* to decide, so the
  /// window never opens. Always released: [maybeShow] clears it on every path,
  /// including the ones where no sheet is shown at all.
  static void reserve() => isShowing.value = true;

  /// Gives the screen back without ever having asked for it.
  ///
  /// The menu's start-up has several early exits before the paywall is even
  /// considered, each guarded by the screen having gone away. Left reserved,
  /// the checklist would stay silent for the rest of the session — a flag
  /// raised for a sheet that never came.
  static void release() => isShowing.value = false;

  static Future<void> maybeShow(BuildContext context) async {
    try {
      final userId = Supabase.instance.client.auth.currentUser?.id;
      if (userId == null || userId.isEmpty) return;

      final prefs = await SharedPreferences.getInstance();
      final key = '${_keyPrefix}_$userId';
      if (prefs.getBool(key) ?? false) return;

      final entitlements = context.read<EntitlementController>();
      await entitlements.refresh();
      if (!context.mounted) return;

      // Someone who already pays (or was given a plan, as TestFlight users
      // are) is not sold one.
      if (entitlements.tier != AccessTier.free) {
        await prefs.setBool(key, true);
        return;
      }

      // Warm the offerings cache before showing so prices render immediately
      // (the paywall reads BillingService.cachedPackageOptions as initialData)
      // instead of flashing empty while RevenueCat loads on this fresh session.
      await BillingService().getPackageOptions();

      await prefs.setBool(key, true);
      if (!context.mounted) return;
      await showPaywall(context, fullScreen: true);
    } finally {
      // Every path, not just the one that showed something: dismissed by the
      // cross, closed by a purchase, skipped because the user is already
      // premium, or abandoned because the screen went away. A flag left raised
      // would silence the checklist for the rest of the session.
      isShowing.value = false;
    }
  }
}
