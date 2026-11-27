import 'package:ceo_os/core/access/access_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('with nothing to read, every value has a default', () {
    final config = AccessConfig.fromRows();

    expect(config.blackoutFreeDailySessions, 1);
    expect(config.blackoutFreeMaxMinutes, 30);
    expect(config.proThemes, isEmpty);
    expect(config.revenuecatEntitlementId, 'premium');
    expect(config.revenuecatOfferingId, isNull);
    expect(config.revenuecatTiersOfferingId, isNull);
    expect(config.revenuecatIosApiKey, isNull);
    expect(config.revenuecatAndroidApiKey, isNull);
  });

  test('the premium row wins over the global row, key by key', () {
    final config = AccessConfig.fromRows(
      global: {
        'blackout_free_max_minutes': 45,
        'blackout_free_daily_sessions': 2,
        'revenuecat_offering_id': 'from_global',
      },
      premium: {
        'blackout_free_max_minutes': 30,
        'revenuecat_tiers_offering_id': 'tiers',
      },
    );

    expect(config.blackoutFreeMaxMinutes, 30, reason: 'premium overrides');
    expect(config.blackoutFreeDailySessions, 2, reason: 'only global has it');
    expect(config.revenuecatOfferingId, 'from_global');
    expect(config.revenuecatTiersOfferingId, 'tiers');
  });

  test('reads the keys the plan contract names', () {
    final config = AccessConfig.fromRows(
      premium: {
        'blackout_free_daily_sessions': '3',
        'blackout_free_max_minutes': 20.0,
        'pro_themes': ['modern_desert', 'royal_violet'],
        'revenuecat_entitlement_id': ' premium ',
        'revenuecat_offering_id': 'default',
        'revenuecat_tiers_offering_id': 'tiers',
        'revenuecat_ios_api_key': 'appl_key',
        'revenuecat_android_api_key': '',
      },
    );

    expect(config.blackoutFreeDailySessions, 3);
    expect(config.blackoutFreeMaxMinutes, 20);
    expect(config.proThemes, {'modern_desert', 'royal_violet'});
    expect(config.revenuecatEntitlementId, 'premium');
    expect(config.revenuecatOfferingId, 'default');
    expect(config.revenuecatTiersOfferingId, 'tiers');
    expect(config.revenuecatIosApiKey, 'appl_key');
    expect(config.revenuecatAndroidApiKey, isNull, reason: 'blank is absent');
  });

  test('the old quota keys are no longer read', () {
    final config = AccessConfig.fromRows(
      premium: {
        'premium_themes': ['modern_desert'],
        'habits_free_limit': 99,
        'tasks_free_limit': 99,
        'notes_free_limit': 99,
        'focus_free_daily_limit': 99,
        'paywall_enabled': false,
        'launch_premium_labels_enabled': true,
      },
    );

    expect(
      config.proThemes,
      isEmpty,
      reason: 'premium_themes became pro_themes',
    );
    expect(config.blackoutFreeDailySessions, 1);
    expect(config.blackoutFreeMaxMinutes, 30);
  });

  test('a value of the wrong type falls back instead of failing', () {
    final config = AccessConfig.fromRows(
      premium: {
        'blackout_free_max_minutes': 'soon',
        'pro_themes': 'modern_desert',
      },
    );

    expect(config.blackoutFreeMaxMinutes, 30);
    expect(config.proThemes, isEmpty);
  });
}
