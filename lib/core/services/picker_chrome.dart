import '../providers/language_provider.dart';
import '../theme/app_colors.dart';

/// What Apple's picker shows around its list: its title, its two buttons, the
/// line above the list, and the app's light or dark.
///
/// The list itself is Apple's and cannot be styled. What surrounds it was
/// written in English in the native code and drawn in the system's look, so a
/// French user in a dark app got "Select Distractions" on a white sheet.
class PickerChrome {
  const PickerChrome({
    required this.title,
    required this.cancel,
    required this.done,
    required this.dark,
    this.subtitle,
    this.header,
  });

  /// The picker of apps to block, with [header] above the list when the
  /// caller has something to ask, such as which apps to tick.
  factory PickerChrome.apps(LanguageProvider language, {String? header}) =>
      PickerChrome(
        title: language.t('l30_picker_title'),
        cancel: language.t('l30_picker_cancel'),
        done: language.t('l30_picker_done'),
        dark: AppColors.isDark,
        header: header,
      );

  /// The picker of websites to block.
  factory PickerChrome.sites(LanguageProvider language) => PickerChrome(
    title: language.t('l30_picker_sites_title'),
    subtitle: language.t('l30_picker_sites_subtitle'),
    cancel: language.t('l30_picker_cancel'),
    done: language.t('l30_picker_done'),
    dark: AppColors.isDark,
  );

  final String title;
  final String? subtitle;
  final String cancel;
  final String done;
  final bool dark;
  final String? header;

  /// The arguments the native picker reads.
  Map<String, Object> toArguments() => {
    'title': title,
    'cancelLabel': cancel,
    'doneLabel': done,
    'isDarkTheme': dark,
    'subtitle': ?subtitle,
    'headerText': ?header,
  };
}
