import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';

import '../core/providers/language_overrides.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';

class LegalDocumentSheet {
  const LegalDocumentSheet._();

  static Future<void> showPrivacyPolicy(BuildContext context, {bool isFr = false}) async {
    String t(String key) => _text(key, isFr: isFr);

    final sections = <_LegalSection>[
      _LegalSection(t('l13_priv_collect_title'), t('l13_priv_collect_body')),
      _LegalSection(t('l13_priv_use_title'), t('l13_priv_use_body')),
      _LegalSection(t('l13_priv_third_title'), t('l13_priv_third_body')),
      _LegalSection(t('l13_priv_storage_title'), t('l13_priv_storage_body')),
      _LegalSection(t('l13_priv_rights_title'), t('l13_priv_rights_body')),
    ];

    await _show(
      context,
      title: t('l13_privacy_title'),
      subtitle: t('l13_legal_updated'),
      sections: sections,
    );
  }

  static Future<void> showTermsOfUse(BuildContext context, {bool isFr = false}) async {
    final platform = switch (defaultTargetPlatform) {
      TargetPlatform.iOS => 'ios',
      TargetPlatform.android => 'android',
      _ => 'other',
    };
    final vars = {
      'store': _text('l13_store_$platform', isFr: isFr),
      'settings': _text('l13_settings_$platform', isFr: isFr),
      'account': _text('l13_account_$platform', isFr: isFr),
    };
    String t(String key) => _text(key, isFr: isFr, vars: vars);

    final sections = <_LegalSection>[
      _LegalSection(t('l13_terms_accept_title'), t('l13_terms_accept_body')),
      _LegalSection(t('l13_terms_account_title'), t('l13_terms_account_body')),
      _LegalSection(t('l13_terms_avail_title'), t('l13_terms_avail_body')),
      _LegalSection(t('l13_terms_subs_title'), t('l13_terms_subs_body')),
      _LegalSection(t('l13_terms_end_title'), t('l13_terms_end_body')),
    ];

    await _show(
      context,
      title: t('l13_terms_title'),
      subtitle: t('l13_legal_updated'),
      sections: sections,
    );
  }

  /// Prix des formules, en euros (France). Ce sont des données, pas du texte :
  /// les phrases qui les entourent sont dans le bloc L13 de language_overrides.
  static const _prices = <String, String>{
    'pro_month': '5,99 €',
    'pro_week': '1,99 €',
    'god_month': '12,99 €',
    'god_week': '3,99 €',
  };

  /// Lit une phrase du bloc L13 dans la langue choisie, puis remplace les
  /// `{clés}` par les prix et les noms de boutique.
  static String _text(
    String key, {
    required bool isFr,
    Map<String, String> vars = const {},
  }) {
    var value = kTranslationOverrides[isFr ? 'fr' : 'en']?[key] ?? key;
    for (final entry in {..._prices, ...vars}.entries) {
      value = value.replaceAll('{${entry.key}}', entry.value);
    }
    return value;
  }

  static Future<void> _show(
    BuildContext context, {
    required String title,
    required String subtitle,
    required List<_LegalSection> sections,
  }) async {
    await showCupertinoModalPopup<void>(
      context: context,
      // Stronger scrim so the page behind doesn't bleed colour through the
      // sheet — keeps the legal text readable in both light and dark themes.
      barrierColor: AppColors.overlayScrim.withValues(alpha: 0.88),
      builder: (popupContext) => SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
            // Opaque themed container instead of translucent GlassCard +
            // BackdropFilter. Glass blur over a white app surface in light
            // theme produced near-white text-on-white; using `background`
            // guarantees a solid contrast surface in every theme.
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                color: AppColors.background,
                border: Border.all(
                  color: AppColors.glassBorder.withValues(alpha: 0.55),
                  width: 0.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.glassShadow.withValues(
                      alpha: AppColors.isDark ? 0.32 : 0.14,
                    ),
                    blurRadius: 28,
                    offset: const Offset(0, 12),
                    spreadRadius: -10,
                  ),
                ],
              ),
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.headline.copyWith(
                                color: AppColors.label,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.caption1.copyWith(
                                color: AppColors.secondaryLabel,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () => Navigator.of(popupContext).pop(),
                        child: Icon(
                          CupertinoIcons.xmark_circle_fill,
                          color: AppColors.secondaryLabel,
                          size: 26,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.of(context).size.height * 0.62,
                    ),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: sections.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (_, index) {
                        final section = sections[index];
                        return Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(18),
                            // Solid themed card surface (not translucent) so
                            // body text always sits on an opaque background.
                            color: AppColors.cardBase,
                            border: Border.all(
                              color: AppColors.border.withValues(alpha: 0.45),
                              width: 0.5,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                section.title,
                                style: AppTypography.overline.copyWith(
                                  fontSize: 11,
                                  color: AppColors.primaryOrange,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.6,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                section.body,
                                style: AppTypography.body.copyWith(
                                  fontSize: 13,
                                  height: 1.5,
                                  // Use `label` (primary text) instead of
                                  // `secondaryLabel`. Secondary tones risk
                                  // low contrast on themed surfaces; primary
                                  // text is always WCAG-compliant.
                                  color: AppColors.label,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LegalSection {
  final String title;
  final String body;

  const _LegalSection(this.title, this.body);
}
