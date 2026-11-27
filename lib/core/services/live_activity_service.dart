import 'dart:io';

import 'package:live_activities/live_activities.dart';

import '../utils/app_logger.dart';

/// Keeps the running Blackout session visible on the Lock Screen, in the
/// banner, and in the Dynamic Island — the way a music player stays visible
/// while it plays.
///
/// iOS-only (ActivityKit). Every method is a no-op elsewhere.
///
/// The widget that renders this lives in `ios/LiveActivityExtension/`; its
/// README documents the contract with the `live_activities` plugin (the
/// attributes type name, and the App Group the payload travels through).
class LiveActivityService {
  LiveActivityService._();
  static final LiveActivityService instance = LiveActivityService._();

  final LiveActivities _plugin = LiveActivities();
  bool _initialized = false;

  // ActivityKit outlives the process: an activity started before the app was
  // killed is still on the Lock Screen when it comes back, while `_activityId`
  // is not. So the first start of each process clears whatever the system
  // still holds before showing the session it is about to restore — otherwise
  // the user ends up with two banners for one session.
  bool _reconciledWithSystem = false;

  // App Group shared with the Widget Extension. Keep in sync with
  // `sessionAppGroupId` in ios/LiveActivityExtension/LiveActivityAttributes.swift
  // and with Signing & Capabilities → App Groups in Xcode.
  static const String _appGroupId = 'group.com.wakeapp.ceoos.liveactivity';

  String? _activityId;

  bool get _isSupported => Platform.isIOS;

  Future<void> _ensureInit() async {
    if (_initialized || !_isSupported) return;
    try {
      await _plugin.init(appGroupId: _appGroupId);
      _initialized = true;
    } catch (e) {
      AppLogger.error('Failed to init LiveActivities plugin.', e);
    }
  }

  /// Show the running session.
  ///
  /// [endAt] is the absolute moment the session is scheduled to end — the
  /// widget feeds it to `Text(timerInterval:)`, which ticks on-device, so no
  /// update ever has to be pushed while the session runs.
  Future<void> start({
    required String title,
    required DateTime startAt,
    required DateTime endAt,
  }) async {
    if (!_isSupported) return;
    await _ensureInit();
    if (!_initialized) return;

    try {
      if (!_reconciledWithSystem) {
        _reconciledWithSystem = true;
        try {
          await _plugin.endAllActivities();
        } catch (_) {}
        _activityId = null;
      }

      final prior = _activityId;
      _activityId = null;
      if (prior != null) {
        await _plugin.endActivity(prior);
      }

      final activityId = 'blackout_${DateTime.now().millisecondsSinceEpoch}';
      final payload = <String, dynamic>{
        'title': title,
        'startAtMs': startAt.millisecondsSinceEpoch,
        'endAtMs': endAt.millisecondsSinceEpoch,
      };
      // Asking for a push token on a build without the APNs entitlement is a
      // way to fail the whole request, and the countdown needs no push.
      final result = await _plugin.createActivity(
        activityId,
        payload,
        iOSEnableRemoteUpdates: false,
      );
      // The plugin returns either the same id or a platform-generated one.
      _activityId = result ?? activityId;
    } catch (e) {
      AppLogger.error('Failed to start Live Activity.', e);
    }
  }

  /// End and dismiss the session currently shown.
  Future<void> end() async {
    if (!_isSupported) return;
    final id = _activityId;
    _activityId = null;
    if (id == null) return;
    try {
      await _plugin.endActivity(id);
    } catch (e) {
      AppLogger.error('Failed to end Live Activity.', e);
    }
  }

  /// Dismiss whatever the system is still showing, tracked or not.
  ///
  /// Used when the app comes back with no session to restore: the process that
  /// started the activity is gone, so nothing else can end it.
  Future<void> endOrphans() async {
    if (!_isSupported) return;
    await _ensureInit();
    if (!_initialized) return;
    _reconciledWithSystem = true;
    _activityId = null;
    try {
      await _plugin.endAllActivities();
    } catch (e) {
      AppLogger.error('Failed to clear orphan Live Activities.', e);
    }
  }
}
