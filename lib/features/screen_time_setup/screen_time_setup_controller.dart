import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/services/screen_time_service.dart';

/// State behind the single Screen Time access ask.
///
/// There is no step machine here on purpose: granting Apple's Screen Time
/// authorization is one action, so the controller only tracks whether we still
/// need it and exposes the two ways to get it (in-app prompt, or Settings when
/// the user has already refused once).
class ScreenTimeSetupController extends ChangeNotifier {
  static const _prefSetupComplete = 'ios_screen_time_setup_complete';
  static const _prefLastGranted = 'ios_screen_time_last_granted_v1';

  final ScreenTimeService _screenTimeService;
  SharedPreferences? _prefs;
  bool _initialized = false;
  bool _isLoading = true;
  bool _setupComplete = false;
  bool _lastKnownGranted = false;
  bool _recheckScheduled = false;
  FocusProtectionStatus _protectionStatus = FocusProtectionStatus.unknown;

  ScreenTimeSetupController({ScreenTimeService? screenTimeService})
    : _screenTimeService = screenTimeService ?? ScreenTimeService();

  bool get isLoading => _isLoading;
  bool get isSetupComplete => _setupComplete;
  FocusProtectionStatus get protectionStatus => _protectionStatus;

  bool get isAuthorized => _protectionStatus.isAuthorized;

  /// Granted now, or granted the last time the system clearly said so. The
  /// summary keeps its place on that, so a cold read that answers "not
  /// determined" for a moment does not make it jump.
  bool get hasKnownAccess => isAuthorized || _lastKnownGranted;

  bool get isSupported => _protectionStatus.isSupported;
  bool get shouldPrompt => _protectionStatus.shouldPrompt;
  bool get shouldOpenSettings => _protectionStatus.shouldOpenSettings;

  bool get isSetupRequired =>
      _isIos && isSupported && !_protectionStatus.isAuthorized;

  bool get _isIos => !kIsWeb && Platform.isIOS;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    if (!_isIos) {
      _setupComplete = true;
      _isLoading = false;
      notifyListeners();
      return;
    }

    _prefs = await SharedPreferences.getInstance();
    _setupComplete = _prefs?.getBool(_prefSetupComplete) ?? false;
    _lastKnownGranted = _prefs?.getBool(_prefLastGranted) ?? false;
    // The remembered grant is known from here on: the summary's place is kept
    // now, not after the system has answered.
    notifyListeners();

    await refreshProtectionStatus();
    _syncCompletionState();
    _recheckSoonIfUnsettled();
    _isLoading = false;
    notifyListeners();
  }

  Future<void> refreshProtectionStatus() async {
    if (!_isIos) {
      _protectionStatus = const FocusProtectionStatus(
        permissionState: FocusPermissionState.approved,
      );
      return;
    }
    _protectionStatus = await _screenTimeService.getProtectionStatus();
    await _rememberGrant();
  }

  Future<void> refreshAndSync() async {
    await refreshProtectionStatus();
    _syncCompletionState();
    _recheckSoonIfUnsettled();
    notifyListeners();
  }

  Future<void> markSetupComplete() async {
    _setupComplete = true;
    await _prefs?.setBool(_prefSetupComplete, true);
    notifyListeners();
  }

  Future<void> requestScreenTimeAccess() async {
    await _screenTimeService.requestPermissions();
  }

  Future<void> openSystemSettings() async {
    await _screenTimeService.openSystemSettings();
  }

  /// A device that can't grant the permission is "done" — there is nothing left
  /// to ask it for.
  void _syncCompletionState() {
    _setupComplete = !isSupported || isAuthorized;
  }

  /// Only a clear answer moves the remembered grant: "approved" sets it, "denied"
  /// clears it. "Not determined" or "unknown" right after launch change nothing.
  Future<void> _rememberGrant() async {
    final granted = switch (_protectionStatus.permissionState) {
      FocusPermissionState.approved => true,
      FocusPermissionState.denied => false,
      _ => null,
    };
    if (granted == null) return;
    _lastKnownGranted = granted;
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    await prefs.setBool(_prefLastGranted, granted);
  }

  /// The first read after launch can say "not determined" on a device that was
  /// granted. One re-read a little later settles it; it is never repeated.
  void _recheckSoonIfUnsettled() {
    if (_recheckScheduled || !_lastKnownGranted) return;
    if (!_protectionStatus.shouldPrompt) return;
    _recheckScheduled = true;
    unawaited(Future<void>.delayed(const Duration(seconds: 2), refreshAndSync));
  }
}
