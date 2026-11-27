import 'package:flutter/foundation.dart';

/// The remote knobs that shape what a plan gets, read from `app_configs`.
///
/// Two rows feed it, `global` and `premium`, and `premium` wins. Every value
/// has a default, so the app stays usable when the config cannot be reached.
@immutable
class AccessConfig {
  /// The paid themes in production. Used whenever app_configs cannot say, so a
  /// missing or unreadable row keeps them closed.
  static const Set<String> defaultProThemes = {'royal_violet', 'modern_desert'};

  /// Free Blackout: sessions allowed per day, and the longest one (minutes).
  final int blackoutFreeDailySessions;
  final int blackoutFreeMaxMinutes;

  /// Themes only Pro (and above) can pick. An empty list is taken at its word:
  /// no theme is Pro.
  final Set<String> proThemes;

  /// RevenueCat: the God entitlement, the offerings, the public SDK keys.
  /// `revenuecatTiersOfferingId` is only read by versions that sell Pro.
  final String revenuecatEntitlementId;
  final String? revenuecatOfferingId;
  final String? revenuecatTiersOfferingId;
  final String? revenuecatIosApiKey;
  final String? revenuecatAndroidApiKey;

  const AccessConfig({
    this.blackoutFreeDailySessions = 1,
    this.blackoutFreeMaxMinutes = 30,
    this.proThemes = defaultProThemes,
    this.revenuecatEntitlementId = 'premium',
    this.revenuecatOfferingId,
    this.revenuecatTiersOfferingId,
    this.revenuecatIosApiKey,
    this.revenuecatAndroidApiKey,
  });

  /// [global] is overridden by [premium] key by key.
  factory AccessConfig.fromRows({
    Map<String, dynamic> global = const {},
    Map<String, dynamic> premium = const {},
  }) {
    final json = <String, dynamic>{...global, ...premium};
    return AccessConfig(
      blackoutFreeDailySessions: _int(
        json['blackout_free_daily_sessions'],
        fallback: 1,
      ),
      blackoutFreeMaxMinutes: _int(
        json['blackout_free_max_minutes'],
        fallback: 30,
      ),
      proThemes: _proThemes(json['pro_themes']),
      revenuecatEntitlementId:
          _string(json['revenuecat_entitlement_id']) ?? 'premium',
      revenuecatOfferingId: _string(json['revenuecat_offering_id']),
      revenuecatTiersOfferingId: _string(json['revenuecat_tiers_offering_id']),
      revenuecatIosApiKey: _string(json['revenuecat_ios_api_key']),
      revenuecatAndroidApiKey: _string(json['revenuecat_android_api_key']),
    );
  }

  /// Anything that is not a list (missing, null, a stray string) keeps the
  /// defaults: a malformed row must not open a paid theme.
  static Set<String> _proThemes(Object? raw) {
    if (raw is Iterable) return raw.map((value) => value.toString()).toSet();
    return defaultProThemes;
  }

  static int _int(Object? raw, {required int fallback}) {
    if (raw is int) return raw;
    if (raw is num) return raw.round();
    if (raw is String) return int.tryParse(raw.trim()) ?? fallback;
    return fallback;
  }

  static String? _string(Object? raw) {
    final value = raw?.toString().trim();
    return value == null || value.isEmpty ? null : value;
  }
}
