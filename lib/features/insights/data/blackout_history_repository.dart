import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/repositories/ceo_mode_repository.dart';
import '../../../core/services/offline_cache.dart';
import '../../../core/services/supabase_service.dart';
import '../../../core/utils/app_logger.dart';
import 'blackout_session.dart';

/// Reads the signed-in user's Blackout sessions for the stats screen, and the
/// frozen Focus history the rank still counts. Read only: nothing is written
/// here.
class BlackoutHistoryRepository {
  BlackoutHistoryRepository({SupabaseService? supabaseService})
    : _supabaseService = supabaseService ?? SupabaseService();

  final SupabaseService _supabaseService;

  SupabaseClient get _client => _supabaseService.client;

  // ── The device's copy (L39) ───────────────────────────────────────────────

  static const String _sessionsKey = 'blackout_sessions_v1';
  static const String _focusKey = 'focus_history_minutes_v1';

  /// What a new account starts with (see [OfflineCache]): no session.
  static const List<String> deviceCopyKeys = [_sessionsKey];
  static Map<String, Map<String, dynamic>> get deviceCopyRecords => {
    _focusKey: {'minutes': 0},
  };

  /// The sessions the device holds, started at or after [since] (every one
  /// when null), newest first. Null when it holds none.
  List<BlackoutSession>? peekSessions({DateTime? since}) {
    final rows = OfflineCache.peekList(_sessionsKey);
    if (rows == null) return null;
    return _sessionsFrom(rows, since: since);
  }

  /// The Focus minutes the device holds. Null when it holds none.
  int? peekFocusHistoryMinutes() =>
      (OfflineCache.peekMap(_focusKey)?['minutes'] as num?)?.toInt();

  static List<BlackoutSession> _sessionsFrom(
    List<Map<String, dynamic>> rows, {
    DateTime? since,
  }) => [
    for (final row in rows)
      if (BlackoutSession.fromRow(row) case final session?)
        if (since == null || !session.startedAt.isBefore(since)) session,
  ];

  /// Keeps [rows] read from [since] on, in place of the copy's rows from that
  /// moment: a read of the last week replaces the last week and keeps the rest.
  Future<void> _keep(
    List<Map<String, dynamic>> rows,
    DateTime? since,
    String owner,
  ) async {
    final held = OfflineCache.peekList(_sessionsKey) ?? const [];
    final older = since == null
        ? const <Map<String, dynamic>>[]
        : held.where((row) {
            final start = DateTime.tryParse('${row['start_time']}');
            return start != null && start.isBefore(since);
          });
    await OfflineCache.writeList(_sessionsKey, [
      ...rows,
      ...older,
    ], owner: owner);
  }

  /// The sessions started at or after [since], or every session when [since]
  /// is null, newest first.
  ///
  /// Null when they cannot be read (signed out, offline, refused). An unreadable
  /// history is not an empty one, and the screen has to say which it is.
  Future<List<BlackoutSession>?> sessions({DateTime? since}) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return null;
    try {
      var query = _client
          .from('ceo_mode_sessions')
          .select('start_time, end_time, duration_minutes, completed, active')
          .eq('created_by', uid);
      if (since != null) {
        query = query.gte('start_time', instantForDatabase(since));
      }
      final rows = (await query.order(
        'start_time',
        ascending: false,
      )).map((row) => Map<String, dynamic>.from(row)).toList(growable: false);
      await _keep(rows, since, uid);
      return _sessionsFrom(rows);
    } catch (error) {
      AppLogger.error('Reading Blackout sessions for the stats.', error);
      return null;
    }
  }

  /// Minutes of the frozen Focus history: completed sessions only, summed as the
  /// rank sums them. The table is no longer written; it is read so that the hour
  /// total matches the rank.
  ///
  /// Null when it cannot be read, for the same reason as [sessions].
  Future<int?> focusHistoryMinutes() async {
    final owner = OfflineCache.owner;
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return null;
    try {
      final rows = await _client
          .from('focus_sessions')
          .select('duration_minutes')
          .eq('created_by', uid)
          .eq('completed', true);
      var total = 0;
      for (final row in rows) {
        total += (row['duration_minutes'] as num?)?.toInt() ?? 0;
      }
      await OfflineCache.writeMap(_focusKey, {'minutes': total}, owner: owner);
      return total;
    } catch (error) {
      AppLogger.error('Reading the Focus history for the stats.', error);
      return null;
    }
  }
}
