import '../../../core/providers/language_provider.dart';
import '../../../core/widgets/rank_art.dart';
import '../state/blackout_stats.dart';

/// A duration in the wording the rest of the app already uses: "45m", "2h",
/// "2h 15m", or the French forms.
String insightsDuration(LanguageProvider language, int minutes) {
  if (minutes < 60) {
    return language
        .t('hub_duration_minutes')
        .replaceFirst('{minutes}', '$minutes');
  }
  final hours = minutes ~/ 60;
  final remaining = minutes % 60;
  if (remaining == 0) {
    return language.t('hub_duration_hours').replaceFirst('{hours}', '$hours');
  }
  return language
      .t('hub_duration_hours_minutes')
      .replaceFirst('{hours}', '$hours')
      .replaceFirst('{minutes}', '$remaining');
}

String insightsDays(LanguageProvider language, int days) =>
    language.t('rank_days_value').replaceFirst('{count}', '$days');

/// A rank as the screen names it, whatever spelling the server sent.
String insightsRankLabel(LanguageProvider language, String? rawRankName) {
  switch (RankArt.canonicalKey(rawRankName ?? '')) {
    case 'awakened':
      return language.t('rank_awakened');
    case 'immortal':
      return language.t('rank_immortal');
    case 'diamond':
      return language.t('rank_diamond');
    case 'platinum':
      return language.t('rank_platinum');
    case 'gold':
      return language.t('rank_gold');
    case 'silver':
      return language.t('rank_silver');
    case 'bronze':
      return language.t('rank_bronze');
    default:
      return language.t('rank_asleep');
  }
}

String insightsStepLabel(LanguageProvider language, InsightsRankStep step) {
  return switch (step) {
    InsightsRankStep.platinum => language.t('rank_platinum'),
    InsightsRankStep.diamond => language.t('rank_diamond'),
    InsightsRankStep.immortal => language.t('rank_immortal'),
    InsightsRankStep.awakened => language.t('rank_awakened'),
  };
}

/// The hour shown as a range, "21 h – 22 h" in French.
String insightsHourRange(LanguageProvider language, int startHour) {
  return language
      .t('insights_best_hour_value')
      .replaceFirst('{start}', '$startHour')
      .replaceFirst('{end}', '${(startHour + 1) % 24}');
}
