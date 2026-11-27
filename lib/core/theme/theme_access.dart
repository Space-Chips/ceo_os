import '../access/access_config.dart';
import '../access/access_tier.dart';
import '../access/paid_feature.dart';
import 'theme_catalog.dart';

/// Whether a plan may use the theme [presetId].
///
/// The one rule behind the profile, the onboarding and the downgrade: a theme
/// listed in `pro_themes` needs the plan of [PaidFeature.advancedThemes], any
/// other theme is open to everyone. A legacy id resolves to the theme it was
/// renamed to, so it cannot slip past the list.
bool isThemeAvailable(String presetId, AccessTier tier, AccessConfig config) {
  final id = ThemeCatalog.resolveById(presetId).id;
  if (!config.proThemes.contains(id)) return true;
  return tier.atLeast(PaidFeature.advancedThemes.requiredTier);
}
