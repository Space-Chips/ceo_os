import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';

import '../../components/components.dart';
import '../../core/access/entitlement_controller.dart';
import '../../core/providers/language_provider.dart';
import '../../core/providers/theme_provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import 'premium_comparison_table.dart';

class UpgradeScreen extends StatelessWidget {
  const UpgradeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    // Keep this screen reactive to live theme changes.
    context.watch<ThemeProvider>();
    final language = context.watch<LanguageProvider>();
    final t = language.t;
    final entitlements = context.watch<EntitlementController>();
    return CupertinoPageScaffold(
      backgroundColor: AppColors.background,
      navigationBar: CupertinoNavigationBar(
        backgroundColor: AppColors.background.withValues(alpha: 0.92),
        border: Border.all(color: AppColors.border.withValues(alpha: 0.2)),
        middle: Text(
          t('upgrade_title'),
          style: AppTypography.headline.copyWith(color: AppColors.label),
        ),
      ),
      child: AmbientBackdrop(
        child: SafeArea(
          // Before the plan is known the paywall draws its own skeleton (its
          // prices, button and terms as bones) and the table marks no column.
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
            children: [
              PaywallSurface(
                child: PremiumPaywallContent(
                  tier: entitlements.tier,
                  resolved: entitlements.isResolved,
                ),
              ),
              const SizedBox(height: 14),
              PremiumComparisonTable(
                currentTier: entitlements.isResolved ? entitlements.tier : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
