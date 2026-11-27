import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../utils/app_logger.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../access/plan_limit.dart';
import '../models/task_models.dart';
import '../repositories/task_repository.dart';
import '../notifications/notification_center.dart';
import '../notifications/notification_scheduler.dart';
import '../notifications/sources/agenda_notifications.dart';
import '../notifications/sources/task_notifications.dart';

class TaskProvider extends ChangeNotifier {
  final TaskRepository _repository;

  List<ParetoTask> _tasks = [];
  List<CalendarEvent> _events = [];
  List<TaskGroup> _groups = [];
  bool _isLoading = false;
  bool _hasLoaded = false;
  bool _hasLoadedEvents = false;

  /// The account whose tasks and events were read last. The provider lives as
  /// long as the app, so after a sign-out and another sign-in the lists in
  /// memory are the previous account's: they do not count as read for the new
  /// one, whose pages show their skeleton until its own read lands.
  String? _tasksReadFor;
  String? _eventsReadFor;

  /// The account whose device copy was last taken (see [_followAccount]).
  String? _copyFor;

  /// Takes the signed-in account's device copy, the first time anything is
  /// read for that account (L39). The lists are then on screen from the first
  /// frame, and the network reads only bring them up to date. An account the
  /// device holds nothing for starts empty and unread: its pages show their
  /// bones until the first read lands, never the previous account's lists.
  void _followAccount() {
    final uid = _currentUid;
    if (uid == null || uid == _copyFor) return;
    _copyFor = uid;
    if (_tasksReadFor != uid) {
      final tasks = _repository.peekTasks();
      _tasks = tasks == null ? [] : [...tasks];
      if (tasks != null) {
        _hasLoaded = true;
        _tasksReadFor = uid;
      }
    }
    if (_eventsReadFor != uid) {
      final events = _repository.peekEvents();
      _events = events == null ? [] : [...events];
      if (events != null) {
        _hasLoadedEvents = true;
        _eventsReadFor = uid;
      }
    }
  }

  static String? get _currentUid {
    try {
      return Supabase.instance.client.auth.currentUser?.id;
    } catch (_) {
      return null;
    }
  }

  static const _uuid = Uuid();

  TaskProvider({TaskRepository? repository})
    : _repository = repository ?? TaskRepository();

  /// The notification sources this provider feeds. Registered only on the God
  /// plan (see GodSurfaces): a plan without the modules schedules none of them.
  ///
  /// The agenda source pulls from this provider on every sync, so the rolling
  /// window always reflects the current event list. The task source is apart
  /// on purpose: the agenda reacts to times the user set, this one to a task
  /// nothing has happened to.
  Map<String, NotifSource> get notificationSources => {
    AgendaNotificationSource.sourceId: AgendaNotificationSource(
      events: () => _events,
      tasks: () => _tasks,
      translator: NotificationCenter.instance.translate,
    ).call,
    TaskNotificationSource.sourceId: TaskNotificationSource(
      tasks: () => _tasks,
      translator: NotificationCenter.instance.translate,
    ).call,
  };

  List<ParetoTask> get tasks {
    _followAccount();
    return List.unmodifiable(_tasks);
  }

  List<CalendarEvent> get events {
    _followAccount();
    return List.unmodifiable(_events);
  }
  List<TaskGroup> get groups => List.unmodifiable(_groups);
  bool get isLoading => _isLoading;

  /// True once the first read of the tasks has finished, whatever came of it.
  /// Before that an empty list means "not read yet", not "no task": the page
  /// shows its skeleton, never its empty state.
  bool get hasLoaded {
    _followAccount();
    return _hasLoaded && _tasksReadFor == _currentUid;
  }

  /// True once the first read of the events has finished, whatever came of
  /// it. Before that an empty list means "not read yet", not "no event": the
  /// calendar shows bones where the events go, never an empty month.
  bool get hasLoadedEvents {
    _followAccount();
    return _hasLoadedEvents && _eventsReadFor == _currentUid;
  }

  String _pendingKey() {
    final uid = Supabase.instance.client.auth.currentUser?.id ?? 'guest';
    return 'pending::tasks::$uid::v1';
  }

  Future<List<Map<String, dynamic>>> _loadPending() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList(_pendingKey()) ?? const <String>[];
      return raw
          .map((s) => Map<String, dynamic>.from(_decodeJsonMap(s)))
          .toList(growable: true);
    } catch (_) {
      return <Map<String, dynamic>>[];
    }
  }

  Future<void> _savePending(List<Map<String, dynamic>> items) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _pendingKey(),
        items.map(_encodeJson).toList(growable: false),
      );
    } catch (_) {
      // Best effort only.
    }
  }

  Map<String, dynamic> _decodeJsonMap(String raw) {
    if (raw.isEmpty) return <String, dynamic>{};
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return <String, dynamic>{};
    return Map<String, dynamic>.from(decoded);
  }

  String _encodeJson(Map<String, dynamic> value) => jsonEncode(value);

  Future<void> _flushPendingIfAny() async {
    final pending = await _loadPending();
    if (pending.isEmpty) return;

    final remaining = <Map<String, dynamic>>[];
    for (final item in pending) {
      try {
        await _repository.addTask(
          (item['title'] as String?) ?? '',
          importance: item['importance'] as String?,
          duration: item['duration'] as String?,
          groupId: item['groupId'] as String?,
          deadline: item['deadline'] != null
              ? DateTime.tryParse(item['deadline'] as String)
              : null,
          description: item['description'] as String?,
          syncToCalendar: (item['syncToCalendar'] as bool?) ?? false,
        );
      } catch (_) {
        remaining.add(item);
      }
    }
    await _savePending(remaining);
  }

  /// The whole set, completed tasks included: it is what the device keeps, and
  /// a read of half of it would take the other half off the screens.
  Future<void> loadTasks() => loadTasksWithCompleted();

  Future<void> loadTasksWithCompleted({bool includeCompleted = true}) async {
    final uid = _currentUid;
    _followAccount();
    _isLoading = true;
    notifyListeners();
    try {
      _tasks = [
        ...await _repository.getTasks(includeCompleted: includeCompleted),
      ];
      await _flushPendingIfAny();
    } catch (e) {
      AppLogger.error('loading tasks', e);
    } finally {
      _isLoading = false;
      _hasLoaded = true;
      _tasksReadFor = uid;
      notifyListeners();
    }
  }

  Future<void> loadGroups() async {
    try {
      _groups = await _repository.getTaskGroups();
      notifyListeners();
    } catch (e) {
      AppLogger.error('loading task groups', e);
    }
  }

  Future<PlanWriteResult> addTask(
    String title, {
    String? importance,
    String? duration,
    String? groupId,
    DateTime? deadline,
    String? description,
    bool syncToCalendar = false,
  }) async {
    try {
      await _repository.addTask(
        title,
        importance: importance,
        duration: duration,
        groupId: groupId,
        deadline: deadline,
        description: description,
        syncToCalendar: syncToCalendar,
      );
      await loadTasksWithCompleted(includeCompleted: true);
      await loadEvents();
      return PlanWriteResult.saved;
    } catch (e) {
      // The server refused because of the plan. Replaying would be refused
      // again forever, and showing the task would show something that will
      // never exist: neither queue it nor surface it.
      if (isPlanLimitRefusal(e)) return PlanWriteResult.refusedByPlan;

      AppLogger.error('adding task', e);
      // Offline-first fallback: store a pending create and surface it locally.
      final uid = Supabase.instance.client.auth.currentUser?.id ?? 'local';
      final local = ParetoTask(
        id: 'local-task-${_uuid.v4()}',
        createdBy: uid,
        title: title,
        importanceLevel: importance,
        timeDuration: duration,
        completed: false,
        groupId: groupId,
        deadline: deadline,
        description: description,
        createdAt: DateTime.now(),
      );
      _tasks = [local, ..._tasks];
      notifyListeners();

      final pending = await _loadPending();
      pending.add({
        'title': title,
        'importance': importance,
        'duration': duration,
        'groupId': groupId,
        'deadline': deadline?.toIso8601String(),
        'description': description,
        'syncToCalendar': syncToCalendar,
      });
      await _savePending(pending);
      return PlanWriteResult.saved;
    }
  }

  Future<void> addTaskGroup(String name, {String? color}) async {
    try {
      await _repository.addTaskGroup(name, color: color);
      await loadGroups();
    } catch (e) {
      AppLogger.error('adding group', e);
    }
  }

  Future<void> completeTask(String id) async {
    try {
      await _repository.completeTask(id);
      await loadTasksWithCompleted(includeCompleted: true);
    } catch (e) {
      AppLogger.error('completing task', e);
    }
  }

  Future<void> uncompleteTask(String id) async {
    try {
      await _repository.uncompleteTask(id);
      await loadTasksWithCompleted(includeCompleted: true);
    } catch (e) {
      AppLogger.error('uncompleting task', e);
    }
  }

  Future<void> deleteTask(String id) async {
    try {
      await _repository.deleteTask(id);
      _tasks.removeWhere((t) => t.id == id);
      notifyListeners();
    } catch (e) {
      AppLogger.error('deleting task', e);
    }
  }

  Future<void> loadEvents() async {
    final uid = _currentUid;
    _followAccount();
    _isLoading = true;
    notifyListeners();
    try {
      _events = await _repository.getAllEvents();
      // Rebuild the notification schedule from the fresh list (covers add/edit/
      // delete since each routes through loadEvents). Fire-and-forget.
      unawaited(NotificationCenter.instance.sync());
    } catch (e) {
      AppLogger.error('loading events', e);
    } finally {
      _isLoading = false;
      _hasLoadedEvents = true;
      _eventsReadFor = uid;
      notifyListeners();
    }
  }

  Future<void> addCalendarEvent({
    required String title,
    required String date,
    String? time,
    int? durationMinutes,
    String? description,
    String? sourceType,
    String? sourceId,
    String? recurrenceRule,
    String? eventTypeId,
  }) async {
    try {
      await _repository.addEvent(
        title,
        date,
        time: time,
        durationMinutes: durationMinutes,
        description: description,
        sourceType: sourceType,
        sourceId: sourceId,
        recurrenceRule: recurrenceRule,
        eventTypeId: eventTypeId,
      );
      await loadEvents();
    } catch (e) {
      AppLogger.error('adding event', e);
    }
  }
}
