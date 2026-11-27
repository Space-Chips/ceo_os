import 'package:in_app_review/in_app_review.dart';

import '../../features/first_run/rank_unlock_gate.dart';
import '../utils/app_logger.dart';
import 'premium_onboarding_prompt_service.dart';
import 'user_scoped_prefs.dart';

/// Asks the OS to show its native "rate this app" sheet, once, right after a
/// Blackout session the user saw through to the end.
///
/// There is no custom dialog here on purpose. Apple and Google own that sheet
/// entirely — we cannot style it, cannot read its outcome, and cannot put a
/// "do you like WakeApp?" question in front of it to filter out unhappy users.
/// That filtering is review gating and it is against both stores' rules.
/// So the only decision left to us is *when* to ask, and that is this file.
///
/// The system also decides whether the sheet appears at all: iOS shows it at
/// most three times per user per year and silently does nothing otherwise.
/// A request is therefore a chance, not an event — which is why it is spent on
/// a finished session rather than on app launch.
class AppReviewService {
  /// Bumped only if the triggering rule changes enough to be worth re-asking
  /// a user who already saw it under the old one.
  static const String _keyAsked = 'app_review_asked_v1';

  /// Called from the end of every *completed* Blackout session.
  ///
  /// Called on all of them, not just the first: the once-ever flag below is
  /// what makes it land on the first one, and leaving the call unconditional
  /// means a first session that arrives while something else owns the screen
  /// simply defers to the next one instead of losing the prompt for good.
  ///
  /// Never throws: a rating prompt must not be able to break the end of a
  /// session, which is also where the streak and the stats are written.
  static Future<void> maybeAskAfterCompletedBlackout() async {
    try {
      // The first completed session is exactly what unlocks Bronze, so this is
      // a certainty on the very run that matters, not a rare race. Skipping
      // costs nothing — the flag is still unset, so the next completed session
      // asks instead.
      if (RankUnlockGate.isCelebrating.value) return;
      if (PremiumOnboardingPromptService.isShowing.value) return;

      final prefs = await UserScopedPrefs.open();
      // A guest may never come back, and the one attempt we get on this device
      // is worth more spent on an account.
      if (prefs.isGuest) return;
      if (prefs.getBool(_keyAsked) ?? false) return;

      final review = InAppReview.instance;
      if (!await review.isAvailable()) return;

      // Written before the request, not after: the API returns as soon as it
      // has handed the sheet to the system, tells us nothing about what the
      // user did, and there is no callback to wait for. Marking it afterwards
      // would be marking the same unknown outcome, one await later.
      await prefs.setBool(_keyAsked, true);
      await review.requestReview();
    } catch (e) {
      AppLogger.error('requesting app review', e);
    }
  }
}
