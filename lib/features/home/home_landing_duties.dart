import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/providers/auth_provider.dart';
import '../../core/providers/language_provider.dart';
import '../../core/repositories/user_repository.dart';
import '../../core/services/premium_onboarding_prompt_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../control_center_setup/onboarding_blocks.dart';

/// Waits, briefly, for the session to be restored.
///
/// The redirect-based auth flow can build a fresh home before Supabase has
/// finished restoring the session, and every per-user read keys off the current
/// user: loading while it is momentarily null silently yields "no data".
/// Returns whether a user is there once the wait is over.
Future<bool> awaitSignedInUser({required bool Function() isMounted}) async {
  final authClient = Supabase.instance.client.auth;
  for (
    var attempt = 0;
    attempt < 20 && authClient.currentUser == null;
    attempt++
  ) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (!isMounted()) return false;
  }
  return authClient.currentUser != null;
}

/// The start-up work owed by the screen everyone lands on, whatever shape it
/// takes: the onboarding paywall, the profile row, the offer to cancel a
/// scheduled account deletion.
///
/// It sits *around* the home rather than inside either of them. The Control
/// Center used to carry it, which was right while it was the only home; now a
/// Free or Pro user lands on the base home, and a plan change swaps one home
/// for the other. Left inside the Control Center, two thirds of the users
/// would have lost the way back from a deletion they asked for, and the
/// swap would have run it all again.
class HomeLandingDuties extends StatefulWidget {
  const HomeLandingDuties({super.key, required this.child});

  final Widget child;

  @override
  State<HomeLandingDuties> createState() => _HomeLandingDutiesState();
}

class _HomeLandingDutiesState extends State<HomeLandingDuties> {
  final UserRepository _userRepository = UserRepository();
  bool _didPromptPendingDeletion = false;

  @override
  void initState() {
    super.initState();
    // Claimed before the first frame, because the checklist is drawn on that
    // frame and starts talking immediately. Whether a paywall actually opens is
    // decided several awaits later, in _run — far too late to stop the guide's
    // opening line being spoken under it.
    PremiumOnboardingPromptService.reserve();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_run()));
  }

  @override
  void dispose() {
    // If this screen went away before the paywall was even considered,
    // the claim it made must go with it.
    PremiumOnboardingPromptService.release();
    super.dispose();
  }

  Future<void> _run() async {
    if (!mounted) return;
    await awaitSignedInUser(isMounted: () => mounted);
    if (!mounted) return;

    // The onboarding paywall, from the one place everyone lands.
    //
    // It used to run at the end of setup, which stopped covering the main
    // case the day onboarding started asking for the account *after* the
    // configuration: that user leaves setup for the sign-up screen and only
    // reaches the app later. Here it catches both orders. The service is
    // once-per-account and no-ops without a session, so the cost on every
    // other launch is one preference read.
    await PremiumOnboardingPromptService.maybeShow(context);
    if (!mounted) return;

    await _hydrateUser();
    if (!mounted) return;

    // The blocks chosen during onboarding become real now that the account
    // exists. Not awaited: the home must not wait on the network for them, and
    // the claim never throws.
    unawaited(OnboardingBlocks.claim());

    // If the signed-in user previously requested a soft account deletion that
    // has not yet been purged, offer to cancel it (recovery within the
    // 3-day grace period). Non-blocking and shown at most once per session.
    _maybePromptPendingDeletion();
  }

  /// Makes sure this account has a `profiles` row.
  ///
  /// Best effort, and it has to be: an account created seconds ago has no row
  /// yet, so the write below always runs for exactly the user whose first
  /// launch this is — and it can fail on its own terms, none of which the home
  /// screen can act on. Failing loudly and carrying on is the point; an
  /// unguarded throw here used to take the rest of start-up with it.
  Future<void> _hydrateUser() async {
    try {
      final existing = await _userRepository.getProfile();
      if (existing == null) {
        await _userRepository.upsertProfile();
      }
    } catch (error) {
      debugPrint('🏠 profile hydration failed: $error');
    }
  }

  /// Surfaces the "cancel scheduled deletion" dialog when the profile carries a
  /// future `deletion_scheduled_at`. Detection lives on [AuthProvider]
  /// (`hasPendingDeletion` / `pendingDeletionDate`), populated on login.
  void _maybePromptPendingDeletion() {
    if (_didPromptPendingDeletion) return;
    final auth = context.read<AuthProvider>();
    if (!auth.hasPendingDeletion) return;
    _didPromptPendingDeletion = true;

    final date = auth.pendingDeletionDate?.toLocal();
    final language = context.read<LanguageProvider>();
    final dateLabel = date == null
        ? ''
        : '${date.year.toString().padLeft(4, '0')}-'
              '${date.month.toString().padLeft(2, '0')}-'
              '${date.day.toString().padLeft(2, '0')}';

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final cancelDeletion = await showCupertinoDialog<bool>(
        context: context,
        builder: (dialogContext) => CupertinoAlertDialog(
          title: Text(
            language.t('pending_deletion_title'),
            style: AppTypography.mono,
          ),
          content: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              language
                  .t('pending_deletion_message')
                  .replaceFirst('{date}', dateLabel),
              style: AppTypography.mono.copyWith(
                fontSize: 12,
                color: AppColors.secondaryLabel,
              ),
            ),
          ),
          actions: [
            CupertinoDialogAction(
              isDestructiveAction: true,
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(
                language.t('pending_deletion_keep_deleting'),
                style: AppTypography.mono.copyWith(color: AppColors.error),
              ),
            ),
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(
                language.t('pending_deletion_cancel_action'),
                style: AppTypography.mono.copyWith(
                  color: AppColors.primaryOrange,
                ),
              ),
            ),
          ],
        ),
      );

      if (cancelDeletion != true || !mounted) return;

      try {
        await context.read<AuthProvider>().cancelScheduledDeletion();
      } catch (_) {
        return;
      }
      if (!mounted) return;
      await showCupertinoDialog<void>(
        context: context,
        builder: (dialogContext) => CupertinoAlertDialog(
          title: Text(
            language.t('deletion_cancelled'),
            style: AppTypography.mono,
          ),
          content: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              language.t('deletion_cancelled_message'),
              style: AppTypography.mono.copyWith(
                fontSize: 12,
                color: AppColors.secondaryLabel,
              ),
            ),
          ),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(
                language.t('ok'),
                style: AppTypography.mono.copyWith(
                  color: AppColors.primaryOrange,
                ),
              ),
            ),
          ],
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
