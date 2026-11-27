import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import '../models/settings_models.dart';
import '../notifications/notification_center.dart';
import '../repositories/feature_repository.dart';
import '../utils/app_logger.dart';
import '../utils/domain_utils.dart';
import 'classic_blocking_local_store.dart';
import 'screen_time_service.dart';

/// On Android a category row keeps the selector `category:<key>` next to the
/// package names. The native side takes the bare key.
const String androidCategorySelectorPrefix = 'category:';

/// The category key of an Android selector, or null for a package name.
String? androidCategoryKeyOf(String selector) =>
    selector.startsWith(androidCategorySelectorPrefix)
    ? selector.substring(androidCategorySelectorPrefix.length)
    : null;

class ClassicBlockingSyncResult {
  final bool activePause;
  final int enforceableAppCount;
  final int enforceableWebsiteCount;
  final int effectiveTargetCount;

  const ClassicBlockingSyncResult({
    required this.activePause,
    required this.enforceableAppCount,
    required this.enforceableWebsiteCount,
    required this.effectiveTargetCount,
  });
}

class ClassicBlockingCoordinator {
  ClassicBlockingCoordinator({
    ClassicBlockingLocalStore? localStore,
    ScreenTimeService? screenTimeService,
  }) : _localStore = localStore ?? ClassicBlockingLocalStore(),
       _screenTimeService = screenTimeService ?? ScreenTimeService();

  final ClassicBlockingLocalStore _localStore;
  final ScreenTimeService _screenTimeService;

  String? _clean(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  List<String> _collectNonEmpty(Iterable<String?> values) {
    final out = <String>{};
    for (final value in values) {
      final cleaned = _clean(value);
      if (cleaned != null) {
        out.add(cleaned);
      }
    }
    return out.toList(growable: false);
  }

  /// Brings the native blocking state in line with these lists.
  ///
  /// One sync runs at a time, whichever coordinator asks: the editor, the hub
  /// and the onboarding each hold one, and a change used to set off a sync from
  /// several of them at once, each rewriting the whole shield on the iPhone's
  /// main thread, the one that also carries the taps (L43). A request made
  /// while a sync runs waits for it, and the requests that pile up meanwhile
  /// become a single sync made with the latest lists: each caller passes what is
  /// on record when it asks, so the latest is the most recent record.
  Future<ClassicBlockingSyncResult> syncNativeState({
    required List<BlockedApp> apps,
    required List<BlockedWebsite> websites,
    required List<RestPeriod> restPeriods,
    required bool adultShieldEnabled,
  }) {
    final next = _next ??= _QueuedSync();
    next.run = () => _syncOnce(
      apps: apps,
      websites: websites,
      restPeriods: restPeriods,
      adultShieldEnabled: adultShieldEnabled,
    );
    if (!_draining) unawaited(_drain());
    return next.done.future;
  }

  /// The sync waiting for the one in progress, if any.
  static _QueuedSync? _next;
  static bool _draining = false;

  static Future<void> _drain() async {
    _draining = true;
    try {
      while (_next != null) {
        final job = _next!;
        _next = null;
        try {
          job.done.complete(await job.run());
        } catch (error, stack) {
          job.done.completeError(error, stack);
        }
      }
    } finally {
      _draining = false;
    }
  }

  /// What the last sync handed the iPhone, as one string, with the day it was
  /// handed on (a new day resets the daily limits). A sync that would hand the
  /// same again does nothing: rewriting an unchanged shield blocks nothing more.
  /// Forgotten when the app comes back to the foreground, since the system may
  /// have cleared the shield meanwhile (Screen Time turned off then on again).
  static String? _appliedOnIos;
  static AppLifecycleListener? _resumeWatch;

  Future<ClassicBlockingSyncResult> _syncOnce({
    required List<BlockedApp> apps,
    required List<BlockedWebsite> websites,
    required List<RestPeriod> restPeriods,
    required bool adultShieldEnabled,
  }) async {
    // The Adult Shield rides in the websites list as a sentinel row, not as a
    // domain. It is taken out here, at the one place that talks to the native
    // side, so the marker never reaches iOS or Android as a bogus domain. The
    // flag alone carries the shield: it is required, because a caller that
    // forgot it used to switch the shield off on every sync.
    websites = websites
        .where(
          (site) =>
              (site.urlDomain ?? '').trim() !=
              FeatureRepository.adultContentShieldMarker,
        )
        .toList(growable: false);

    // The sync leaves the stored tokens alone. Its lists were read before it
    // ran, and a token saved since then (an app the onboarding blocked a moment
    // ago) is not in them: cleaning up against them erased that token, and the
    // app was neither blocked nor named. Each deletion removes its own token.
    final appBindings = await _localStore.loadAppBindings();
    final hydratedAppBindings = await _backfillIosAppBindings(
      apps: apps,
      existingBindings: appBindings,
    );
    var websiteBindings = await _localStore.loadWebsiteBindings();
    websiteBindings = await _backfillAndroidWebsiteBindings(
      websites: websites,
      existingBindings: websiteBindings,
    );
    websiteBindings = await _backfillIosWebsiteBindings(
      websites: websites,
      existingBindings: websiteBindings,
    );
    final pauseActive = _hasActivePause(restPeriods);

    final alwaysBlockedApps = apps.where(
      (item) =>
          _isFullyBlocked(item.timeLimitMinutes) &&
          _isAppEnforceable(hydratedAppBindings[item.id]),
    );
    final pauseScopedApps = apps.where(
      (item) => _isAppEnforceable(hydratedAppBindings[item.id]),
    );

    final alwaysBlockedSites = websites.where(
      (item) =>
          _isFullyBlocked(item.timeLimitMinutes) &&
          _isWebsiteEnforceable(websiteBindings[item.id]),
    );
    final pauseScopedSites = websites.where(
      (item) => _isWebsiteEnforceable(websiteBindings[item.id]),
    );

    final baseAppBindings = {
      for (final item in alwaysBlockedApps)
        item.id: hydratedAppBindings[item.id]!,
    };
    final baseWebsiteBindings = {
      for (final item in alwaysBlockedSites) item.id: websiteBindings[item.id]!,
    };
    final pauseAppBindings = {
      for (final item in pauseScopedApps)
        item.id: hydratedAppBindings[item.id]!,
    };
    final pauseWebsiteBindings = {
      for (final item in pauseScopedSites) item.id: websiteBindings[item.id]!,
    };

    final basePackageIdentifiers = _collectNonEmpty(
      baseAppBindings.values.map((binding) => binding.nativeIdentifier),
    );

    final basePayloads = _collectNonEmpty([
      ...baseAppBindings.values.map((binding) => binding.nativePayload),
      ...baseWebsiteBindings.values.map((binding) => binding.nativePayload),
    ]);

    final baseWebsiteDomains = _collectNonEmpty(
      baseWebsiteBindings.values.map((binding) => binding.nativeIdentifier),
    );

    final pausePackageIdentifiers = _collectNonEmpty(
      pauseAppBindings.values.map((binding) => binding.nativeIdentifier),
    );

    final pausePayloads = _collectNonEmpty([
      ...pauseAppBindings.values.map((binding) => binding.nativePayload),
      ...pauseWebsiteBindings.values.map((binding) => binding.nativePayload),
    ]);

    final pauseWebsiteDomains = _collectNonEmpty(
      pauseWebsiteBindings.values.map((binding) => binding.nativeIdentifier),
    );

    final baseClassicPackages = Platform.isIOS
        ? basePayloads
        : _androidPackageSelectors(basePackageIdentifiers);
    final baseCategoryKeys = Platform.isIOS
        ? const <String>[]
        : _androidCategoryKeys(basePackageIdentifiers);
    final pauseClassicPackages = Platform.isIOS
        ? pausePayloads
        : _androidPackageSelectors(pausePackageIdentifiers);
    final pauseCategoryKeys = Platform.isIOS
        ? const <String>[]
        : _androidCategoryKeys(pausePackageIdentifiers);
    final enabled =
        baseClassicPackages.isNotEmpty ||
        baseCategoryKeys.isNotEmpty ||
        baseWebsiteDomains.isNotEmpty ||
        adultShieldEnabled;
    final dailyLimitEntries = _buildDailyLimitEntries(
      apps: apps,
      websites: websites,
      appBindings: hydratedAppBindings,
      websiteBindings: websiteBindings,
    );
    final scheduledPausePeriods = restPeriods
        .map(_toNativePausePeriod)
        .whereType<Map<String, dynamic>>()
        .toList(growable: false);

    try {
      if (Platform.isIOS) {
        await _syncIos(
          packages: baseClassicPackages,
          websiteDomains: baseWebsiteDomains,
          adultShield: adultShieldEnabled,
          enabled: enabled,
          pausePackages: pauseClassicPackages,
          pauseWebsiteDomains: pauseWebsiteDomains,
          pausePeriods: scheduledPausePeriods,
          dailyLimits: dailyLimitEntries,
          notificationCopy: _limitNotificationCopy(),
        );
      } else {
        await _screenTimeService.syncClassicShieldConfig(
          baseClassicPackages,
          baseCategoryKeys,
          websiteDomains: baseWebsiteDomains,
          adultShield: adultShieldEnabled,
        );
        await _screenTimeService.setClassicShieldEnabled(enabled);
        await _screenTimeService.syncClassicPauseSchedule(
          pauseClassicPackages,
          pauseCategoryKeys,
          scheduledPausePeriods,
          websiteDomains: pauseWebsiteDomains,
        );
        await _screenTimeService.syncClassicDailyLimits(
          dailyLimitEntries,
          notificationCopy: _limitNotificationCopy(),
        );
      }
    } catch (error) {
      AppLogger.error('Failed to sync classic blocking state.', error);
    }

    return ClassicBlockingSyncResult(
      activePause: pauseActive,
      enforceableAppCount: hydratedAppBindings.values
          .where((item) => item.isEnforceable)
          .length,
      enforceableWebsiteCount: websiteBindings.values
          .where((item) => item.isEnforceable)
          .length,
      effectiveTargetCount: pauseActive
          ? pauseAppBindings.length + pauseWebsiteBindings.length
          : baseAppBindings.length + baseWebsiteBindings.length,
    );
  }

  /// The iPhone takes the whole configuration in one call and computes the
  /// shield once, where the four calls above each computed it again.
  Future<void> _syncIos({
    required List<String> packages,
    required List<String> websiteDomains,
    required bool adultShield,
    required bool enabled,
    required List<String> pausePackages,
    required List<String> pauseWebsiteDomains,
    required List<Map<String, dynamic>> pausePeriods,
    required List<Map<String, dynamic>> dailyLimits,
    required Map<String, String> notificationCopy,
  }) async {
    _resumeWatch ??= AppLifecycleListener(onResume: () => _appliedOnIos = null);
    final state = jsonEncode({
      'day': DateFormat('yyyy-MM-dd').format(DateTime.now()),
      'packages': packages,
      'websites': websiteDomains,
      'adultShield': adultShield,
      'enabled': enabled,
      'pausePackages': pausePackages,
      'pauseWebsites': pauseWebsiteDomains,
      'pausePeriods': pausePeriods,
      'dailyLimits': dailyLimits,
      'notificationCopy': notificationCopy,
    });
    if (state == _appliedOnIos) return;
    final applied = await _screenTimeService.syncClassicState(
      packages: packages,
      websiteDomains: websiteDomains,
      adultShield: adultShield,
      enabled: enabled,
      pausePackages: pausePackages,
      pauseWebsiteDomains: pauseWebsiteDomains,
      pausePeriods: pausePeriods,
      dailyLimits: dailyLimits,
      notificationCopy: notificationCopy,
    );
    // A call that failed leaves nothing recorded: the next sync tries again.
    _appliedOnIos = applied ? state : null;
  }

  bool _hasActivePause(List<RestPeriod> periods) {
    final now = DateTime.now();
    return periods.any((period) {
      final start = period.startTime;
      final end = period.endTime;
      if (end == null) return false;
      if (start != null && start.isAfter(now)) return false;
      return end.isAfter(now);
    });
  }

  Map<String, dynamic>? _toNativePausePeriod(RestPeriod period) {
    final start = period.startTime;
    final end = period.endTime;
    if (start == null || end == null) return null;
    if (!end.isAfter(start)) return null;
    return {
      'id': period.id,
      'startMillis': start.millisecondsSinceEpoch,
      'endMillis': end.millisecondsSinceEpoch,
    };
  }

  bool _isFullyBlocked(int? limitMinutes) => (limitMinutes ?? 0) <= 0;

  /// Android package names only: category rows travel apart, as bare keys.
  List<String> _androidPackageSelectors(List<String> selectors) => selectors
      .where((selector) => androidCategoryKeyOf(selector) == null)
      .toList(growable: false);

  List<String> _androidCategoryKeys(List<String> selectors) => [
    for (final selector in selectors) ?androidCategoryKeyOf(selector),
  ];

  bool _isAppEnforceable(ClassicBlockBinding? binding) =>
      binding != null &&
      (Platform.isIOS
          ? (binding.nativePayload?.trim().isNotEmpty ?? false)
          : (binding.nativeIdentifier?.trim().isNotEmpty ?? false));

  bool _isWebsiteEnforceable(ClassicBlockBinding? binding) =>
      binding != null &&
      (Platform.isIOS
          ? ((binding.nativePayload?.trim().isNotEmpty ?? false) ||
                (binding.nativeIdentifier?.trim().isNotEmpty ?? false))
          : (binding.nativeIdentifier?.trim().isNotEmpty ?? false));

  Future<Map<String, ClassicBlockBinding>> _backfillIosAppBindings({
    required List<BlockedApp> apps,
    required Map<String, ClassicBlockBinding> existingBindings,
  }) async {
    if (!Platform.isIOS) return existingBindings;

    var changed = false;
    final mutable = Map<String, ClassicBlockBinding>.from(existingBindings);
    for (final app in apps) {
      final existing = mutable[app.id];
      if (existing?.nativePayload?.trim().isNotEmpty ?? false) {
        continue;
      }
      final bundleId = existing?.nativeIdentifier?.trim();
      if (bundleId == null || bundleId.isEmpty) continue;
      final encoded = await _screenTimeService.encodeApplicationBundleSelection(
        bundleId,
      );
      if (encoded == null || encoded.trim().isEmpty) continue;

      final binding = ClassicBlockBinding(
        nativeIdentifier: bundleId,
        nativePayload: encoded.trim(),
      );
      mutable[app.id] = binding;
      await _localStore.saveAppBinding(
        rowId: app.id,
        nativeIdentifier: binding.nativeIdentifier,
        nativePayload: binding.nativePayload,
      );
      changed = true;
    }
    return changed ? mutable : existingBindings;
  }

  Future<Map<String, ClassicBlockBinding>> _backfillAndroidWebsiteBindings({
    required List<BlockedWebsite> websites,
    required Map<String, ClassicBlockBinding> existingBindings,
  }) async {
    if (!Platform.isAndroid) return existingBindings;

    var changed = false;
    final mutable = Map<String, ClassicBlockBinding>.from(existingBindings);
    for (final website in websites) {
      final existing = mutable[website.id];
      if (existing?.nativeIdentifier?.trim().isNotEmpty ?? false) {
        continue;
      }
      final normalized = normalizeDomainInput(
        website.urlDomain,
        allowedSpecialValues: {'__ADULT_CONTENT__'},
      );
      if (normalized == null || normalized == '__ADULT_CONTENT__') continue;
      final binding = ClassicBlockBinding(nativeIdentifier: normalized);
      mutable[website.id] = binding;
      await _localStore.saveWebsiteBinding(
        rowId: website.id,
        nativeIdentifier: normalized,
      );
      changed = true;
    }
    return changed ? mutable : existingBindings;
  }

  Future<Map<String, ClassicBlockBinding>> _backfillIosWebsiteBindings({
    required List<BlockedWebsite> websites,
    required Map<String, ClassicBlockBinding> existingBindings,
  }) async {
    if (!Platform.isIOS) return existingBindings;

    var changed = false;
    final mutable = Map<String, ClassicBlockBinding>.from(existingBindings);
    for (final website in websites) {
      final existing = mutable[website.id];
      if (existing?.nativePayload?.trim().isNotEmpty ?? false) {
        continue;
      }
      final normalized = normalizeDomainInput(website.urlDomain);
      if (normalized == null || normalized.isEmpty) continue;
      final encoded = await _screenTimeService.encodeWebsiteDomainSelection(
        normalized,
      );
      if (encoded == null || encoded.trim().isEmpty) continue;

      final binding = ClassicBlockBinding(
        nativeIdentifier: _clean(existing?.nativeIdentifier) ?? normalized,
        nativePayload: encoded.trim(),
      );
      mutable[website.id] = binding;
      await _localStore.saveWebsiteBinding(
        rowId: website.id,
        nativeIdentifier: binding.nativeIdentifier,
        nativePayload: binding.nativePayload,
      );
      changed = true;
    }
    return changed ? mutable : existingBindings;
  }

  /// The name the limit notification will read out, or null to let the native
  /// side use its own fallback ("This app").
  ///
  /// iOS hands out opaque tokens, so a picked app frequently has no name until
  /// the system resolves one asynchronously; until then the row carries a
  /// numbered stand-in. Sending that stand-in produced the notification
  /// "Screen time blocked app 3 is blocked until tomorrow." Falling back to
  /// the bundle id, and then to the native generic, is always better than
  /// reading a placeholder aloud.
  static String? _notificationLabel(String? appName, String? bundleId) {
    final name = appName?.trim();
    if (name != null && name.isNotEmpty && !_isPlaceholderName(name)) {
      return name;
    }
    final bundle = bundleId?.trim();
    if (bundle == null || bundle.isEmpty) return null;
    final tail = bundle.split('.').last.trim();
    return tail.isEmpty ? null : tail;
  }

  /// Mirrors `_isGenericAppName` in the screen-time screen. Duplicated rather
  /// than shared because the screen is a legacy widget this service must not
  /// depend on; both are covered by tests.
  static bool _isPlaceholderName(String value) {
    final normalized = value
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'\s+\d+$'), '')
        .trim();
    return const {
      'unknown app',
      'blocked app',
      'selected app',
      'app bloquée',
      'app inconnue',
      'screen time blocked app',
      'screen time unknown app',
    }.contains(normalized);
  }

  List<Map<String, dynamic>> _buildDailyLimitEntries({
    required List<BlockedApp> apps,
    required List<BlockedWebsite> websites,
    required Map<String, ClassicBlockBinding> appBindings,
    required Map<String, ClassicBlockBinding> websiteBindings,
  }) {
    final bySelector = <String, Map<String, dynamic>>{};

    for (final app in apps) {
      final limit = app.timeLimitMinutes;
      if (limit == null || limit <= 0) continue;
      final binding = appBindings[app.id];
      if (!_isAppEnforceable(binding)) continue;
      final selector = Platform.isIOS
          ? _clean(binding?.nativePayload)
          : _clean(binding?.nativeIdentifier);
      if (selector == null) continue;
      final categoryKey = Platform.isIOS ? null : androidCategoryKeyOf(selector);
      _mergeDailyLimitEntry(
        bySelector: bySelector,
        selector: categoryKey ?? selector,
        rowId: app.id,
        limitMinutes: limit,
        kind: categoryKey == null ? 'app' : 'category',
        label: categoryKey == null
            ? _notificationLabel(app.appName, binding?.nativeIdentifier)
            : null,
      );
    }

    for (final website in websites) {
      final limit = website.timeLimitMinutes;
      if (limit == null || limit <= 0) continue;
      final binding = websiteBindings[website.id];
      if (!_isWebsiteEnforceable(binding)) continue;
      final selector = Platform.isIOS
          ? _clean(binding?.nativePayload)
          : _clean(binding?.nativeIdentifier);
      if (selector == null) continue;
      _mergeDailyLimitEntry(
        bySelector: bySelector,
        selector: selector,
        rowId: website.id,
        limitMinutes: limit,
        kind: 'website',
        label: website.urlDomain,
      );
    }

    return bySelector.values.toList(growable: false);
  }

  /// Translated templates for the two notifications the DeviceActivity
  /// extension posts. Resolved here because Dart owns the translation table;
  /// the extension only interpolates {label} and {minutes}.
  Map<String, String> _limitNotificationCopy() {
    String t(String key) => NotificationCenter.instance.translate(key);
    return {
      'warnTitle': t('notif_limit_warn_title'),
      'warnBody': t('notif_limit_warn_body'),
      'reachedTitle': t('notif_limit_reached_title'),
      'reachedBody': t('notif_limit_reached_body'),
      'fallbackLabel': t('notif_limit_fallback_label'),
    };
  }

  void _mergeDailyLimitEntry({
    required Map<String, Map<String, dynamic>> bySelector,
    required String selector,
    required String rowId,
    required int limitMinutes,
    required String kind,
    String? label,
  }) {
    final trimmed = selector.trim();
    if (trimmed.isEmpty) return;
    final existing = bySelector[trimmed];
    if (existing == null || (existing['limitMinutes'] as int) > limitMinutes) {
      bySelector[trimmed] = {
        'id': rowId,
        'selector': trimmed,
        'limitMinutes': limitMinutes,
        'kind': kind,
        // Shown in the limit notifications posted from the DeviceActivity
        // extension, which has no other way to name what it just blocked.
        if (label != null && label.trim().isNotEmpty) 'label': label.trim(),
      };
    }
  }
}

/// A sync waiting its turn. Requests made while it waits replace its lists and
/// share its outcome.
class _QueuedSync {
  late Future<ClassicBlockingSyncResult> Function() run;
  final Completer<ClassicBlockingSyncResult> done =
      Completer<ClassicBlockingSyncResult>();
}
