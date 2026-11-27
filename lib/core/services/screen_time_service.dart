import 'package:flutter/services.dart';

import '../utils/app_logger.dart';
import 'picker_chrome.dart';

enum FocusPermissionState {
  unknown,
  approved,
  notDetermined,
  denied,
  unsupported,
}

class IosFamilyActivitySelection {
  final String payload;
  final String? preferredLabel;
  final String? bundleIdentifier;
  final String? domain;

  const IosFamilyActivitySelection({
    required this.payload,
    this.preferredLabel,
    this.bundleIdentifier,
    this.domain,
  });

  factory IosFamilyActivitySelection.fromJson(Map<Object?, Object?> json) {
    final appName = (json['appName'] as String?)?.trim();
    final domain = (json['domain'] as String?)?.trim();
    return IosFamilyActivitySelection(
      payload: (json['payload'] as String?)?.trim() ?? '',
      preferredLabel: appName == null || appName.isEmpty ? null : appName,
      bundleIdentifier: (json['bundleIdentifier'] as String?)?.trim(),
      domain: domain == null || domain.isEmpty ? null : domain,
    );
  }
}

class FocusProtectionStatus {
  final FocusPermissionState permissionState;

  const FocusProtectionStatus({required this.permissionState});

  static const unknown = FocusProtectionStatus(
    permissionState: FocusPermissionState.unknown,
  );

  bool get isAuthorized => permissionState == FocusPermissionState.approved;
  bool get isSupported => permissionState != FocusPermissionState.unsupported;
  bool get shouldPrompt =>
      permissionState == FocusPermissionState.notDetermined ||
      permissionState == FocusPermissionState.unknown;
  bool get shouldOpenSettings => permissionState == FocusPermissionState.denied;

  factory FocusProtectionStatus.fromNativeStatus(String? rawStatus) {
    switch ((rawStatus ?? '').trim().toLowerCase()) {
      case 'approved':
        return const FocusProtectionStatus(
          permissionState: FocusPermissionState.approved,
        );
      case 'not_determined':
        return const FocusProtectionStatus(
          permissionState: FocusPermissionState.notDetermined,
        );
      case 'denied':
        return const FocusProtectionStatus(
          permissionState: FocusPermissionState.denied,
        );
      case 'unsupported':
      case 'unsupported_os':
        return const FocusProtectionStatus(
          permissionState: FocusPermissionState.unsupported,
        );
      default:
        return FocusProtectionStatus.unknown;
    }
  }
}

class AndroidLaunchableApp {
  final String name;
  final String packageName;
  final Uint8List? iconBytes;
  final bool isBlocked;

  const AndroidLaunchableApp({
    required this.name,
    required this.packageName,
    this.iconBytes,
    this.isBlocked = false,
  });

  factory AndroidLaunchableApp.fromJson(Map<Object?, Object?> json) {
    final rawIcon = json['icon'];
    return AndroidLaunchableApp(
      name: (json['name'] as String?)?.trim().isNotEmpty == true
          ? (json['name'] as String).trim()
          : ((json['packageName'] as String?)?.trim() ?? 'App'),
      packageName: (json['packageName'] as String?)?.trim() ?? '',
      iconBytes: rawIcon is Uint8List ? rawIcon : null,
      isBlocked: json['isBlocked'] == true || json['blocked'] == true,
    );
  }
}

/// Today's foreground time on Android, in milliseconds, per app package, per
/// category key and per limited website (domain).
class AndroidTodayUsage {
  final bool hasUsageAccess;
  final Map<String, int> packagesMillis;
  final Map<String, int> categoriesMillis;
  final Map<String, int> websitesMillis;

  const AndroidTodayUsage({
    required this.hasUsageAccess,
    required this.packagesMillis,
    required this.categoriesMillis,
    required this.websitesMillis,
  });

  static const empty = AndroidTodayUsage(
    hasUsageAccess: false,
    packagesMillis: {},
    categoriesMillis: {},
    websitesMillis: {},
  );

  factory AndroidTodayUsage.fromJson(Map<Object?, Object?> json) {
    Map<String, int> millisOf(Object? raw) {
      if (raw is! Map) return const {};
      return {
        for (final entry in raw.entries)
          if (entry.key is String && entry.value is num)
            entry.key as String: (entry.value as num).toInt(),
      };
    }

    return AndroidTodayUsage(
      hasUsageAccess: json['hasUsageAccess'] == true,
      packagesMillis: millisOf(json['packages']),
      categoriesMillis: millisOf(json['categories']),
      websitesMillis: millisOf(json['websites']),
    );
  }
}

/// Android's screen-time figures for the hub, in milliseconds: today's foreground time,
/// and the daily average over the days before it. Each is null when it cannot be read
/// (no usage access), and a null is shown as a dash, never as zero.
class AndroidScreenTime {
  final int? todayMillis;
  final int? averageDailyMillis;

  const AndroidScreenTime({this.todayMillis, this.averageDailyMillis});

  static const unknown = AndroidScreenTime();

  factory AndroidScreenTime.fromJson(Map<Object?, Object?> json) {
    return AndroidScreenTime(
      todayMillis: (json['todayMillis'] as num?)?.toInt(),
      averageDailyMillis: (json['averageDailyMillis'] as num?)?.toInt(),
    );
  }
}

/// The two halves of the Android protection, read apart: the Accessibility switch
/// ticked in Settings, and the service connected. The protection is on only with both.
class AccessibilityDetails {
  final bool enabledInSettings;
  final bool connected;

  const AccessibilityDetails({
    required this.enabledInSettings,
    required this.connected,
  });

  static const none = AccessibilityDetails(
    enabledInSettings: false,
    connected: false,
  );

  factory AccessibilityDetails.fromJson(Map<Object?, Object?> json) {
    return AccessibilityDetails(
      enabledInSettings: json['enabledInSettings'] == true,
      connected: json['connected'] == true,
    );
  }
}

class ScreenTimeService {
  static const MethodChannel _channel = MethodChannel('com.ceoos.app/focus');
  static final Set<String> _missingNativeMethods = <String>{};
  String? _lastIosWebsitePickerError;

  bool _shouldSkipMissingMethod(String method) {
    // Never permanently give up on a channel method: MissingPluginException
    // can be transient (e.g. right after a hot restart, before the native
    // channel re-attaches) rather than proof the method doesn't exist on
    // this platform. Treating one failure as permanent silently broke
    // classic blocking whenever that race fired once, with no user-visible
    // error. _markMissingMethod still logs once below, so this isn't silent
    // - it's just no longer permanent.
    return false;
  }

  void _markMissingMethod(String method) {
    if (_missingNativeMethods.add(method)) {
      AppLogger.warning(
        "Native $method method missing in the current runtime. Stop the app completely and relaunch it; hot restart does not load new native channel methods.",
      );
    }
  }

  // iOS only: the Family Controls prompt. Android never calls this. Its
  // Accessibility switch is reached through the explanation screen, which
  // Google Play requires before any Settings screen opens.
  Future<bool> requestPermissions() async {
    const method = 'requestPermissions';
    if (_shouldSkipMissingMethod(method)) return false;
    try {
      final bool result = await _channel.invokeMethod(method);
      return result;
    } on PlatformException catch (e) {
      AppLogger.error("Failed to request permissions: '${e.message}'.");
      return false;
    } on MissingPluginException {
      _markMissingMethod(method);
      return false;
    }
  }

  // Check if authorized
  Future<bool> isAuthorized() async {
    const method = 'isAuthorized';
    if (_shouldSkipMissingMethod(method)) return false;
    try {
      final bool result = await _channel.invokeMethod(method);
      return result;
    } on PlatformException catch (e) {
      AppLogger.error("Failed to check authorization: '${e.message}'.");
      return false;
    } on MissingPluginException {
      _markMissingMethod(method);
      return false;
    }
  }

  Future<FocusProtectionStatus> getProtectionStatus() async {
    const method = 'getAuthorizationStatus';
    if (_shouldSkipMissingMethod(method)) {
      final authorized = await isAuthorized();
      return authorized
          ? const FocusProtectionStatus(
              permissionState: FocusPermissionState.approved,
            )
          : FocusProtectionStatus.unknown;
    }
    try {
      final String? result = await _channel.invokeMethod<String>(method);
      return FocusProtectionStatus.fromNativeStatus(result);
    } on PlatformException catch (e) {
      AppLogger.error("Failed to read protection status: '${e.message}'.");
      final authorized = await isAuthorized();
      return authorized
          ? const FocusProtectionStatus(
              permissionState: FocusPermissionState.approved,
            )
          : FocusProtectionStatus.unknown;
    } on MissingPluginException {
      _markMissingMethod(method);
      final authorized = await isAuthorized();
      return authorized
          ? const FocusProtectionStatus(
              permissionState: FocusPermissionState.approved,
            )
          : FocusProtectionStatus.unknown;
    }
  }

  Future<bool> openSystemSettings() async {
    const method = 'openSystemSettings';
    if (_shouldSkipMissingMethod(method)) return false;
    try {
      final bool? result = await _channel.invokeMethod<bool>(method);
      return result ?? false;
    } on PlatformException catch (e) {
      AppLogger.error("Failed to open system settings: '${e.message}'.");
      return false;
    } on MissingPluginException {
      _markMissingMethod(method);
      return false;
    }
  }

  Future<FocusPermissionState> getAccessibilityPermissionState() {
    return _getPermissionState('getAccessibilityStatus');
  }

  /// Android: whether the Accessibility switch is ticked in Settings, and whether the
  /// service is connected. A switch ticked without the connection blocks nothing.
  Future<AccessibilityDetails> getAccessibilityDetails() async {
    const method = 'getAccessibilityDetails';
    if (_shouldSkipMissingMethod(method)) return AccessibilityDetails.none;
    try {
      final result = await _channel.invokeMethod<Map<Object?, Object?>>(method);
      if (result == null) return AccessibilityDetails.none;
      return AccessibilityDetails.fromJson(result);
    } on PlatformException catch (e) {
      AppLogger.error("Failed to read accessibility details: '${e.message}'.");
      return AccessibilityDetails.none;
    } on MissingPluginException {
      _markMissingMethod(method);
      return AccessibilityDetails.none;
    }
  }

  Future<FocusPermissionState> getUsageAccessPermissionState() {
    return _getPermissionState('getUsageAccessStatus');
  }

  Future<FocusPermissionState> _getPermissionState(String method) async {
    if (_shouldSkipMissingMethod(method)) return FocusPermissionState.unknown;
    try {
      final raw = await _channel.invokeMethod<String>(method);
      return _permissionStateFromNative(raw);
    } on PlatformException catch (e) {
      AppLogger.error("Failed to read $method: '${e.message}'.");
      return FocusPermissionState.unknown;
    } on MissingPluginException {
      _markMissingMethod(method);
      return FocusPermissionState.unknown;
    }
  }

  FocusPermissionState _permissionStateFromNative(String? raw) {
    switch ((raw ?? '').trim().toLowerCase()) {
      case 'approved':
      case 'granted':
      case 'enabled':
        return FocusPermissionState.approved;
      case 'not_determined':
      case 'notdetermined':
        return FocusPermissionState.notDetermined;
      case 'denied':
      case 'disabled':
        return FocusPermissionState.denied;
      case 'unsupported':
      case 'unsupported_os':
        return FocusPermissionState.unsupported;
      default:
        return FocusPermissionState.unknown;
    }
  }

  Future<bool> openAccessibilitySettings() {
    return _openAndroidSettings('openAccessibilitySettings');
  }

  Future<bool> openUsageAccessSettings() {
    return _openAndroidSettings('openUsageAccessSettings');
  }

  Future<bool> _openAndroidSettings(String method) async {
    if (_shouldSkipMissingMethod(method)) return false;
    try {
      return await _channel.invokeMethod<bool>(method) ?? false;
    } on PlatformException catch (e) {
      AppLogger.error("Failed to open $method: '${e.message}'.");
      return false;
    } on MissingPluginException {
      _markMissingMethod(method);
      return false;
    }
  }

  Future<void> syncClassicShieldConfig(
    List<String> packageNames,
    List<String> categories, {
    List<String> websiteDomains = const [],
    bool adultShield = false,
  }) async {
    const method = 'syncClassicShieldConfig';
    if (_shouldSkipMissingMethod(method)) return;
    try {
      await _channel.invokeMethod(method, {
        'packages': packageNames,
        'categories': categories,
        'websites': websiteDomains,
        'adultShield': adultShield,
      });
    } on PlatformException catch (e) {
      AppLogger.error("Failed to sync classic shield config: '${e.message}'.");
    } on MissingPluginException {
      _markMissingMethod(method);
    }
  }

  Future<void> setClassicShieldEnabled(bool enabled) async {
    const method = 'setClassicShieldEnabled';
    if (_shouldSkipMissingMethod(method)) return;
    try {
      await _channel.invokeMethod(method, {'enabled': enabled});
    } on PlatformException catch (e) {
      AppLogger.error("Failed to toggle classic shield: '${e.message}'.");
    } on MissingPluginException {
      _markMissingMethod(method);
    }
  }

  Future<void> syncClassicPauseSchedule(
    List<String> packageNames,
    List<String> categories,
    List<Map<String, dynamic>> periods, {
    List<String> websiteDomains = const [],
  }) async {
    const method = 'syncClassicPauseSchedule';
    if (_shouldSkipMissingMethod(method)) return;
    try {
      await _channel.invokeMethod(method, {
        'packages': packageNames,
        'categories': categories,
        'websites': websiteDomains,
        'periods': periods,
      });
    } on PlatformException catch (e) {
      AppLogger.error("Failed to sync classic pause schedule: '${e.message}'.");
    } on MissingPluginException {
      _markMissingMethod(method);
    }
  }

  /// iPhone only: the whole classic configuration in one call, the blocks, the
  /// switch, the pauses and the daily limits, so the native side computes the
  /// shield once instead of once per part (L43). The keys of each part are the
  /// ones its own call used to take. True when the native side took it all,
  /// false when it failed or could not schedule a pause or a daily limit.
  Future<bool> syncClassicState({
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
    const method = 'syncClassicState';
    if (_shouldSkipMissingMethod(method)) return false;
    try {
      final applied = await _channel.invokeMethod<bool>(method, {
        'shield': {
          'packages': packages,
          'websites': websiteDomains,
          'adultShield': adultShield,
        },
        'enabled': enabled,
        'pause': {
          'packages': pausePackages,
          'websites': pauseWebsiteDomains,
          'periods': pausePeriods,
        },
        'dailyLimits': {
          'entries': dailyLimits,
          'notificationCopy': notificationCopy,
        },
      });
      return applied ?? false;
    } on PlatformException catch (e) {
      AppLogger.error("Failed to sync the classic blocking state: '${e.message}'.");
      return false;
    } on MissingPluginException {
      _markMissingMethod(method);
      return false;
    }
  }

  /// [notificationCopy] carries the already-translated notification templates
  /// down to the DeviceActivity extension, which fires when a limit is crossed
  /// and has no access to the app's translation table.
  Future<void> syncClassicDailyLimits(
    List<Map<String, dynamic>> entries, {
    Map<String, String> notificationCopy = const {},
  }) async {
    const method = 'syncClassicDailyLimits';
    if (_shouldSkipMissingMethod(method)) return;
    try {
      await _channel.invokeMethod(method, {
        'entries': entries,
        'notificationCopy': notificationCopy,
      });
    } on PlatformException catch (e) {
      AppLogger.error("Failed to sync classic daily limits: '${e.message}'.");
    } on MissingPluginException {
      _markMissingMethod(method);
    }
  }

  /// Today's foreground time on Android, as the blocking engine counts it. Empty
  /// when the native side is missing or usage access is off.
  Future<AndroidTodayUsage> getTodayUsage() async {
    const method = 'getTodayUsage';
    if (_shouldSkipMissingMethod(method)) return AndroidTodayUsage.empty;
    try {
      final result = await _channel.invokeMethod<Map<Object?, Object?>>(method);
      if (result == null) return AndroidTodayUsage.empty;
      return AndroidTodayUsage.fromJson(result);
    } on PlatformException catch (e) {
      AppLogger.error("Failed to read today's usage: '${e.message}'.");
      return AndroidTodayUsage.empty;
    } on MissingPluginException {
      _markMissingMethod(method);
      return AndroidTodayUsage.empty;
    }
  }

  /// Android: today's screen time and the daily average, as the native usage read
  /// counts them. Unknown when the native side is missing or usage access is off.
  Future<AndroidScreenTime> getAndroidScreenTime() async {
    const method = 'getScreenTimeSummary';
    if (_shouldSkipMissingMethod(method)) return AndroidScreenTime.unknown;
    try {
      final result = await _channel.invokeMethod<Map<Object?, Object?>>(method);
      if (result == null) return AndroidScreenTime.unknown;
      return AndroidScreenTime.fromJson(result);
    } on PlatformException catch (e) {
      AppLogger.error("Failed to read screen time: '${e.message}'.");
      return AndroidScreenTime.unknown;
    } on MissingPluginException {
      _markMissingMethod(method);
      return AndroidScreenTime.unknown;
    }
  }

  // Start a strict CEO shield profile (platform specific). [endsAt] is the
  // planned end: the native side lifts the shield then, even if the app is
  // never reopened. On Android it is refused (returns false) while the
  // accessibility service is not connected: nothing would be blocked.
  Future<bool> startCeoShield({required DateTime endsAt}) async {
    const method = 'startCeoShield';
    if (_shouldSkipMissingMethod(method)) return false;
    try {
      await _channel.invokeMethod(method, {
        'endsAtMillis': endsAt.millisecondsSinceEpoch,
      });
      return true;
    } on PlatformException catch (e) {
      AppLogger.error("Failed to start CEO shield: '${e.message}'.");
      return false;
    } on MissingPluginException {
      _markMissingMethod(method);
      return false;
    }
  }

  // Stop shielding
  Future<void> stopShield() async {
    const method = 'stopShield';
    if (_shouldSkipMissingMethod(method)) return;
    try {
      await _channel.invokeMethod(method);
    } on PlatformException catch (e) {
      AppLogger.error("Failed to stop shield: '${e.message}'.");
    } on MissingPluginException {
      _markMissingMethod(method);
    }
  }

  Future<void> syncScreenTimeTheme(Map<String, String> tokens) async {
    const method = 'syncScreenTimeTheme';
    if (_shouldSkipMissingMethod(method)) return;
    try {
      // The native handler reads the map from args["tokens"], so it must be
      // wrapped — passing the bare map made saveScreenTimeTheme a silent no-op
      // and left the Screen Time cards on their dark fallback colors.
      await _channel.invokeMethod(method, {'tokens': tokens});
    } on PlatformException catch (e) {
      AppLogger.error("Failed to sync Screen Time theme: '${e.message}'.");
    } on MissingPluginException {
      _markMissingMethod(method);
    }
  }

  // The summary is drawn by the extension, in another process: it reads the app
  // language from the App Group, the same way it reads the theme.
  Future<void> syncScreenTimeLanguage(String languageCode) async {
    const method = 'syncScreenTimeLanguage';
    if (_shouldSkipMissingMethod(method)) return;
    try {
      await _channel.invokeMethod(method, {'language': languageCode});
    } on PlatformException catch (e) {
      AppLogger.error("Failed to sync Screen Time language: '${e.message}'.");
    } on MissingPluginException {
      _markMissingMethod(method);
    }
  }

  // iOS only: Open Family Activity Picker
  //
  // The native side returns a List<Map<String, Any>> where each map is shaped
  // like { "payload": "<encoded>", "appName"?: "...", "bundleIdentifier"?: "..." }
  // for app pickers, or { "payload": "<encoded>", "domain"?: "..." } for the
  // website picker. We must NOT cast the raw list to List<String> — doing so
  // throws `_Map<Object?, Object?> is not a subtype of String` the moment the
  // caller iterates it.
  Future<List<String>?> openFamilyActivityPicker() async {
    const method = 'openFamilyActivityPicker';
    if (_shouldSkipMissingMethod(method)) return null;
    try {
      final List<dynamic>? result = await _channel.invokeMethod(method);
      if (result == null) return null;
      return _extractPayloads(result);
    } on PlatformException catch (e) {
      AppLogger.error("Failed to open picker: '${e.message}'.");
      return null;
    } on MissingPluginException {
      _markMissingMethod(method);
      return null;
    }
  }

  Future<List<String>?> openFamilyActivityWebsitePicker({
    PickerChrome? chrome,
  }) async {
    const method = 'openFamilyActivityWebsitePicker';
    if (_shouldSkipMissingMethod(method)) return null;
    try {
      final List<dynamic>? result = await _channel.invokeMethod(
        method,
        chrome?.toArguments(),
      );
      if (result == null) return null;
      return _extractPayloads(result);
    } on PlatformException catch (e) {
      _lastIosWebsitePickerError = e.message;
      AppLogger.error("Failed to open website picker: '${e.message}'.");
      return null;
    } on MissingPluginException {
      _markMissingMethod(method);
      return null;
    }
  }

  /// Same as [openFamilyActivityPicker] but preserves the `appName` and
  /// `bundleIdentifier` metadata that the native side returns for each picked
  /// item. Using this avoids the round-trip via `describeAppSelectionPayload`
  /// and prevents the blocked apps list from showing a generic
  /// "screen time blocked app" placeholder when the label is available
  /// straight from the picker callback.
  ///
  /// [chrome] puts the picker in the app's language and look; its header is the
  /// one line the picker lets us say above the list.
  Future<List<IosFamilyActivitySelection>?>
  openFamilyActivityPickerWithMetadata({PickerChrome? chrome}) async {
    const method = 'openFamilyActivityPicker';
    if (_shouldSkipMissingMethod(method)) return null;
    try {
      final List<dynamic>? raw = await _channel.invokeMethod(
        method,
        chrome?.toArguments(),
      );
      if (raw == null) return null;
      final selections = <IosFamilyActivitySelection>[];
      for (final item in raw) {
        String? payload;
        String? appName;
        String? bundleIdentifier;
        if (item is String) {
          payload = item;
        } else if (item is Map) {
          final p = item['payload'];
          payload = p is String ? p : null;
          final n = item['appName'];
          appName = n is String ? n : null;
          final b = item['bundleIdentifier'];
          bundleIdentifier = b is String ? b : null;
        }
        if (payload == null) continue;
        final trimmedPayload = payload.trim();
        if (trimmedPayload.isEmpty) continue;
        final trimmedAppName = appName?.trim();
        final trimmedBundle = bundleIdentifier?.trim();
        selections.add(
          IosFamilyActivitySelection(
            payload: trimmedPayload,
            preferredLabel:
                (trimmedAppName != null && trimmedAppName.isNotEmpty)
                ? trimmedAppName
                : null,
            bundleIdentifier:
                (trimmedBundle != null && trimmedBundle.isNotEmpty)
                ? trimmedBundle
                : null,
          ),
        );
      }
      return selections;
    } on PlatformException catch (e) {
      AppLogger.error("Failed to open picker: '${e.message}'.");
      return null;
    } on MissingPluginException {
      _markMissingMethod(method);
      return null;
    }
  }

  Future<List<IosFamilyActivitySelection>?>
  openFamilyActivityWebsitePickerWithMetadata({PickerChrome? chrome}) async {
    const method = 'openFamilyActivityWebsitePicker';
    if (_shouldSkipMissingMethod(method)) return null;
    try {
      final List<dynamic>? raw = await _channel.invokeMethod(
        method,
        chrome?.toArguments(),
      );
      if (raw == null) return null;
      final selections = <IosFamilyActivitySelection>[];
      for (final item in raw) {
        String? payload;
        String? domain;
        if (item is String) {
          payload = item;
        } else if (item is Map) {
          final p = item['payload'];
          payload = p is String ? p : null;
          final d = item['domain'];
          domain = d is String ? d : null;
        }
        if (payload == null) continue;
        final trimmedPayload = payload.trim();
        if (trimmedPayload.isEmpty) continue;
        final trimmedDomain = domain?.trim();
        selections.add(
          IosFamilyActivitySelection(
            payload: trimmedPayload,
            domain: (trimmedDomain != null && trimmedDomain.isNotEmpty)
                ? trimmedDomain
                : null,
          ),
        );
      }
      return selections;
    } on PlatformException catch (e) {
      _lastIosWebsitePickerError = e.message;
      AppLogger.error("Failed to open website picker: '${e.message}'.");
      return null;
    } on MissingPluginException {
      _markMissingMethod(method);
      return null;
    }
  }

  /// Normalises the native picker payload list to a `List<String>` of
  /// `payload` values, tolerating both legacy String items and the current
  /// `Map` shape returned by AppDelegate's `finishPicker`.
  List<String> _extractPayloads(List<dynamic> raw) {
    final out = <String>[];
    for (final item in raw) {
      if (item is String) {
        final t = item.trim();
        if (t.isNotEmpty) out.add(t);
      } else if (item is Map) {
        final p = item['payload'];
        if (p is String) {
          final t = p.trim();
          if (t.isNotEmpty) out.add(t);
        }
      }
    }
    return out;
  }

  String? takeLastIosWebsitePickerError() {
    final error = _lastIosWebsitePickerError;
    _lastIosWebsitePickerError = null;
    return error;
  }

  Future<String?> encodeApplicationBundleSelection(
    String bundleIdentifier,
  ) async {
    return _invokeStringMethod('encodeApplicationBundleSelection', {
      'bundleIdentifier': bundleIdentifier,
    });
  }

  Future<String?> encodeWebsiteDomainSelection(String domain) async {
    return _invokeStringMethod('encodeWebsiteDomainSelection', {
      'domain': domain,
    });
  }

  Future<IosFamilyActivitySelection?> describeAppSelectionPayload(
    String payload,
  ) async {
    return _describeSelectionPayload('describeAppSelectionPayload', payload);
  }

  Future<IosFamilyActivitySelection?> describeWebsiteSelectionPayload(
    String payload,
  ) async {
    return _describeSelectionPayload(
      'describeWebsiteSelectionPayload',
      payload,
    );
  }

  Future<String?> _invokeStringMethod(
    String method,
    Map<String, dynamic> args,
  ) async {
    if (_shouldSkipMissingMethod(method)) return null;
    try {
      return await _channel.invokeMethod<String>(method, args);
    } on PlatformException catch (e) {
      AppLogger.error("Failed to invoke $method: '${e.message}'.");
      return null;
    } on MissingPluginException {
      _markMissingMethod(method);
      return null;
    }
  }

  Future<IosFamilyActivitySelection?> _describeSelectionPayload(
    String method,
    String payload,
  ) async {
    if (_shouldSkipMissingMethod(method)) return null;
    try {
      final result = await _channel.invokeMethod<Map<Object?, Object?>>(
        method,
        {'payload': payload},
      );
      if (result == null) return null;
      return IosFamilyActivitySelection.fromJson({
        ...result,
        'payload': payload,
      });
    } on PlatformException catch (e) {
      AppLogger.error("Failed to invoke $method: '${e.message}'.");
      return null;
    } on MissingPluginException {
      _markMissingMethod(method);
      return null;
    }
  }

  Future<List<AndroidLaunchableApp>> listAndroidLaunchableApps() async {
    const method = 'listLaunchableApps';
    if (_shouldSkipMissingMethod(method)) return const [];
    try {
      final List<dynamic>? result = await _channel.invokeMethod(method);
      if (result == null) return const [];
      return result
          .whereType<Map<Object?, Object?>>()
          .map(AndroidLaunchableApp.fromJson)
          .where((app) => app.packageName.isNotEmpty)
          .toList(growable: false);
    } on PlatformException catch (e) {
      AppLogger.error("Failed to list launchable apps: '${e.message}'.");
      return const [];
    } on MissingPluginException {
      _markMissingMethod(method);
      return const [];
    }
  }
}
