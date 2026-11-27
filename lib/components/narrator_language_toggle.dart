import 'package:flutter/cupertino.dart';
import 'package:provider/provider.dart';

import '../core/providers/language_provider.dart';
import '../core/theme/app_colors.dart';
import '../core/theme/app_typography.dart';

/// The language switch the narrator carries with it.
///
/// Wherever the narrator speaks, the user has to be able to say "not in that
/// language" — and be answered *in the sentence they are already reading*,
/// not after starting the conversation over. So this is one widget, placed
/// top-right on every narrated surface, rather than a picker copied into each
/// screen: the welcome intro grew its own, and six more copies is how the
/// label, the sheet and the persistence flag drift apart.
///
/// It writes with `persistToCloud: false` on purpose: the tap must land in the
/// sentence being typed, not behind a network write. The choice is still the
/// user's own, so [LanguageProvider.setLanguage] records it as owed to the
/// account and the next sync carries it up — including a choice made during
/// onboarding, before there is an account to carry it to. That is what makes
/// this language the one the *next* narrated screen opens in.
class NarratorLanguageToggle extends StatelessWidget {
  /// The languages the narrator is actually written in. The app ships more
  /// UI locales, but every narrated line is authored as an `isFr` pair — so
  /// offering a third here would promise a voice that does not exist.
  static const List<(String code, String nativeLabel)> languages = [
    ('en', 'English'),
    ('fr', 'Français'),
  ];

  /// Slightly dimmed by default: it has to be findable without competing with
  /// the line being written. [prominent] lifts it for surfaces that are dark,
  /// busy, or animated underneath it (the rank pack, the first-run panel).
  final bool prominent;

  const NarratorLanguageToggle({super.key, this.prominent = false});

  static String labelFor(String code) {
    final normalized = code.toLowerCase();
    for (final option in languages) {
      if (normalized.startsWith(option.$1)) return option.$2;
    }
    return languages.first.$2;
  }

  /// True when [code] selects the French narration. The single definition of
  /// the `isFr` flag every narrated surface is driven by.
  static bool isFrench(String code) => code.toLowerCase().startsWith('fr');

  /// [isFrench] for the ambient provider, rebuilding the caller on change.
  /// Every narrated screen needs exactly this line; it is here so none of them
  /// can forget the `watch` and end up with a toggle that changes nothing.
  static bool watch(BuildContext context) =>
      isFrench(context.watch<LanguageProvider>().languageCode);

  Future<void> _pick(BuildContext context) async {
    final language = context.read<LanguageProvider>();
    final current = language.languageCode.toLowerCase();
    final selected = await showCupertinoModalPopup<String>(
      context: context,
      builder: (popupContext) => CupertinoActionSheet(
        title: Text(language.t('language')),
        message: Text(language.t('language_picker_subtitle')),
        actions: [
          for (final option in languages)
            CupertinoActionSheetAction(
              isDefaultAction: current.startsWith(option.$1),
              onPressed: () => Navigator.of(popupContext).pop(option.$1),
              child: Text(option.$2),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.of(popupContext).pop(),
          child: Text(language.t('cancel')),
        ),
      ),
    );

    if (selected == null || current.startsWith(selected)) return;
    await language.setLanguage(selected, persistToCloud: false);
  }

  @override
  Widget build(BuildContext context) {
    final language = context.watch<LanguageProvider>();
    return CupertinoButton(
      // 44pt of touch target around a small label: the label stays discreet,
      // the tap target does not.
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      minimumSize: const Size(44, 44),
      onPressed: () => _pick(context),
      child: Text(
        labelFor(language.languageCode),
        style: AppTypography.footnote.copyWith(
          fontSize: 11.5,
          color: prominent ? AppColors.secondaryLabel : AppColors.tertiaryLabel,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
