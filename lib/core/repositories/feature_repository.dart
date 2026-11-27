import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../access/plan_limit.dart';
import '../app_events.dart';

import '../models/habit_models.dart';
import '../models/settings_models.dart';
import '../models/task_models.dart';
import '../models/user_models.dart';
import '../services/family_controls_local_store.dart';
import '../services/offline_cache.dart';
import '../services/supabase_service.dart';
import '../services/write_queue.dart';
import '../config/apple_review_compliance.dart';
import 'win_streak_repository.dart';

class FeatureRepository {
  static const String adultContentShieldMarker = '__ADULT_CONTENT__';
  final SupabaseService _supabaseService;
  final FamilyControlsLocalStore _familyControlsLocalStore;
  late final WinStreakRepository _winStreakRepository = WinStreakRepository(
    supabaseService: _supabaseService,
  );

  FeatureRepository({
    SupabaseService? supabaseService,
    FamilyControlsLocalStore? familyControlsLocalStore,
  }) : _supabaseService = supabaseService ?? SupabaseService(),
       _familyControlsLocalStore =
           familyControlsLocalStore ?? FamilyControlsLocalStore();

  SupabaseClient get _client => _supabaseService.client;
  String get _currentUserId => _client.auth.currentUser!.id;
  bool get _useLocalFamilyControlsStorage =>
      AppleReviewCompliance.exposesLocalOnlyFamilyControls;

  // ── The device's copy (L39) ───────────────────────────────────────────────
  //
  // Each read below keeps its answer on the device; these peeks give it back
  // synchronously, for a page's first frame. Null: the device holds none.

  /// The lists a new account starts with, empty (see [OfflineCache]).
  static const List<String> deviceCopyKeys = [
    'notes_v1',
    'objectives_v1',
    'event_types_v1',
    'weekly_contract_v1',
    'weekly_habit_scores_v1',
  ];

  List<Note>? peekNotes() =>
      OfflineCache.peekTypedList('notes_v1', Note.fromJson);

  List<Objective>? peekObjectives() =>
      OfflineCache.peekTypedList('objectives_v1', Objective.fromJson);

  List<EventType>? peekEventTypes() =>
      OfflineCache.peekTypedList('event_types_v1', EventType.fromJson);

  AppSettings? peekAppSettings() {
    final rows = OfflineCache.peekList('app_settings_v1');
    if (rows == null || rows.isEmpty) return null;
    try {
      return AppSettings.fromJson(rows.first);
    } catch (_) {
      return null;
    }
  }

  /// The contract in force the device holds: a record whose contract is null
  /// when it holds none in force. Null when it holds nothing.
  ({WeeklyContract? contract})? peekCurrentWeeklyContract() {
    final rows = OfflineCache.peekList('weekly_contract_v1');
    if (rows == null) return null;
    return (contract: _contractInForce(rows));
  }

  WeeklyContract? _contractInForce(List<Map<String, dynamic>> rows) {
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    for (final row in rows) {
      final end = row['week_end_date'] as String?;
      if (end != null && end.compareTo(today) >= 0) {
        try {
          return WeeklyContract.fromJson(row);
        } catch (_) {
          return null;
        }
      }
    }
    return null;
  }

  /// What is blocked, as the device holds it: on iPhone the device is its only
  /// copy, elsewhere the last answer of the server.
  List<BlockedApp>? peekBlockedApps() => _useLocalFamilyControlsStorage
      ? _familyControlsLocalStore.peekBlockedApps()
      : OfflineCache.peekTypedList('blocked_apps_v1', BlockedApp.fromJson);

  List<BlockedWebsite>? peekBlockedWebsites() => _useLocalFamilyControlsStorage
      ? _familyControlsLocalStore.peekBlockedWebsites()
      : OfflineCache.peekTypedList(
          'blocked_websites_v1',
          BlockedWebsite.fromJson,
        );

  List<RestPeriod>? peekRestPeriods() => _useLocalFamilyControlsStorage
      ? _familyControlsLocalStore.peekRestPeriods()
      : OfflineCache.peekTypedList('rest_periods_v1', RestPeriod.fromJson);

  List<WeeklyHabitScore>? peekWeeklyHabitScores({int limit = 12}) {
    final scores = OfflineCache.peekTypedList(
      'weekly_habit_scores_v1',
      WeeklyHabitScore.fromJson,
    );
    return scores?.take(limit).toList(growable: false);
  }

  String? normalizeDomainInput(
    String? domain, {
    Set<String> allowedSpecialValues = const {},
  }) {
    final value = domain?.trim().toLowerCase();
    if (value == null || value.isEmpty) return null;
    if (allowedSpecialValues.contains(value)) return value;
    return value
        .replaceFirst(RegExp(r'^https?://'), '')
        .replaceFirst(RegExp(r'^www\\.'), '')
        .split('/')
        .first;
  }

  Future<AppSettings?> getAppSettings() async {
    final owner = OfflineCache.owner;
    // The auth session can still be restoring when Home first reads settings.
    // Reading with a null user used to throw (currentUser!) and fall through to
    // an empty cache, which the home menu interpreted as "no config" and reset
    // to the 4-app default. Fall back to the last known cache instead, and
    // never write the cache from this unknown state.
    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      final cached = await OfflineCache.readList('app_settings_v1');
      if (cached == null || cached.isEmpty) return null;
      return AppSettings.fromJson(cached.first);
    }
    try {
      final response = await _client
          .from('app_settings')
          .select()
          .eq('created_by', userId)
          .maybeSingle();
      if (response == null) {
        // Genuinely no row yet for this user. Do NOT overwrite a
        // possibly-valid cache with an empty list: a later transient failure
        // would then read back "empty" and clobber the menu to the default.
        return null;
      }
      await OfflineCache.writeList('app_settings_v1', [
        response.cast<String, dynamic>(),
      ], owner: owner);
      return AppSettings.fromJson(response);
    } catch (_) {
      final cached = await OfflineCache.readList('app_settings_v1');
      if (cached == null || cached.isEmpty) return null;
      return AppSettings.fromJson(cached.first);
    }
  }

  /// Writes this account's active apps, whether or not it already has a row.
  ///
  /// One statement, not a read followed by an insert: the row is written from
  /// two places — the walk out of setup and the home menu repairing the mirror
  /// — and both used to read first and insert when the read came back empty.
  /// Whichever lost that race hit the unique constraint on `created_by` and
  /// threw, into a caller that said nothing. `saveActiveAppsFast` already
  /// writes it this way; this is the same statement.
  Future<void> saveActiveApps(List<String> apps) async {
    await _client.from('app_settings').upsert({
      'created_by': _currentUserId,
      'active_apps': apps,
    }, onConflict: 'created_by');
  }

  Future<String> saveActiveAppsFast(
    List<String> apps, {
    String? settingsId,
  }) async {
    if (settingsId != null && settingsId.isNotEmpty) {
      await _client
          .from('app_settings')
          .update({'active_apps': apps})
          .eq('id', settingsId)
          .eq('created_by', _currentUserId);
      return settingsId;
    }

    final created = await _client
        .from('app_settings')
        .upsert({
          'created_by': _currentUserId,
          'active_apps': apps,
        }, onConflict: 'created_by')
        .select('id')
        .single();
    return created['id'] as String;
  }

  Future<List<Note>> getNotes() async {
    final owner = OfflineCache.owner;
    try {
      final response = await _client
          .from('notes')
          .select()
          .eq('created_by', _currentUserId)
          .order('updated_date', ascending: false);
      final raw = (response as List)
          .whereType<Map>()
          .map((m) => m.cast<String, dynamic>())
          .toList(growable: false);
      await OfflineCache.writeList('notes_v1', raw, owner: owner);
      return raw.map(Note.fromJson).toList(growable: false);
    } catch (_) {
      final cached = await OfflineCache.readList('notes_v1');
      if (cached == null) return const [];
      return cached.map(Note.fromJson).toList(growable: false);
    }
  }

  Future<int> countNotes() async {
    final response = await _client
        .from('notes')
        .select('id')
        .eq('created_by', _currentUserId);
    return (response as List).length;
  }

  Future<String> createNote(String title, String content) async {
    final owner = OfflineCache.owner;
    final clientId = const Uuid().v4();
    final payload = {
      'id': clientId,
      'created_by': _currentUserId,
      'title': title,
      'content': content,
      'updated_date': DateTime.now().toIso8601String(),
    };
    try {
      final inserted = await _client
          .from('notes')
          .insert(payload)
          .select('id')
          .single();
      final id = inserted['id'] as String;
      await _reviseNotesCopy(
        owner,
        (rows) => [
          {...payload, 'id': id},
          ...rows,
        ],
      );
      return id;
    } catch (error) {
      // The plan refused the note. It would be refused again at every replay,
      // and listing it locally would show a note that will never exist, so it
      // is neither queued nor cached: the caller turns it into the paywall.
      if (isPlanLimitRefusal(error)) rethrow;
      await WriteQueue.enqueue(
        table: 'notes',
        type: WriteOpType.insert,
        payload: payload,
      );
      // Optimistically append to cache so the notes list shows the new note.
      await _reviseNotesCopy(
        owner,
        (rows) => [Map<String, dynamic>.from(payload), ...rows],
      );
      return clientId;
    }
  }

  Future<void> updateNote(String id, String title, String content) async {
    final owner = OfflineCache.owner;
    final payload = {
      'title': title,
      'content': content,
      'updated_date': DateTime.now().toIso8601String(),
    };
    final match = {'id': id, 'created_by': _currentUserId};
    try {
      await _client
          .from('notes')
          .update(payload)
          .eq('id', id)
          .eq('created_by', _currentUserId);
    } catch (_) {
      await WriteQueue.enqueue(
        table: 'notes',
        type: WriteOpType.update,
        payload: payload,
        match: match,
      );
    }
    await _reviseNotesCopy(
      owner,
      (rows) => [
        for (final row in rows) row['id'] == id ? {...row, ...payload} : row,
      ],
    );
  }

  /// Keeps the device's copy of the notes as the server now holds them, after
  /// a write from this device (L39). The Notes screen opens on this copy: left
  /// as it was before the write, it would offer the old text for editing, and
  /// the next autosave would put it back over the new one.
  Future<void> _reviseNotesCopy(
    String? owner,
    List<Map<String, dynamic>> Function(List<Map<String, dynamic>> rows) change,
  ) async {
    final held =
        OfflineCache.peekList('notes_v1') ??
        await OfflineCache.readList('notes_v1') ??
        const <Map<String, dynamic>>[];
    await OfflineCache.writeList('notes_v1', change(held), owner: owner);
  }

  Future<void> updateBlockedWebsiteDomain(String id, String? domain) async {
    final normalized = normalizeDomainInput(
      domain,
      allowedSpecialValues: {adultContentShieldMarker},
    );
    final nextValue = (normalized != null && normalized.isNotEmpty)
        ? normalized
        : null;
    if (_useLocalFamilyControlsStorage) {
      await _familyControlsLocalStore.updateBlockedWebsiteDomain(id, nextValue);
      return;
    }
    if (nextValue == null) return;
    await _client
        .from('blocked_websites')
        .update({'url_domain': nextValue})
        .eq('id', id)
        .eq('created_by', _currentUserId);
  }

  Future<void> updateBlockedAppName(String id, String appName) async {
    final trimmed = appName.trim();
    if (trimmed.isEmpty) return;
    if (_useLocalFamilyControlsStorage) {
      await _familyControlsLocalStore.updateBlockedAppName(id, trimmed);
      return;
    }
    await _client
        .from('blocked_apps')
        .update({'app_name': trimmed})
        .eq('id', id)
        .eq('created_by', _currentUserId);
  }

  Future<void> deleteRestPeriod(String id) async {
    if (_useLocalFamilyControlsStorage) {
      await _familyControlsLocalStore.deleteRestPeriod(id);
      return;
    }
    final match = {'id': id, 'created_by': _currentUserId};
    try {
      await _client
          .from('rest_periods')
          .delete()
          .eq('id', id)
          .eq('created_by', _currentUserId);
    } catch (_) {
      await WriteQueue.enqueue(
        table: 'rest_periods',
        type: WriteOpType.delete,
        match: match,
      );
    }
  }

  Future<void> deleteNote(String id) async {
    final owner = OfflineCache.owner;
    final match = {'id': id, 'created_by': _currentUserId};
    try {
      await _client
          .from('notes')
          .delete()
          .eq('id', id)
          .eq('created_by', _currentUserId);
    } catch (_) {
      await WriteQueue.enqueue(
        table: 'notes',
        type: WriteOpType.delete,
        match: match,
      );
    }
    await _reviseNotesCopy(
      owner,
      (rows) => [
        for (final row in rows)
          if (row['id'] != id) row,
      ],
    );
  }

  Future<List<Objective>> getObjectives() async {
    final owner = OfflineCache.owner;
    try {
      final response = await _client
          .from('objectives')
          .select()
          .eq('created_by', _currentUserId)
          .eq('archived', false)
          .order('created_at', ascending: false);
      final raw = (response as List)
          .whereType<Map>()
          .map((m) => m.cast<String, dynamic>())
          .toList(growable: false);
      await OfflineCache.writeList('objectives_v1', raw, owner: owner);
      return raw.map(Objective.fromJson).toList(growable: false);
    } catch (_) {
      final cached = await OfflineCache.readList('objectives_v1');
      if (cached == null) return const [];
      return cached.map(Objective.fromJson).toList(growable: false);
    }
  }

  Future<Objective?> createObjective(String title) async {
    final owner = OfflineCache.owner;
    if (title.trim().isEmpty) return null;
    final clientId = const Uuid().v4();
    final payload = {
      'id': clientId,
      'created_by': _currentUserId,
      'title': title.trim(),
      'archived': false,
      'created_at': DateTime.now().toIso8601String(),
    };
    try {
      final response = await _client
          .from('objectives')
          .insert(payload)
          .select()
          .single();
      // Objectives have no provider in front of them, so nothing else would
      // tell the first-run guide the goal now exists — its line stayed
      // outstanding and its button kept blinking.
      reportAppDataChange();
      return Objective.fromJson(response);
    } catch (_) {
      await WriteQueue.enqueue(
        table: 'objectives',
        type: WriteOpType.insert,
        payload: payload,
      );
      final cached = await OfflineCache.readList('objectives_v1') ?? const [];
      await OfflineCache.writeList('objectives_v1', [
        Map<String, dynamic>.from(payload),
        ...cached,
      ], owner: owner);
      // Queued rather than written, but it is in the local cache and every
      // reader sees it — so it counts.
      reportAppDataChange();
      try {
        return Objective.fromJson(payload);
      } catch (_) {
        return null;
      }
    }
  }

  Future<void> archiveObjective(String objectiveId) async {
    const payload = {'archived': true};
    final match = {'id': objectiveId, 'created_by': _currentUserId};
    try {
      await _client
          .from('objectives')
          .update(payload)
          .eq('id', objectiveId)
          .eq('created_by', _currentUserId);
    } catch (_) {
      await WriteQueue.enqueue(
        table: 'objectives',
        type: WriteOpType.update,
        payload: payload,
        match: match,
      );
    }
  }

  Future<List<EventType>> getEventTypes() async {
    final owner = OfflineCache.owner;
    try {
      final response = await _client
          .from('event_types')
          .select()
          .eq('created_by', _currentUserId)
          .order('created_at', ascending: false);
      final raw = (response as List)
          .whereType<Map>()
          .map((m) => m.cast<String, dynamic>())
          .toList(growable: false);
      await OfflineCache.writeList('event_types_v1', raw, owner: owner);
      return raw.map(EventType.fromJson).toList(growable: false);
    } catch (_) {
      final cached = await OfflineCache.readList('event_types_v1');
      if (cached == null) return const [];
      return cached.map(EventType.fromJson).toList(growable: false);
    }
  }

  Future<void> createEventType(String name, String color, String icon) async {
    final owner = OfflineCache.owner;
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) return;
    final payload = {
      'id': const Uuid().v4(),
      'created_by': _currentUserId,
      'name': trimmedName,
      'color': color,
      'icon': icon,
      'created_at': DateTime.now().toIso8601String(),
    };
    try {
      await _client.from('event_types').insert(payload);
    } catch (_) {
      await WriteQueue.enqueue(
        table: 'event_types',
        type: WriteOpType.insert,
        payload: payload,
      );
      final cached = await OfflineCache.readList('event_types_v1') ?? const [];
      await OfflineCache.writeList('event_types_v1', [
        Map<String, dynamic>.from(payload),
        ...cached,
      ], owner: owner);
    }
  }

  Future<void> deleteEventType(String id) async {
    final match = {'id': id, 'created_by': _currentUserId};
    try {
      await _client
          .from('event_types')
          .delete()
          .eq('id', id)
          .eq('created_by', _currentUserId);
    } catch (_) {
      await WriteQueue.enqueue(
        table: 'event_types',
        type: WriteOpType.delete,
        match: match,
      );
    }
  }

  Future<WinStreak?> getWinStreak() async {
    return _winStreakRepository.getOrRepair();
  }

  /// The streak the device holds, for a page's first frame (L39): a record
  /// whose streak is null when the account has none. Null: the device holds
  /// nothing.
  ({WinStreak? streak})? peekWinStreak() =>
      _winStreakRepository.peekWinStreak();

  Future<List<BlockedApp>> getBlockedApps() async {
    final owner = OfflineCache.owner;
    if (_useLocalFamilyControlsStorage) {
      return _familyControlsLocalStore.getBlockedApps();
    }
    try {
      final response = await _client
          .from('blocked_apps')
          .select()
          .eq('created_by', _currentUserId)
          .order('created_at', ascending: false);
      final raw = (response as List)
          .whereType<Map>()
          .map((m) => m.cast<String, dynamic>())
          .toList(growable: false);
      await OfflineCache.writeList('blocked_apps_v1', raw, owner: owner);
      return raw.map(BlockedApp.fromJson).toList(growable: false);
    } catch (_) {
      final cached = await OfflineCache.readList('blocked_apps_v1');
      if (cached == null) return const [];
      return cached.map(BlockedApp.fromJson).toList(growable: false);
    }
  }

  Future<BlockedApp?> createBlockedAppRecord(String appName) async {
    final owner = OfflineCache.owner;
    final trimmedName = appName.trim();
    if (trimmedName.isEmpty) return null;
    if (_useLocalFamilyControlsStorage) {
      return _familyControlsLocalStore.createBlockedAppRecord(
        createdBy: _currentUserId,
        appName: trimmedName,
      );
    }
    final payload = {
      'id': const Uuid().v4(),
      'created_by': _currentUserId,
      'app_name': trimmedName,
      'time_limit_minutes': 0,
      'created_at': DateTime.now().toIso8601String(),
    };
    try {
      final response = await _client
          .from('blocked_apps')
          .insert(payload)
          .select()
          .single();
      return BlockedApp.fromJson(response);
    } catch (_) {
      await WriteQueue.enqueue(
        table: 'blocked_apps',
        type: WriteOpType.insert,
        payload: payload,
      );
      final cached = await OfflineCache.readList('blocked_apps_v1') ?? const [];
      await OfflineCache.writeList('blocked_apps_v1', [
        Map<String, dynamic>.from(payload),
        ...cached,
      ], owner: owner);
      try {
        return BlockedApp.fromJson(payload);
      } catch (_) {
        return null;
      }
    }
  }

  Future<void> createBlockedApp(String appName) async {
    await createBlockedAppRecord(appName);
  }

  Future<void> deleteBlockedApp(String id) async {
    if (_useLocalFamilyControlsStorage) {
      await _familyControlsLocalStore.deleteBlockedApp(id);
      return;
    }
    final match = {'id': id, 'created_by': _currentUserId};
    try {
      await _client
          .from('blocked_apps')
          .delete()
          .eq('id', id)
          .eq('created_by', _currentUserId);
    } catch (_) {
      await WriteQueue.enqueue(
        table: 'blocked_apps',
        type: WriteOpType.delete,
        match: match,
      );
    }
  }

  Future<void> setAdultContentShieldEnabled(bool enabled) async {
    if (_useLocalFamilyControlsStorage) {
      await _familyControlsLocalStore.setAdultContentShieldEnabled(
        enabled: enabled,
        createdBy: _currentUserId,
        marker: adultContentShieldMarker,
      );
      return;
    }
    if (enabled) {
      final existing = await _client
          .from('blocked_websites')
          .select('id')
          .eq('created_by', _currentUserId)
          .eq('url_domain', adultContentShieldMarker)
          .maybeSingle();
      if (existing == null) {
        await _client.from('blocked_websites').insert({
          'created_by': _currentUserId,
          'url_domain': adultContentShieldMarker,
          'time_limit_minutes': 0,
        });
      }
    } else {
      await _client
          .from('blocked_websites')
          .delete()
          .eq('created_by', _currentUserId)
          .eq('url_domain', adultContentShieldMarker);
    }

    // Keep the native focus blocker in sync so this toggle has direct effect.
    try {
      await _client
          .from('block_lists')
          .update({'adult_blocking': enabled})
          .eq('created_by', _currentUserId);
    } catch (_) {
      // Ignore if block_lists is not available in this environment.
    }
  }

  Future<void> addBlockedAppTime(String id, int minutes) async {
    if (_useLocalFamilyControlsStorage) {
      await _familyControlsLocalStore.addBlockedAppTime(id, minutes);
      return;
    }
    final row = await _client
        .from('blocked_apps')
        .select('time_limit_minutes')
        .eq('id', id)
        .eq('created_by', _currentUserId)
        .maybeSingle();
    if (row == null) return;
    final current = (row['time_limit_minutes'] as num?)?.toInt() ?? 0;
    await _client
        .from('blocked_apps')
        .update({'time_limit_minutes': current + minutes})
        .eq('id', id)
        .eq('created_by', _currentUserId);
  }

  Future<void> setBlockedWebsiteTime(String id, int minutes) async {
    final safe = minutes < 0 ? 0 : minutes;
    if (_useLocalFamilyControlsStorage) {
      await _familyControlsLocalStore.setBlockedWebsiteTime(id, safe);
      return;
    }
    await _client
        .from('blocked_websites')
        .update({'time_limit_minutes': safe})
        .eq('id', id)
        .eq('created_by', _currentUserId);
  }

  Future<void> setBlockedAppTime(String id, int minutes) async {
    final safe = minutes < 0 ? 0 : minutes;
    if (_useLocalFamilyControlsStorage) {
      await _familyControlsLocalStore.setBlockedAppTime(id, safe);
      return;
    }
    await _client
        .from('blocked_apps')
        .update({'time_limit_minutes': safe})
        .eq('id', id)
        .eq('created_by', _currentUserId);
  }

  Future<List<BlockedWebsite>> getBlockedWebsites() async {
    final owner = OfflineCache.owner;
    if (_useLocalFamilyControlsStorage) {
      return _familyControlsLocalStore.getBlockedWebsites();
    }
    try {
      final response = await _client
          .from('blocked_websites')
          .select()
          .eq('created_by', _currentUserId)
          .order('created_at', ascending: false);
      final raw = (response as List)
          .whereType<Map>()
          .map((m) => m.cast<String, dynamic>())
          .toList(growable: false);
      await OfflineCache.writeList('blocked_websites_v1', raw, owner: owner);
      return raw.map(BlockedWebsite.fromJson).toList(growable: false);
    } catch (_) {
      final cached = await OfflineCache.readList('blocked_websites_v1');
      if (cached == null) return const [];
      return cached.map(BlockedWebsite.fromJson).toList(growable: false);
    }
  }

  Future<BlockedWebsite?> createBlockedWebsiteRecord(String urlDomain) async {
    final owner = OfflineCache.owner;
    final trimmedDomain = urlDomain.trim();
    if (trimmedDomain.isEmpty) return null;
    // Mirror createBlockedAppRecord: when the local Family Controls store is
    // active, persist there instead of forcing a Supabase insert that would
    // silently fail (RLS, missing auth, offline…) and swallow the new site.
    if (_useLocalFamilyControlsStorage) {
      return _familyControlsLocalStore.createBlockedWebsiteRecord(
        createdBy: _currentUserId,
        urlDomain: trimmedDomain,
      );
    }
    final payload = {
      'id': const Uuid().v4(),
      'created_by': _currentUserId,
      'url_domain': trimmedDomain,
      'time_limit_minutes': 0,
      'created_at': DateTime.now().toIso8601String(),
    };
    try {
      final response = await _client
          .from('blocked_websites')
          .insert(payload)
          .select()
          .single();
      return BlockedWebsite.fromJson(response);
    } catch (_) {
      await WriteQueue.enqueue(
        table: 'blocked_websites',
        type: WriteOpType.insert,
        payload: payload,
      );
      final cached =
          await OfflineCache.readList('blocked_websites_v1') ?? const [];
      await OfflineCache.writeList('blocked_websites_v1', [
        Map<String, dynamic>.from(payload),
        ...cached,
      ], owner: owner);
      try {
        return BlockedWebsite.fromJson(payload);
      } catch (_) {
        return null;
      }
    }
  }

  Future<void> createBlockedWebsite(String urlDomain) async {
    await createBlockedWebsiteRecord(urlDomain);
  }

  Future<void> deleteBlockedWebsite(String id) async {
    if (_useLocalFamilyControlsStorage) {
      await _familyControlsLocalStore.deleteBlockedWebsite(id);
      return;
    }
    final match = {'id': id, 'created_by': _currentUserId};
    try {
      await _client
          .from('blocked_websites')
          .delete()
          .eq('id', id)
          .eq('created_by', _currentUserId);
    } catch (_) {
      await WriteQueue.enqueue(
        table: 'blocked_websites',
        type: WriteOpType.delete,
        match: match,
      );
    }
  }

  Future<void> addBlockedWebsiteTime(String id, int minutes) async {
    if (_useLocalFamilyControlsStorage) {
      await _familyControlsLocalStore.addBlockedWebsiteTime(id, minutes);
      return;
    }
    final row = await _client
        .from('blocked_websites')
        .select('time_limit_minutes')
        .eq('id', id)
        .eq('created_by', _currentUserId)
        .maybeSingle();
    if (row == null) return;
    final current = (row['time_limit_minutes'] as num?)?.toInt() ?? 0;
    await _client
        .from('blocked_websites')
        .update({'time_limit_minutes': current + minutes})
        .eq('id', id)
        .eq('created_by', _currentUserId);
  }

  Future<List<RestPeriod>> getRestPeriods() async {
    final owner = OfflineCache.owner;
    if (_useLocalFamilyControlsStorage) {
      return _familyControlsLocalStore.getRestPeriods();
    }
    try {
      final response = await _client
          .from('rest_periods')
          .select()
          .eq('created_by', _currentUserId)
          .order('created_at', ascending: false);
      final raw = (response as List)
          .whereType<Map>()
          .map((m) => m.cast<String, dynamic>())
          .toList(growable: false);
      await OfflineCache.writeList('rest_periods_v1', raw, owner: owner);
      return raw.map(RestPeriod.fromJson).toList(growable: false);
    } catch (_) {
      final cached = await OfflineCache.readList('rest_periods_v1');
      if (cached == null) return const [];
      return cached.map(RestPeriod.fromJson).toList(growable: false);
    }
  }

  Future<void> createRestPeriod({
    required DateTime startTime,
    required DateTime endTime,
    bool active = true,
    String reason = 'flemme',
  }) async {
    final owner = OfflineCache.owner;
    final cleanedReason = reason.trim();
    final effectiveReason = cleanedReason.isEmpty ? 'flemme' : cleanedReason;
    if (_useLocalFamilyControlsStorage) {
      await _familyControlsLocalStore.createRestPeriod(
        createdBy: _currentUserId,
        startTime: startTime,
        endTime: endTime,
        active: active,
        reason: effectiveReason,
      );
      return;
    }
    final payload = {
      'id': const Uuid().v4(),
      'created_by': _currentUserId,
      'start_time': startTime.toIso8601String(),
      'end_time': endTime.toIso8601String(),
      'active': active,
      'reason': effectiveReason,
      'created_at': DateTime.now().toIso8601String(),
    };
    try {
      await _client.from('rest_periods').insert(payload);
    } catch (_) {
      await WriteQueue.enqueue(
        table: 'rest_periods',
        type: WriteOpType.insert,
        payload: payload,
      );
      final cached = await OfflineCache.readList('rest_periods_v1') ?? const [];
      await OfflineCache.writeList('rest_periods_v1', [
        Map<String, dynamic>.from(payload),
        ...cached,
      ], owner: owner);
    }
  }

  Future<void> updateRestPeriodActive(String id, bool active) async {
    if (_useLocalFamilyControlsStorage) {
      await _familyControlsLocalStore.updateRestPeriodActive(id, active);
      return;
    }
    final payload = {'active': active};
    final match = {'id': id, 'created_by': _currentUserId};
    try {
      await _client
          .from('rest_periods')
          .update(payload)
          .eq('id', id)
          .eq('created_by', _currentUserId);
    } catch (_) {
      await WriteQueue.enqueue(
        table: 'rest_periods',
        type: WriteOpType.update,
        payload: payload,
        match: match,
      );
    }
  }

  Future<void> updateRestPeriod({
    required String id,
    DateTime? startTime,
    DateTime? endTime,
    bool? active,
  }) async {
    if (_useLocalFamilyControlsStorage) {
      await _familyControlsLocalStore.updateRestPeriod(
        id: id,
        startTime: startTime,
        endTime: endTime,
        active: active,
      );
      return;
    }
    final payload = <String, dynamic>{};
    if (startTime != null) payload['start_time'] = startTime.toIso8601String();
    if (endTime != null) payload['end_time'] = endTime.toIso8601String();
    if (active != null) payload['active'] = active;
    if (payload.isEmpty) return;

    final match = {'id': id, 'created_by': _currentUserId};
    try {
      await _client
          .from('rest_periods')
          .update(payload)
          .eq('id', id)
          .eq('created_by', _currentUserId);
    } catch (_) {
      await WriteQueue.enqueue(
        table: 'rest_periods',
        type: WriteOpType.update,
        payload: payload,
        match: match,
      );
    }
  }

  /// Rolling 7-day contract model: the active contract is the most recent
  /// committed one whose 7-day window (week_start_date .. week_end_date) has
  /// not yet elapsed. Once it ends there is no active contract and the UI
  /// shows the form to start a new one — guaranteeing every contract lasts a
  /// full 7 days from the moment it is committed (not the calendar week).
  Future<WeeklyContract?> getCurrentWeeklyContract() async {
    final owner = OfflineCache.owner;
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());

    final rows = await _client
        .from('weekly_contracts')
        .select()
        .eq('created_by', _currentUserId)
        .eq('committed', true)
        .gte('week_end_date', today)
        .order('week_start_date', ascending: false)
        .limit(1);

    final list = (rows as List)
        .whereType<Map>()
        .map((m) => m.cast<String, dynamic>())
        .toList(growable: false);
    await OfflineCache.writeList('weekly_contract_v1', list, owner: owner);
    if (list.isEmpty) return null;
    return WeeklyContract.fromJson(list.first);
  }

  /// Commits a fresh 7-day contract starting today. Drafts are kept locally in
  /// the UI, so only an actual commitment is persisted. The 7-day lock is
  /// enforced by the UI (the commit action is disabled while a contract is
  /// still active); the upsert is idempotent for a same-day re-commit.
  Future<void> upsertCurrentWeeklyContract({
    required String reward,
    required String sanction,
    required int threshold,
    required bool committed,
  }) async {
    if (!committed) return;

    final now = DateTime.now();
    final start = DateFormat('yyyy-MM-dd').format(now);
    final end = DateFormat(
      'yyyy-MM-dd',
    ).format(now.add(const Duration(days: 6)));

    await _client.from('weekly_contracts').upsert({
      'created_by': _currentUserId,
      'week_start_date': start,
      'week_end_date': end,
      'reward_text': reward,
      'sanction_text': sanction,
      'success_threshold_percentage': threshold,
      'committed': true,
    }, onConflict: 'created_by,week_start_date,week_end_date');
  }

  Future<List<WeeklyHabitScore>> getWeeklyHabitScores({int limit = 12}) async {
    final owner = OfflineCache.owner;
    final response = await _client
        .from('weekly_habit_scores')
        .select()
        .eq('created_by', _currentUserId)
        .order('week_start_date', ascending: false)
        .limit(limit);
    final raw = (response as List)
        .whereType<Map>()
        .map((m) => m.cast<String, dynamic>())
        .toList(growable: false);
    // The longest read keeps its rows: a read of the last week only must not
    // shorten the history the device holds.
    final held = OfflineCache.peekList('weekly_habit_scores_v1');
    if (held == null || raw.length >= held.length) {
      await OfflineCache.writeList('weekly_habit_scores_v1', raw, owner: owner);
    } else {
      await OfflineCache.writeList('weekly_habit_scores_v1', [
        ...raw,
        ...held.skip(raw.length),
      ], owner: owner);
    }
    return raw.map(WeeklyHabitScore.fromJson).toList();
  }

  Future<List<Map<String, dynamic>>> getScreenTimeLogs({int days = 14}) async {
    final owner = OfflineCache.owner;
    if (_useLocalFamilyControlsStorage) return const [];
    try {
      final since = DateTime.now().subtract(Duration(days: days));
      final response = await _client
          .from('screen_time_logs')
          .select()
          .eq('created_by', _currentUserId)
          .gte('created_at', since.toIso8601String())
          .order('created_at', ascending: false);
      final raw = (response as List)
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList(growable: false);
      await OfflineCache.writeList('screen_time_logs_v1', raw, owner: owner);
      return raw;
    } catch (_) {
      final cached = await OfflineCache.readList('screen_time_logs_v1');
      return cached ?? const [];
    }
  }
}
