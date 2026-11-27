import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/supabase_service.dart';

/// The user's sessions could not be read, so how many were started today is not
/// known. Not a number: a caller that treated "unknown" as zero would hand out
/// a free session every time the connection drops.
class BlackoutCountUnavailable implements Exception {
  const BlackoutCountUnavailable([this.cause]);

  final Object? cause;

  @override
  String toString() => 'BlackoutCountUnavailable($cause)';
}

/// [moment] as the database is told about it: the exact instant, written with
/// the offset of the device ("2026-10-10T23:30:00.000+02:00").
///
/// A bare local time ("2026-10-10T23:30:00") carries no zone, and a
/// `timestamptz` column reads it in the database's own (UTC): an evening
/// session would be filed under the next day, and the daily count of free
/// sessions would be wrong for every user outside UTC. With the offset the
/// instant is exact; a plain `timestamp` column ignores the offset and keeps the
/// local time, exactly as before.
String instantForDatabase(DateTime moment) {
  final local = moment.toLocal();
  final offsetMinutes = local.timeZoneOffset.inMinutes;
  final sign = offsetMinutes < 0 ? '-' : '+';
  final hours = (offsetMinutes.abs() ~/ 60).toString().padLeft(2, '0');
  final minutes = (offsetMinutes.abs() % 60).toString().padLeft(2, '0');
  return '${local.toIso8601String()}$sign$hours:$minutes';
}

class CeoModeRepository {
  final SupabaseService _supabaseService;

  CeoModeRepository({SupabaseService? supabaseService})
    : _supabaseService = supabaseService ?? SupabaseService();

  SupabaseClient get _client => _supabaseService.client;
  String? get _currentUserId => _client.auth.currentUser?.id;

  Future<String?> createSession({
    required DateTime startTime,
    required int durationMinutes,
    required int approvedAppsCount,
  }) async {
    final uid = _currentUserId;
    if (uid == null) return null;

    try {
      final row = await _client
          .from('ceo_mode_sessions')
          .insert({
            'created_by': uid,
            'active': true,
            'start_time': instantForDatabase(startTime),
            'duration_minutes': durationMinutes,
            'approved_apps_count': approvedAppsCount,
          })
          .select('id')
          .single();
      return row['id'] as String?;
    } catch (_) {
      return null;
    }
  }

  /// Closes a session.
  ///
  /// [completed] is what the win streak reads: only a session that reached its
  /// planned end earns its day. It is persisted rather than inferred later from
  /// the timestamps, because the provider already knows the outcome for certain
  /// at this point.
  Future<void> endSession({
    required String sessionId,
    required DateTime endTime,
    required bool completed,
  }) async {
    try {
      await _client
          .from('ceo_mode_sessions')
          .update({
            'active': false,
            'end_time': instantForDatabase(endTime),
            'completed': completed,
          })
          .eq('id', sessionId);
    } catch (_) {}
  }

  /// When each session this user began since [since] started, in any state:
  /// finished, abandoned or still running. The daily limit counts sessions
  /// started, so how one ended is deliberately not read.
  ///
  /// Throws [BlackoutCountUnavailable] when the answer cannot be had (signed
  /// out, offline, refused): callers must not read that as "none".
  Future<List<DateTime>> sessionStartsSince(DateTime since) async {
    final uid = _currentUserId;
    if (uid == null) throw const BlackoutCountUnavailable();

    try {
      final rows = await _client
          .from('ceo_mode_sessions')
          .select('start_time')
          .eq('created_by', uid)
          .gte('start_time', instantForDatabase(since));

      return [
        for (final row in rows)
          // A row the filter returned did start in the window, whatever its
          // timestamp looks like: if it cannot be read it still counts.
          DateTime.tryParse('${row['start_time']}') ?? since,
      ];
    } catch (error) {
      throw BlackoutCountUnavailable(error);
    }
  }
}
