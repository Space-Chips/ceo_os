import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';

import '../../core/access/access_tier.dart';
import '../../core/providers/language_provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';

/// Gratuit, Pro and God side by side. The rows are the plan table of
/// `_HUB/refonte_3_plans/PLAN.md` §1, nothing else.
class PremiumComparisonTable extends StatelessWidget {
  /// The plan the user has now: its column is marked. Null while the plan is
  /// not known yet: no column is marked, rather than a wrong one.
  final AccessTier? currentTier;

  const PremiumComparisonTable({
    super.key,
    this.currentTier = AccessTier.free,
  });

  @override
  Widget build(BuildContext context) {
    final t = context.watch<LanguageProvider>().t;
    final surface = AppColors.isDark
        ? AppColors.surface
        : AppColors.cardBackgroundAlt;

    final rows = <_Row>[
      _Row(t('cmp_row_screen_time'), t('cmp_full'), t('cmp_full'), t('cmp_full')),
      _Row(t('cmp_row_blackout'), t('cmp_blackout_limited'), t('cmp_unlimited'), t('cmp_unlimited')),
      _Row(t('cmp_row_rank'), t('cmp_yes'), t('cmp_yes'), t('cmp_yes')),
      _Row(t('cmp_row_stats'), t('cmp_yes'), t('cmp_yes'), t('cmp_yes')),
      _Row(t('cmp_row_stats_advanced'), t('cmp_no'), t('cmp_yes'), t('cmp_yes')),
      _Row(t('cmp_row_themes'), t('cmp_basic'), t('cmp_basic_plus'), t('cmp_basic_plus')),
      _Row(t('cmp_row_modules'), t('cmp_no'), t('cmp_no'), t('cmp_yes')),
      _Row(t('cmp_row_widgets'), t('cmp_blackout'), t('cmp_blackout'), t('cmp_all')),
      _Row(t('cmp_row_home'), t('cmp_home_base'), t('cmp_home_base'), t('cmp_home_god')),
    ];

    return Container(
      decoration: BoxDecoration(
        color: surface.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: AppColors.glassBorder.withValues(alpha: 0.45),
          width: 0.5,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.glassShadow,
            blurRadius: 28,
            offset: const Offset(0, 14),
            spreadRadius: -6,
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                _cell(
                  flex: 4,
                  text: t('cmp_head_feature'),
                  color: AppColors.tertiaryLabel,
                  header: true,
                ),
                _cell(
                  flex: 3,
                  text: t('cmp_head_free'),
                  color: AppColors.tertiaryLabel,
                  header: true,
                ),
                _cell(
                  flex: 3,
                  text: 'Pro',
                  color: AppColors.primaryOrange,
                  header: true,
                ),
                _cell(
                  flex: 3,
                  text: 'God',
                  color: AppColors.primaryOrange,
                  header: true,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                _cell(flex: 4, text: '', color: AppColors.tertiaryLabel),
                _currentMark(AccessTier.free, t),
                _currentMark(AccessTier.pro, t),
                _currentMark(AccessTier.god, t),
              ],
            ),
            const SizedBox(height: 10),
            for (var i = 0; i < rows.length; i++) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  _cell(
                    flex: 4,
                    text: rows[i].title,
                    color: AppColors.label,
                    bold: true,
                    fontSize: 14,
                  ),
                  _cell(
                    flex: 3,
                    text: rows[i].free,
                    color: AppColors.tertiaryLabel,
                    fontSize: 12,
                  ),
                  _cell(
                    flex: 3,
                    text: rows[i].pro,
                    color: AppColors.label,
                    bold: true,
                    fontSize: 12,
                  ),
                  _cell(
                    flex: 3,
                    text: rows[i].god,
                    color: AppColors.label,
                    bold: true,
                    fontSize: 12,
                  ),
                ],
              ),
              if (i < rows.length - 1) ...[
                const SizedBox(height: 10),
                Container(
                  height: 0.5,
                  color: AppColors.border.withValues(alpha: 0.18),
                ),
                const SizedBox(height: 10),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _currentMark(AccessTier tier, String Function(String) t) {
    final isCurrent = tier == currentTier;
    return Expanded(
      flex: 3,
      child: Text(
        isCurrent ? t('cmp_current') : '',
        textAlign: TextAlign.center,
        style: AppTypography.overline.copyWith(
          fontSize: 9,
          color: AppColors.success,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.8,
        ),
      ),
    );
  }

  Widget _cell({
    required int flex,
    required String text,
    required Color color,
    bool header = false,
    bool bold = false,
    double fontSize = 11,
  }) {
    return Expanded(
      flex: flex,
      child: Text(
        text,
        textAlign: flex == 4 ? TextAlign.start : TextAlign.center,
        style: AppTypography.footnote.copyWith(
          fontSize: header ? 11 : fontSize,
          color: color,
          fontWeight: header || bold ? FontWeight.w800 : FontWeight.w500,
          height: 1.3,
          letterSpacing: header ? 1.2 : 0,
        ),
      ),
    );
  }
}

class _Row {
  final String title;
  final String free;
  final String pro;
  final String god;

  const _Row(this.title, this.free, this.pro, this.god);
}
