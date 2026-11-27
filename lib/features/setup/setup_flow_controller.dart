import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/services/screen_time_service.dart';

/// Android's setup now asks for one thing: the Accessibility service. Usage
/// access is requested later, when the first app limit is set, and blocking
/// draws its cover without the overlay permission.
class SetupFlowController extends ChangeNotifier {
  static const _prefSetupComplete = 'screen_time_setup_complete';
  final ScreenTimeService _screenTimeService;
  SharedPreferences? _prefs;
  bool _initialized = false;
  bool _isLoading = true;
  bool _setupComplete = false;
  FocusPermissionState _accessibilityState = FocusPermissionState.unknown;
  AccessibilityDetails _accessibilityDetails = AccessibilityDetails.none;

  SetupFlowController({ScreenTimeService? screenTimeService})
    : _screenTimeService = screenTimeService ?? ScreenTimeService();

  bool get isLoading => _isLoading;
  bool get isSetupComplete => _setupComplete;

  /// The Accessibility service is ticked and connected: the whole Android setup.
  bool get allPermissionsGranted =>
      _accessibilityState == FocusPermissionState.approved;

  /// The Accessibility switch is ticked in Settings. Without [accessibilityConnected]
  /// it blocks nothing, which the explanation screen says apart from a switch off.
  bool get accessibilityEnabledInSettings =>
      _accessibilityDetails.enabledInSettings;

  bool get accessibilityConnected => _accessibilityDetails.connected;

  bool get _requiresAndroidSetup => !kIsWeb && Platform.isAndroid;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    if (!_requiresAndroidSetup) {
      _setupComplete = true;
      _isLoading = false;
      notifyListeners();
      return;
    }

    _prefs = await SharedPreferences.getInstance();
    await refreshPermissionStates();
    _setupComplete = allPermissionsGranted;
    await _prefs?.setBool(_prefSetupComplete, _setupComplete);
    _isLoading = false;
    notifyListeners();
  }

  /// Opens the Accessibility list. Only the explanation screen calls this, once
  /// the user has accepted the explanation.
  Future<bool> openAccessibilitySettings() {
    return _screenTimeService.openAccessibilitySettings();
  }

  Future<void> refreshPermissionStates() async {
    if (!_requiresAndroidSetup) {
      _accessibilityState = FocusPermissionState.approved;
      _accessibilityDetails = const AccessibilityDetails(
        enabledInSettings: true,
        connected: true,
      );
      return;
    }

    _accessibilityState =
        await _screenTimeService.getAccessibilityPermissionState();
    _accessibilityDetails = await _screenTimeService.getAccessibilityDetails();
    notifyListeners();
  }

  Future<void> markSetupComplete() async {
    _setupComplete = true;
    await _prefs?.setBool(_prefSetupComplete, true);
    notifyListeners();
  }
}
