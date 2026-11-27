import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../models/habit_models.dart';
import '../services/offline_cache.dart';
import '../services/supabase_service.dart';
import '../services/write_queue.dart';
import '../utils/app_logger.dart';

class HabitRepository {
  final SupabaseService _supabaseService;

  HabitRepository({SupabaseService? supabaseService})
    : _supabaseService = supabaseService ?? SupabaseService();

  SupabaseClient get _client => _supabaseService.client;
  String get _currentUserId => _client.auth.currentUser!.id;

  String _cacheKey(String suffix) =>
      'habit_repository::$_currentUserId::$suffix';

  // ── The device's copy (L39) ───────────────────────────────────────────────

  static String _keyFor(String uid, String suffix) =>
      'habit_repository::$uid::$suffix';

  static String? get _uidOrNull {
    try {
      return Supabase.instance.client.auth.currentUser?.id;
    } catch (_) {
      return null;
    }
  }

  static List<Map<String, dynamic>>? _peekRows(String suffix) {
    final uid = _uidOrNull;
    if (uid == null) return null;
    final raw = OfflineCache.peekRaw(_keyFor(uid, suffix));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      return decoded
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList(growable: false);
    } catch (_) {
      return null;
    }
  }

  /// The signed-in account's key for [suffix], or null when nobody is signed
  /// in. Taken at the start of a read, so its answer goes into the copy of the
  /// account that asked.
  static String? _ownKey(String suffix) {
    final uid = _uidOrNull;
    return uid == null ? null : _keyFor(uid, suffix);
  }

  /// The habits the device holds. Null when it holds none.
  List<Habit>? peekHabits() {
    final rows = _peekRows('habits_v1');
    if (rows == null) return null;
    try {
      return rows.map(Habit.fromJson).toList();
    } catch (_) {
      return null;
    }
  }

  /// The completions of [date] the device holds. A day it has no copy of, for
  /// an account whose habits it does hold, has nothing done on it yet as far as
  /// this device knows: an empty list, which the next read corrects. Null only
  /// when the device holds nothing of the account.
  List<HabitCompletion>? peekCompletionsForDate(DateTime date) {
    final dateStr = DateFormat('yyyy-MM-dd').format(date);
    final rows = _peekRows('completions_${dateStr}_v1');
    if (rows == null) return _peekRows('habits_v1') == null ? null : const [];
    try {
      return rows.map(HabitCompletion.fromJson).toList();
    } catch (_) {
      return null;
    }
  }

  /// The completions from [start] to [end] the device holds: the copy of that
  /// exact range when there is one, otherwise the copies of its days put
  /// together. Null only when the device holds nothing of the account.
  List<HabitCompletion>? peekCompletionsForDateRange(
    DateTime start,
    DateTime end,
  ) {
    final startStr = DateFormat('yyyy-MM-dd').format(start);
    final endStr = DateFormat('yyyy-MM-dd').format(end);
    final rows = _peekRows('completions_range_${startStr}_${endStr}_v1');
    if (rows != null) {
      try {
        return rows.map(HabitCompletion.fromJson).toList();
      } catch (_) {
        return null;
      }
    }
    if (_peekRows('habits_v1') == null) return null;
    final days = <HabitCompletion>[];
    for (
      var day = DateTime(start.year, start.month, start.day);
      !day.isAfter(end);
      day = day.add(const Duration(days: 1))
    ) {
      days.addAll(peekCompletionsForDate(day) ?? const []);
    }
    return days;
  }

  /// Gives an account created on this device an empty list of habits.
  static Future<void> seedNewAccount(String uid) =>
      OfflineCache.seedRaw(_keyFor(uid, 'habits_v1'), '[]');

  Future<List<Habit>> getHabits() async {
    // The key is the account's at the start of the read: an answer landing
    // after another account signed in must not go into that account's copy.
    final habitsKey = _ownKey('habits_v1');
    try {
      final response = await _client
          .from('habits')
          .select()
          .eq('created_by', _currentUserId)
          .eq('archived', false)
          .order('created_at');

      try {
        final prefs = await SharedPreferences.getInstance();
        if (habitsKey != null) {
          await prefs.setString(habitsKey, jsonEncode(response));
        }
      } catch (_) {
        // Best effort only.
      }

      final list = (response as List)
          .map((data) => Habit.fromJson(data))
          .toList();
      debugPrint('[HABIT⚑repo] getHabits: SERVER ok → ${list.length} habits');
      return list;
    } catch (e) {
      debugPrint('[HABIT⚑repo] getHabits: SERVER FAILED ($e) → cache fallback');
      AppLogger.error('Error getting habits.', e);
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(_cacheKey('habits_v1'));
        if (raw == null || raw.isEmpty) {
          debugPrint(
            '[HABIT⚑repo] getHabits: cache VIDE → retourne [] (tout disparaît)',
          );
          return [];
        }
        final decoded = jsonDecode(raw);
        if (decoded is! List) return [];
        final cached = decoded
            .whereType<Map>()
            .map((row) => Habit.fromJson(Map<String, dynamic>.from(row)))
            .toList();
        debugPrint('[HABIT⚑repo] getHabits: cache → ${cached.length} habits');
        return cached;
      } catch (err) {
        debugPrint(
          '[HABIT⚑repo] getHabits: cache PARSE FAILED ($err) → [] (tout disparaît)',
        );
        return [];
      }
    }
  }

  Future<Habit?> createHabit(
    String title, {
    bool isDaily = true,
    String? icon,
    String? category,
    String? quote,
    String? frequencyType,
    int? intervalDays,
    String? targetType,
    int? targetValue,
    String? targetUnit,
    String? reminderTime,
    bool autoPopup = false,
    String? colorTheme,
    List<int>? specificDays,
    bool syncToCalendar = false,
  }) async {
    final clientId = const Uuid().v4();
    final payload = <String, dynamic>{
      'id': clientId,
      'created_by': _currentUserId,
      // Include created_at so the offline fallback (which builds a Habit from
      // this exact payload and caches it) never trips Habit.fromJson's date
      // parsing — otherwise one offline create would throw and wipe the whole
      // cached habit list on the next load.
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'title': title,
      'is_daily': isDaily,
      'icon': icon,
      'category': category,
      'quote': quote,
      'frequency_type': frequencyType ?? 'daily',
      'interval_days': intervalDays,
      'target_type': targetType ?? 'all',
      'target_value': targetValue,
      'target_unit': targetUnit,
      'reminder_time': reminderTime,
      'auto_popup': autoPopup,
      'color_theme': colorTheme,
      'specific_days': specificDays,
      'archived': false,
    };
    try {
      final response = await _client
          .from('habits')
          .insert(payload)
          .select()
          .single();
      final habit = Habit.fromJson(response);

      if (syncToCalendar && reminderTime != null) {
        final now = DateTime.now();
        final dateStr = DateFormat('yyyy-MM-dd').format(now);
        await _client.from('calendar_events').insert({
          'created_by': _currentUserId,
          'title': 'Habit: $title',
          'description': quote,
          'event_date': dateStr,
          'event_time': '$reminderTime:00',
          'source_type': 'habit',
          'source_id': habit.id,
          'recurrence_rule': frequencyType ?? 'daily',
        });
      }

      debugPrint('[HABIT⚑repo] INSERT-OK id=${habit.id}');
      return habit;
    } catch (e) {
      // Server-side free-tier limit (trigger raises P0001). This is NOT a
      // transient/offline error: queuing it would retry forever and never
      // persist (zombie habit). Rethrow so the provider surfaces a paywall
      // instead of silently swallowing the create.
      final msg = e.toString();
      if (msg.contains('Free tier limit reached') || msg.contains('P0001')) {
        debugPrint(
          '[HABIT⚑repo] INSERT-BLOCKED by free limit → rethrow (paywall)',
        );
        rethrow;
      }
      debugPrint('[HABIT⚑repo] INSERT-FAILED → offline path. error=$e');
      AppLogger.error('Error creating habit (queued for sync).', e);
      // Queue the insert and rebuild a Habit from the payload so the UI can
      // proceed. Optimistically append to the local habits cache.
      await WriteQueue.enqueue(
        table: 'habits',
        type: WriteOpType.insert,
        payload: payload,
      );
      await _optimisticallyAppendHabit(payload);

      if (syncToCalendar && reminderTime != null) {
        final now = DateTime.now();
        final dateStr = DateFormat('yyyy-MM-dd').format(now);
        await WriteQueue.enqueue(
          table: 'calendar_events',
          type: WriteOpType.insert,
          payload: {
            'id': const Uuid().v4(),
            'created_by': _currentUserId,
            'title': 'Habit: $title',
            'description': quote,
            'event_date': dateStr,
            'event_time': '$reminderTime:00',
            'source_type': 'habit',
            'source_id': clientId,
            'recurrence_rule': frequencyType ?? 'daily',
          },
        );
      }

      try {
        final h = Habit.fromJson(payload);
        debugPrint('[HABIT⚑repo] offline: built Habit ${h.id} from payload ✓');
        return h;
      } catch (err) {
        debugPrint(
          '[HABIT⚑repo] ⚠️ offline: Habit.fromJson(payload) FAILED → '
          'returning NULL. error=$err',
        );
        return null;
      }
    }
  }

  Future<void> _optimisticallyAppendHabit(Map<String, dynamic> habitRow) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey('habits_v1'));
      final list = <Map<String, dynamic>>[];
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          list.addAll(
            decoded.whereType<Map>().map((m) => m.cast<String, dynamic>()),
          );
        }
      }
      list.add(Map<String, dynamic>.from(habitRow));
      await prefs.setString(_cacheKey('habits_v1'), jsonEncode(list));
    } catch (_) {
      // Best effort only.
    }
  }

  Future<void> archiveHabit(String habitId) async {
    const payload = {'archived': true};
    final match = {'id': habitId, 'created_by': _currentUserId};
    try {
      await _client
          .from('habits')
          .update(payload)
          .eq('id', habitId)
          .eq('created_by', _currentUserId);
    } catch (_) {
      await WriteQueue.enqueue(
        table: 'habits',
        type: WriteOpType.update,
        payload: payload,
        match: match,
      );
    }
  }

  Future<void> _removeHabitFromCache(String habitId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey('habits_v1'));
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final list = decoded
          .whereType<Map>()
          .map((m) => m.cast<String, dynamic>())
          .where((m) => m['id'] != habitId)
          .toList();
      await prefs.setString(_cacheKey('habits_v1'), jsonEncode(list));
    } catch (_) {
      // Best effort only.
    }
  }

  /// Permanently deletes a habit. ON DELETE CASCADE removes its completions and
  /// logs at the DB level, so nothing is left behind (no soft-archive rows).
  Future<void> deleteHabit(String habitId) async {
    final match = {'id': habitId, 'created_by': _currentUserId};
    try {
      await _client
          .from('habits')
          .delete()
          .eq('id', habitId)
          .eq('created_by', _currentUserId);
    } catch (_) {
      await WriteQueue.enqueue(
        table: 'habits',
        type: WriteOpType.delete,
        payload: const {},
        match: match,
      );
    }
    await _removeHabitFromCache(habitId);
  }

  Future<List<HabitCompletion>> getCompletionsForHabit(String habitId) async {
    try {
      final response = await _client
          .from('habit_completions')
          .select()
          .eq('habit_id', habitId)
          .eq('created_by', _currentUserId)
          .order('date', ascending: false);

      return (response as List)
          .map((data) => HabitCompletion.fromJson(data))
          .toList();
    } catch (e) {
      AppLogger.error('Error getting completions.', e);
      return [];
    }
  }

  Future<List<HabitCompletion>> getCompletionHistory(String habitId) async {
    return getCompletionsForHabit(habitId);
  }

  Future<List<HabitCompletion>> getTodaysCompletions() async {
    final now = DateTime.now();
    return getCompletionsForDate(now);
  }

  Future<List<HabitCompletion>> getCompletionsForDate(DateTime date) async {
    final dateStr = DateFormat('yyyy-MM-dd').format(date);
    final dayKey = _ownKey('completions_${dateStr}_v1');

    try {
      final response = await _client
          .from('habit_completions')
          .select()
          .eq('created_by', _currentUserId)
          .eq('date', dateStr);

      try {
        final prefs = await SharedPreferences.getInstance();
        if (dayKey != null) await prefs.setString(dayKey, jsonEncode(response));
      } catch (_) {
        // Best effort only.
      }

      return (response as List)
          .map((data) => HabitCompletion.fromJson(data))
          .toList();
    } catch (e) {
      AppLogger.error('Error getting completions for date.', e);
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(_cacheKey('completions_${dateStr}_v1'));
        if (raw == null || raw.isEmpty) return [];
        final decoded = jsonDecode(raw);
        if (decoded is! List) return [];
        return decoded
            .whereType<Map>()
            .map(
              (row) => HabitCompletion.fromJson(Map<String, dynamic>.from(row)),
            )
            .toList();
      } catch (_) {
        return [];
      }
    }
  }

  Future<List<HabitCompletion>> getCompletionsForDateRange(
    DateTime start,
    DateTime end,
  ) async {
    final startStr = DateFormat('yyyy-MM-dd').format(start);
    final endStr = DateFormat('yyyy-MM-dd').format(end);
    final cacheId = 'range_${startStr}_$endStr';
    final rangeKey = _ownKey('completions_${cacheId}_v1');

    try {
      final response = await _client
          .from('habit_completions')
          .select()
          .eq('created_by', _currentUserId)
          .gte('date', startStr)
          .lte('date', endStr);

      try {
        final prefs = await SharedPreferences.getInstance();
        if (rangeKey != null) {
          await prefs.setString(rangeKey, jsonEncode(response));
        }
      } catch (_) {
        // Best effort only.
      }

      return (response as List)
          .map((data) => HabitCompletion.fromJson(data))
          .toList();
    } catch (e) {
      AppLogger.error('Error getting completions range.', e);
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(_cacheKey('completions_${cacheId}_v1'));
        if (raw == null || raw.isEmpty) return [];
        final decoded = jsonDecode(raw);
        if (decoded is! List) return [];
        return decoded
            .whereType<Map>()
            .map(
              (row) => HabitCompletion.fromJson(Map<String, dynamic>.from(row)),
            )
            .toList();
      } catch (_) {
        return [];
      }
    }
  }

  /// Flips the habit's completion on [date], or sets it to [to] when given.
  ///
  /// [to] is what the user saw the habit become when they touched it: the page
  /// can be showing this device's copy, older than the server, and flipping the
  /// server's value would then undo a habit done on another device instead of
  /// ticking it.
  Future<void> toggleCompletion(
    String habitId,
    DateTime date, {
    double? amount,
    bool? to,
  }) async {
    final dateStr = DateFormat('yyyy-MM-dd').format(date);

    try {
      // Check if exists
      final existing = await _client
          .from('habit_completions')
          .select()
          .eq('habit_id', habitId)
          .eq('created_by', _currentUserId)
          .eq('date', dateStr)
          .maybeSingle();

      if (existing != null) {
        // Toggle
        final current = existing['completed'] as bool;
        await _client
            .from('habit_completions')
            .update({
              'completed': to ?? !current,
              'state': amount
                  ?.toString(), // Use state to store the amount if needed
            })
            .eq('id', existing['id'])
            .eq('created_by', _currentUserId);
      } else {
        // Insert
        await _client.from('habit_completions').insert({
          'habit_id': habitId,
          'created_by': _currentUserId,
          'date': dateStr,
          'completed': to ?? true,
          'state': amount?.toString(),
          'checked_in_date': DateTime.now().toIso8601String(),
        });
      }
    } catch (_) {
      // Offline fallback — derive next state from local cache and enqueue an
      // upsert. Optimistically rewrite the cache so the UI reflects the toggle.
      await _offlineToggleCompletion(
        habitId: habitId,
        dateStr: dateStr,
        amount: amount,
        to: to,
      );
    }
  }

  Future<void> _offlineToggleCompletion({
    required String habitId,
    required String dateStr,
    double? amount,
    bool? to,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final cacheKey = _cacheKey('completions_${dateStr}_v1');
    final raw = prefs.getString(cacheKey);
    List<Map<String, dynamic>> cached = const [];
    if (raw != null && raw.isNotEmpty) {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        cached = decoded
            .whereType<Map>()
            .map((m) => m.cast<String, dynamic>())
            .toList(growable: true);
      } else {
        cached = <Map<String, dynamic>>[];
      }
    } else {
      cached = <Map<String, dynamic>>[];
    }

    final idx = cached.indexWhere((row) => row['habit_id'] == habitId);
    final nextCompleted =
        to ??
        (idx == -1 ? true : !(cached[idx]['completed'] as bool? ?? false));

    final nowIso = DateTime.now().toIso8601String();
    final id = idx == -1
        ? const Uuid().v4()
        : (cached[idx]['id'] as String? ?? const Uuid().v4());

    final upsertRow = <String, dynamic>{
      'id': id,
      'habit_id': habitId,
      'created_by': _currentUserId,
      'date': dateStr,
      'completed': nextCompleted,
      'state': amount?.toString(),
      'checked_in_date': nextCompleted ? nowIso : null,
    };

    if (idx == -1) {
      cached.add(upsertRow);
    } else {
      cached[idx] = {...cached[idx], ...upsertRow};
    }
    try {
      await prefs.setString(cacheKey, jsonEncode(cached));
    } catch (_) {
      // Best effort.
    }

    await WriteQueue.enqueue(
      table: 'habit_completions',
      type: WriteOpType.upsert,
      payload: upsertRow,
      onConflict: 'habit_id,created_by,date',
    );
  }

  Future<void> setCompletionForDate({
    required String habitId,
    required DateTime date,
    required bool completed,
    String? state,
  }) async {
    final dateStr = DateFormat('yyyy-MM-dd').format(date);
    try {
      final existing = await _client
          .from('habit_completions')
          .select()
          .eq('habit_id', habitId)
          .eq('created_by', _currentUserId)
          .eq('date', dateStr)
          .maybeSingle();

      if (existing == null) {
        await _client.from('habit_completions').insert({
          'habit_id': habitId,
          'created_by': _currentUserId,
          'date': dateStr,
          'completed': completed,
          'state': state,
          'checked_in_date': completed
              ? DateTime.now().toIso8601String()
              : null,
        });
        return;
      }

      await _client
          .from('habit_completions')
          .update({
            'completed': completed,
            'state': state,
            'checked_in_date': completed
                ? DateTime.now().toIso8601String()
                : null,
          })
          .eq('id', existing['id'])
          .eq('created_by', _currentUserId);
    } catch (_) {
      await _offlineSetCompletion(
        habitId: habitId,
        dateStr: dateStr,
        completed: completed,
        state: state,
      );
    }
  }

  Future<void> _offlineSetCompletion({
    required String habitId,
    required String dateStr,
    required bool completed,
    String? state,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final cacheKey = _cacheKey('completions_${dateStr}_v1');
    final raw = prefs.getString(cacheKey);
    List<Map<String, dynamic>> cached = <Map<String, dynamic>>[];
    if (raw != null && raw.isNotEmpty) {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        cached = decoded
            .whereType<Map>()
            .map((m) => m.cast<String, dynamic>())
            .toList(growable: true);
      }
    }

    final idx = cached.indexWhere((row) => row['habit_id'] == habitId);
    final id = idx == -1
        ? const Uuid().v4()
        : (cached[idx]['id'] as String? ?? const Uuid().v4());

    final nowIso = DateTime.now().toIso8601String();
    final upsertRow = <String, dynamic>{
      'id': id,
      'habit_id': habitId,
      'created_by': _currentUserId,
      'date': dateStr,
      'completed': completed,
      'state': state,
      'checked_in_date': completed ? nowIso : null,
    };

    if (idx == -1) {
      cached.add(upsertRow);
    } else {
      cached[idx] = {...cached[idx], ...upsertRow};
    }
    try {
      await prefs.setString(cacheKey, jsonEncode(cached));
    } catch (_) {}

    await WriteQueue.enqueue(
      table: 'habit_completions',
      type: WriteOpType.upsert,
      payload: upsertRow,
      onConflict: 'habit_id,created_by,date',
    );
  }

  // --- Habit Logs (Diary) ---

  Future<List<HabitLog>> getHabitLogs(String habitId) async {
    try {
      final response = await _client
          .from('habit_logs')
          .select()
          .eq('habit_id', habitId)
          .eq('created_by', _currentUserId)
          .order('date', ascending: false);

      return (response as List).map((data) => HabitLog.fromJson(data)).toList();
    } catch (e) {
      AppLogger.error('Error getting habit logs.', e);
      return [];
    }
  }

  Future<void> createHabitLog(String habitId, String content) async {
    final now = DateTime.now();
    final dateStr = DateFormat('yyyy-MM-dd').format(now);
    final payload = {
      'habit_id': habitId,
      'created_by': _currentUserId,
      'content': content,
      'date': dateStr,
    };
    try {
      await _client.from('habit_logs').insert(payload);
    } catch (_) {
      await WriteQueue.enqueue(
        table: 'habit_logs',
        type: WriteOpType.insert,
        payload: payload,
      );
    }
  }
}
