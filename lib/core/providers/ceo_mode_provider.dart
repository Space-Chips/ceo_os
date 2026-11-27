import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../access/access_config.dart';
import '../access/access_repository.dart';
import '../access/blackout_policy.dart';
import '../access/entitlement_controller.dart';
import '../access/paid_feature.dart';
import '../app_events.dart';
import '../notifications/notification_center.dart';
import '../notifications/sources/activation_notifications.dart';
import '../notifications/sources/blocking_notifications.dart';
import '../notifications/sources/progression_notifications.dart';
import '../repositories/ceo_mode_repository.dart';
import '../repositories/feature_repository.dart';
import '../repositories/user_repository.dart';
import '../repositories/win_streak_repository.dart';
import '../services/offline_cache.dart';
import '../services/app_review_service.dart';
import '../services/screen_time_service.dart';
import '../services/live_activity_service.dart';
import '../services/stats_engine.dart';
import '../../features/ceo_mode/blackout_briefing_status.dart';
import 'package:flutter/widgets.dart';

enum CeoModeState { idle, active, exitPending }

class CeoModeProvider extends ChangeNotifier with WidgetsBindingObserver {
  CeoModeProvider({
    CeoModeRepository? ceoModeRepository,
    ScreenTimeService? screenTimeService,
    required EntitlementController entitlements,
    AccessRepository? accessRepository,
    WinStreakRepository? winStreakRepository,
    BlackoutPolicy? policy,
  }) : _ceoModeRepository = ceoModeRepository ?? CeoModeRepository(),
       _screenTimeService = screenTimeService ?? ScreenTimeService(),
       _entitlements = entitlements,
       _access = accessRepository ?? AccessRepository(),
       _policy = policy ?? BlackoutPolicy(),
       _winStreakRepository = winStreakRepository ?? WinStreakRepository() {
    _registerNotificationSources();
    // The allowance follows the plan: a purchase, a restore or a downgrade
    // changes what the screen must show without anyone reopening it.
    _entitlements.addListener(notifyListeners);
    Future.microtask(initialize);
  }

  /// All three sources this provider owns pull their data on every notification
  /// sync rather than pushing a snapshot, so starting or ending a session
  /// self-corrects the schedule without any explicit cancel.
  ///
  /// Blackout drives all of them: it is what ends a session, what validates a
  /// streak day, and what retires the activation sequence — which is why they
  /// live here rather than in providers of their own.
  void _registerNotificationSources() {
    NotificationCenter.instance.registerSource(
      BlockingNotificationSource.sourceId,
      BlockingNotificationSource(
        blackoutEndAt: () => _sessionEndAt,
        blackoutStartAt: () => _sessionStartAt,
        restPeriods: () => FeatureRepository().getRestPeriods(),
        translator: NotificationCenter.instance.translate,
      ).call,
    );

    NotificationCenter.instance.registerSource(
      ProgressionNotificationSource.sourceId,
      ProgressionNotificationSource(
        winStreak: _winStreakRepository.getSnapshot,
        translator: NotificationCenter.instance.translate,
      ).call,
    );

    // Also driven by Blackout, and by the same fact: a first completed session
    // is what ends this sequence, exactly as it is what starts a streak.
    NotificationCenter.instance.registerSource(
      ActivationNotificationSource.sourceId,
      ActivationNotificationSource(
        accountCreatedAt: _userRepository.accountCreatedAt,
        winStreak: _winStreakRepository.getSnapshot,
        translator: NotificationCenter.instance.translate,
      ).call,
    );
  }

  final CeoModeRepository _ceoModeRepository;
  final ScreenTimeService _screenTimeService;
  final EntitlementController _entitlements;
  final AccessRepository _access;
  final BlackoutPolicy _policy;
  final WinStreakRepository _winStreakRepository;
  final UserRepository _userRepository = UserRepository();
  final StatsEngine _statsEngine = StatsEngine();

  static const List<String> approvedApps = [];
  static const int _defaultDurationMinutes = 30;
  static const int _exitDelayMinutes = 10;

  static const String _prefsState = 'ceo_mode_state';
  static const String _prefsSessionId = 'ceo_mode_session_id';
  static const String _prefsSelectedDuration = 'ceo_mode_selected_duration';
  static const String _prefsStartAtMs = 'ceo_mode_start_at_ms';
  static const String _prefsEndAtMs = 'ceo_mode_end_at_ms';
  static const String _prefsExitReadyAtMs = 'ceo_mode_exit_ready_at_ms';
  static const String _prefsPreparationStatus = 'ceo_mode_preparation_status';

  Timer? _ticker;
  bool _initialized = false;
  bool _busy = false;
  bool _ending = false;
  bool _isAuthorized = false;
  FocusProtectionStatus _protectionStatus = FocusProtectionStatus.unknown;

  CeoModeState _state = CeoModeState.idle;
  int _selectedDurationMinutes = _defaultDurationMinutes;
  DateTime? _sessionStartAt;
  DateTime? _sessionEndAt;
  DateTime? _exitReadyAt;
  String? _sessionId;
  String? _lastStartIssue;

  // What the free plan has left today. Read from the server when the Blackout
  // screen opens and again at every start; kept here so the screen can show it
  // without asking. Null count: not read yet, or not readable.
  AccessConfig _config = const AccessConfig();
  int? _startedToday;
  BlackoutDay? _countedDay;
  Timer? _dayRollover;
  BlackoutPreparationStatus _preparationStatus =
      BlackoutPreparationStatus.notSeen;

  CeoModeState get state => _state;
  bool get isBusy => _busy;
  bool get isInitialized => _initialized;
  bool get isAuthorized => _isAuthorized;
  FocusProtectionStatus get protectionStatus => _protectionStatus;
  bool get isSessionActive => _state != CeoModeState.idle;
  bool get isExitPending => _state == CeoModeState.exitPending;

  /// The duration the screen shows and the next session will use: the one the
  /// user picked, brought back to what the plan allows. The pick itself is kept
  /// as it was, so a Pro who drops to free and comes back finds it again.
  int get selectedDurationMinutes => isSessionActive
      ? _selectedDurationMinutes
      : allowance.clampMinutes(_selectedDurationMinutes);

  /// Why the last [startSession] returned false: `permissions` (Android: the
  /// Accessibility service is not connected, the screen opens the explanation),
  /// `permissions_denied` (iOS), `unsupported`, `activation_failed`, or one of the
  /// refusals of the plan: `daily_limit` and `too_long` (both lead to the
  /// paywall), `quota_unavailable` (the day's count could not be read: an
  /// error, never a paywall).
  String? get lastStartIssue => _lastStartIssue;

  /// What the plan allows right now. Before the day's count is known it assumes
  /// none was started, which only decides what the screen shows: the start
  /// itself is checked again against fresh reads.
  BlackoutAllowance get allowance => _policy.evaluate(
    tier: _entitlements.tier,
    sessionsStartedToday: _startedTodayIfCurrent ?? 0,
    config: _config,
  );

  bool get _isUnlimited => _entitlements.can(PaidFeature.blackoutUnlimited);

  /// The count read earlier, unless midnight has passed since.
  int? get _startedTodayIfCurrent =>
      _countedDay == _policy.today ? _startedToday : null;

  /// Said once, before the first session, and never again.
  bool get shouldShowBlackoutBriefing =>
      _preparationStatus == BlackoutPreparationStatus.notSeen;

  int get sessionRemainingSeconds {
    if (_sessionEndAt == null) return 0;
    return _sessionEndAt!.difference(DateTime.now()).inSeconds.clamp(0, 86400);
  }

  int get exitCountdownRemainingSeconds {
    if (_state != CeoModeState.exitPending || _exitReadyAt == null) return 0;
    return _exitReadyAt!.difference(DateTime.now()).inSeconds.clamp(0, 36000);
  }

  bool get canFinalizeExit =>
      _state == CeoModeState.exitPending && exitCountdownRemainingSeconds == 0;

  String get sessionTimerLabel => _formatClock(sessionRemainingSeconds);
  String get exitCountdownLabel => _formatClock(exitCountdownRemainingSeconds);

  String get homeCardLabel {
    if (_state == CeoModeState.exitPending) {
      return 'EXIT WINDOW ${_formatClock(exitCountdownRemainingSeconds)}';
    }
    if (_state == CeoModeState.active) {
      return 'IN SESSION ${_formatClock(sessionRemainingSeconds)}';
    }
    return 'MAXIMUM FOCUS';
  }

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    WidgetsBinding.instance.addObserver(this);

    // From the preferences already in memory when they are (L39): the duration
    // and a running session are then restored before the first frame of the
    // screen that asked, not one frame after it.
    await _restoreFromPrefs(
      OfflineCache.memory ?? await SharedPreferences.getInstance(),
    );
    if (_state == CeoModeState.idle) {
      // Nothing to restore: any Live Activity still on the Lock Screen belongs
      // to a session that ended while the app was not running, and only this
      // process can dismiss it.
      unawaited(LiveActivityService.instance.endOrphans());
    }
    await _refreshProtectionStatus();
    _ensureTicker();
    notifyListeners();
  }

  void setDuration(int minutes) {
    if (_state != CeoModeState.idle) return;
    if (minutes <= 0) return;
    _selectedDurationMinutes = minutes;
    unawaited(_persistState());
    notifyListeners();
  }

  /// A duration asked for from outside the app (the home-screen widget), brought
  /// back to what the plan allows. Returns the one that was applied.
  Future<int> applyRequestedDuration(int minutes) async {
    if (!_entitlements.isResolved) await _entitlements.refresh();
    final applied = allowance.clampMinutes(minutes);
    setDuration(applied);
    return applied;
  }

  /// Reads what the free plan has left today, for the screen to show before the
  /// user tries. Never throws: when the count cannot be read the screen keeps
  /// what it knew, and [startSession] does not rely on it.
  Future<void> refreshAllowance() async {
    if (!_entitlements.isResolved) await _entitlements.refresh();
    if (_isUnlimited) return;
    try {
      await _readQuota();
    } on BlackoutCountUnavailable {
      // Shown as-is; the start is checked again.
    }
    notifyListeners();
  }

  Future<void> _readQuota() async {
    _config = await _access.fetchConfig();
    final day = _policy.today;
    final starts = await _ceoModeRepository.sessionStartsSince(day.start);
    _startedToday = _policy.countStartedToday(starts);
    _countedDay = day;
    _scheduleDayRollover(day);
  }

  /// When the day ends the session used today is available again: tell the
  /// screen, which would otherwise keep announcing "tomorrow" until reopened.
  void _scheduleDayRollover(BlackoutDay day) {
    _dayRollover?.cancel();
    _dayRollover = Timer(day.end.difference(_policy.now), () {
      notifyListeners();
      unawaited(refreshAllowance());
    });
  }

  /// The check that counts, made on fresh reads because what the screen shows
  /// may be hours old. Null when the start is allowed, otherwise the issue.
  Future<String?> _quotaIssueFor(int minutes) async {
    if (!_entitlements.isResolved) await _entitlements.refresh();
    if (_isUnlimited) return null;
    try {
      await _readQuota();
    } on BlackoutCountUnavailable {
      return 'quota_unavailable';
    }
    final verdict = allowance;
    if (!verdict.canStartNow) return 'daily_limit';
    if (!verdict.allowsDuration(minutes)) return 'too_long';
    return null;
  }

  /// iOS only: the Family Controls prompt. On Android the explanation screen
  /// stands in for it, and this is never called there.
  Future<bool> requestPermissions() async {
    await _screenTimeService.requestPermissions();
    await _refreshProtectionStatus();
    notifyListeners();
    return _isAuthorized;
  }

  Future<void> refreshProtectionStatus() async {
    await _refreshProtectionStatus();
    notifyListeners();
  }

  /// Puts the briefing back to unheard, so the narrator says its piece — and
  /// its goodbye — again on the next session. Only ever called by the profile's
  /// "replay the guide" action.
  Future<void> resetBriefing() async {
    _preparationStatus = BlackoutPreparationStatus.notSeen;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefsPreparationStatus);
    notifyListeners();
  }

  Future<void> markBriefingSeen() async {
    const next = BlackoutPreparationStatus.completed;
    if (_preparationStatus == next) return;
    _preparationStatus = next;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsPreparationStatus, next.storageValue);
    notifyListeners();
  }

  /// iOS only: Android opens Accessibility through the explanation screen.
  Future<bool> openSystemSettings() async {
    return _screenTimeService.openSystemSettings();
  }

  Future<bool> startSession() async {
    if (_state != CeoModeState.idle || _busy) return false;

    _busy = true;
    _lastStartIssue = null;
    notifyListeners();

    try {
      final minutes = selectedDurationMinutes;
      final quotaIssue = await _quotaIssueFor(minutes);
      if (quotaIssue != null) {
        _lastStartIssue = quotaIssue;
        return false;
      }
      _selectedDurationMinutes = minutes;

      await _refreshProtectionStatus();
      // iOS asks for Family Controls here. Android never opens Settings from
      // this path: the explanation screen comes first, and the Blackout screen
      // sends the user there when this start is refused.
      if (!_isAuthorized && !_isAndroid) {
        await requestPermissions();
      }
      if (!_isAuthorized) {
        _lastStartIssue = _protectionStatus.isSupported
            ? (_protectionStatus.shouldOpenSettings
                  ? 'permissions_denied'
                  : 'permissions')
            : 'unsupported';
        return false;
      }

      final now = DateTime.now();
      final endsAt = now.add(Duration(minutes: _selectedDurationMinutes));
      _sessionStartAt = now;
      _sessionEndAt = endsAt;
      _exitReadyAt = null;
      _state = CeoModeState.active;

      final shieldingApplied = await _activateShielding(endsAt);
      if (!shieldingApplied) {
        // Android refuses the shield while the service is down. Re-reading the
        // state tells that apart from any other failure, so the screen can
        // offer the explanation instead of a generic error.
        await _refreshProtectionStatus();
        _failStart(_isAuthorized ? 'activation_failed' : 'permissions');
        return false;
      }

      final metered = !_isUnlimited;
      _sessionId = await _ceoModeRepository.createSession(
        startTime: now,
        durationMinutes: _selectedDurationMinutes,
        approvedAppsCount: approvedApps.length,
      );
      if (metered) {
        if (_sessionId == null) {
          // A free session that leaves no trace would be given again by the
          // next count: no record, no session.
          await _screenTimeService.stopShield();
          _failStart('quota_unavailable');
          return false;
        }
        _startedToday = (_startedTodayIfCurrent ?? 0) + 1;
      }
      unawaited(
        _statsEngine.recordCeoSessionStarted(
          plannedDurationMinutes: _selectedDurationMinutes,
        ),
      );

      await _persistState();
      _ensureTicker();
      unawaited(
        LiveActivityService.instance.start(
          title: 'Blackout Mode',
          startAt: now,
          endAt: _sessionEndAt!,
        ),
      );
      return true;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  void _failStart(String issue) {
    _lastStartIssue = issue;
    _state = CeoModeState.idle;
    _sessionStartAt = null;
    _sessionEndAt = null;
    _exitReadyAt = null;
    _sessionId = null;
  }

  void requestExit() {
    if (_state == CeoModeState.idle) return;
    _state = CeoModeState.exitPending;
    _exitReadyAt = DateTime.now().add(
      const Duration(minutes: _exitDelayMinutes),
    );
    unawaited(_persistState());
    notifyListeners();
  }

  void returnToSession() {
    if (_state != CeoModeState.exitPending) return;
    _state = CeoModeState.active;
    _exitReadyAt = null;
    unawaited(_persistState());
    notifyListeners();
  }

  Future<bool> finalizeExit() async {
    if (!canFinalizeExit || _ending) return false;
    await _endSession(completed: false);
    return true;
  }

  Future<bool> _activateShielding(DateTime endsAt) async {
    return _screenTimeService.startCeoShield(endsAt: endsAt);
  }

  Future<void> _refreshProtectionStatus() async {
    _protectionStatus = await _screenTimeService.getProtectionStatus();
    _isAuthorized = _protectionStatus.isAuthorized;
  }

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  void _ensureTicker() {
    _ticker?.cancel();
    if (!isSessionActive) return;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      _onTick();
    });
  }

  void _onTick() {
    if (!isSessionActive) {
      _ticker?.cancel();
      return;
    }

    if (sessionRemainingSeconds <= 0) {
      unawaited(_endSession(completed: true));
      return;
    }
    notifyListeners();
  }

  /// Folds the session that just ended into the win streak.
  ///
  /// The streak is rebuilt from history rather than incremented, so this is
  /// safe to call twice for the same session — which matters, because a session
  /// can be closed either by the ticker or by session restore.
  Future<void> _recordStreakDay() async {
    await _winStreakRepository.getOrRepair();
    // The first completed session is what unlocks Bronze and what ticks the
    // last line of the first-run guide. Announced here so neither has to poll.
    reportAppDataChange();
  }

  Future<void> _endSession({required bool completed}) async {
    if (_ending) return;
    _ending = true;
    final endedAt = DateTime.now();
    final sessionId = _sessionId;

    try {
      await _screenTimeService.stopShield();

      if (sessionId != null) {
        await _ceoModeRepository.endSession(
          sessionId: sessionId,
          endTime: endedAt,
          completed: completed,
        );
      }
      if (completed) {
        await _recordStreakDay();
        // No permission request here any more. Opening the Blackout screen
        // always precedes finishing a session, so this could only ever run
        // second — and requestPermissionsOnce would already have answered.
      }
      final startedAt = _sessionStartAt;
      if (startedAt != null) {
        final elapsed = endedAt
            .difference(startedAt)
            .inMinutes
            .clamp(0, 24 * 60);
        if (completed) {
          unawaited(
            _statsEngine.recordCeoSessionCompleted(durationMinutes: elapsed),
          );
          unawaited(_statsEngine.recordProductiveTime(minutes: elapsed));
          // A session carried to its end is the best thing this app asks of
          // anyone, so it is where the one rating prompt we get is spent.
          // Completed sessions only: a session the user walked out of is the
          // worst possible moment to ask what they think.
          unawaited(AppReviewService.maybeAskAfterCompletedBlackout());
        } else {
          unawaited(
            _statsEngine.recordCeoSessionBroken(elapsedMinutes: elapsed),
          );
        }
      }

      _state = CeoModeState.idle;
      _sessionStartAt = null;
      _sessionEndAt = null;
      _exitReadyAt = null;
      _sessionId = null;
      _ticker?.cancel();
      unawaited(LiveActivityService.instance.end());
      _ticker = null;
      await _clearPersistedState();
    } finally {
      _ending = false;
      notifyListeners();
    }
  }

  Future<void> _restoreFromPrefs(SharedPreferences prefs) async {
    _selectedDurationMinutes =
        prefs.getInt(_prefsSelectedDuration) ?? _defaultDurationMinutes;
    _preparationStatus = BlackoutPreparationStatus.fromStorage(
      prefs.getString(_prefsPreparationStatus),
    );

    final rawState = prefs.getString(_prefsState);
    final startAtMs = prefs.getInt(_prefsStartAtMs);
    final endAtMs = prefs.getInt(_prefsEndAtMs);
    final exitReadyAtMs = prefs.getInt(_prefsExitReadyAtMs);
    final sessionId = prefs.getString(_prefsSessionId);

    if (rawState == null || rawState == CeoModeState.idle.name) {
      return;
    }

    final restoredStart = startAtMs == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(startAtMs);
    final restoredEnd = endAtMs == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(endAtMs);
    final restoredExitReadyAt = exitReadyAtMs == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(exitReadyAtMs);

    if (restoredStart == null || restoredEnd == null) {
      await _clearPersistedState();
      return;
    }

    final now = DateTime.now();
    if (!restoredEnd.isAfter(now)) {
      if (sessionId != null) {
        // The app was killed mid-session and the planned end has since passed.
        // Nothing recorded an early exit, so the session ran its course.
        await _ceoModeRepository.endSession(
          sessionId: sessionId,
          endTime: restoredEnd,
          completed: true,
        );
        await _recordStreakDay();
      }
      await _clearPersistedState();
      return;
    }

    _state = rawState == CeoModeState.exitPending.name
        ? CeoModeState.exitPending
        : CeoModeState.active;
    _sessionStartAt = restoredStart;
    _sessionEndAt = restoredEnd;
    _exitReadyAt = _state == CeoModeState.exitPending
        ? (restoredExitReadyAt ??
              now.add(const Duration(minutes: _exitDelayMinutes)))
        : null;
    _sessionId = sessionId;
    unawaited(
      LiveActivityService.instance.start(
        title: 'Blackout Mode',
        startAt: restoredStart,
        endAt: restoredEnd,
      ),
    );
  }

  Future<void> _persistState() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_prefsSelectedDuration, _selectedDurationMinutes);
    await prefs.setString(_prefsState, _state.name);

    if (_sessionId != null) {
      await prefs.setString(_prefsSessionId, _sessionId!);
    } else {
      await prefs.remove(_prefsSessionId);
    }

    if (_sessionStartAt != null) {
      await prefs.setInt(
        _prefsStartAtMs,
        _sessionStartAt!.millisecondsSinceEpoch,
      );
    } else {
      await prefs.remove(_prefsStartAtMs);
    }

    if (_sessionEndAt != null) {
      await prefs.setInt(_prefsEndAtMs, _sessionEndAt!.millisecondsSinceEpoch);
    } else {
      await prefs.remove(_prefsEndAtMs);
    }

    if (_exitReadyAt != null) {
      await prefs.setInt(
        _prefsExitReadyAtMs,
        _exitReadyAt!.millisecondsSinceEpoch,
      );
    } else {
      await prefs.remove(_prefsExitReadyAtMs);
    }

    // Every session mutation lands here, so this is the one place both of this
    // provider's sources need rebuilding: the blackout reminders, and the streak
    // reminder that a completed session has just made moot.
    // Fire-and-forget: nothing waits on it.
    unawaited(NotificationCenter.instance.sync());
  }

  Future<void> _clearPersistedState() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_prefsSelectedDuration, _selectedDurationMinutes);
    await prefs.setString(_prefsState, CeoModeState.idle.name);
    await prefs.remove(_prefsSessionId);
    await prefs.remove(_prefsStartAtMs);
    await prefs.remove(_prefsEndAtMs);
    await prefs.remove(_prefsExitReadyAtMs);
  }

  String _formatClock(int totalSeconds) {
    final secs = totalSeconds.clamp(0, 99 * 3600);
    final h = secs ~/ 3600;
    final m = (secs % 3600) ~/ 60;
    final s = secs % 60;

    if (h > 0) {
      return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!isSessionActive) return;

    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      if (_state == CeoModeState.exitPending) {
        _exitReadyAt = DateTime.now().add(
          const Duration(minutes: _exitDelayMinutes),
        );
        unawaited(_persistState());
        notifyListeners();
      }
      return;
    }

    if (state == AppLifecycleState.resumed) {
      unawaited(refreshProtectionStatus());
      if (sessionRemainingSeconds <= 0) {
        unawaited(_endSession(completed: true));
      } else {
        _ensureTicker();
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _entitlements.removeListener(notifyListeners);
    _dayRollover?.cancel();
    _ticker?.cancel();
    super.dispose();
  }
}
