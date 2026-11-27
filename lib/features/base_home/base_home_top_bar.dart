import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';

import '../../core/access/access_tier.dart';
import '../../core/access/paid_feature.dart';
import '../../core/providers/language_provider.dart';
import '../../core/theme/app_colors.dart';
import '../home/widgets/home_top_bar_parts.dart';

/// The feature whose paywall opens the plan the pill points at: Pro for someone
/// on Free, God for someone on Pro. The paywall preselects the cheapest plan
/// that unlocks the feature it is given.
PaidFeature upgradeFeatureFor(AccessTier tier) => switch (tier) {
  AccessTier.free => PaidFeature.blackoutUnlimited,
  AccessTier.pro || AccessTier.god => PaidFeature.notes,
};

/// Top bar of the base home: menu, plan, win streak.
///
/// The Control Center's bar minus what only God has — no Notes. Built from the
/// same glass controls, so the two bars are the same object.
class BaseHomeTopBar extends StatelessWidget {
  const BaseHomeTopBar({
    super.key,
    required this.tier,
    required this.winStreak,
    required this.onOpenMenu,
    required this.onOpenPlan,
    required this.onOpenStreak,
  });

  final AccessTier tier;

  /// Null until read.
  final int? winStreak;

  /// Opens the side menu: the same one the Control Center opens.
  final VoidCallback onOpenMenu;
  final VoidCallback onOpenPlan;
  final VoidCallback onOpenStreak;

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageProvider>();
    final onFree = tier == AccessTier.free;

    return Row(
      children: [
        Semantics(
          button: true,
          label: language.t('secondary_menu'),
          child: InteractiveLift(
            key: const Key('base-home-menu'),
            onTap: onOpenMenu,
            borderRadius: 24,
            glowColor: AppColors.edgeGlowSoft,
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    AppColors.backgroundLight.withValues(alpha: 0.30),
                    AppColors.surface.withValues(alpha: 0.20),
                  ],
                ),
                border: Border.all(
                  color: AppColors.glassBorder.withValues(alpha: 0.22),
                  width: 0.5,
                ),
              ),
              child: Icon(
                CupertinoIcons.person_fill,
                color: AppColors.secondaryLabel,
                size: 18,
              ),
            ),
          ),
        ),
        const SizedBox(width: 9),
        Flexible(
          child: ShortcutPill(
            key: const Key('base-home-plan'),
            label: onFree
                ? language.t('base_home_plan_go_pro')
                : language.t('base_home_plan_pro'),
            icon: onFree
                ? CupertinoIcons.arrow_up_circle_fill
                : CupertinoIcons.checkmark_seal_fill,
            iconColor: onFree ? AppColors.secondaryLabel : AppColors.success,
            labelColor: AppColors.secondaryLabel,
            labelFontSize: onFree ? null : 15,
            labelFontWeight: onFree ? null : FontWeight.w700,
            iconSize: onFree ? 12 : 15,
            onTap: onOpenPlan,
          ),
        ),
        const Spacer(),
        StreakPill(
          key: const Key('base-home-streak'),
          streak: winStreak,
          onTap: onOpenStreak,
        ),
      ],
    );
  }
}
