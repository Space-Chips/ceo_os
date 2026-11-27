import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../../core/access/entitlement_controller.dart';
import '../../../core/access/paid_feature.dart';
import '../../../core/models/user_models.dart';
import '../../../core/repositories/feature_repository.dart';
import '../../../core/repositories/user_repository.dart';
import '../../../core/repositories/win_streak_repository.dart';
import '../../../core/services/screen_time_service.dart';
import '../../../core/utils/app_logger.dart';
import '../../screen_time_manager/screen_time_hub_source.dart';
import '../data/blackout_history_repository.dart';
import 'blackout_stats.dart';

/// Holds what the stats screen shows, and decides what it is allowed to compute.
///
/// The base figures are read for everyone. The advanced figures are read and
/// computed only while the plan can see them, and are dropped the moment it
/// cannot: a free account never holds them.
class InsightsController extends ChangeNotifier {
  InsightsController({
    required EntitlementController entitlements,
    BlackoutHistoryRepository? history,
    WinStreakRepository? streaks,
    UserRepository? users,
    FeatureRepository? features,
    ScreenTimeService? screenTimeService,
    DateTime Function()? clock,
  }) : _entitlements = entitlements,
       _history = history ?? BlackoutHistoryRepository(),
       _streaks = streaks ?? WinStreakRepository(),
       _users = users ?? UserRepository(),
       _features = features ?? FeatureRepository(),
       _screenTimeService = screenTimeService ?? ScreenTimeService(),
       _clock = clock ?? DateTime.now {
    _entitlements.addListener(_onPlanChanged);
    _takeDeviceCopy();
  }

  /// What the device holds is on the screen's first frame (L39): the week, the
  /// streak, the rank and, for a plan that sees them, the advanced figures.
  /// [load] only brings them up to date.
  void _takeDeviceCopy() {
    final now = _clock();
    final since = DateTime(now.year, now.month, now.day - 8);
    final sessions = _history.peekSessions(since: since);
    final streak = _streaks.peekWinStreak();
    final rank = _users.peekUserRank();
    if (sessions == null || streak == null || rank == null) return;
    _week = computeBlackoutWeek(sessions, now: now);
    _streak = streak.streak;
    _rankName = rank.rank?.rankName?.trim();
    // On iPhone the figures of the day are Apple's own report, drawn by the
    // system; the server's logs are never read there.
    _loading = false;
    if (!advancedUnlocked) return;
    final all = _history.peekSessions();
    final focus = _history.peekFocusHistoryMinutes();
    if (all == null || focus == null) return;
    _advanced = computeBlackoutAdvanced(
      all,
      now: now,
      focusHistoryMinutes: focus,
    );
  }

  final EntitlementController _entitlements;
  final BlackoutHistoryRepository _history;
  final WinStreakRepository _streaks;
  final UserRepository _users;
  final FeatureRepository _features;
  final ScreenTimeService _screenTimeService;
  final DateTime Function() _clock;

  bool _disposed = false;
  bool _loading = true;
  BlackoutWeekStats? _week;
  WinStreak? _streak;
  String? _rankName;
  ScreenTimeHubSnapshot _screenTime = ScreenTimeHubSnapshot.empty;

  bool _fetchingAdvanced = false;
  bool _advancedFailed = false;
  BlackoutAdvancedStats? _advanced;

  bool get loading => _loading;

  /// The last seven days. Null when the Blackout history could not be read.
  BlackoutWeekStats? get week => _week;

  WinStreak? get streak => _streak;
  String? get rankName => _rankName;
  ScreenTimeHubSnapshot get screenTime => _screenTime;

  /// False until the plan is known. Until then the advanced section is neither
  /// unlocked nor locked: a Pro account must not flash the paywall.
  bool get planResolved => _entitlements.isResolved;

  bool get advancedUnlocked => _entitlements.can(PaidFeature.advancedStats);

  /// Only ever set for a plan that can see the advanced figures. Null while
  /// they are locked, loading or unreadable.
  BlackoutAdvancedStats? get advanced => advancedUnlocked ? _advanced : null;

  bool get advancedLoading =>
      advancedUnlocked && _advanced == null && !_advancedFailed;

  bool get advancedUnavailable =>
      advancedUnlocked && _advanced == null && _advancedFailed;

  /// Reads everything the screen shows. Calls made once per visit.
  Future<void> load() async {
    final now = _clock();
    // A little more than the seven days, so a session that started just before
    // midnight on the first day is still read. The day itself is decided in
    // memory, by computeBlackoutWeek.
    final since = DateTime(now.year, now.month, now.day - 8);

    final sessionsRead = _history.sessions(since: since);
    final streakRead = _guard(_streaks.getOrRepair);
    final rankRead = _guard(_users.getUserRank);
    // On Android the figures come from the native usage read, as on the hub. The
    // server's logs are never written there and would show a zero nobody measured.
    final android = !kIsWeb && Platform.isAndroid;
    final logsRead = android
        ? Future<List<Map<String, dynamic>>?>.value()
        : _guard(() => _features.getScreenTimeLogs(days: 14));
    final usageRead = android
        ? _guard(_screenTimeService.getAndroidScreenTime)
        : Future<AndroidScreenTime?>.value();

    final sessions = await sessionsRead;
    final streak = await streakRead;
    final rank = await rankRead;
    final logs = await logsRead;
    final usage = await usageRead;
    if (_disposed) return;

    _week = sessions == null
        ? null
        : computeBlackoutWeek(sessions, now: _clock());
    _streak = streak;
    _rankName = rank?.rankName?.trim();
    _screenTime = android
        ? ScreenTimeHubSnapshot(usage: ScreenTimeUsageFigures.fromAndroid(usage))
        : ScreenTimeHubSnapshot(logs: logs ?? const <Map<String, dynamic>>[]);
    _loading = false;
    _notify();

    if (advancedUnlocked) await _loadAdvanced();
  }

  Future<void> _loadAdvanced() async {
    if (_fetchingAdvanced) return;
    _fetchingAdvanced = true;
    final sessionsRead = _history.sessions();
    final focusRead = _history.focusHistoryMinutes();
    final sessions = await sessionsRead;
    final focusMinutes = await focusRead;
    _fetchingAdvanced = false;
    if (_disposed) return;

    // The plan may have gone while the history was being read. The answer is
    // then not ours to keep.
    if (!advancedUnlocked) {
      _notify();
      return;
    }
    // Both sources or neither: an hour total short of the Focus history would
    // be a wrong figure, not a partial one.
    if (sessions == null || focusMinutes == null) {
      // An unreadable history keeps the figures the device held.
      _advancedFailed = _advanced == null;
    } else {
      _advancedFailed = false;
      _advanced = computeBlackoutAdvanced(
        sessions,
        now: _clock(),
        focusHistoryMinutes: focusMinutes,
      );
    }
    _notify();
  }

  void _onPlanChanged() {
    if (_disposed) return;
    if (advancedUnlocked) {
      if (_advanced == null && !_fetchingAdvanced && !_loading) {
        unawaited(_loadAdvanced());
      }
    } else {
      _advanced = null;
      _advancedFailed = false;
    }
    _notify();
  }

  Future<T?> _guard<T>(Future<T> Function() read) async {
    try {
      return await read();
    } catch (error) {
      AppLogger.error('Reading the stats.', error);
      return null;
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _entitlements.removeListener(_onPlanChanged);
    super.dispose();
  }
}
