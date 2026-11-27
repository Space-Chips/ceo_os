import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/apple_review_compliance.dart';
import '../models/user_models.dart';
import '../services/offline_cache.dart';
import '../services/supabase_service.dart';
import '../services/win_streak_math.dart';
import '../utils/app_logger.dart';

/// Owns the win streak: the number of consecutive days on which the user
/// completed a Blackout session.
///
/// The streak used to live in `FocusRepository` and to be fed by Focus
/// sessions. Focus is gone; Blackout (`ceo_mode_sessions`) is what counts now.
/// The historical `focus_sessions` table is still *read* here, and only read —
/// nothing writes to it any more. That is deliberate: users in production built
/// streaks of several months on Focus sessions, and dropping the table from the
/// rebuild would silently reset them to zero the next time a repair ran.
class WinStreakRepository {
  WinStreakRepository({SupabaseService? supabaseService})
    : _supabaseService = supabaseService ?? SupabaseService();

  final SupabaseService _supabaseService;

  SupabaseClient get _client => _supabaseService.client;
  String get _currentUserId => _client.auth.currentUser?.id ?? '';

  // ── The device's copy (L39) ───────────────────────────────────────────────

  static const String _streakKey = 'win_streak_v1';
  static const String _recentKey = 'recent_sessions_v1';
  static const String _completedKey = 'completed_sessions_v1';

  /// What a new account starts with (see [OfflineCache]): no streak, no
  /// session.
  static const List<String> deviceCopyKeys = [_recentKey];
  static Map<String, Map<String, dynamic>> get deviceCopyRecords => {
    _streakKey: {'row': null},
    _completedKey: {'count': 0},
  };

  /// The streak the device holds: a record whose streak is null when the
  /// account has none yet. Null when the device holds nothing.
  ({WinStreak? streak})? peekWinStreak() {
    final held = OfflineCache.peekMap(_streakKey);
    if (held == null) return null;
    final row = held['row'];
    if (row is! Map) return (streak: null);
    try {
      return (streak: WinStreak.fromJson(row.cast<String, dynamic>()));
    } catch (_) {
      return null;
    }
  }

  /// The last finished sessions the device holds, newest first. Null when it
  /// holds none.
  List<Map<String, dynamic>>? peekRecentSessions() =>
      OfflineCache.peekList(_recentKey);

  /// The number of completed sessions the device holds. Null when it holds
  /// none.
  int? peekCompletedSessionCount() =>
      (OfflineCache.peekMap(_completedKey)?['count'] as num?)?.toInt();

  Future<void> _keepStreak(Map<String, dynamic>? row, String? owner) =>
      OfflineCache.writeMap(_streakKey, {'row': row}, owner: owner);

  /// Cheap single-row read of the persisted streak.
  ///
  /// Unlike [getOrRepair] this does not rebuild from the session history — it
  /// runs on every notification sync, so it has to stay to one query. Returns
  /// null when there is no row yet or the user is signed out.
  Future<WinStreak?> getSnapshot() async {
    final owner = OfflineCache.owner;
    try {
      final row = await _client
          .from('win_streaks')
          .select()
          .eq('created_by', _currentUserId)
          .maybeSingle();
      await _keepStreak(row, owner);
      if (row == null) return null;
      return WinStreak.fromJson(row);
    } catch (e) {
      AppLogger.error('Error reading win streak snapshot.', e);
      return peekWinStreak()?.streak;
    }
  }

  /// Number of completed sessions across both eras.
  ///
  /// Feeds the surfaces that only ask "has this user ever finished one?" —
  /// the rank screen and the first-run guide.
  Future<int> completedSessionCount() async {
    final owner = OfflineCache.owner;
    try {
      final sessions = await _readAllSessions();
      final count = sessions.where((row) => row.completed).length;
      await OfflineCache.writeMap(_completedKey, {
        'count': count,
      }, owner: owner);
      return count;
    } catch (e) {
      AppLogger.error('Error counting completed sessions.', e);
      return peekCompletedSessionCount() ?? 0;
    }
  }

  /// The last few finished Blackout sessions, newest first.
  ///
  /// Only closed sessions are returned: a session still running has no outcome
  /// to show yet. Rows carry `duration_minutes` and `completed`, which is what
  /// the streak screen renders.
  Future<List<Map<String, dynamic>>> recentSessions({int limit = 10}) async {
    final owner = OfflineCache.owner;
    try {
      final rows = await _client
          .from('ceo_mode_sessions')
          .select('duration_minutes, completed, end_time, start_time')
          .eq('created_by', _currentUserId)
          .not('end_time', 'is', null)
          .order('end_time', ascending: false)
          .limit(limit);
      final sessions = (rows as List)
          .whereType<Map>()
          .map((row) => row.cast<String, dynamic>())
          .toList(growable: false);
      await OfflineCache.writeList(_recentKey, sessions, owner: owner);
      return sessions;
    } catch (e) {
      AppLogger.error('Error reading recent sessions.', e);
      return peekRecentSessions()?.take(limit).toList(growable: false) ??
          const [];
    }
  }

  /// Recomputes the streak from the full history and persists it if it moved.
  ///
  /// Idempotent by design: it writes nothing when the recomputed values match
  /// what is already stored, which is what keeps it safe to call on every app
  /// resume.
  Future<WinStreak?> getOrRepair() async {
    final owner = OfflineCache.owner;
    try {
      final existing = await _client
          .from('win_streaks')
          .select()
          .eq('created_by', _currentUserId)
          .maybeSingle();

      final sessions = await _readAllSessions();
      final completed = sessions
          .where((row) => row.completed)
          .toList(growable: false);

      final tally = computeWinStreak(
        completedEndTimes: completed.map((row) => row.endedAt),
        completedCount: completed.length,
        failedCount: sessions.length - completed.length,
        now: DateTime.now(),
      );

      final unchanged =
          ((existing?['current_streak'] as num?)?.toInt() ?? 0) ==
              tally.currentStreak &&
          ((existing?['longest_streak'] as num?)?.toInt() ?? 0) ==
              tally.longestStreak &&
          ((existing?['total_completed_sessions'] as num?)?.toInt() ?? 0) ==
              tally.totalCompleted &&
          ((existing?['total_failed_sessions'] as num?)?.toInt() ?? 0) ==
              tally.totalFailed &&
          (existing?['last_session_date'] as String?)?.trim() ==
              tally.lastSessionDate;

      if (!unchanged) {
        await _persist(tally);
      }

      final refreshed = await _client
          .from('win_streaks')
          .select()
          .eq('created_by', _currentUserId)
          .maybeSingle();
      await _keepStreak(refreshed, owner);
      if (refreshed == null) return null;
      return WinStreak.fromJson(refreshed);
    } catch (e) {
      AppLogger.error('Error rebuilding win streak from sessions.', e);
      // A network blip must not blank a streak on screen: fall back to the
      // stored row rather than to nothing.
      return getSnapshot();
    }
  }

  Future<void> _persist(WinStreakTally tally) async {
    await _client.from('win_streaks').upsert({
      'created_by': _currentUserId,
      'current_streak': tally.currentStreak,
      'longest_streak': tally.longestStreak,
      'total_completed_sessions': tally.totalCompleted,
      'total_failed_sessions': tally.totalFailed,
      'last_session_date': tally.lastSessionDate,
    }, onConflict: 'created_by');

    if (AppleReviewCompliance.allowSocialScreenTimeSurfaces) {
      await _client
          .from('leaderboard_entries')
          .update({
            'win_streak': tally.currentStreak,
            'last_sync_date': DateTime.now().toIso8601String(),
          })
          .eq('created_by', _currentUserId);
    }

    await _client
        .from('user_ranks')
        .update({'win_streak_bonus': tally.currentStreak})
        .eq('created_by', _currentUserId);
  }

  /// Blackout sessions plus the frozen Focus history, as one list.
  Future<List<_StreakSession>> _readAllSessions() async {
    final blackout = await _client
        .from('ceo_mode_sessions')
        .select('completed, end_time, start_time')
        .eq('created_by', _currentUserId);

    final focus = await _client
        .from('focus_sessions')
        .select('completed, end_time, created_at')
        .eq('created_by', _currentUserId);

    return [
      // A Blackout session with no `end_time` is still running, and a running
      // session has not earned its day yet — no fallback, so it is dropped
      // entirely rather than counted from its start time.
      ..._parse(blackout),
      // Focus rows are frozen history: `created_at` is a safe net for the few
      // old rows written before `end_time` was always populated.
      ..._parse(focus, fallbackKey: 'created_at'),
    ];
  }

  List<_StreakSession> _parse(dynamic rows, {String? fallbackKey}) {
    return (rows as List)
        .whereType<Map>()
        .map((row) => row.cast<String, dynamic>())
        .map((row) {
          final raw =
              (row['end_time'] ??
                      (fallbackKey == null ? null : row[fallbackKey]))
                  as String?;
          final parsed = raw == null ? null : DateTime.tryParse(raw);
          if (parsed == null) return null;
          return _StreakSession(
            endedAt: parsed.toLocal(),
            completed: row['completed'] == true,
          );
        })
        .whereType<_StreakSession>()
        .toList(growable: false);
  }
}

class _StreakSession {
  const _StreakSession({required this.endedAt, required this.completed});

  final DateTime endedAt;
  final bool completed;
}
