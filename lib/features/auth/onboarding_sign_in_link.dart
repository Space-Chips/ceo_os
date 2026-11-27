import 'package:flutter/cupertino.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/providers/language_provider.dart';
import '../../core/services/user_scoped_prefs.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../control_center_setup/control_center_setup_store.dart';
import '../first_run/first_run_store.dart';
import 'sign_in_shortcut.dart';

/// The way out of onboarding for someone who already has an account.
///
/// Onboarding no longer opens on "new here, or do we know each other?" — that
/// question came before the user had seen anything. The cost of removing it is
/// that a returning user could be walked through a setup they finished months
/// ago, so the way in has to be present on *every* screen of the flow rather
/// than at one fork they may already have passed.
///
/// Tapping it abandons the draft. Someone signing into an existing account
/// keeps that account's control centre: it is authoritative and follows them
/// across devices, and a half-built local one must not outlive the decision to
/// walk away from it. Clearing it also means the next person to sign up on this
/// device does not inherit a stranger's choices.
class OnboardingSignInLink extends StatelessWidget {
  const OnboardingSignInLink({super.key});

  Future<void> _signIn(BuildContext context) async {
    final router = GoRouter.of(context);
    // Say which door this is, before anyone knows which account will appear.
    await SignInShortcut.mark();
    // Both halves of what a guest can have decided: the control centre they
    // were building, and the guide that was armed on the way out of it.
    // Leaving the guide behind would greet them with a checklist for a setup
    // they never finished and no longer own.
    await UserScopedPrefs.discardGuest([
      ...ControlCenterSetupStore.scopedKeys,
      ...FirstRunStore.scopedKeys,
    ]);
    router.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageProvider>();

    return CupertinoButton(
      // A quiet underlined label, matched to the language toggle opposite it:
      // same size, same weight, same generous tap target around a small word.
      // Boxing it made it the loudest thing in a row whose job is to stay out
      // of the way — the way out of onboarding, not an invitation to leave.
      // No horizontal padding: the gap to the back button is set once, in the
      // header row, so the label starts exactly where it was placed.
      padding: const EdgeInsets.symmetric(horizontal: 0, vertical: 6),
      minimumSize: const Size(44, 44),
      onPressed: () => _signIn(context),
      child: Text(
        language.t('onboarding_have_account'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTypography.footnote.copyWith(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: AppColors.secondaryLabel,
          decoration: TextDecoration.underline,
          decorationColor: AppColors.secondaryLabel.withValues(alpha: 0.4),
        ),
      ),
    );
  }
}
