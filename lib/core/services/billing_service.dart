import 'dart:convert';
import 'dart:async';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'offline_cache.dart';

import '../access/access_config.dart';
import '../access/access_repository.dart';
import '../access/access_tier.dart';
import '../access/entitlement_controller.dart';
import '../access/package_tier.dart';
import '../notifications/notification_center.dart';
import '../notifications/sources/trial_notifications.dart';
import 'billing_diagnostics_service.dart';
import 'trial_offer.dart';

enum BillingPurchaseStatus {
  success,
  pendingBackendSync,
  userCancelled,
  nothingToRestore,
  unavailable,
  failed,
}

class BillingPurchaseResult {
  final BillingPurchaseStatus status;
  final String? message;

  const BillingPurchaseResult({required this.status, this.message});

  bool get succeeded =>
      status == BillingPurchaseStatus.success ||
      status == BillingPurchaseStatus.pendingBackendSync;
}

class BillingService {
  static final BillingService _instance = BillingService._internal();

  factory BillingService() => _instance;

  BillingService._internal();

  final AccessRepository _access = AccessRepository();
  final SupabaseClient _client = Supabase.instance.client;
  final BillingDiagnosticsService _diag = BillingDiagnosticsService();

  StreamSubscription<AuthState>? _authSubscription;
  bool _initialized = false;
  bool _configured = false;
  String? _configuredUserId;
  AccessConfig? _config;
  EntitlementController? _entitlements;
  List<BillingPackageOption>? _cachedOptions;

  bool get isConfigured => _configured;

  /// The plan system to tell when the store confirms a purchase or a restore.
  /// Bound once at start-up, where the controller is created.
  void bindEntitlements(EntitlementController entitlements) {
    _entitlements = entitlements;
  }

  /// Last successfully fetched package options, if any. Lets the paywall render
  /// prices instantly (as FutureBuilder initialData) instead of flashing empty
  /// for ~2s while RevenueCat offerings load.
  ///
  /// Before this session has read them, the offers the device kept from the
  /// last read are given instead (L39): the paywall opens with its prices. They
  /// are the store's, the same for whoever is signed in, so they are kept for
  /// the device; on iPhone the right to a free trial follows the Apple ID, which
  /// is the device's too. Buying always reads the offer again first, and the
  /// trial reminder only fires for a trial the store really holds.
  List<BillingPackageOption>? get cachedPackageOptions =>
      _cachedOptions ?? _heldOptions();

  static const String _heldOptionsKey = 'billing_package_options_v1';

  static List<BillingPackageOption>? _heldOptions() {
    final raw = OfflineCache.memory?.getString(_heldOptionsKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final options = [
        for (final row in (jsonDecode(raw) as List).whereType<Map>())
          BillingPackageOption.fromJson(row.cast<String, dynamic>()),
      ];
      return options.isEmpty ? null : options;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _keepOptions(List<BillingPackageOption> options) async {
    try {
      final prefs = OfflineCache.memory ?? await SharedPreferences.getInstance();
      await prefs.setString(
        _heldOptionsKey,
        jsonEncode([for (final option in options) option.toJson()]),
      );
    } catch (_) {}
  }

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    _registerTrialReminder();
    try {
      await _configureIfPossible();
      // Warm the offerings cache in the background so the first paywall (the
      // onboarding upsell) shows prices immediately instead of after a delay.
      unawaited(getPackageOptions());
    } catch (_) {
      _configured = false;
      _configuredUserId = null;
    }
    _authSubscription = _client.auth.onAuthStateChange.listen((event) async {
      await _syncIdentity(event.session?.user.id);
    });
  }

  Future<void> dispose() async {
    await _authSubscription?.cancel();
    _authSubscription = null;
    _initialized = false;
    _configured = false;
    _configuredUserId = null;
  }

  Future<List<BillingPackageOption>> getPackageOptions() async {
    if (!await _configureIfPossible()) return const [];

    try {
      await _diag.log('offerings_fetch_start');
      final offerings = await Purchases.getOfferings();
      final offering = _tiersOffering(offerings);
      if (offering == null) {
        await _diag.log('offerings_fetch_empty');
        return const [];
      }

      // Monthly, then weekly, then the rest. The annual plan is filtered out
      // here (see [sellablePackages]) so retiring it in the store is not a
      // prerequisite for it to disappear from the app. A package that names no
      // plan is not sold at all: the paywall cannot place it.
      final sellable = sellableOfferingPackages(offering);
      final eligibility = await _trialEligibility(sellable);
      final options = <BillingPackageOption>[
        for (final package in sellable)
          BillingPackageOption.fromPackage(
            package,
            trialEligible: shouldShowTrial(
              status: eligibility[package.storeProduct.identifier],
              isAndroid: Platform.isAndroid,
            ),
          ),
      ];
      await _diag.log(
        'offerings_fetch_success',
        data: {'count': options.length},
      );
      _cachedOptions = options;
      await _keepOptions(options);
      return options;
    } catch (_) {
      await _diag.log('offerings_fetch_failed');
      return const [];
    }
  }

  Future<BillingPurchaseResult> purchasePremium({
    String? packageIdentifier,
  }) async {
    if (!await _configureIfPossible()) {
      await _diag.log('purchase_unavailable');
      return const BillingPurchaseResult(
        status: BillingPurchaseStatus.unavailable,
      );
    }

    try {
      await _diag.log('purchase_start');
      final offerings = await Purchases.getOfferings();
      final offering = _tiersOffering(offerings);
      final package = packageForPurchase(offering, packageIdentifier);
      if (package == null) {
        await _diag.log('purchase_no_package');
        return const BillingPurchaseResult(
          status: BillingPurchaseStatus.unavailable,
        );
      }

      await _diag.log(
        'purchase_package_selected',
        data: {
          'identifier': package.identifier,
          'storeProductId': package.storeProduct.identifier,
        },
      );
      await Purchases.purchase(PurchaseParams.package(package));
      final plan = await _settlePlan('purchase');
      return BillingPurchaseResult(
        status: plan.confirmed
            ? BillingPurchaseStatus.success
            : BillingPurchaseStatus.pendingBackendSync,
      );
    } on PlatformException catch (error) {
      final code = PurchasesErrorHelper.getErrorCode(error);
      if (code == PurchasesErrorCode.purchaseCancelledError) {
        await _diag.log('purchase_cancelled');
        return const BillingPurchaseResult(
          status: BillingPurchaseStatus.userCancelled,
        );
      }
      await _diag.log(
        'purchase_failed_platform',
        data: {'code': code.name, 'message': error.message},
      );
      return BillingPurchaseResult(
        status: BillingPurchaseStatus.failed,
        message: error.message,
      );
    } catch (error) {
      await _diag.log('purchase_failed', data: {'error': error.toString()});
      return BillingPurchaseResult(
        status: BillingPurchaseStatus.failed,
        message: error.toString(),
      );
    }
  }

  Future<BillingPurchaseResult> restorePurchases() async {
    if (!await _configureIfPossible()) {
      await _diag.log('restore_unavailable');
      return const BillingPurchaseResult(
        status: BillingPurchaseStatus.unavailable,
      );
    }

    try {
      await _diag.log('restore_start');
      await Purchases.restorePurchases();
      final plan = await _settlePlan('restore');
      return BillingPurchaseResult(
        status: plan.confirmed
            ? BillingPurchaseStatus.success
            : plan.vouched
            ? BillingPurchaseStatus.pendingBackendSync
            : BillingPurchaseStatus.nothingToRestore,
      );
    } on PlatformException catch (error) {
      await _diag.log(
        'restore_failed_platform',
        data: {'message': error.message},
      );
      return BillingPurchaseResult(
        status: BillingPurchaseStatus.failed,
        message: error.message,
      );
    } catch (error) {
      await _diag.log('restore_failed', data: {'error': error.toString()});
      return BillingPurchaseResult(
        status: BillingPurchaseStatus.failed,
        message: error.toString(),
      );
    }
  }

  /// Tells the plan system what the store just did, then lets it ask the
  /// server. `vouched`: the store reports an entitlement of ours, so the plan
  /// is granted at once. `confirmed`: the server agrees too.
  Future<({bool vouched, bool confirmed})> _settlePlan(String event) async {
    final entitlements = _entitlements;
    if (entitlements == null) return (vouched: false, confirmed: false);
    final vouched = await entitlements.startPurchaseGrace();
    await entitlements.refresh();
    await _diag.log(
      '${event}_post_activation',
      data: {
        'vouched': vouched,
        'tier': entitlements.tier.name,
        'provisional': entitlements.isProvisional,
      },
    );
    return (
      vouched: vouched,
      confirmed: vouched && !entitlements.isProvisional,
    );
  }

  Future<bool> _configureIfPossible() async {
    try {
      _config = await _access.fetchConfig();
      final apiKey = _apiKeyForPlatform(_config!);
      if (apiKey == null || apiKey.isEmpty) {
        _configured = false;
        await _diag.log('configure_no_api_key');
        return false;
      }

      final userId = _client.auth.currentUser?.id;
      if (_configured && _configuredUserId == userId) {
        return true;
      }

      final configuration = PurchasesConfiguration(apiKey)..appUserID = userId;

      await Purchases.setLogLevel(LogLevel.warn);
      await Purchases.configure(configuration);
      _configured = true;
      _configuredUserId = userId;
      await _diag.log(
        'configure_success',
        data: {'hasUser': userId != null && userId.isNotEmpty},
      );
      return true;
    } catch (_) {
      _configured = false;
      _configuredUserId = null;
      await _diag.log('configure_failed');
      return false;
    }
  }

  Future<void> _syncIdentity(String? userId) async {
    if (!_configured) {
      await _configureIfPossible();
      return;
    }

    try {
      if (userId == null || userId.isEmpty) {
        if (_configuredUserId != null) {
          await _diag.log('identity_logout');
          await Purchases.logOut();
          _configuredUserId = null;
        }
        return;
      }
      if (_configuredUserId != userId) {
        await _diag.log('identity_login');
        await Purchases.logIn(userId);
        _configuredUserId = userId;
      }
    } catch (_) {
      _configured = false;
      _configuredUserId = null;
      await _diag.log('identity_sync_failed');
    }
  }

  /// Puts the pre-charge warning of a free trial on the notification schedule.
  /// Registered unconditionally and cheap when there is no trial: the source
  /// reads the store's entitlement and returns nothing unless it is a trial
  /// that will really convert.
  void _registerTrialReminder() {
    NotificationCenter.instance.registerSource(
      TrialNotificationSource.sourceId,
      TrialNotificationSource(
        snapshot: _trialSnapshot,
        translator: NotificationCenter.instance.translate,
        priceFor: (productId) {
          for (final option in _cachedOptions ?? const <BillingPackageOption>[]) {
            if (option.package?.storeProduct.identifier == productId) {
              return '${option.priceLabel}${_cadenceSuffix(option.cadence)}';
            }
          }
          return null;
        },
      ).call,
    );
  }

  String _cadenceSuffix(BillingCadence cadence) {
    final isFr =
        NotificationCenter.instance.translate('notif_trial_locale') == 'fr';
    return switch (cadence) {
      BillingCadence.week => isFr ? '/semaine' : '/week',
      BillingCadence.month => isFr ? '/mois' : '/month',
      BillingCadence.other => '',
    };
  }

  Future<TrialSnapshot?> _trialSnapshot() async {
    if (!_configured) return null;
    final config = _config ?? await _access.fetchConfig();
    final entitlementId = config.revenuecatEntitlementId.trim();
    if (entitlementId.isEmpty) return null;
    final info = await Purchases.getCustomerInfo();
    final entitlement = info.entitlements.all[entitlementId];
    if (entitlement == null) return null;
    final expiration = entitlement.expirationDate;
    return TrialSnapshot(
      isActive: entitlement.isActive,
      periodType: entitlement.periodType,
      willRenew: entitlement.willRenew,
      expiration: expiration == null
          ? null
          : DateTime.tryParse(expiration)?.toLocal(),
      productIdentifier: entitlement.productIdentifier,
    );
  }

  /// Called once a free trial has just been bought: asks for notification
  /// permission in the one moment the reason is obvious ("so we can remind you
  /// before the first charge"), then schedules the reminder now rather than
  /// waiting for the next foreground.
  Future<void> armTrialReminder() async {
    await NotificationCenter.instance.requestPermissionsOnce();
    await NotificationCenter.instance.sync();
  }

  /// The offering that sells the plans: the `tiers` one (Pro and God) when it is
  /// configured and present, otherwise the configured or current offering. A
  /// build that finds only the historical `default` offering sells God alone.
  Offering? _tiersOffering(Offerings offerings) {
    final tiersId = _config?.revenuecatTiersOfferingId?.trim();
    if (tiersId != null && tiersId.isNotEmpty) {
      final candidate = offerings.getOffering(tiersId);
      if (candidate != null) return candidate;
    }
    return _selectOffering(offerings);
  }

  Offering? _selectOffering(Offerings offerings) {
    final preferredId = _config?.revenuecatOfferingId?.trim();
    if (preferredId != null && preferredId.isNotEmpty) {
      final candidate = offerings.getOffering(preferredId);
      if (candidate != null) return candidate;
    }
    return offerings.current;
  }


  /// Store verdict on the free trial for each product that carries one. A
  /// failed lookup returns an empty map, which [shouldShowTrial] reads as
  /// "do not promise a trial".
  Future<Map<String, IntroEligibilityStatus>> _trialEligibility(
    List<Package> packages,
  ) async {
    final ids = <String>{
      for (final package in packages)
        if (freeTrialDaysOf(package.storeProduct) != null)
          package.storeProduct.identifier,
    }.toList();
    if (ids.isEmpty) return const {};
    try {
      final result = await Purchases.checkTrialOrIntroductoryPriceEligibility(
        ids,
      );
      return {for (final e in result.entries) e.key: e.value.status};
    } catch (_) {
      await _diag.log('trial_eligibility_failed');
      return const {};
    }
  }

  String? _apiKeyForPlatform(AccessConfig config) {
    if (Platform.isIOS) return config.revenuecatIosApiKey;
    if (Platform.isAndroid) return config.revenuecatAndroidApiKey;
    return null;
  }
}

/// What the paywall may sell from [offering]: monthly first, then weekly, then
/// the rest. The annual plan is never among them, and a package that names no
/// plan is not sold at all.
@visibleForTesting
List<Package> sellableOfferingPackages(Offering offering) => sellablePackages([
  ?offering.monthly,
  ?offering.weekly,
  ?offering.lifetime,
  ...offering.availablePackages,
]).where((p) => tierOfPackage(p) != null).toList();

/// The package a purchase buys. A purchase never silently becomes another plan:
/// an identifier that is not sellable in this offering (a retired annual plan, a
/// stale paywall, a Pro package the offering does not carry) resolves to
/// nothing. Only a purchase with no identifier at all falls back to God, the plan
/// the app has always sold, never Pro.
@visibleForTesting
Package? packageForPurchase(Offering? offering, String? identifier) {
  if (offering == null) return null;
  final sellable = sellableOfferingPackages(offering);
  if (identifier == null || identifier.isEmpty) {
    return defaultSellablePackage(
      sellable.where((p) => tierOfPackage(p) == AccessTier.god),
    );
  }
  for (final package in sellable) {
    if (package.identifier == identifier) return package;
  }
  return null;
}

class BillingPackageOption {
  final String identifier;
  final String title;
  final String priceLabel;
  final String durationLabel;
  final String? renewalLabel;
  final String? introOfferLabel;
  final bool isLifetime;

  /// The store's own package. Null for an offer kept on the device from an
  /// earlier read: buying reads the offer again by [identifier].
  final Package? package;

  /// The price as a number, in the store's currency.
  final double price;

  /// Length of the free trial the product carries, whether or not this user may
  /// still use it. Null when the product has none.
  final int? freeTrialDays;

  /// The store said this user can still take the free trial.
  final bool trialEligible;

  final BillingCadence cadence;

  /// The plan this option buys (Pro or God). Null only for a package the app
  /// does not know, which is never offered.
  final AccessTier? tier;

  const BillingPackageOption({
    required this.identifier,
    required this.title,
    required this.priceLabel,
    required this.durationLabel,
    required this.price,
    this.package,
    this.renewalLabel,
    this.introOfferLabel,
    this.isLifetime = false,
    this.freeTrialDays,
    this.trialEligible = false,
    this.cadence = BillingCadence.other,
    this.tier,
  });

  /// The trial to spell out on the paywall for this option, or null. Both the
  /// product's offer and the user's eligibility must hold: a returning
  /// subscriber must never be shown a free week the store will refuse them.
  int? get trialDaysToShow => trialEligible ? freeTrialDays : null;

  /// What the device keeps of the offer: everything the paywall shows.
  Map<String, dynamic> toJson() => {
    'identifier': identifier,
    'title': title,
    'price_label': priceLabel,
    'duration_label': durationLabel,
    'renewal_label': renewalLabel,
    'intro_offer_label': introOfferLabel,
    'is_lifetime': isLifetime,
    'price': price,
    'free_trial_days': freeTrialDays,
    'trial_eligible': trialEligible,
    'cadence': cadence.name,
    'tier': tier?.name,
  };

  factory BillingPackageOption.fromJson(Map<String, dynamic> json) {
    return BillingPackageOption(
      identifier: json['identifier'] as String,
      title: json['title'] as String,
      priceLabel: json['price_label'] as String,
      durationLabel: json['duration_label'] as String,
      renewalLabel: json['renewal_label'] as String?,
      introOfferLabel: json['intro_offer_label'] as String?,
      isLifetime: json['is_lifetime'] == true,
      price: (json['price'] as num).toDouble(),
      freeTrialDays: (json['free_trial_days'] as num?)?.toInt(),
      trialEligible: json['trial_eligible'] == true,
      cadence: BillingCadence.values.firstWhere(
        (c) => c.name == json['cadence'],
        orElse: () => BillingCadence.other,
      ),
      tier: AccessTier.values
          .where((tier) => tier.name == json['tier'])
          .firstOrNull,
    );
  }

  factory BillingPackageOption.fromPackage(
    Package package, {
    bool trialEligible = false,
  }) {
    final storeProduct = package.storeProduct;
    final durationLabel = _durationLabelForPackage(package);
    final renewalLabel = _renewalLabelForPackage(package, storeProduct);
    final freeTrialDays = freeTrialDaysOf(storeProduct);
    return BillingPackageOption(
      identifier: package.identifier,
      title: _titleForPackage(package, storeProduct),
      priceLabel: storeProduct.priceString,
      durationLabel: durationLabel,
      renewalLabel: renewalLabel,
      // A free trial is described by the paywall in the user's language, with
      // dates; the generic "€0.00 for the first week" label stays only for
      // paid introductory prices.
      introOfferLabel: freeTrialDays != null
          ? null
          : _introOfferLabelForProduct(storeProduct),
      isLifetime: package.packageType == PackageType.lifetime,
      package: package,
      price: storeProduct.price,
      freeTrialDays: freeTrialDays,
      trialEligible: trialEligible && freeTrialDays != null,
      cadence: cadenceOf(storeProduct.subscriptionPeriod),
      tier: tierOfPackage(package),
    );
  }
}

String _titleForPackage(Package package, StoreProduct product) {
  switch (package.packageType) {
    case PackageType.weekly:
      return 'Weekly';
    case PackageType.monthly:
      return 'Monthly';
    case PackageType.twoMonth:
      return '2 Months';
    case PackageType.threeMonth:
      return '3 Months';
    case PackageType.sixMonth:
      return '6 Months';
    case PackageType.annual:
      return 'Annual';
    case PackageType.lifetime:
      return 'Lifetime';
    case PackageType.custom:
    case PackageType.unknown:
      return product.title.trim().isEmpty ? 'Premium' : product.title;
  }
}

String _durationLabelForPackage(Package package) {
  switch (package.packageType) {
    case PackageType.weekly:
      return '1 week';
    case PackageType.monthly:
      return '1 month';
    case PackageType.twoMonth:
      return '2 months';
    case PackageType.threeMonth:
      return '3 months';
    case PackageType.sixMonth:
      return '6 months';
    case PackageType.annual:
      return '12 months';
    case PackageType.lifetime:
      return 'One-time purchase';
    case PackageType.custom:
    case PackageType.unknown:
      return 'Subscription';
  }
}

String? _renewalLabelForPackage(Package package, StoreProduct product) {
  if (package.packageType == PackageType.lifetime) {
    return 'One-time purchase';
  }

  final period = product.subscriptionPeriod;
  if (period == null || period.isEmpty) {
    return 'Auto-renewable subscription';
  }

  return switch (period) {
    'P1W' => 'Auto-renews every week',
    'P1M' => 'Auto-renews every month',
    'P2M' => 'Auto-renews every 2 months',
    'P3M' => 'Auto-renews every 3 months',
    'P6M' => 'Auto-renews every 6 months',
    'P1Y' => 'Auto-renews every year',
    _ => 'Auto-renewable subscription',
  };
}

String? _introOfferLabelForProduct(StoreProduct product) {
  final intro = product.introductoryPrice;
  if (intro == null) return null;

  final unitLabel = switch (intro.periodUnit) {
    PeriodUnit.day =>
      intro.periodNumberOfUnits == 1
          ? 'day'
          : '${intro.periodNumberOfUnits} days',
    PeriodUnit.week =>
      intro.periodNumberOfUnits == 1
          ? 'week'
          : '${intro.periodNumberOfUnits} weeks',
    PeriodUnit.month =>
      intro.periodNumberOfUnits == 1
          ? 'month'
          : '${intro.periodNumberOfUnits} months',
    PeriodUnit.year =>
      intro.periodNumberOfUnits == 1
          ? 'year'
          : '${intro.periodNumberOfUnits} years',
    PeriodUnit.unknown => 'period',
  };

  if (intro.cycles <= 1) {
    return '${intro.priceString} for the first $unitLabel';
  }
  return '${intro.priceString} for ${intro.cycles} billing cycles';
}
