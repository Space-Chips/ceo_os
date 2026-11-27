import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';

import '../../../components/liquid_button.dart';
import '../../../core/access/access_config.dart';
import '../../../core/access/access_repository.dart';
import '../../../core/access/access_tier.dart';
import '../../../core/access/entitlement_controller.dart';
import '../../../core/providers/language_provider.dart';
import '../../../core/providers/theme_provider.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/theme/theme_access.dart';
import '../../../core/theme/theme_catalog.dart';

class ThemePickerScreen extends StatefulWidget {
  final VoidCallback onContinue;

  const ThemePickerScreen({super.key, required this.onContinue});

  @override
  State<ThemePickerScreen> createState() => _ThemePickerScreenState();
}

class _ThemePickerScreenState extends State<ThemePickerScreen> {
  AccessConfig _config = const AccessConfig();

  @override
  void initState() {
    super.initState();
    _loadConfig();
  }

  Future<void> _loadConfig() async {
    try {
      final config = await AccessRepository().fetchConfig();
      if (!mounted) return;
      setState(() => _config = config);
    } catch (_) {}
  }

  bool _isPro(String presetId) => _config.proThemes.contains(presetId);

  void _onSelect(BuildContext context, AppThemePreset preset) {
    final tier = context.read<EntitlementController>().tier;
    // A locked theme does nothing here: its Pro badge shows why. The paywall
    // comes later in the onboarding, not on this tap.
    if (!isThemeAvailable(preset.id, tier, _config)) return;
    context.read<ThemeProvider>().selectThemeForOnboarding(preset.id);
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    final language = context.watch<LanguageProvider>();
    final isFr = language.languageCode.toLowerCase().startsWith('fr');
    final selectedId = theme.currentPreset.id;
    final tier = context.select<EntitlementController, AccessTier>(
      (e) => e.tier,
    );
    final proLabel = language.t('theme_pro_badge');

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 6),
            Expanded(
              child: ListView.separated(
                padding: EdgeInsets.zero,
                itemCount: ThemeCatalog.presets.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (context, index) {
                  final preset = ThemeCatalog.presets[index];
                  return _ThemeRow(
                    preset: preset,
                    selected: preset.id == selectedId,
                    isPro: _isPro(preset.id),
                    locked: !isThemeAvailable(preset.id, tier, _config),
                    proLabel: proLabel,
                    onTap: () => _onSelect(context, preset),
                  );
                },
              ),
            ),
            const SizedBox(height: 16),
            LiquidButton(
              label: isFr ? 'Continuer' : 'Continue',
              onPressed: widget.onContinue,
              fullWidth: true,
              height: 54,
            ),
          ],
        ),
      ),
    );
  }
}

class _ThemeRow extends StatelessWidget {
  final AppThemePreset preset;
  final bool selected;
  final bool isPro;
  final bool locked;
  final String proLabel;
  final VoidCallback onTap;

  const _ThemeRow({
    required this.preset,
    required this.selected,
    required this.isPro,
    required this.locked,
    required this.proLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final palette = preset.palette;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Opacity(
        opacity: locked ? 0.55 : 1,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            color: AppColors.cardBackgroundStrong.withValues(alpha: 0.46),
            border: Border.all(
              color: selected
                  ? AppColors.label.withValues(alpha: 0.55)
                  : AppColors.border.withValues(alpha: 0.30),
              width: selected ? 0.8 : 0.5,
            ),
          ),
          child: Row(
            children: [
              _ThemeSwatch(palette: palette),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            preset.name,
                            style: AppTypography.body.copyWith(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: AppColors.label,
                            ),
                          ),
                        ),
                        if (isPro) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              color: AppColors.cardBackgroundStrong.withValues(
                                alpha: 0.70,
                              ),
                              border: Border.all(
                                color: AppColors.border.withValues(alpha: 0.40),
                                width: 0.5,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (locked) ...[
                                  Icon(
                                    CupertinoIcons.lock_fill,
                                    size: 9,
                                    color: AppColors.secondaryLabel,
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                Text(
                                  proLabel,
                                  style: AppTypography.overline.copyWith(
                                    fontSize: 9,
                                    color: AppColors.secondaryLabel,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1.2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              _SelectionRadio(selected: selected),
            ],
          ),
        ),
      ),
    );
  }

}

class _ThemeSwatch extends StatelessWidget {
  final AppThemePalette palette;

  const _ThemeSwatch({required this.palette});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 60,
      height: 60,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: palette.bgPrimary,
        border: Border.all(
          color: AppColors.border.withValues(alpha: 0.30),
          width: 0.5,
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 4,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(2),
              color: palette.textPrimary.withValues(alpha: 0.85),
            ),
          ),
          const SizedBox(height: 4),
          Container(
            width: 18,
            height: 4,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(2),
              color: palette.accent,
            ),
          ),
        ],
      ),
    );
  }
}

class _SelectionRadio extends StatelessWidget {
  final bool selected;

  const _SelectionRadio({required this.selected});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected
            ? AppColors.label.withValues(alpha: 0.18)
            : AppColors.background.withValues(alpha: 0.30),
        border: Border.all(
          color: selected
              ? AppColors.label.withValues(alpha: 0.85)
              : AppColors.border.withValues(alpha: 0.35),
          width: selected ? 1.2 : 0.5,
        ),
      ),
      child: selected
          ? Icon(CupertinoIcons.checkmark_alt, size: 14, color: AppColors.label)
          : null,
    );
  }
}
