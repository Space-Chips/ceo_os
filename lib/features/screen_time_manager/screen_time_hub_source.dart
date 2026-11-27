import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/models/settings_models.dart';
import '../../core/models/user_models.dart';
import '../../core/repositories/feature_repository.dart';
import '../../core/repositories/user_repository.dart';
import '../../core/services/classic_blocking_coordinator.dart';
import '../../core/services/screen_time_service.dart';
import '../../core/services/user_scoped_prefs.dart';
import '../../core/utils/app_logger.dart';

/// The lowest rank, under the name `RankArt.canonicalKey` gives it. A read that
/// answers without a rank is this one, not Bronze: Bronze is only earned after
/// a first finished Blackout session.
const _lowestRankName = 'sleeping';

const _millisecondsPerMinute = 60000;

/// Android's own screen-time figures, in minutes: today's foreground time, and the
/// daily average over the days before it. Both or none: a read with one figure
/// missing is no read.
class ScreenTimeUsageFigures {
  const ScreenTimeUsageFigures({
    required this.todayMinutes,
    required this.averageDailyMinutes,
  });

  final int todayMinutes;
  final int averageDailyMinutes;

  /// Both native figures in minutes, or none: a read with one figure missing shows
  /// nothing, rather than a half-known summary. The hub and the stats read the
  /// figures through this one conversion.
  static ScreenTimeUsageFigures? fromAndroid(AndroidScreenTime? native) {
    final todayMillis = native?.todayMillis;
    final averageMillis = native?.averageDailyMillis;
    if (todayMillis == null || averageMillis == null) return null;
    return ScreenTimeUsageFigures(
      todayMinutes: todayMillis ~/ _millisecondsPerMinute,
      averageDailyMinutes: averageMillis ~/ _millisecondsPerMinute,
    );
  }
}

/// What the Screen Time hub shows that comes from outside the widget.
///
/// Every figure is null until it is known, and the hub shows a dash for it:
/// a zero is only ever a figure that was actually measured.
class ScreenTimeHubSnapshot {
  const ScreenTimeHubSnapshot({
    this.logs,
    this.rankName,
    this.blockedTargets,
    this.usage,
  });

  /// Nothing known yet.
  static const ScreenTimeHubSnapshot empty = ScreenTimeHubSnapshot();

  /// The app's own screen-time logs, one row per app and day
  /// (`date`, `duration_seconds`). The fallback of the native report on iOS. Null
  /// until they have been read, and always null on Android, where nothing writes
  /// them: the figures are in [usage] there.
  final List<Map<String, dynamic>>? logs;

  /// The rank as the server names it, such as `Bronze`. Null until a read has
  /// answered; a read that answers without a rank means the lowest one.
  final String? rankName;

  /// Blocked apps, blocked sites and the adult-content shield, counted once
  /// each.
  final int? blockedTargets;

  /// Android's native figures. Null on iOS, and on Android without usage access.
  final ScreenTimeUsageFigures? usage;

  /// Whether any figure is known. The hub reads the figures only once this is true,
  /// and shows dashes until then. The name predates the native figures and is kept
  /// because the hub reads it.
  bool get hasLogs => logs != null || usage != null;

  int todayMinutes({DateTime? now}) {
    final usage = this.usage;
    if (usage != null) return usage.todayMinutes;
    final todayKey = (now ?? DateTime.now()).toIso8601String().split('T').first;
    var seconds = 0;
    for (final log in logs ?? const []) {
      final date = (log['date'] ?? '').toString().split('T').first;
      if (date != todayKey) continue;
      seconds += (log['duration_seconds'] as num?)?.toInt() ?? 0;
    }
    return seconds ~/ 60;
  }

  /// The daily mean: the native figure when there is one, otherwise the mean over the
  /// most recent [days] days that have a log.
  int averageDailyMinutes({int days = 7}) {
    final usage = this.usage;
    if (usage != null) return usage.averageDailyMinutes;
    final secondsByDay = <String, int>{};
    for (final log in logs ?? const []) {
      final rawDate = (log['date'] ?? '').toString();
      if (rawDate.isEmpty) continue;
      final day = rawDate.split('T').first;
      secondsByDay[day] =
          (secondsByDay[day] ?? 0) +
          ((log['duration_seconds'] as num?)?.toInt() ?? 0);
    }
    if (secondsByDay.isEmpty) return 0;

    final recentDays =
        (secondsByDay.keys.toList()..sort((a, b) => b.compareTo(a)))
            .take(days)
            .toList();
    final totalSeconds = recentDays.fold<int>(
      0,
      (sum, day) => sum + (secondsByDay[day] ?? 0),
    );
    return (totalSeconds / 60 / recentDays.length).round();
  }
}

/// The figures the hub showed last time, kept per account, so the next opening
/// can show them while the network answers. Only the rank and the number of
/// blocked targets are kept, since they change rarely: a stored "today" would
/// be a wrong figure by the next day, so the logs never are.
abstract final class ScreenTimeHubLastKnown {
  static const _key = 'screen_time_hub_last_known_v1';

  static Future<ScreenTimeHubSnapshot?> read() async {
    try {
      return _decode((await UserScopedPrefs.open()).getString(_key));
    } catch (_) {
      // Best effort: without it the hub shows dashes until the network answers.
      return null;
    }
  }

  /// [read], from the preferences already in memory: the hub's first frame
  /// (L39). Null when nothing was kept, or before the preferences are loaded.
  static ScreenTimeHubSnapshot? peek() {
    try {
      return _decode(UserScopedPrefs.peek()?.getString(_key));
    } catch (_) {
      return null;
    }
  }

  static ScreenTimeHubSnapshot? _decode(String? raw) {
    if (raw == null) return null;
    final json = jsonDecode(raw) as Map<String, dynamic>;
    return ScreenTimeHubSnapshot(
      rankName: json['rank_name'] as String?,
      blockedTargets: json['blocked_targets'] as int?,
    );
  }

  /// What a new account starts with: the first rank, nothing blocked yet.
  static Future<void> seedNewAccount(String uid) async {
    try {
      final prefs = await UserScopedPrefs.open(userId: uid);
      if (prefs.getString(_key) != null) return;
      await prefs.setString(
        _key,
        jsonEncode({'rank_name': _lowestRankName, 'blocked_targets': 0}),
      );
    } catch (_) {}
  }

  static Future<void> write(ScreenTimeHubSnapshot snapshot) async {
    try {
      final prefs = await UserScopedPrefs.open();
      await prefs.setString(
        _key,
        jsonEncode({
          'rank_name': snapshot.rankName,
          'blocked_targets': snapshot.blockedTargets,
        }),
      );
    } catch (_) {
      // Best effort: a missed write only means dashes on the next opening.
    }
  }
}

/// Where the hub gets its [ScreenTimeHubSnapshot] from.
abstract interface class ScreenTimeHubSource {
  Future<ScreenTimeHubSnapshot> load();
}

/// The real source: the repositories, plus the native blocking state brought in
/// line with what they hold.
class RepositoryScreenTimeHubSource implements ScreenTimeHubSource {
  RepositoryScreenTimeHubSource({
    FeatureRepository? features,
    UserRepository? users,
    ClassicBlockingCoordinator? blocking,
    ScreenTimeService? screenTime,
  }) : _features = features ?? FeatureRepository(),
       _users = users ?? UserRepository(),
       _blocking = blocking ?? ClassicBlockingCoordinator(),
       _screenTime = screenTime ?? ScreenTimeService();

  final FeatureRepository _features;
  final UserRepository _users;
  final ClassicBlockingCoordinator _blocking;
  final ScreenTimeService _screenTime;

  bool _isAdultShield(BlockedWebsite site) =>
      (site.urlDomain ?? '').trim() ==
      FeatureRepository.adultContentShieldMarker;

  @override
  Future<ScreenTimeHubSnapshot> load() async {
    // The rank is read once the server has recomputed it. Everything else starts
    // at the same time instead of waiting for that recomputation.
    final rank = _users.refreshLeaderboardForMe().then(
      (_) => _users.getUserRank(),
    );

    // The native shield follows the blocks as soon as they are read, without
    // waiting for the rank: a server round trip later, a change made meanwhile
    // would already have been pushed, and these older lists would come after it.
    final blocks = Future.wait<dynamic>([
      _features.getBlockedApps(),
      _features.getBlockedWebsites(),
      _features.getRestPeriods(),
    ]).then((read) {
      final sites = read[1] as List<BlockedWebsite>;
      unawaited(
        _syncNativeState(
          apps: read[0] as List<BlockedApp>,
          websites: sites.where((site) => !_isAdultShield(site)).toList(),
          adultShieldEnabled: sites.any(_isAdultShield),
          restPeriods: read[2] as List<RestPeriod>,
        ),
      );
      return read;
    });

    // On Android the figures come from the native usage read. The server's logs are
    // not read there: nothing writes them, so they would show a zero that was never
    // measured.
    final android = !kIsWeb && Platform.isAndroid;
    final results = await Future.wait<dynamic>([
      android ? Future<dynamic>.value() : _features.getScreenTimeLogs(days: 14),
      rank,
      blocks,
      android ? _screenTime.getAndroidScreenTime() : Future<dynamic>.value(),
    ]);
    final logs = results[0] as List<Map<String, dynamic>>?;
    final userRank = results[1] as UserRank?;
    final read = results[2] as List<dynamic>;
    final blockedApps = read[0] as List<BlockedApp>;
    final blockedSites = read[1] as List<BlockedWebsite>;
    final usage = ScreenTimeUsageFigures.fromAndroid(
      results[3] as AndroidScreenTime?,
    );

    final adultShieldEnabled = blockedSites.any(_isAdultShield);
    final plainSites = blockedSites
        .where((site) => !_isAdultShield(site))
        .toList(growable: false);

    final rankName = userRank?.rankName?.trim();
    final snapshot = ScreenTimeHubSnapshot(
      logs: logs,
      usage: usage,
      rankName: (rankName == null || rankName.isEmpty)
          ? _lowestRankName
          : rankName,
      blockedTargets:
          blockedApps.length + plainSites.length + (adultShieldEnabled ? 1 : 0),
    );

    unawaited(ScreenTimeHubLastKnown.write(snapshot));
    return snapshot;
  }

  /// Brings the native blocking state in line with what the repositories hold.
  /// Its errors are logged, not thrown: nothing on the hub waits for it.
  Future<void> _syncNativeState({
    required List<BlockedApp> apps,
    required List<BlockedWebsite> websites,
    required bool adultShieldEnabled,
    required List<RestPeriod> restPeriods,
  }) async {
    try {
      await _blocking.syncNativeState(
        apps: apps,
        websites: websites,
        adultShieldEnabled: adultShieldEnabled,
        restPeriods: restPeriods,
      );
    } catch (error) {
      AppLogger.error('Could not sync the native Screen Time state.', error);
    }
  }
}
